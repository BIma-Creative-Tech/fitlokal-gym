import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { proxies } from '../src/util.js';
test('semua berkas bisa dimuat', () => { for (const d of ['src', 'scripts', 'wa/src']) for (const f of readdirSync(d).filter(f => f.endsWith('.js'))) { const r = spawnSync(process.execPath, ['--check', `${d}/${f}`], { encoding: 'utf8' }); assert.equal(r.status, 0, d + '/' + f + r.stderr); } });
test('server menyala dengan semua pengaturan, lalu berhenti dengan rapi', async t => {
  const d = mkdtempSync(join(tmpdir(), 'gym-')), f = join(d, 'wa.json'), port = 20000 + process.pid % 20000; t.after(() => rmSync(d, { recursive: true })); writeFileSync(f, JSON.stringify({ contoh: { kind: 'gateway', url: 'http://127.0.0.1:1', token: 'z'.repeat(32) } }));
  const p = spawn(process.execPath, ['src/server.js'], { env: { ...process.env, PORT: port, DATABASE_URL: process.env.TEST_DATABASE_URL ?? 'postgres://x:x@127.0.0.1:1/x', QR_SECRET: 'q'.repeat(40), PHOTO_KEY: Buffer.alloc(32, 1).toString('base64'), WA_FILE: f, TRUST_PROXY: '127.0.0.1' }, stdio: ['ignore', 'pipe', 'ignore'] }), end = new Promise(r => p.on('exit', (c, s) => r(c ?? s))); t.after(() => p.kill('SIGKILL'));
  let log = ''; p.stdout.on('data', x => { log += x; });
  let s; for (let i = 0; i < 100 && s !== 200; i++) { await new Promise(r => setTimeout(r, 100)); s = await fetch(`http://127.0.0.1:${port}/`).then(r => r.status, () => 0); } assert.equal(s, 200);
  await fetch(`http://127.0.0.1:${port}/app.js`, { headers: { 'x-forwarded-for': '198.51.100.7, 203.0.113.9' } }).then(r => r.text()); for (let i = 0; i < 50 && !log.includes('"/app.js"'); i++) await new Promise(r => setTimeout(r, 50));
  assert.equal(JSON.parse(log.split('\n').find(x => x.includes('"/app.js"'))).req.ip, '203.0.113.9', 'IP diambil dari proxy, bukan dari isian pengirim'); p.kill('SIGTERM'); assert.equal(await end, 0);
});
test('TRUST_PROXY hanya menerima IP atau CIDR', () => {
  assert.equal(proxies(undefined), false); assert.equal(proxies(' '), false); assert.deepEqual(proxies('10.0.0.0/24, ::1'), ['10.0.0.0/24', '::1']);
  for (const x of ['1', 'true', '10.0.0.0/33', '10.0.0.0/0', '10.0.0.0/8/8', 'proxy']) assert.throws(() => proxies(x), /TRUST_PROXY/, x);
});
