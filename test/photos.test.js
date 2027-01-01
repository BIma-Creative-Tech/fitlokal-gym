import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { setup } from './helpers.js';
import { readKeys, seal, unseal } from '../src/photos.js';
const eq = assert.equal, K = () => randomBytes(32).toString('base64'), JPG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from('RAHASIA-BADAN'.repeat(20))]), image = JPG.toString('base64');
async function dunia(t, photoKeys = readKeys(K())) {
  const w = await setup({ photoKeys }); t.after(w.close); const adm = await w.login('dewi.admin'); let n = 0;
  const member = async (phone, born = '1995-03-02', photo = true) => {
    const m = (await w.call(adm, 'POST', '/members', { name: 'Uji Foto', phone, born, guardianName: 'Ibu Sari', branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-foto-' + n++ });
    const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); if (photo) await w.call(tok, 'PATCH', '/my/consents', { photo: true }); return { id: m.id, tok };
  };
  return { ...w, adm, member, simpan: (tok, id, x) => w.call(tok, 'PUT', '/my/photos/' + id, { on: '2027-01-04', pose: 'depan', image, ...x }) };
}
test('enkripsi: isi yang diubah, dipindah, atau dibuka dengan kunci lain ditolak', () => {
  const k = randomBytes(32), s = seal(k, 'a', JPG); assert.deepEqual(unseal(k, 'a', s), JPG); assert.notDeepEqual(seal(k, 'a', JPG), s); assert.ok(!s.includes('RAHASIA'));
  assert.throws(() => unseal(k, 'b', s)); assert.throws(() => unseal(randomBytes(32), 'a', s)); const x = Buffer.from(s); x[x.length - 1] ^= 1; assert.throws(() => unseal(k, 'a', x)); assert.throws(() => readKeys('pendek')); eq(readKeys('').length, 0);
});
test('foto hanya bisa dibuka pemiliknya dan tersimpan terenkripsi', async t => {
  const w = await dunia(t), a = await w.member('081211110001'), b = await w.member('081211110002'), id = randomUUID(); eq((await w.simpan(a.tok, id)).s, 200); eq((await w.simpan(a.tok, id)).s, 200);
  const l = (await w.call(a.tok, 'GET', '/my/photos')).b; assert.deepEqual(l.photos, [{ id, on: '2027-01-04', pose: 'depan' }]); const r = await w.call(a.tok, 'GET', '/my/photos/' + id); eq(r.b.image, image); eq(r.h['cache-control'], 'no-store');
  eq((await w.call(b.tok, 'GET', '/my/photos/' + id)).s, 404); await w.call(b.tok, 'DELETE', '/my/photos/' + id); eq((await w.simpan(b.tok, id)).b.error, 'bad_id'); eq((await w.call(a.tok, 'GET', '/my/photos/' + id)).s, 200);
  for (const u of ['dewi.admin', 'pemilik', 'coach.arga']) eq((await w.call(await w.login(u), 'GET', '/my/photos/' + id)).s, 403);
  const x = (await w.exec('select data from photo')).rows[0].data; assert.ok(!Buffer.from(x).includes('RAHASIA')); assert.ok(!JSON.stringify((await w.call(w.adm, 'GET', '/members/' + a.id)).b).includes(id));
  // Baris yang dipindah ke member lain langsung di database tetap tidak bisa dibuka.
  await w.simpan(b.tok, randomUUID()); await w.exec('update photo set member_id = $1 where id = $2', [b.id, id]); eq((await w.call(b.tok, 'GET', '/my/photos/' + id)).s, 500);
});
test('izin, umur, isi, dan jumlah foto diperiksa', async t => {
  const w = await dunia(t), a = await w.member('081211110001', '1995-03-02', false), muda = await w.member('081211110002', '2012-03-02'), pem = await w.login('pemilik'); eq((await w.simpan(a.tok, randomUUID())).b.error, 'no_consent'); eq((await w.simpan(muda.tok, randomUUID())).b.error, 'adult_only');
  await w.call(a.tok, 'PATCH', '/my/consents', { photo: true }); eq((await w.simpan(a.tok, randomUUID(), { image: Buffer.alloc(200).toString('base64') })).b.error, 'bad_image'); eq((await w.simpan(a.tok, randomUUID(), { on: '2027-01-05' })).b.error, 'bad_date'); eq((await w.simpan(a.tok, 'bukan-uuid')).s, 404);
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
