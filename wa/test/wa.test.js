import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { EventEmitter, once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { makeServer } from '../src/http.js';
import { Late, Session, Stopped, authState } from '../src/session.js';
import { openStore } from '../src/store.js';
const eq = assert.equal, KEY = randomBytes(32).toString('base64'), TOKEN = 'z'.repeat(40), A = '+6281211110001';
const folder = t => { const d = mkdtempSync(join(tmpdir(), 'wa-')); t.after(() => rmSync(d, { recursive: true })); return join(d, 'sesi.db'); };
/** Pengganti koneksi WhatsApp. */
function palsu(t, opt = {}) {
  const sent = [], logs = [], socks = [], store = openStore(folder(t), KEY), make = cfg => { const s = { ev: new EventEmitter(), cfg, requestPairingCode: async () => 'ABCD1234', onWhatsApp: async n => [{ exists: n !== '6281299990000', jid: n + '@s.whatsapp.net' }], sendMessage: async (jid, m) => { if (opt.broken) throw new Error('rahasia ' + m.text); sent.push([jid, m.text]); }, end() {} }; socks.push(s); return s; };
  const s = new Session({ store, number: A, make, log: x => logs.push(x), gap: { otp: [0, 0], info: [0, 0] }, ...opt }); s.start(); t.after(() => { s.stop(); store.close(); }); return { s, sent, logs, socks, store, emit: (e, x) => socks.at(-1).ev.emit(e, x), open: () => socks.at(-1).ev.emit('connection.update', { connection: 'open' }) };
}
const putus = statusCode => ({ connection: 'close', lastDisconnect: { error: { output: { statusCode } } } });
test('sesi tersimpan terenkripsi, terbaca lagi, dan kunci salah ditolak', async t => {
  const f = folder(t), a = openStore(f, KEY), st = authState(a); st.creds.pairingCode = 'RAHASIA1'; st.save(); await st.keys.set({ session: { '6281211110001.0': Buffer.from('kunci-sesi') }, 'pre-key': { 1: { public: Buffer.from('p') } } }); a.close();
  const isi = readFileSync(f).toString('latin1'); assert.ok(!/RAHASIA1|6281211110001|kunci-sesi/.test(isi)); const b = openStore(f, KEY), s2 = authState(b); eq(s2.creds.pairingCode, 'RAHASIA1'); eq(Buffer.from((await s2.keys.get('session', ['6281211110001.0']))['6281211110001.0']).toString(), 'kunci-sesi'); await s2.keys.set({ session: { '6281211110001.0': null } }); eq((await s2.keys.get('session', ['6281211110001.0']))['6281211110001.0'], null); b.close();
  const c = openStore(f, randomBytes(32).toString('base64')); eq(c.get('creds'), null); c.close(); assert.throws(() => openStore(f, 'pendek'));
});
test('kirim lewat HTTP: token, isi, status, dan tidak ada nomor di log', async t => {
  const w = palsu(t), srv = makeServer(w.s, TOKEN, x => w.logs.push(x)).listen(0, '127.0.0.1'); await once(srv, 'listening'); t.after(() => srv.close()); const u = 'http://127.0.0.1:' + srv.address().port, kirim = async (b, token = TOKEN) => { const r = await fetch(u + '/send', { method: 'POST', headers: { authorization: 'Bearer ' + token }, body: JSON.stringify(b) }); await r.arrayBuffer(); return r.status; }, x = { to: A, kind: 'otp', text: '123456 kode' };
  eq((await fetch(u + '/health')).status, 503); eq(await kirim(x), 503); w.open(); eq((await fetch(u + '/health')).status, 200); eq(await kirim(x, 'salah'), 401); eq(await kirim({ ...x, to: '0812' }), 400); eq(await kirim({ ...x, text: 'a'.repeat(5000) }), 400); eq(await kirim(x), 204); assert.deepEqual(w.sent, [['6281211110001@s.whatsapp.net', '123456 kode']]); eq(await kirim({ ...x, to: '+6281299990000' }), 422); assert.throws(() => makeServer(w.s, 'pendek'));
  assert.ok(!/8121|123456/.test(w.logs.join()));
});
test('STOP menghentikan pemberitahuan, bukan kode, dan MULAI mengaktifkan lagi', async t => {
  const w = palsu(t), pesan = (c, key = { remoteJid: '123@lid', remoteJidAlt: '6281211110001@s.whatsapp.net' }) => w.emit('messages.upsert', { type: 'notify', messages: [{ key, message: { conversation: c } }] }); w.open(); pesan(' stop '); await assert.rejects(w.s.send(A, 'info', 'halo')); await w.s.send(A, 'otp', 'kode'); pesan('STOP', { remoteJid: '6281211110002@s.whatsapp.net', fromMe: true }); await w.s.send('+6281211110002', 'info', 'halo'); pesan('mulai'); await w.s.send(A, 'info', 'halo'); eq(w.sent.length, 3);
  w.emit('messages.upsert', { type: 'append', messages: [{ key: { remoteJid: '6281211110001@s.whatsapp.net' }, message: { ephemeralMessage: { message: { extendedTextMessage: { text: 'Stop' } } } } }] }); await assert.rejects(w.s.send(A, 'info', 'halo'), Stopped);
});
test('batas harian, urutan, dan kegagalan tidak menahan pesan berikutnya', async t => {
  let t0 = Date.parse('2027-01-04T03:00:00Z'); const w = palsu(t, { daily: 2, now: () => t0 }); w.open(); const r = await Promise.allSettled([w.s.send('+6281299990000', 'otp', 'x'), w.s.send(A, 'otp', '1'), w.s.send(A, 'info', '2'), w.s.send(A, 'otp', '3')]); assert.deepEqual(r.map(x => x.status), ['rejected', 'fulfilled', 'fulfilled', 'rejected']); assert.deepEqual(w.sent.map(x => x[1]), ['1', '2']); t0 += 864e5; await w.s.send(A, 'otp', '4'); eq(w.sent.length, 3);
});
test('sambungan: kode penautan sekali, sambung ulang, dan berhenti bila diblokir', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] }); const w = palsu(t); w.emit('connection.update', { qr: 'x' }); w.emit('connection.update', { qr: 'y' }); await new Promise(setImmediate); w.socks[0].cfg.auth.creds.registered = true; eq(w.logs.filter(x => x.includes('ABCD1234')).length, 1);
  w.emit('connection.update', putus(515)); t.mock.timers.tick(500); eq(w.socks.length, 2); w.socks[0].ev.emit('connection.update', { connection: 'open' }); eq(w.s.ready, false, 'koneksi lama diabaikan'); w.socks[1].cfg.auth.creds.account = {}; w.open(); eq(w.s.ready, true);
  w.emit('connection.update', putus(428)); eq(w.s.ready, false); t.mock.timers.tick(2000); eq(w.socks.length, 3); w.store.set([['stop|1', '1']]); w.emit('connection.update', putus(401)); t.mock.timers.tick(30_000); eq(w.socks.length, 4); eq(w.store.get('stop|1'), '1'); eq(w.store.get('creds'), null); w.emit('connection.update', putus(403)); t.mock.timers.tick(3e5); eq(w.socks.length, 4);
});
test('kiriman yang tidak jelas nasibnya diulang paling banyak sekali', async t => {
  const w = palsu(t); w.open(); let n = 0; w.socks[0].sendMessage = async () => { n++; throw new Error('putus'); }; for (let i = 0; i < 4; i++) await assert.rejects(w.s.send(A, 'info', 'halo', { id: 'p' })); eq(n, 2);
});
test('pesan dengan id sama tidak dobel, yang terlambat dibuang, dan putus sebelum tertaut meminta kode baru', async t => {
  const w = palsu(t); w.open(); let lepas; const sock = w.socks[0], asli = sock.onWhatsApp; sock.onWhatsApp = async n => { await new Promise(r => { lepas = r; }); return asli(n); };
  const a = w.s.send(A, 'otp', '1', { id: 'x' }), b = w.s.send(A, 'otp', '1', { id: 'x' }), c = w.s.send(A, 'otp', '2', { id: 'y', waitMs: 5 }); await new Promise(r => setTimeout(r, 30)); sock.onWhatsApp = asli; lepas(); await a; await b; await assert.rejects(c, Late); eq(w.sent.length, 1);
  await w.s.send(A, 'otp', '1', { id: 'x' }); eq(w.sent.length, 1); await w.s.send(A, 'otp', '2', { id: 'y' }); eq(w.sent.length, 2);
  sock.cfg.auth.creds.registered = true; t.mock.timers.enable({ apis: ['setTimeout'] }); w.emit('connection.update', putus(408)); t.mock.timers.tick(5000); eq(w.socks.length, 2); assert.ok(!w.socks[1].cfg.auth.creds.registered); w.emit('connection.update', { qr: 'x' }); await new Promise(setImmediate); eq(w.logs.filter(x => x.includes('ABCD1234')).length, 1);
});
