// Connection-scoped inbound/outbound transfers for the ds-harness-remote tunnel.
// Mirrors the wire contract used by RemoteTunnelCarrier in packages/dsh_remote:
// an oversized unary request is uploaded as ordered, canonical base64 chunks,
// then committed as the same { endpoint, payload: { args } } envelope as a direct
// harness.remote.call. Oversized unary responses are read back in the same way.
import { Buffer } from 'node:buffer';

export const TRANSFER_CHUNK_BYTES = 512 * 1024;
export const MAX_TRANSFER_BYTES = 288 * 1024 * 1024;
export const INLINE_TRANSFER_RESPONSE_BYTES = 2 * 1024 * 1024;
const MAX_ACTIVE_PER_DIRECTION = 2;
const DEFAULT_IDLE_MS = 2 * 60_000;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export class RemoteTransferError extends Error {
  constructor(code, message, retryable = false) {
    super(message);
    this.name = 'RemoteTransferError';
    this.code = code;
    this.retryable = retryable;
  }
}

const bad = message => new RemoteTransferError('INVALID_MESSAGE', message);
const isId = value => typeof value === 'string' && UUID_RE.test(value);
const isPositiveInt = value => Number.isSafeInteger(value) && value > 0;
const isNonNegativeInt = value => Number.isSafeInteger(value) && value >= 0;

/**
 * Per-connection state. Nothing is keyed globally: a transfer id can only be
 * continued, committed, read, or closed on the authenticated connection that
 * opened it. All untrusted sizes are bounded before allocating or decoding.
 */
export class RemoteTransferStore {
  #incoming = new Map();
  #outgoing = new Map();
  #chunkBytes;
  #maxBytes;
  #inlineResponseBytes;
  #maxActive;
  #idleMs;

  constructor({
    chunkBytes = TRANSFER_CHUNK_BYTES,
    maxBytes = MAX_TRANSFER_BYTES,
    inlineResponseBytes = INLINE_TRANSFER_RESPONSE_BYTES,
    maxActive = MAX_ACTIVE_PER_DIRECTION,
    idleMs = DEFAULT_IDLE_MS,
  } = {}) {
    this.#chunkBytes = chunkBytes;
    this.#maxBytes = maxBytes;
    this.#inlineResponseBytes = inlineResponseBytes;
    this.#maxActive = maxActive;
    this.#idleMs = idleMs;
  }

  #arm(map, transferId, record) {
    clearTimeout(record.timer);
    record.timer = setTimeout(() => {
      if (map.get(transferId) === record) map.delete(transferId);
    }, this.#idleMs);
    record.timer.unref?.();
  }

