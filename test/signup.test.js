import test from 'node:test';
import assert from 'node:assert/strict';
import { setup } from './helpers.js';
import { ageOn } from '../src/util.js';
const eq = assert.equal;
async function dunia(t) {
  const w = await setup(); t.after(w.close); const adm = await w.login('dewi.admin');
  const daftar = x => w.call(null, 'POST', '/register', { gym: 'contoh', name: 'Calon Member', phone: '081233334444', born: '1995-03-02', branchId: w.a.branches[0], privacyAccepted: true, ...x });
  return { ...w, adm, daftar, antre: async (tok = adm) => (await w.call(tok, 'GET', '/registrations')).b.rows };
}
test('umur dihitung dari tanggal lahir', () => { eq(ageOn('2009-01-05', '2027-01-04'), 17); eq(ageOn('2009-01-04', '2027-01-04'), 18); });
test('pendaftaran dari aplikasi masuk antrean cabangnya dan bisa dilengkapi', async t => {
  const w = await dunia(t); eq((await w.daftar({ born: undefined })).s, 400); eq((await w.daftar({ privacyAccepted: false })).s, 400); eq((await w.daftar({ consents: { promo: true }, sex: 'P', email: 'calon@contoh.id' })).s, 200);
  const l = await w.antre(); eq(l.length, 1); eq(l[0].status, 'registered'); eq((await w.call(w.adm, 'GET', '/registrations')).b.total, 1); eq((await w.antre(await w.login('budi.admin'))).length, 0); eq((await w.call(await w.login('coach.arga'), 'GET', '/registrations')).s, 403);
  const url = '/members/' + l[0].id, m = (await w.call(w.adm, 'GET', url)).b.member; eq(m.born, '1995-03-02'); eq(m.sex, 'P');
  eq((await w.call(w.adm, 'PATCH', url, { phone: '0812-9999-0000', emergencyName: 'Ibu' })).b.phone, '+6281299990000'); eq((await w.call(w.adm, 'PATCH', url, { phone: 'abcdefghi' })).b.error, 'bad_phone');
  await w.daftar({ phone: '081277778888', name: 'Orang Kedua' }); eq((await w.call(w.adm, 'PATCH', url, { phone: '081277778888' })).b.error, 'phone_used');
});
test('di bawah 18 tahun perlu nama wali, di semua jalur', async t => {
  const w = await dunia(t); eq((await w.daftar({ born: '2012-05-01' })).b.error, 'guardian'); eq((await w.daftar({ born: '2020-05-01', guardianName: 'Ibu Sari' })).b.error, 'bad_age'); eq((await w.daftar({ born: '2027-05-01' })).b.error, 'bad_age'); eq((await w.daftar({ born: '2012-05-01', guardianName: 'Ibu Sari' })).s, 200);
  const d = { name: 'Anak Baru', phone: '081255556666', branchId: w.a.branches[0], privacyAccepted: true }; eq((await w.call(w.adm, 'POST', '/members', { ...d, born: '2012-05-01' })).b.error, 'guardian');
  const url = '/members/' + (await w.antre())[0].id; eq((await w.call(w.adm, 'PATCH', url, { guardianName: null })).b.error, 'guardian'); eq((await w.call(w.adm, 'PATCH', url, { guardianName: null, born: '1999-05-01' })).s, 200); eq((await w.call(w.adm, 'PATCH', url, { born: '2012-05-01' })).b.error, 'guardian');
});
test('pendaftaran bisa dihapus selama belum ada tagihan', async t => {
  const w = await dunia(t), baru = async phone => { await w.daftar({ phone }); return (await w.antre())[0].id; }, a = await baru('081211110001');
  const i = (await w.call(w.adm, 'POST', `/members/${a}/invoices`, { packageId: w.a.packages.bulanan })).b; eq((await w.call(w.adm, 'DELETE', '/members/' + a)).b.error, 'has_history'); await w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-daftar' });
  const l = (await w.call(w.adm, 'POST', `/members/${a}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); const kode = (await w.call(tok, 'GET', '/my')).b.rewards.referral.code;
  w.plus(1000); const b = (await w.call(w.adm, 'POST', '/members', { name: 'Diajak Batal', phone: '081211110002', branchId: w.a.branches[0], privacyAccepted: true, consents: { health: true }, health: { weightKg: 70 }, referralCode: kode })).b.id; eq((await w.call(tok, 'GET', '/my')).b.rewards.referral.friends.length, 1);
  eq((await w.call(await w.login('budi.admin'), 'DELETE', '/members/' + b)).s, 403); eq((await w.call(w.adm, 'DELETE', '/members/' + b)).s, 200); eq((await w.call(w.adm, 'GET', '/members/' + b)).s, 404); eq((await w.call(tok, 'GET', '/my')).b.rewards.referral.friends.length, 0); eq((await w.exec('select count(*)::int as n from consent where member_id = $1', [b])).rows[0].n, 0);
});
test('jawaban pertanyaan awal tersimpan, berat target ikut izin kesehatan', async t => {
  const w = await dunia(t), m = (await w.call(w.adm, 'POST', '/members', { name: 'Rani Puspita', phone: '081211112222', branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(w.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-kuis' });
  const l = (await w.call(w.adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' });
  const quiz = { on: '2027-01-04', goal: 'pulih', obstacle: 'waktu', cardio: 'ya', time: 'pagi', days: 3, minutes: 45, priority: 'Glute' }, kirim = data => w.call(tok, 'POST', '/my/sync', { since: 0, changes: [{ kind: 'prefs', id: '00000000-0000-4000-8000-000000000000', updatedAt: '2027-01-04T02:00:00Z', data }] });
  let r = (await kirim({ welcomed: true, quiz, targetKg: 60 })).b; eq(r.rejected.length, 0); assert.deepEqual(r.docs[0].data, { welcomed: true, quiz }); await w.call(tok, 'PATCH', '/my/consents', { health: true }); r = (await kirim({ targetKg: 60 })).b; eq(r.docs[0].data.targetKg, 60);
  await w.call(tok, 'PATCH', '/my/consents', { health: false }); assert.deepEqual((await kirim({})).b.docs[0].data, { welcomed: true, quiz }); eq((await kirim({ quiz: { ...quiz, days: 9 } })).b.rejected.length, 1);
});
test('program bisa diberi tujuan dan penjelasan', async t => {
  const w = await dunia(t), id = w.a.packages.pemula, p = (await w.call(w.adm, 'PATCH', '/packages/' + id, { goal: 'kurus' })).b; eq(p.goal, 'kurus'); assert.match(p.description, /trainer/); eq((await w.call(w.adm, 'PATCH', '/packages/' + id, { goal: null, price: 1000 })).b.goal, null); eq((await w.call(w.adm, 'PATCH', '/packages/' + id, { goal: 'salah' })).s, 400);
});
test('antrean: yang lama lebih dulu, bisa dilanjutkan, dan pendaftar ulang terlihat', async t => {
  const w = await dunia(t); for (let i = 0; i < 52; i++) { await w.daftar({ phone: '0812900000' + String(i).padStart(2, '0'), name: 'Orang ' + i }); w.plus(1000); }
  const a = (await w.call(w.adm, 'GET', '/registrations')).b, b = (await w.call(w.adm, 'GET', '/registrations?offset=50')).b; eq(a.total, 52); eq(a.rows[0].name, 'Orang 0'); assert.deepEqual(b.rows.map(x => x.name), ['Orang 50', 'Orang 51']);
  const d = await w.daftar({ phone: '081290000000', name: 'Nama Lain', branchId: w.a.branches[1] }); eq(d.s, 200); const x = (await w.call(w.adm, 'GET', '/registrations')).b.rows[0]; eq(x.name, 'Orang 0'); eq(x.again, true); assert.notEqual(x.again_branch, x.branch);
  eq((await w.call(await w.login('budi.admin'), 'POST', `/registrations/${x.id}/done`)).s, 403); await w.call(w.adm, 'POST', `/registrations/${x.id}/done`); eq((await w.call(w.adm, 'GET', '/registrations')).b.rows[0].again, false); eq((await w.call(w.adm, 'PATCH', '/members/' + x.id, { born: null })).b.error, 'born_needed');
});
test('data kesehatan dari sebelum izin dicabut tidak kembali', async t => {
  const w = await dunia(t), m = (await w.call(w.adm, 'POST', '/members', { name: 'Rani Puspita', phone: '081211112222', branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(w.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-izin' });
  const l = (await w.call(w.adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); 
  const izin = async v => (await w.call(tok, 'PATCH', '/my/consents', { health: v })).b.healthEpoch, lama = await izin(true); await izin(false); const baru = await izin(true); assert.ok(baru > lama);
  const kirim = healthEpoch => w.call(tok, 'POST', '/my/sync', { since: 0, healthEpoch, changes: [{ kind: 'prefs', id: '00000000-0000-4000-8000-000000000000', updatedAt: '2020-01-01T00:00:00Z', data: { targetKg: 55, level: 2 } }, { kind: 'measure', id: '11111111-0000-4000-8000-000000000000', updatedAt: '2020-01-01T00:00:00Z', data: { on: '2027-01-04', weight: 60 } }] });
  let r = (await kirim(lama)).b; assert.deepEqual(r.docs.map(x => x.data), [{ level: 2 }]); eq(r.rejected[0].error, 'no_consent'); eq(r.healthEpoch, baru); r = (await kirim(baru)).b; eq(r.docs.length, 2, 'jam ponsel yang salah tidak menghilangkan catatan'); eq(r.docs.find(x => x.kind === 'prefs').data.targetKg, 55);
});
