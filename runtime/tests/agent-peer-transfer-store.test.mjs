// Unit coverage for the Host's connection-scoped chunked unary transfer store.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import {
  MAX_TRANSFER_BYTES, RemoteTransferError, RemoteTransferStore, TRANSFER_CHUNK_BYTES,
} from '../agent-host/lib/remote/transfer.js';

const ID1 = '01900000-0000-7000-8000-000000000001';
const ID2 = '01900000-0000-7000-8000-000000000002';
const ID3 = '01900000-0000-7000-8000-000000000003';
const rejects = (code, fn) => assert.throws(fn, error => error instanceof RemoteTransferError && error.code === code);

test('transfer protocol bounds match the Dart RemoteTunnelCarrier contract', () => {
  assert.equal(TRANSFER_CHUNK_BYTES, 512 * 1024);
  assert.equal(MAX_TRANSFER_BYTES, 288 * 1024 * 1024);
});

test('ordered chunks reassemble UTF-8 request bytes exactly and are consumed once', () => {
  const store = new RemoteTransferStore();
  const bytes = Buffer.from(JSON.stringify({ endpoint: 'session/prompt', payload: { args: { text: '多图'.repeat(300_000) } } }), 'utf8');
  const chunks = Math.ceil(bytes.length / TRANSFER_CHUNK_BYTES);
  assert.ok(chunks > 1);
  assert.deepEqual(store.open(ID1, bytes.length, chunks), { opened: true, transferId: ID1 });
  for (let i = 0; i < chunks; i++) {
    const data = bytes.subarray(i * TRANSFER_CHUNK_BYTES, Math.min((i + 1) * TRANSFER_CHUNK_BYTES, bytes.length)).toString('base64');
    assert.deepEqual(store.append(ID1, i, data), { accepted: true, transferId: ID1, index: i });
  }
  assert.ok(store.takeIncoming(ID1).equals(bytes));
  rejects('TRANSFER_NOT_FOUND', () => store.takeIncoming(ID1));
});

test('open rejects invalid ids, counts, sizes, duplicates, and excess concurrency', () => {
  const store = new RemoteTransferStore({ maxActive: 1, maxBytes: 2 * TRANSFER_CHUNK_BYTES });
  rejects('INVALID_MESSAGE', () => store.open('not-a-uuid', 10, 1));
  rejects('INVALID_MESSAGE', () => store.open(ID1, 0, 0));
  rejects('INVALID_MESSAGE', () => store.open(ID1, 2 * TRANSFER_CHUNK_BYTES + 1, 2 * TRANSFER_CHUNK_BYTES + 1));
  rejects('INVALID_MESSAGE', () => store.open(ID1, TRANSFER_CHUNK_BYTES + 1, 1));
  store.open(ID1, TRANSFER_CHUNK_BYTES + 1, 2);
  rejects('REQUEST_CONFLICT', () => store.open(ID1, 10, 1));
  rejects('RATE_LIMITED', () => store.open(ID2, 10, 1));
  assert.equal(store.close(ID1).closed, true);
  assert.equal(store.close(ID1).closed, false);
  assert.equal(store.open(ID2, 10, 1).opened, true);
});

test('malformed, oversized, out-of-order and incomplete chunks fail closed', () => {
  const store = new RemoteTransferStore({ chunkBytes: 4 });
  store.open(ID1, 6, 2);
  rejects('INVALID_MESSAGE', () => store.append(ID1, 0, 'YQ===')); // wrong encoded length
  rejects('TRANSFER_NOT_FOUND', () => store.append(ID1, 0, 'QUFB')); // bad chunk consumed state

  store.open(ID1, 6, 2);
  rejects('INVALID_MESSAGE', () => store.append(ID1, 0, 'QU!B')); // non-base64
  rejects('TRANSFER_NOT_FOUND', () => store.takeIncoming(ID1));

  store.open(ID1, 2, 1);
  rejects('INVALID_MESSAGE', () => store.append(ID1, 0, 'AB==')); // non-canonical trailing bits
  store.open(ID1, 6, 2);
  assert.equal(store.append(ID1, 0, 'QUFBQQ==').accepted, true);
  rejects('INVALID_MESSAGE', () => store.append(ID1, 0, 'QUFB')); // duplicate/out-of-order
  rejects('TRANSFER_NOT_FOUND', () => store.takeIncoming(ID1));

  store.open(ID1, 6, 2);
  store.append(ID1, 0, 'QUFBQQ==');
  rejects('INVALID_MESSAGE', () => store.takeIncoming(ID1)); // only one of two chunks
  rejects('TRANSFER_NOT_FOUND', () => store.append(ID1, 1, 'QkI='));
});

test('small responses stay inline; large responses are read back sequentially once', () => {
  const store = new RemoteTransferStore({ chunkBytes: 16, inlineResponseBytes: 32, maxBytes: 1024 });
  assert.deepEqual(store.encodeResponse(ID1, { ok: true }), { kind: 'inline', response: { ok: true } });
  const response = { ok: true, value: { base64: 'A'.repeat(100) } };
  const expected = Buffer.from(JSON.stringify(response), 'utf8');
  const descriptor = store.encodeResponse(ID2, response);
  assert.equal(descriptor.kind, 'chunked');
  assert.equal(descriptor.transferId, ID2);
  assert.equal(descriptor.totalBytes, expected.length);
  assert.equal(descriptor.totalChunks, Math.ceil(expected.length / 16));
  rejects('INVALID_MESSAGE', () => store.read(ID2, 1)); // wrong order consumes response
  rejects('TRANSFER_NOT_FOUND', () => store.read(ID2, 0));

  store.encodeResponse(ID3, response);
  const parts = [];
  for (let i = 0; i < Math.ceil(expected.length / 16); i++) {
    const chunk = store.read(ID3, i);
    assert.equal(chunk.transferId, ID3);
    assert.equal(chunk.index, i);
    parts.push(Buffer.from(chunk.data, 'base64'));
  }
  assert.ok(Buffer.concat(parts).equals(expected));
  rejects('TRANSFER_NOT_FOUND', () => store.read(ID3, 0));
});

test('response storage is bounded, close and clear release pending state', () => {
  const store = new RemoteTransferStore({ chunkBytes: 4, inlineResponseBytes: 4, maxBytes: 16, maxActive: 1 });
  rejects('RESPONSE_TOO_LARGE', () => store.encodeResponse(ID1, { x: 'x'.repeat(32) }));
  store.encodeResponse(ID1, { x: '12345678' });
  rejects('RATE_LIMITED', () => store.encodeResponse(ID2, { x: '12345678' }));
  assert.equal(store.close(ID1).closed, true);
  store.open(ID1, 8, 2);
  store.append(ID1, 0, 'QUFBQQ==');
  store.clear();
  rejects('TRANSFER_NOT_FOUND', () => store.takeIncoming(ID1));
});

test('idle transfers expire without explicit cleanup', async () => {
  const store = new RemoteTransferStore({ chunkBytes: 4, idleMs: 15 });
  store.open(ID1, 4, 1);
  await sleep(35);
  rejects('TRANSFER_NOT_FOUND', () => store.append(ID1, 0, 'QUFBQQ=='));
  store.encodeResponse(ID2, { x: '12345678' });
  await sleep(35);
  rejects('TRANSFER_NOT_FOUND', () => store.read(ID2, 0));
});