  #remove(map, transferId) {
    const record = map.get(transferId);
    if (record === undefined) return false;
    clearTimeout(record.timer);
    map.delete(transferId);
    return true;
  }

  open(transferId, totalBytes, totalChunks) {
    if (!isId(transferId)) throw bad('transferId must be a UUID.');
    if (!isPositiveInt(totalBytes) || totalBytes > this.#maxBytes) {
      throw bad('transfer totalBytes is outside the allowed range.');
    }
    if (!isPositiveInt(totalChunks) || totalChunks !== Math.ceil(totalBytes / this.#chunkBytes)) {
      throw bad('transfer totalChunks does not match totalBytes.');
    }
    if (this.#incoming.has(transferId) || this.#outgoing.has(transferId)) {
      throw new RemoteTransferError('REQUEST_CONFLICT', 'The transfer id is already active.');
    }
    if (this.#incoming.size >= this.#maxActive) {
      throw new RemoteTransferError('RATE_LIMITED', 'Too many request transfers are active.', true);
    }
    const record = { totalBytes, totalChunks, chunks: [], receivedBytes: 0, timer: undefined };
    this.#incoming.set(transferId, record);
    this.#arm(this.#incoming, transferId, record);
    return { opened: true, transferId };
  }

  append(transferId, index, data) {
    if (!isId(transferId)) throw bad('transferId must be a UUID.');
    if (!isNonNegativeInt(index)) throw bad('transfer chunk index must be a non-negative integer.');
    if (typeof data !== 'string' || data.length === 0) throw bad('transfer chunk data must be non-empty base64.');
    const record = this.#incoming.get(transferId);
    if (record === undefined) throw new RemoteTransferError('TRANSFER_NOT_FOUND', 'The request transfer is not active.');
    if (index !== record.chunks.length || index >= record.totalChunks) {
      this.#remove(this.#incoming, transferId);
      throw bad('Request transfer chunks must arrive exactly once and in order.');
    }
    const expectedBytes = Math.min(this.#chunkBytes, record.totalBytes - index * this.#chunkBytes);
    // A canonical base64 string has exactly 4*ceil(n/3) characters. Check the
    // expected length first so a huge untrusted string is never decoded.
    if (data.length !== Math.ceil(expectedBytes / 3) * 4) {
      this.#remove(this.#incoming, transferId);
      throw bad('The request transfer chunk size is invalid.');
    }
    if (!/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(data)) {
      this.#remove(this.#incoming, transferId);
      throw bad('The request transfer chunk is not canonical base64.');
    }
    const bytes = Buffer.from(data, 'base64');
    if (bytes.length !== expectedBytes || bytes.toString('base64') !== data) {
      this.#remove(this.#incoming, transferId);
      throw bad('The request transfer chunk is not canonical base64.');
    }
    record.chunks.push(bytes);
    record.receivedBytes += bytes.length;
    this.#arm(this.#incoming, transferId, record);
    return { accepted: true, transferId, index };
  }

  /** Consume a complete upload. The id is released even if it is incomplete. */
  takeIncoming(transferId) {
    if (!isId(transferId)) throw bad('transferId must be a UUID.');
    const record = this.#incoming.get(transferId);
    if (record === undefined) throw new RemoteTransferError('TRANSFER_NOT_FOUND', 'The request transfer is not active.');
    this.#remove(this.#incoming, transferId);
    if (record.chunks.length !== record.totalChunks || record.receivedBytes !== record.totalBytes) {
      throw bad('The request transfer is incomplete.');
    }
    return Buffer.concat(record.chunks, record.totalBytes);
  }

  encodeResponse(transferId, response) {
    const bytes = Buffer.from(JSON.stringify(response), 'utf8');
    if (bytes.length <= this.#inlineResponseBytes) return { kind: 'inline', response };
    if (bytes.length > this.#maxBytes) {
      throw new RemoteTransferError('RESPONSE_TOO_LARGE', 'The response exceeds the bounded transfer limit.');
    }
    if (this.#outgoing.size >= this.#maxActive) {
      throw new RemoteTransferError('RATE_LIMITED', 'Too many response transfers are active.', true);
    }
    const record = {
      bytes,
      nextIndex: 0,
      totalChunks: Math.ceil(bytes.length / this.#chunkBytes),
      timer: undefined,
    };
    this.#outgoing.set(transferId, record);
    this.#arm(this.#outgoing, transferId, record);
    return { kind: 'chunked', transferId, totalBytes: bytes.length, totalChunks: record.totalChunks };
  }

  read(transferId, index) {
    if (!isId(transferId)) throw bad('transferId must be a UUID.');
    if (!isNonNegativeInt(index)) throw bad('transfer chunk index must be a non-negative integer.');
    const record = this.#outgoing.get(transferId);
    if (record === undefined) throw new RemoteTransferError('TRANSFER_NOT_FOUND', 'The response transfer is not active.');
    if (index !== record.nextIndex || index >= record.totalChunks) {
      this.#remove(this.#outgoing, transferId);
      throw bad('Response transfer chunks must be read exactly once and in order.');
    }
    const start = index * this.#chunkBytes;
    const end = Math.min(start + this.#chunkBytes, record.bytes.length);
    record.nextIndex += 1;
    if (record.nextIndex === record.totalChunks) this.#remove(this.#outgoing, transferId);
    else this.#arm(this.#outgoing, transferId, record);
    return { transferId, index, data: record.bytes.subarray(start, end).toString('base64') };
  }

  close(transferId) {
    if (!isId(transferId)) throw bad('transferId must be a UUID.');
    const incoming = this.#remove(this.#incoming, transferId);
    const outgoing = this.#remove(this.#outgoing, transferId);
    return { closed: incoming || outgoing, transferId };
  }

  clear() {
    for (const id of this.#incoming.keys()) this.#remove(this.#incoming, id);
    for (const id of this.#outgoing.keys()) this.#remove(this.#outgoing, id);
  }
}
