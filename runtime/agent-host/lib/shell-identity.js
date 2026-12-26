// Fish shell identity only: keeps Remote pairing stable using the same identity.json
// as the retired Gateway, without opening sockets, discovery, firewall or relay code.
import { createHash } from 'node:crypto';
import { chmodSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { hostname } from 'node:os';
import { join } from 'node:path';
import { generateKey } from './gateway/noise.js';

export function createShellIdentity(dataRoot, { name = hostname().replace(/\.local$/i, '') } = {}) {
  const dir = join(dataRoot, 'gateway');
  const file = join(dir, 'identity.json');
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  let identity;
  try { identity = JSON.parse(readFileSync(file, 'utf8')); } catch { /* first run */ }
  if (typeof identity?.privateKey !== 'string' || typeof identity?.publicKey !== 'string') {
    const key = generateKey();
    identity = { v: 1, privateKey: key.privateKey.toString('base64url'), publicKey: key.publicKey.toString('base64url'), name, port: 0 };
    const temporary = file + '.tmp-' + process.pid;
    writeFileSync(temporary, JSON.stringify(identity), { mode: 0o600 });
    renameSync(temporary, file);
  }
  const key = { privateKey: Buffer.from(identity.privateKey, 'base64url'), publicKey: Buffer.from(identity.publicKey, 'base64url') };
  if (key.privateKey.length === 0 || key.publicKey.length === 0) throw new Error('The shell identity file is invalid.');
  try { chmodSync(file, 0o600); } catch { /* Windows ACLs own file access */ }
  return {
    id: createHash('sha256').update(key.publicKey).digest('hex').slice(0, 16),
    key,
    name: typeof identity.name === 'string' && identity.name ? identity.name : name,
  };
}
