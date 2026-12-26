#!/usr/bin/env node
// Fish shell runtime entry. No Hive, rooms, Gateway, pairing or remote-control CLI.
import { resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { cleanAgentDiagnostic } from '../lib/agents/diagnostics.js';
import { findHost } from '../lib/instance.js';
import { setAutostart } from '../lib/service/autostart.js';
import { contentHash, install, readInstalled, RUNNER, start, stop, uninstall } from '../lib/service/install.js';
import { startShellHost, VERSION } from '../lib/shell-host.js';

const log = message => console.error(cleanAgentDiagnostic(String(message)));
const RESTART = 75, ALREADY_RUNNING = 3;
const USAGE = 'usage: dsh-fish-shell <serve|start|status|stop|autostart|update|uninstall> [--data <dir>]';

const commands = {
  async serve({ host, port, dataRoot }) {
    const supervised = process.env.DSH_GO_HOST_SUPERVISED === '1';
    delete process.env.DSH_GO_HOST_SUPERVISED;
    const service = await startShellHost({
      host, port, dataRoot, logger: { debug: log, warn: log },
      ...supervised ? { build: await contentHash(), onRestart: () => process.exit(RESTART) } : {},
    });
    const end = () => { service.close().catch(failure => { log(failure.message); process.exitCode = 1; }); };
    process.on('SIGTERM', end);
    process.on('SIGINT', end);
    if (!supervised) console.log(service.url);
  },
  async start({ args, dataRoot, id, json }) {
    if (!await readInstalled()) await install({ id, dataRoot });
    const running = await start(dataRoot, args);
    console.log(json ? JSON.stringify(running) : running.url + '/?token=' + running.token);
  },
  async status({ dataRoot }) {
    const running = await findHost(dataRoot);
    console.log(running ? 'running: ' + running.url + ' (pid ' + running.pid + ', version ' + running.version + ')' : 'not running');
    if (!running) process.exitCode = 1;
  },
  async stop({ dataRoot }) {
    console.log(await stop(dataRoot) ? 'stopped' : 'not running');
  },
  async autostart({ rest: [value], dataRoot, id }) {
    if (value !== 'on' && value !== 'off') throw new Error(USAGE);
    if (dataRoot) throw new Error('what starts with the computer uses the default data directory');
    if (value === 'on' && !await readInstalled()) await install({ id, dataRoot });
    const { on, needsLogin } = await setAutostart(value === 'on', RUNNER);
    console.log(on ? 'on' + (needsLogin ? ', from when you sign in until you sign out' : '') : 'off');
  },
  async update({ dataRoot, id }) { console.log((await install({ id, dataRoot })).id); },
  async uninstall({ dataRoot }) { await uninstall(dataRoot); console.log('removed'); },
};

try {
  const { values, positionals: [command, ...rest] } = parseArgs({
    allowPositionals: true,
    options: {
      host: { type: 'string' }, port: { type: 'string', default: '0' }, data: { type: 'string' },
      id: { type: 'string', default: VERSION }, json: { type: 'boolean' }, version: { type: 'boolean' },
    },
  });
  if (values.version) console.log(VERSION);
  else {
    if (!Object.hasOwn(commands, command ?? '') || rest.length > (command === 'autostart' ? 1 : 0)) throw new Error(USAGE);
    const port = Number(values.port);
    if (!/^\d+$/.test(values.port) || port > 65535) throw new Error('--port must be an integer from 0 to 65535');
    if (values.host === '' || values.data === '') throw new Error('--host and --data must not be empty');
    const dataRoot = values.data && resolve(values.data);
    const args = ['--port', values.port, ...values.host ? ['--host', values.host] : [], ...dataRoot ? ['--data', dataRoot] : []];
    await commands[command]({ host: values.host, port, dataRoot, args, rest, id: values.id, json: values.json });
  }
} catch (failure) {
  log(failure?.message ?? failure);
  process.exitCode = failure?.code === 'already-running' ? ALREADY_RUNNING : 1;
}
