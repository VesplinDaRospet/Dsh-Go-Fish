// Fish shell host: owns process lifecycle, the official DSH engine and Remote.
// Hive rooms, AgentHub, the old Gateway and their background services are not
// imported or started here. The official engine runs as the same `dsh web` child.
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { mkdir } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createDiagnosticLog } from './diagnostic-log.js';
import { createDsh } from './dsh.js';
import { RemoteManager } from './remote/manager.js';
import { claimHost, DEFAULT_DATA_ROOT, lastHost } from './instance.js';
import { readAutostart, setAutostart } from './service/autostart.js';
import { readInstalled, RUNNER } from './service/install.js';
import { CliEnvironmentManager } from './agents/cli-env.js';
import { createShellIdentity } from './shell-identity.js';

export const VERSION = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).version;
const SERVICE_PATH = '/dsh-go/v1/agent-host';
const REMOTE_ACCOUNT_PATH = '/dsh-go/v1/remote-account';
const DSH_PATH = '/dsh-go/v1/dsh';
// Wire name shared with packages/dsh_client AgentHostPlace; changing it would strand phone/desktop clients.
const COOKIE = 'dsh-go-agents-auth';

function send(res, status, body) {
  const bytes = Buffer.from(JSON.stringify(body));
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': bytes.length,
    'cache-control': 'no-store',
  });
  res.end(bytes);
}
async function readJson(req, maxBytes = 4096) {
  const chunks = [];
  let bytes = 0;
  for await (const chunk of req) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    if ((bytes += buffer.length) > maxBytes) return {};
    chunks.push(buffer);
  }
  try { return Object(JSON.parse(Buffer.concat(chunks).toString('utf8'))); } catch { return {}; }
}
function error(res, status, code, message) { send(res, status, { error: { code, message } }); }

