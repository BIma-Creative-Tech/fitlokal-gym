import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
test('semua berkas bisa dimuat', () => { for (const d of ['src', 'scripts', 'wa/src']) for (const f of readdirSync(d).filter(f => f.endsWith('.js'))) { const r = spawnSync(process.execPath, ['--check', `${d}/${f}`], { encoding: 'utf8' }); assert.equal(r.status, 0, d + '/' + f + r.stderr); } });
test('server menyala dengan semua pengaturan, lalu berhenti dengan rapi', async t => {
  const d = mkdtempSync(join(tmpdir(), 'gym-')), f = join(d, 'wa.json'), port = 20000 + process.pid % 20000; t.after(() => rmSync(d, { recursive: true })); writeFileSync(f, JSON.stringify({ contoh: { kind: 'gateway', url: 'http://127.0.0.1:1', token: 'z'.repeat(32) } }));
  const p = spawn(process.execPath, ['src/server.js'], { env: { ...process.env, PORT: port, DATABASE_URL: process.env.TEST_DATABASE_URL ?? 'postgres://x:x@127.0.0.1:1/x', QR_SECRET: 'q'.repeat(40), PHOTO_KEY: Buffer.alloc(32, 1).toString('base64'), WA_FILE: f }, stdio: 'ignore' }), end = new Promise(r => p.on('exit', (c, s) => r(c ?? s))); t.after(() => p.kill('SIGKILL'));
  let s; for (let i = 0; i < 100 && s !== 200; i++) { await new Promise(r => setTimeout(r, 100)); s = await fetch(`http://127.0.0.1:${port}/`).then(r => r.status, () => 0); } assert.equal(s, 200); p.kill('SIGTERM'); assert.equal(await end, 0);
});
