import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { createServer } from 'node:http';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setup } from './helpers.js';
import { readKeys } from '../src/photos.js';
import { makeSender, readSenders, sendError, sendQueue } from '../src/wa.js';
const eq = assert.equal, A = '+6281211110001', B = '+6281211110002', PW = 'password-baru-uji', image = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(300, 7)]).toString('base64');
async function dunia(t) {
  const out = [], wa = { otp: async (to, x) => { if (wa.tahan) { wa.kode = x.code; await wa.tahan; } if (wa.down) throw sendError('mati', false, wa.down === 'pasti'); out.push({ to, ...x }); }, invite: async (to, x) => { if (wa.down) throw sendError('mati', wa.down === 'nomor', wa.down !== true); out.push({ to, invite: true, ...x }); } };
  const w = await setup({ senders: new Map([['contoh', wa]]), photoKeys: readKeys(randomBytes(32).toString('base64')) }); t.after(w.close); const adm = await w.login('dewi.admin'); let n = 0;
  const member = async (phone, lunas = true) => { const m = (await w.call(adm, 'POST', '/members', { name: 'Uji Kode', phone, born: '1995-03-02', branchId: w.a.branches[0], privacyAccepted: true })).b; if (lunas) { const i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-wa-00' + n++ }); } return m.id; };
  const minta = async (phone, gym = 'contoh', ticket = randomUUID(), ip = '10.0.0.1') => { const r = await w.app.inject({ method: 'POST', url: '/v1/login/code', payload: { gym, phone, ticket }, remoteAddress: ip }); await new Promise(setImmediate); return { s: r.statusCode, b: { ...r.json(), ticket } }; }, pakai = (tickets, code, next = PW) => w.call(null, 'POST', '/login/code/confirm', { gym: 'contoh', tickets: [tickets].flat(), code, next });
  const masuk = async (phone, next) => { w.plus(61_000); const r = await minta(phone); await new Promise(setImmediate); return (await pakai(r.b.ticket, out.at(-1).code, next)).b; };
  const gym = (await w.db.gyms()).find(g => g.slug === 'contoh'), antre = () => sendQueue(w.db, gym, wa, () => new Date(w.clock.t));
  return { ...w, out, wa, adm, member, minta, pakai, masuk, antre };
}
test('pembayaran pertama mengirim petunjuk, lalu member membuat password sendiri', async t => {
  const w = await dunia(t), id = await w.member(A); eq(await w.antre(), 1); eq(w.out[0].to, A); eq(w.out[0].gym.length > 0, true); eq(await w.antre(), 0);
  const r = await w.minta('0812-1111-0001'); eq(r.s, 200); eq(r.b.code, undefined); const { code, to } = w.out.at(-1); eq(to, A); assert.match(code, /^\d{6}$/);
  const x = await w.pakai(r.b.ticket, code); eq(x.s, 200); eq(x.b.username, 'uji.kode'); eq(x.b.mustChange, false); eq((await w.call(x.b.token, 'GET', '/my')).s, 200); eq((await w.pakai(r.b.ticket, code)).b.error, 'bad_code');
  for (const u of ['uji.kode', '081211110001', A]) assert.ok(await w.login(u, 'contoh', PW)); eq(await w.login('081211110009', 'contoh', PW), undefined);
  const d = (await w.call(w.adm, 'GET', '/members/' + id)).b.wa; eq(d.last.status, 'sent'); const db = JSON.stringify((await w.exec('select * from otp')).rows); assert.ok(!db.includes(code));
});
test('kode: salah 5 kali, kedaluwarsa, milik ponsel lain, dan batas permintaan', async t => {
  const w = await dunia(t); await w.member(A); const r = await w.minta(A), { code } = w.out.at(-1), salah = code === '000000' ? '000001' : '000000';
  await w.minta(A); eq(w.out.length, 1, 'jeda 1 menit'); eq((await w.pakai(randomUUID(), code)).b.error, 'bad_code'); for (let i = 0; i < 5; i++) eq((await w.pakai(r.b.ticket, salah)).s, 422); eq((await w.pakai(r.b.ticket, code)).b.error, 'bad_code');
  w.plus(61_000); const r2 = await w.minta(A); w.plus(10 * 6e4); eq((await w.pakai(r2.b.ticket, w.out.at(-1).code)).s, 422);
  for (let i = 0; i < 6; i++) { w.plus(61_000); eq((await w.minta(A)).s, 200); } eq(w.out.length, 4, 'satu jaringan paling banyak 4 sehari'); w.plus(61_000); await w.minta(A, 'contoh', undefined, '10.0.0.2'); eq(w.out.length, 5, 'jaringan lain masih bisa');
  for (let i = 0; i < 12; i++) { w.plus(61_000); await w.minta(A, 'contoh', undefined, '10.0.1.' + i); } eq(w.out.length, 10, 'paling banyak 10 sehari'); w.plus(864e5); await w.minta(A); eq(w.out.length, 11);
});
test('kiriman ulang, jawaban yang hilang, dan gagal kirim tidak menghilangkan kode atau jatah', async t => {
  const w = await dunia(t); await w.member(A); const r = await w.minta(A), k1 = w.out.at(-1).code, lagi = await w.minta(A); eq(w.out.length, 1); await w.minta(A, 'contoh', r.b.ticket); eq(w.out.length, 1); eq((await w.pakai([lagi.b.ticket, r.b.ticket], k1)).s, 200, 'tiket pertama tetap berlaku');
  for (let i = 0; i < 8; i++) { w.wa.down = 'pasti'; await w.minta(A); await new Promise(x => setTimeout(x, 15)); } w.wa.down = false; w.plus(61_000); await w.minta(A); eq(w.out.length, 2);
});
test('jawaban sama untuk nomor asing, belum bayar, dan akun nonaktif', async t => {
  const w = await dunia(t); await w.member(A, false); const id = await w.member(B); await w.masuk(B); const n = w.out.length; await w.exec('update account set active = false where id = (select account_id from member where id = $1)', [id]); w.plus(61_000);
  for (const p of [A, B, '081299990000']) { const r = await w.minta(p); eq(r.s, 200); assert.deepEqual(Object.keys(r.b), ['minutes', 'ticket']); eq((await w.pakai(r.b.ticket, '123123')).b.error, 'bad_code'); } eq(w.out.length, n); eq((await w.minta(A, 'gymlain')).b.error, 'wa_off'); eq((await w.minta(A, 'tidak-ada')).s, 404);
});
test('kode lama tidak berlaku setelah nomor diganti, dan member diberi tahu', async t => {
  const w = await dunia(t), id = await w.member(A), x = await w.masuk(A); w.plus(61_000); const r = await w.minta(A), { code } = w.out.at(-1); eq((await w.call(w.adm, 'PATCH', '/members/' + id, { phone: B })).s, 200);
  eq((await w.pakai(r.b.ticket, code)).s, 422); const n = (await w.call(x.token, 'GET', '/my')).b.notices[0]; eq(n.kind, 'account'); assert.match(n.body, /0002/);
});
test('foto: kode ke nomor pemulihan membuka, nomor yang diganti staf tidak', async t => {
  const w = await dunia(t), id = await w.member(A), a = await w.masuk(A), foto = randomUUID(); await w.call(a.token, 'PATCH', '/my/consents', { photo: true }); eq((await w.call(a.token, 'GET', '/my/photos')).b.recovery, '+6281••••001'); await w.call(a.token, 'POST', '/my/photo-pin', { pin: '482915' });
  const e = (await w.call(a.token, 'GET', '/my')).b.photoEpoch; eq((await w.call(a.token, 'PUT', '/my/photos/' + foto, { epoch: e, on: '2027-01-04', pose: 'depan', image })).s, 200); const buka = tok => w.call(tok, 'GET', '/my/photos/' + foto);
  eq((await buka((await w.masuk(A)).token)).s, 200, 'lupa password biasa tidak mengunci foto');
  // Staf mengganti nomor ke miliknya, lalu masuk dengan kode.
  await w.call(w.adm, 'PATCH', '/members/' + id, { phone: B }); const staf = (await w.masuk(B, 'dibuat-oleh-staf')).token; const k = await buka(staf); eq(k.s, 423); eq(k.b.recovery, '+6281••••001'); w.plus(61_000);
  const tiket = randomUUID(); w.wa.down = 'pasti'; eq((await w.call(staf, 'POST', '/my/photo-code', { ticket: randomUUID() })).b.error, 'wa_failed'); w.wa.down = false; const p = await w.call(staf, 'POST', '/my/photo-code', { ticket: tiket }); eq(p.s, 200); eq(p.b.to, '+6281••••001'); eq(w.out.at(-1).to, A, 'kode tetap ke member'); eq(p.b.code, undefined); eq((await w.call(staf, 'POST', '/my/photo-code/confirm', { tickets: [tiket], code: '000000', pin: '739164' })).b.error, 'bad_code'); eq((await buka(staf)).s, 423);
  // Kode foto tidak bisa dipakai untuk login.
  eq((await w.pakai(tiket, w.out.at(-1).code)).s, 422);
  eq((await w.call(staf, 'POST', '/my/photo-code/confirm', { tickets: [tiket], code: w.out.at(-1).code, pin: '739164' })).s, 200); eq((await buka(staf)).b.image, image);
  eq((await w.exec('select recovery_phone as p from photo_pin')).rows[0].p, A, 'nomor pemulihan tidak ikut berganti');
  // Nomor dikembalikan: lupa password dan PIN sekaligus pulih lewat kode.
  await w.call(w.adm, 'PATCH', '/members/' + id, { phone: A }); await w.call(w.adm, 'POST', `/members/${id}/login`); w.plus(864e5); eq((await buka((await w.masuk(A)).token)).s, 200);
});
test('antrean: dicoba lagi dengan jeda, lalu gagal dan terlihat admin', async t => {
  const w = await dunia(t), id = await w.member(A), st = async () => (await w.call(w.adm, 'GET', '/members/' + id)).b.wa.last; w.wa.down = true; await w.antre(); eq((await st()).status, 'queued'); eq((await w.call(w.adm, 'POST', `/members/${id}/invite`)).b.error, 'just_sent');
  for (const m of [1, 5, 30, 120]) { w.plus(m * 6e4 - 1000); await w.antre(); eq((await st()).status, 'queued'); w.plus(1000); await w.antre(); } eq((await st()).status, 'failed'); w.wa.down = false; eq(await w.antre(), 0);
  eq((await w.call(w.adm, 'POST', `/members/${id}/invite`)).s, 200); w.wa.down = 'nomor'; await w.antre(); eq((await st()).status, 'failed'); eq((await w.call(w.adm, 'POST', `/members/${await w.member(B, false)}/invite`)).b.error, 'not_joined');
});
test('format kiriman ke service sendiri dan ke Meta, tanpa isi pesan di error', async t => {
  const got = []; let status = 204; const srv = createServer((q, r) => { let b = ''; q.on('data', c => { b += c; }); q.on('end', () => { got.push({ url: q.url, auth: q.headers.authorization, body: JSON.parse(b) }); r.writeHead(status).end(status === 400 ? '{"error":{"code":131026,"message":"rahasia"}}' : undefined); }); }); await new Promise(r => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close()); const url = 'http://127.0.0.1:' + srv.address().port, x = { code: '123456', gym: 'Gym\nContoh', minutes: 10 };
  const g = makeSender({ kind: 'gateway', url, token: 'z'.repeat(32) }); await g.otp(A, x); eq(got[0].url, '/send'); eq(got[0].auth, 'Bearer ' + 'z'.repeat(32)); eq(got[0].body.kind, 'otp'); assert.match(got[0].body.text, /^123456 adalah kode verifikasi Gym Contoh\./); status = 422; await assert.rejects(g.otp(A, x), e => e.permanent && !/123456|8121/.test(e.message)); status = 503; await assert.rejects(g.otp(A, x), e => !e.permanent && e.unsent); status = 502; await assert.rejects(g.otp(A, x), e => !e.unsent); const mati = createServer(); await new Promise(r => mati.listen(0, '127.0.0.1', r)); const tutup = mati.address().port; await new Promise(r => mati.close(r)); await assert.rejects(makeSender({ kind: 'gateway', url: 'http://127.0.0.1:' + tutup, token: 'z'.repeat(32) }).otp(A, x), e => e.unsent);
  status = 200; const c = makeSender({ kind: 'cloud', base: url, phoneNumberId: '99', token: 'y'.repeat(20), templates: { otp: 'kode', invite: 'ajak' } }); await c.otp(A, x); const m = got.at(-1); eq(m.url, '/v27.0/99/messages'); eq(m.body.to, '6281211110001'); eq(m.body.template.components[0].parameters[0].text, '123456'); eq(m.body.template.components[1].parameters[0].text, '123456'); status = 400; await assert.rejects(c.otp(A, x), /status 400, kode 131026\.$/);
  const d = mkdtempSync(join(tmpdir(), 'wa-')); t.after(() => rmSync(d, { recursive: true })); const f = join(d, 'wa.json'); writeFileSync(f, JSON.stringify({ contoh: { kind: 'gateway', url, token: 'z'.repeat(32) } })); eq(readSenders(f).has('contoh'), true); writeFileSync(f, '{"contoh":{"kind":"gateway","url":"x","token":"rahasia-pendek"}}'); assert.throws(() => readSenders(f), e => !e.message.includes('rahasia')); eq(readSenders('').size, 0);
});
test('mengganti PIN tidak memindahkan nomor pemulihan, sedangkan kode dan PIN bersama-sama memindahkannya', async t => {
  const w = await dunia(t), id = await w.member(A), a = await w.masuk(A), nomor = async () => (await w.exec('select recovery_phone as p, locked from photo_pin')).rows[0]; await w.call(a.token, 'PATCH', '/my/consents', { photo: true }); await w.call(a.token, 'POST', '/my/photo-pin', { pin: '482915' });
  await w.call(w.adm, 'PATCH', '/members/' + id, { phone: B }); eq((await w.call(a.token, 'POST', '/my/photo-pin', { pin: '739164' })).s, 200); eq((await nomor()).p, A); const x = await w.masuk(B); eq((await w.call(x.token, 'GET', '/my/photos')).s, 423);
  eq((await w.call(x.token, 'POST', '/my/photo-unlock', { pin: '739164' })).s, 200); assert.deepEqual(await nomor(), { p: B, locked: false });
});
test('antrean: pengirim yang belum siap tidak menghabiskan percobaan, dan berhenti setelah 24 jam', async t => {
  const w = await dunia(t), id = await w.member(A), st = async () => (await w.exec('select status from wa_message order by id desc limit 1')).rows[0].status; w.wa.down = 'pasti'; for (let i = 0; i < 20; i++) { await w.antre(); w.plus(10 * 6e4); } eq(await st(), 'queued'); w.wa.down = false; eq(await w.antre(), 1); eq(await st(), 'sent');
  await w.call(w.adm, 'POST', `/members/${id}/invite`); w.plus(6e5); w.wa.down = 'pasti'; await w.call(w.adm, 'POST', `/members/${id}/invite`); await w.antre(); w.plus(25 * 36e5); await w.antre(); eq(await st(), 'failed');
});
test('menebak selama kode belum terkirim tetap memakai jatah', async t => {
  const w = await dunia(t); await w.member(A); let n = 0; w.wa.down = 'pasti';
  for (let i = 0; i < 12; i++) { let lepas; w.wa.kode = null; w.wa.tahan = new Promise(r => { lepas = r; }); const r = await w.minta(A, 'contoh', undefined, '10.0.2.' + i); if (w.wa.kode) { n++; const salah = w.wa.kode === '000000' ? '000001' : '000000'; eq((await w.pakai(r.b.ticket, salah)).s, 422); } lepas(); await new Promise(x => setTimeout(x, 15)); if (w.wa.kode) eq((await w.pakai(r.b.ticket, w.wa.kode)).s, 422, 'kode yang gagal dikirim batal'); w.plus(61_000); } eq(n, 10);
});
test('PIN pertama hanya mencatat nomor yang sudah dibuktikan dengan kode', async t => {
  const w = await dunia(t), id = await w.member(A); await w.masuk(A); const tok = await w.login('uji.kode', 'contoh', PW), nomor = async () => (await w.exec('select recovery_phone as p from photo_pin')).rows[0].p; await w.call(tok, 'PATCH', '/my/consents', { photo: true });
  await w.call(w.adm, 'PATCH', '/members/' + id, { phone: B }); eq((await w.call(tok, 'GET', '/my/photos')).b.recovery, null); await w.call(tok, 'POST', '/my/photo-pin', { pin: '482915' }); eq(await nomor(), null);
  const staf = (await w.masuk(B, 'dibuat-oleh-staf')).token; eq((await w.call(staf, 'GET', '/my/photos')).s, 423); eq((await w.call(staf, 'POST', '/my/photo-code', { ticket: randomUUID() })).b.error, 'no_recovery');
  await w.call(w.adm, 'PATCH', '/members/' + id, { phone: A }); const m = await w.masuk(A); eq((await w.call(m.token, 'GET', '/my/photos')).s, 423); eq((await w.call(m.token, 'POST', '/my/photo-unlock', { pin: '482915' })).s, 200); eq(await nomor(), A);
});
test('pengirim mati: satu jaringan tidak bisa memblokir kode member setelah pengirim pulih', async t => {
  const w = await dunia(t); await w.member(A); w.wa.down = 'pasti'; for (let i = 0; i < 35; i++) { await w.minta(A); await new Promise(x => setTimeout(x, 5)); } w.wa.down = false; eq((await w.exec('select count(*)::int as n from otp')).rows[0].n, 10);
  await w.minta(A, 'contoh', undefined, '10.0.0.9'); eq(w.out.length, 1);
});
