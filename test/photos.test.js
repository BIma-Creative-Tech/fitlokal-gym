import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { setup } from './helpers.js';
import { readKeys, rewrapAll, seal, unseal } from '../src/photos.js';
const PIN = '482915', eq = assert.equal, K = () => randomBytes(32).toString('base64'), JPG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from('RAHASIA-BADAN'.repeat(20))]), image = JPG.toString('base64');
async function dunia(t, photoKeys = readKeys(K())) {
  const w = await setup({ photoKeys }); t.after(w.close); const adm = await w.login('dewi.admin'); let n = 0;
  const member = async (phone, born = '1995-03-02', photo = true) => {
    const m = (await w.call(adm, 'POST', '/members', { name: 'Uji Foto', phone, born, guardianName: 'Ibu Sari', branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-foto-' + n++ });
    const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); if (photo) { await w.call(tok, 'PATCH', '/my/consents', { photo: true }); await w.call(tok, 'POST', '/my/photo-pin', { pin: PIN }); } return { id: m.id, tok, username: l.username };
  };
  return { ...w, adm, member, simpan: async (tok, id, x) => w.call(tok, 'PUT', '/my/photos/' + id, { epoch: (await w.call(tok, 'GET', '/my')).b.photoEpoch, on: '2027-01-04', pose: 'depan', image, ...x }) };
}
test('enkripsi: isi yang diubah, dipindah, atau dibuka dengan kunci lain ditolak', () => {
  const k = randomBytes(32), s = seal(k, 'a', JPG); assert.deepEqual(unseal(k, 'a', s), JPG); assert.notDeepEqual(seal(k, 'a', JPG), s); assert.ok(!s.includes('RAHASIA'));
  assert.throws(() => unseal(k, 'b', s)); assert.throws(() => unseal(randomBytes(32), 'a', s)); const x = Buffer.from(s); x[x.length - 1] ^= 1; assert.throws(() => unseal(k, 'a', x)); assert.throws(() => readKeys('pendek')); eq(readKeys('').length, 0);
});
test('foto hanya bisa dibuka pemiliknya dan tersimpan terenkripsi', async t => {
  const w = await dunia(t), a = await w.member('081211110001'), b = await w.member('081211110002'), id = randomUUID(); eq((await w.simpan(a.tok, id)).s, 200); eq((await w.simpan(a.tok, id)).s, 200);
  const l = (await w.call(a.tok, 'GET', '/my/photos')).b; assert.deepEqual(l.photos, [{ id, on: '2027-01-04', pose: 'depan' }]); const r = await w.call(a.tok, 'GET', '/my/photos/' + id); eq(r.b.image, image); eq(r.h['cache-control'], 'no-store');
  eq((await w.call(b.tok, 'GET', '/my/photos/' + id)).s, 404); eq((await w.simpan(b.tok, id)).b.error, 'bad_id'); await w.call(b.tok, 'DELETE', '/my/photos/' + id); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).s, 200);
  for (const u of ['dewi.admin', 'pemilik', 'coach.arga']) eq((await w.call(await w.login(u), 'GET', '/my/photos/' + id)).s, 403);
  const x = (await w.exec('select data from photo')).rows[0].data; assert.ok(!Buffer.from(x).includes('RAHASIA')); assert.ok(!JSON.stringify((await w.call(w.adm, 'GET', '/members/' + a.id)).b).includes(id));
  // Baris yang dipindah ke member lain langsung di database tetap tidak bisa dibuka.
  await w.simpan(b.tok, randomUUID()); await w.exec('update photo set member_id = $1 where id = $2', [b.id, id]); eq((await w.call(b.tok, 'GET', '/my/photos/' + id)).s, 500);
});
test('izin, umur, isi, dan jumlah foto diperiksa', async t => {
  const w = await dunia(t), a = await w.member('081211110001', '1995-03-02', false), muda = await w.member('081211110002', '2012-03-02'), pem = await w.login('pemilik'); eq((await w.simpan(a.tok, randomUUID())).b.error, 'no_consent'); eq((await w.simpan(muda.tok, randomUUID())).b.error, 'adult_only');
  await w.call(a.tok, 'PATCH', '/my/consents', { photo: true }); eq((await w.simpan(a.tok, randomUUID())).b.error, 'need_pin'); for (const pin of ['111111', '123456', '020395']) eq((await w.call(a.tok, 'POST', '/my/photo-pin', { pin })).b.error, 'weak_pin'); await w.call(a.tok, 'POST', '/my/photo-pin', { pin: PIN }); eq((await w.simpan(a.tok, randomUUID(), { image: Buffer.alloc(200).toString('base64') })).b.error, 'bad_image'); eq((await w.simpan(a.tok, randomUUID(), { on: '2027-01-05' })).b.error, 'bad_date'); eq((await w.simpan(a.tok, 'bukan-uuid')).s, 404);
  eq((await w.call(pem, 'PATCH', '/rules', { photoMax: 1 })).s, 200); const id = randomUUID(); await w.simpan(a.tok, id); eq((await w.simpan(a.tok, randomUUID())).b.error, 'photo_full'); await w.call(a.tok, 'DELETE', '/my/photos/' + id); eq((await w.simpan(a.tok, randomUUID())).s, 200);
});
test('mencabut izin menghapus foto beserta kuncinya', async t => {
  const w = await dunia(t), a = await w.member('081211110001'); await w.simpan(a.tok, randomUUID()); const e = (await w.call(a.tok, 'GET', '/my/photos')).b.epoch; await w.call(a.tok, 'PATCH', '/my/consents', { photo: false });
  eq((await w.exec('select (select count(*) from photo)::int + (select count(*) from photo_key)::int as n')).rows[0].n, 0); eq((await w.call(a.tok, 'GET', '/my/photos')).b.error, 'no_consent'); await w.call(a.tok, 'PATCH', '/my/consents', { photo: true }); const r = (await w.call(a.tok, 'GET', '/my/photos')).b; eq(r.photos.length, 0); assert.ok(r.epoch > e);
});
test('kunci utama bisa diganti tanpa kehilangan foto, dan tanpa kunci fiturnya mati', async t => {
  const lama = K(), baru = K(), keys = readKeys(lama), w = await dunia(t, keys), a = await w.member('081211110001'), id = randomUUID(); await w.simpan(a.tok, id);
  keys.splice(0, 1, ...readKeys(baru)); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).s, 500); keys.splice(0, 1, ...readKeys(`${baru},${lama}`)); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).b.image, image);
  keys.splice(1, 1); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).b.image, image); keys.length = 0; eq((await w.call(a.tok, 'GET', '/my/photos')).b.error, 'photo_off');
});
test('password yang dibuat ulang staf tidak cukup untuk membuka foto', async t => {
  const w = await dunia(t), a = await w.member('081211110001'), id = randomUUID(); await w.simpan(a.tok, id);
  const masuk = async next => { const l = (await w.call(w.adm, 'POST', `/members/${a.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next }); return tok; }, buka = tok => w.call(tok, 'GET', '/my/photos/' + id), pin = (tok, pin) => w.call(tok, 'POST', '/my/photo-unlock', { pin });
  const staf = await masuk('dibuat-oleh-staf'); eq((await buka(staf)).b.error, 'photo_locked'); eq((await w.call(staf, 'GET', '/my/photos')).s, 423); eq((await w.call(staf, 'DELETE', '/my/photos/' + id)).s, 423); eq((await w.call(staf, 'POST', '/my/photo-pin', { pin: '739164' })).s, 423); eq((await w.simpan(staf, randomUUID())).s, 423);
  // Member memakai password yang diketahui staf: PIN hanya membuka sesinya sendiri.
  const m = await w.login(a.username, 'contoh', 'dibuat-oleh-staf'); eq((await pin(m, PIN)).s, 200); eq((await buka(m)).b.image, image); eq((await buka(staf)).s, 423);
  // Staf mengganti password tidak membuka apa pun. Member yang sudah memasukkan PIN membukanya untuk seterusnya.
  await w.call(m, 'POST', '/password', { current: 'dibuat-oleh-staf', next: 'hanya-saya-yang-tahu' }); eq((await buka(staf)).s, 401); eq((await buka(await w.login(a.username, 'contoh', 'hanya-saya-yang-tahu'))).s, 200);
  const s2 = await masuk('dibuat-oleh-staf-2'); for (let i = 4; i >= 0; i--) { const r = await pin(s2, '000001'); eq(r.b.error, 'bad_pin'); assert.match(r.b.message, new RegExp('Sisa ' + i)); } eq((await pin(s2, PIN)).b.error, 'pin_limit'); w.to('2027-01-05T03:00:00Z'); eq((await pin(s2, PIN)).s, 200);
});
test('foto yang dihapus dan foto dari izin lama tidak bisa terkirim lagi', async t => {
  const w = await dunia(t), a = await w.member('081211110001'), id = randomUUID(), telat = randomUUID(); await w.simpan(a.tok, id.toUpperCase()); eq((await w.call(a.tok, 'GET', '/my/photos/' + id.toUpperCase())).b.image, image);
  await w.call(a.tok, 'DELETE', '/my/photos/' + id); eq((await w.simpan(a.tok, id)).b.error, 'photo_gone'); await w.call(a.tok, 'DELETE', '/my/photos/' + telat); eq((await w.simpan(a.tok, telat)).s, 410);
  const { photoEpoch: epoch } = (await w.call(a.tok, 'GET', '/my')).b; await w.call(a.tok, 'PATCH', '/my/consents', { photo: false }); await w.call(a.tok, 'PATCH', '/my/consents', { photo: true }); await w.call(a.tok, 'POST', '/my/photo-pin', { pin: PIN }); eq((await w.simpan(a.tok, randomUUID(), { epoch })).b.error, 'photo_epoch'); eq((await w.simpan(a.tok, randomUUID())).s, 200);
});
test('rotasi membungkus ulang semua member dan melaporkan yang gagal', async t => {
  const lama = K(), baru = K(), keys = readKeys(lama), w = await dunia(t, keys), a = await w.member('081211110001'), id = randomUUID(); const b = await w.member('081211110002'); await w.simpan(a.tok, id); await w.simpan(b.tok, randomUUID());
  const gym = (await w.exec('select gym_id from photo_key limit 1')).rows[0].gym_id, putar = k => w.db.gym(gym, q => rewrapAll(q, readKeys(k)));
  assert.deepEqual(await putar(baru), { total: 2, changed: 0, failed: 2 }); assert.deepEqual(await putar(`${baru},${lama}`), { total: 2, changed: 2, failed: 0 }); assert.deepEqual(await putar(baru), { total: 2, changed: 0, failed: 0 });
  keys.splice(0, 1, ...readKeys(baru)); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).b.image, image);
});
test('script rotasi berjalan di PostgreSQL asli', { skip: !process.env.TEST_DATABASE_URL }, async t => {
  const lama = K(), baru = K(), w = await dunia(t, readKeys(lama)); await w.simpan((await w.member('081211110001')).tok, randomUUID());
  const jalan = k => spawnSync(process.execPath, ['scripts/rotate-photo-key.js'], { env: { ...process.env, DATABASE_URL: process.env.TEST_DATABASE_URL, PHOTO_KEY: k }, encoding: 'utf8' });
  const a = jalan(baru); eq(a.status, 1); assert.match(a.stdout, /1 kunci member, 0 dibungkus ulang, 1 gagal/); const b = jalan(`${baru},${lama}`); eq(b.status, 0, b.stderr); assert.match(b.stdout, /1 dibungkus ulang, 0 gagal/); eq(jalan(baru).status, 0);
});
test('mencabut izin saat terkunci tidak membuka jalan untuk PIN buatan staf', async t => {
  const w = await dunia(t), a = await w.member('081211110001'); await w.simpan(a.tok, randomUUID()); const l = (await w.call(w.adm, 'POST', `/members/${a.id}/login`)).b, staf = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(staf, 'POST', '/password', { current: l.temporaryPassword, next: 'dibuat-oleh-staf' });
  const izin = (tok, photo) => w.call(tok, 'PATCH', '/my/consents', { photo }), buat = (tok, pin) => w.call(tok, 'POST', '/my/photo-pin', { pin }), jumlah = async () => (await w.exec('select count(*)::int as n from photo')).rows[0].n;
  eq((await izin(staf, false)).s, 200); eq(await jumlah(), 0); await izin(staf, true); eq((await buat(staf, '739164')).b.error, 'photo_locked'); eq((await w.simpan(staf, randomUUID())).s, 423);
  // Member membuka dengan PIN lamanya. Setelah itu sesi staf tetap tertutup.
  const m = await w.login(a.username, 'contoh', 'dibuat-oleh-staf'), id = randomUUID(); eq((await w.call(m, 'GET', '/my/photos')).s, 423); eq((await w.call(m, 'POST', '/my/photo-unlock', { pin: PIN })).s, 200); eq((await w.simpan(m, id)).s, 200); eq((await w.call(staf, 'GET', '/my/photos/' + id)).s, 423);
  // Yang sudah memasukkan PIN boleh mulai dari awal dengan PIN baru, dan sesi staf tetap tertutup.
  const baru = randomUUID(); await izin(m, false); await izin(m, true); eq((await buat(m, '739164')).s, 200); eq((await w.simpan(m, baru)).s, 200); eq((await w.call(staf, 'GET', '/my/photos/' + baru)).s, 423);
  // Izin sudah dicabut sebelum password dibuat ulang: staf tetap tidak bisa memasang PIN.
  const b = await w.member('081211110002'); await izin(b.tok, false); const l2 = (await w.call(w.adm, 'POST', `/members/${b.id}/login`)).b, staf2 = await w.login(l2.username, 'contoh', l2.temporaryPassword); await w.call(staf2, 'POST', '/password', { current: l2.temporaryPassword, next: 'dibuat-oleh-staf' }); await izin(staf2, true); eq((await buat(staf2, '739164')).s, 423);
});
