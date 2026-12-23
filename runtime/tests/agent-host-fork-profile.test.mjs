import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { autostartName } from '../agent-host/lib/service/autostart.js';

const source = fileURLToPath(new URL('../agent-host/lib/service/run.mjs', import.meta.url));

test('fork selects its own login entry without changing upstream defaults', () => {
  assert.equal(autostartName({}), 'dsh-go-agents');
  assert.equal(autostartName({ DSH_GO_AUTOSTART_NAME: 'dsh-go-fish-agents' }), 'dsh-go-fish-agents');
});

// Run the real standalone supervisor from a throwaway <root>/host install. Its fake version
// reports the arguments and environment it was actually given, then exits like a stopped host.
function runSupervisor(args, overrides = {}) {
  const root = mkdtempSync(join(tmpdir(), 'dsh-supervisor-fork-'));
  try {
    const host = join(root, 'host');
    const version = join(host, 'versions', 'h');
    mkdirSync(join(version, 'bin'), { recursive: true });
    copyFileSync(source, join(host, 'run.mjs'));
    writeFileSync(join(host, 'state.json'), JSON.stringify({ current: { id: 'test', hash: 'h' } }));
    writeFileSync(join(version, 'bin', 'dsh-go-agents.js'), [
      "const fs = require('fs');",
      "fs.writeFileSync(process.env.PROBE_OUTPUT, JSON.stringify({ args: process.argv.slice(2), env: process.env }));",
      'process.exit(0);',
    ].join('\n'));
    const probe = join(root, 'probe.json');
    const env = { ...process.env, PROBE_OUTPUT: probe, ...overrides };
    for (const key of ['DSH_HOME', 'DSH_GO_HOST_HOME', 'DSH_GO_AUTOSTART_NAME']) if (!(key in overrides)) delete env[key];
    const result = spawnSync(process.execPath, [join(host, 'run.mjs'), ...args], { env, encoding: 'utf8', timeout: 10_000, windowsHide: true });
    assert.equal(result.status, 0, result.stderr || result.error?.message);
    return { root, probe: JSON.parse(readFileSync(probe, 'utf8')) };
  } catch (error) {
    rmSync(root, { recursive: true, force: true });
    throw error;
  }
}

test('installed supervisor supplies fork data, engine and login identity when launched without the app environment', () => {
  const { root, probe } = runSupervisor(['--port', '51321']);
  try {
    assert.deepEqual(probe.args, ['serve', '--port', '51321', '--data', join(root, 'agents')]);
    assert.equal(probe.env.DSH_HOME, join(root, 'engine'));
    assert.equal(probe.env.DSH_GO_HOST_HOME, join(root, 'host'));
    assert.equal(probe.env.DSH_GO_AUTOSTART_NAME, 'dsh-go-fish-agents');
    assert.equal(probe.env.DSH_GO_HOST_SUPERVISED, '1');
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('installed supervisor keeps explicit caller data but never inherits an upstream engine profile', () => {
  const data = join(tmpdir(), 'explicit-data-root');
  const inherited = { DSH_HOME: join(tmpdir(), 'upstream-engine'), DSH_GO_HOST_HOME: join(tmpdir(), 'upstream-host'), DSH_GO_AUTOSTART_NAME: 'dsh-go-agents' };
  const { root, probe } = runSupervisor(['--port', '0', '--data', data], inherited);
  try {
    assert.deepEqual(probe.args, ['serve', '--port', '0', '--data', data]);
    assert.equal(probe.env.DSH_HOME, join(root, 'engine'));
    assert.equal(probe.env.DSH_GO_HOST_HOME, join(root, 'host'));
    assert.equal(probe.env.DSH_GO_AUTOSTART_NAME, 'dsh-go-fish-agents');
  } finally { rmSync(root, { recursive: true, force: true }); }
});
