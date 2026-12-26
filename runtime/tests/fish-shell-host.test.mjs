// Isolated regression for the Fish shell host. No installed engine, live data or network relay.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { startShellHost, VERSION } from '../agent-host/lib/shell-host.js';
import { createShellIdentity } from '../agent-host/lib/shell-identity.js';

const LIB = new URL('../agent-host/lib/', import.meta.url);

async function staticGraph(entry) {
  const seen = new Set();
  async function visit(file) {
    if (seen.has(file)) return;
    seen.add(file);
    const source = await readFile(new URL(file, LIB), 'utf8');
    // Only eager, top-level imports. Legacy agentBackends imports are lazy and require an explicitly injected hub.
    for (const match of source.matchAll(/^import\s+(?:[^'"]*?\s+from\s+)?['"](\.[^'"]+)['"]/gm)) {
      const next = new URL(match[1], new URL(file, LIB)).pathname.slice(LIB.pathname.length);
      await visit(next);
    }
  }
  await visit(entry);
  return seen;
}

test('slim host eagerly reaches no Hive/AgentHub/Gateway/web-hive services', async () => {
  const graph = await staticGraph('shell-host.js');
  assert.ok(graph.size >= 15 && graph.size < 30, 'unexpected eager dependency count: ' + graph.size);
  for (const file of graph) assert.doesNotMatch(file, /(?:^|\/)(?:agents\/hub|web-hive|gateway\/gateway|hive\/|rooms\/|channels\/|peers\/|neighbours\/)/, file);
});

test('authenticated slim host exposes only shell routes, keeps identity, and closes cleanly', async () => {
  const dataRoot = await mkdtemp(join(tmpdir(), 'dsh-fish-shell-test-'));
  const home = await mkdtemp(join(tmpdir(), 'dsh-fish-shell-home-'));
  let host;
  try {
    const before = createShellIdentity(dataRoot);
    assert.equal(before.id, createShellIdentity(dataRoot).id);
    host = await startShellHost({ dataRoot, port: 0, dsh: { home, env: { ...process.env } } });
    const token = new URL(host.url).searchParams.get('token');
    const call = (path, init = {}) => fetch(new URL(path, host.url), {
      redirect: 'manual', ...init, headers: { authorization: 'Bearer ' + token, ...init.headers },
    });
    assert.equal((await fetch(new URL('/', host.url))).status, 401);
    assert.equal(host.slim, true);
    const root = await (await call('/')).json();
    assert.deepEqual(root, { name: 'dsh-go-agent-host', shell: 'dsh-fish-shell', version: VERSION, slim: true });
    const service = await (await call('/dsh-go/v1/agent-host?ping=1')).json();
    assert.equal(service.slim, true);
    assert.equal(service.version, VERSION);
    assert.equal(service.build, undefined);
    const state = await (await call('/dsh-go/v1/remote-account')).json();
    assert.equal(state.signedIn, false);
    assert.equal(state.status, 'off');
    assert.equal(state.gatewayId, before.id);
    assert.equal(state.hostIdentityKey, before.key.publicKey.toString('base64url'));
    const after = JSON.parse(await readFile(join(dataRoot, 'gateway', 'identity.json'), 'utf8'));
    assert.equal(after.privateKey, before.key.privateKey.toString('base64url'));
    for (const path of ['/dsh-go/v1/gateway', '/dsh-go/v1/gateway/status']) {
      const removed = await call(path);
      assert.equal(removed.status, 410);
      assert.equal((await removed.json()).error.code, 'REMOVED_FEATURE');
    }
    for (const [path, action] of [['/dsh-go/v1/dsh', 'join-desktop'], ['/dsh-go/v1/agent-host', 'restart-idle']]) {
      const removed = await call(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ action }) });
      assert.equal(removed.status, 410, action);
      assert.equal((await removed.json()).error.code, 'REMOVED_FEATURE');
    }
    const status = await call('/dsh-go/v1/dsh');
    assert.equal(status.status, 200);
    const engine = await status.json();
    assert.equal(typeof engine, 'object');
    assert.equal(host.remote.state().signedIn, false);
    await host.close();
    await host.close();
    await assert.rejects(fetch(new URL('/', host.url)));
    host = undefined;
    const again = await startShellHost({ dataRoot, port: 0, dsh: { home, env: { ...process.env } } });
    try {
      assert.equal(again.identity.id, before.id);
      assert.equal(Buffer.compare(again.identity.key.privateKey, before.key.privateKey), 0);
    } finally { await again.close(); }
  } finally {
    if (host) await host.close();
    await rm(dataRoot, { recursive: true, force: true });
    await rm(home, { recursive: true, force: true });
  }
});