/** Starts only the Fish shell services. `dsh`/`remote` options remain injection points for tests. */
export async function startShellHost({ host = '127.0.0.1', port = 0, dataRoot = DEFAULT_DATA_ROOT, logger, build, onRestart, dsh: dshOptions, remote: remoteOptions } = {}) {
  await mkdir(dataRoot, { recursive: true });
  const last = await lastHost(dataRoot), lastPort = Number(last?.url?.split(':').at(-1));
  const token = last?.token ?? randomBytes(32).toString('base64url');
  const expected = Buffer.from(token);
  const matches = value => {
    const actual = Buffer.from(value ?? '');
    return actual.length === expected.length && timingSafeEqual(actual, expected);
  };
  const authenticated = req => matches(req.headers.authorization?.match(/^Bearer (.+)$/i)?.[1])
    || (req.headers.cookie ?? '').split(';').some(part => {
      const cookie = part.trim();
      return cookie.startsWith(`${COOKIE}=`) && matches(cookie.slice(COOKIE.length + 1));
    });
  const diagnosticLog = createDiagnosticLog(dataRoot, logger);
  const cliEnv = new CliEnvironmentManager();
  const startedAt = Date.now();
  let closing, release, restarting, remote, autostartReading;
  let dsh;
  try {
    const identity = createShellIdentity(dataRoot);
    dsh = createDsh({ dataRoot, cliEnv, ...dshOptions });
    const server = createServer((req, res) => {
      void handle(req, res).catch(() => {
        if (!res.headersSent) error(res, 500, 'failed', 'shell host request failed');
        else res.destroy();
      });
    });

    async function handle(req, res) {
      let url;
      try { url = new URL(req.url, 'http://localhost'); }
      catch { return error(res, 400, 'bad-request', 'invalid request URL'); }
      if (req.method === 'GET' && url.pathname === '/' && url.searchParams.has('token')) {
        if (!matches(url.searchParams.get('token'))) return error(res, 401, 'unauthorized', 'authentication required');
        res.writeHead(303, {
          location: '/',
          'set-cookie': `${COOKIE}=${token}; Path=/; HttpOnly; SameSite=Strict`,
          'cache-control': 'no-store', 'referrer-policy': 'no-referrer',
        });
        res.end(); return;
      }
      if (!authenticated(req)) return error(res, 401, 'unauthorized', 'authentication required');
      if (closing) return error(res, 503, 'disposed', 'shell host is closing');
      if (url.pathname === '/' && (req.method === 'GET' || req.method === 'HEAD')) {
        // Keep the host protocol name: the app, installer and Remote handshake use it to recognise a live host.
        send(res, 200, { name: 'dsh-go-agent-host', shell: 'dsh-fish-shell', version: VERSION, slim: true }); return;
      }
      if (url.pathname === SERVICE_PATH) return service(req, res, url);
      if (url.pathname === REMOTE_ACCOUNT_PATH) return remote.handle(req, res, url, { send, readJson: r => readJson(r, 16384), error });
      if (url.pathname === DSH_PATH) return dshRoute(req, res);
      if (url.pathname === '/dsh-go/v1/gateway' || url.pathname.startsWith('/dsh-go/v1/gateway/')) return error(res, 410, 'REMOVED_FEATURE', 'The legacy DSH Go Gateway and Hive are not part of the Fish shell.');
      return error(res, 404, 'not-found', 'no such route');
    }

    async function service(req, res, url) {
      let autostartChanged = false;
      if (req.method === 'POST') {
        const { action, autostart } = await readJson(req);
        if (action === 'stop') res.once('close', () => { void close().catch(() => {}); });
        else if (action === 'restart' && onRestart) res.once('close', restart);
        else if (action === 'restart-idle') return error(res, 410, 'REMOVED_FEATURE', 'Automatic idle restart depended on the retired AgentHub; use an explicit restart.');
        else if (typeof autostart === 'boolean' && build) {
          try { await setAutostart(autostart, RUNNER); autostartChanged = true; autostartReading = undefined; }
          catch (failure) { return error(res, 500, failure.code === 'unsupported' ? 'unsupported' : 'failed', failure.message); }
        } else return error(res, 400, 'bad-request', 'action must be stop or restart, or autostart a boolean; only an installed host restarts or starts by itself');
      } else if (req.method !== 'GET') return error(res, 405, 'method-not-allowed', 'method not allowed');
      else if (url.searchParams.get('ping') === '1') {
        return send(res, 200, { v: 1, version: VERSION, build, program: process.execPath, startedAt, restarting: restarting !== undefined, slim: true });
      }
      const readCurrentAutostart = () => {
        if (!build) return Promise.resolve({ supported: false, on: false });
        if (autostartChanged) return readAutostart();
        const pending = autostartReading ??= readAutostart().finally(() => { if (autostartReading === pending) autostartReading = undefined; });
        return pending;
      };
      const [installed, autostart] = await Promise.all([readInstalled(), readCurrentAutostart()]);
      send(res, 200, { v: 1, version: VERSION, build, program: process.execPath, startedAt, installed, autostart, restarting: restarting !== undefined, slim: true });
    }

    async function dshRoute(req, res) {
      if (req.method === 'GET') return send(res, 200, await dsh.status(undefined, { maxProbeMs: 2_000 }));
      if (req.method !== 'POST') return error(res, 405, 'method-not-allowed', 'method not allowed');
      const { action } = await readJson(req);
      if (action === 'join-desktop') return error(res, 410, 'REMOVED_FEATURE', 'Desktop Hive sharing is not part of the Fish shell.');
      if (action !== 'start' && action !== 'stop' && action !== 'restart' && action !== 'install') {
        return error(res, 400, 'bad-request', 'action must be start, stop, restart or install');
      }
      try {
        if (action === 'stop') { const { stopped } = await dsh.stop(); return send(res, 200, { ...await dsh.status(), stopped }); }
        send(res, 200, await dsh[action]());
      } catch (failure) {
        const status = failure.code === 'not-installed' || failure.code === 'stopped' ? 409 : 502;
        error(res, status, failure.code ?? 'failed', failure.message);
      }
    }

    const restart = () => { void close({ restart: true }).then(onRestart, onRestart); };
    server.on('upgrade', (_req, socket) => socket.end('HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n'));
    const listen = async at => { server.listen(at, host); await once(server, 'listening'); };
    if (port === 0 && lastPort > 0) await listen(lastPort).catch(() => listen(0));
    else await listen(port);

    const close = ({ restart = false } = {}) => closing ??= (async () => {
      clearInterval(restarting);
      remote?.close();
      const stopped = new Promise((resolve, reject) => server.close(failure => failure ? reject(failure) : resolve()));
      server.closeIdleConnections?.();
      const forceClose = setTimeout(() => server.closeAllConnections?.(), 250);
      forceClose.unref?.();
      // The small ownership state machine is shared with the legacy host: never stop an inherited engine during handover.
      const dshStopped = !restart && release ? dsh.stop() : undefined;
      try { await Promise.all([stopped.finally(() => clearTimeout(forceClose)), dshStopped]); }
      finally {
        diagnosticLog.close();
        if (dshStopped) await dshStopped.catch(() => {});
        if (!restart) await release?.();
      }
    })();

    const address = server.address();
    const hostname = address.family === 'IPv6' ? `[${address.address}]` : address.address;
    const local = { '0.0.0.0': '127.0.0.1', '::': '[::1]' }[address.address] ?? hostname;
    try {
      release = await claimHost(dataRoot, { v: 1, url: `http://${local}:${address.port}`, token, pid: process.pid, version: VERSION, build, program: process.execPath });
      remote = new RemoteManager({ dataRoot, gateway: identity, dsh, version: VERSION, logger: diagnosticLog, ...remoteOptions });
    } catch (failure) { await close(); throw failure; }
    return { url: `http://${hostname}:${address.port}/?token=${token}`, close, dsh, remote, identity, slim: true };
  } catch (failure) {
    if (!closing) diagnosticLog.close();
    throw failure;
  }
}
