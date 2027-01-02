import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal, U = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const kaki = (x = {}) => ({ name: 'Kaki', items: [{ exercise: 'Leg press', sets: 3, reps: 12, rest: 90 }, { exercise: 'Lompat kotak', sets: 3, reps: 10 }], ...x });
const gerak = (name, startKg = 0) => ({ name, equipment: 'Dumbbell', muscle: 'Paha depan', pattern: 'squat', startKg });
let jam = Date.parse('2027-01-04T01:00:00Z');
const doc = (kind, id, data) => ({ kind, id, updatedAt: new Date(jam += 1000).toISOString(), ...(data ? { data } : { deleted: true }) });
async function dunia(t) {
  const w = await setup(); t.after(w.close);
  const member = async (name, phone, gym = 'contoh') => {
    const adm = await w.login(gym === 'contoh' ? 'dewi.admin' : 'pemilik', gym), g = gym === 'contoh' ? w.a : w.other;
    const m = (await w.call(adm, 'POST', '/members', { name, phone, branchId: g.branches[0], privacyAccepted: true })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: g.packages.bulanan })).b;
    await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-' + phone }); const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, gym, l.temporaryPassword);
    await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-' + phone }); return tok;
  };
  const sync = async (tok, ...changes) => { const r = await w.call(tok, 'POST', '/my/sync', { changes }); eq(r.s, 200); eq(r.b.rejected.length, 0, JSON.stringify(r.b.rejected)); };
  const kirim = (tok, id) => w.call(tok, 'POST', '/my/routine-shares', { routineId: id });
  return { ...w, member, sync, kirim };
}
test('rutinitas dikirim lewat kode, teman membaca versi terbaru, dan beban awal tidak ikut', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), b = await w.member('Rani Puspita', '081233334444');
  await w.sync(a, doc('routine', U(1), kaki()), doc('exercise', U(10), gerak('Lompat kotak', 40)), doc('exercise', U(11), gerak('Tidak dipakai')));
  const s = await w.kirim(a, U(1)); eq(s.s, 200, JSON.stringify(s.b)); assert.match(s.b.code, /^[A-Z2-9]{10}$/); eq((await w.kirim(a, U(1))).b.code, s.b.code);
  const ketik = s.b.code.toLowerCase().replace(/^(.{5})/, '$1-'), r = await w.call(b, 'GET', '/my/routine-shares/' + ketik);
  eq(r.s, 200); assert.deepEqual(r.b, { code: s.b.code, by: 'Bagas', mine: false, name: 'Kaki', items: kaki().items, exercises: [{ name: 'Lompat kotak', equipment: 'Dumbbell', muscle: 'Paha depan', pattern: 'squat' }] });
  eq((await w.call(a, 'GET', '/my/routine-shares/' + s.b.code)).b.mine, true);
  await w.sync(a, doc('routine', U(1), kaki({ name: 'Kaki berat', items: [{ exercise: 'Squat', sets: 5, reps: 5 }] })));
  const r2 = (await w.call(b, 'GET', '/my/routine-shares/' + s.b.code)).b; eq(r2.name, 'Kaki berat'); eq(r2.exercises.length, 0);
});
test('hanya rutinitas sendiri yang tersimpan di server bisa dikirim', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), b = await w.member('Rani Puspita', '081233334444');
  await w.sync(b, doc('routine', U(5), kaki()));
  eq((await w.kirim(a, U(5))).b.error, 'not_synced', 'rutinitas member lain'); eq((await w.kirim(a, U(6))).b.error, 'not_synced', 'belum tersinkron');
  await w.sync(a, doc('routine', U(7), kaki()), doc('routine', U(7))); eq((await w.kirim(a, U(7))).b.error, 'not_synced', 'sudah dihapus');
  eq((await w.call(a, 'POST', '/my/routine-shares', { routineId: U(7), name: 'x' })).s, 400); eq((await w.call(a, 'POST', '/my/routine-shares', { routineId: 'bukan' })).s, 400);
});
test('berhenti berbagi, rutinitas dihapus, gym lain, dan staf', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), b = await w.member('Rani Puspita', '081233334444'), lain = await w.member('Orang Lain', '081255556666', 'gymlain');
  await w.sync(a, doc('routine', U(1), kaki()), doc('routine', U(2), kaki()));
  const k1 = (await w.kirim(a, U(1))).b.code, k2 = (await w.kirim(a, U(2))).b.code;
  eq((await w.call(lain, 'GET', '/my/routine-shares/' + k1)).s, 404); eq((await w.call(await w.login('dewi.admin'), 'GET', '/my/routine-shares/' + k1)).s, 403);
  eq((await w.call(b, 'GET', '/my/routine-shares/SALAH')).s, 404); eq((await w.call(b, 'DELETE', '/my/routine-shares/' + k1)).s, 404); eq((await w.call(b, 'GET', '/my/routine-shares/' + k1)).s, 200);
  eq((await w.call(a, 'DELETE', '/my/routine-shares/' + k1)).s, 200); eq((await w.call(b, 'GET', '/my/routine-shares/' + k1)).b.error, 'not_found');
  eq((await w.kirim(a, U(1))).b.code === k1, false, 'kode lama tidak hidup lagi');
  // Rutinitas yang dihapus membuat kodenya berhenti berlaku, juga bila jam penghapusannya lebih lama dan kalah dari versi server.
  await w.sync(a, doc('routine', U(2))); eq((await w.call(b, 'GET', '/my/routine-shares/' + k2)).s, 404);
  await w.sync(a, doc('routine', U(3), kaki())); const k3 = (await w.kirim(a, U(3))).b.code;
  await w.db.gym(w.a.gym, q => q.query("update training_doc set deleted = true, data = null where kind = 'routine' and id = $1", [U(3)])); eq((await w.call(b, 'GET', '/my/routine-shares/' + k3)).s, 404);
});
test('jumlah kode per member dibatasi', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222');
  for (let i = 1; i <= 51; i += 10) await w.sync(a, ...Array.from({ length: Math.min(10, 52 - i) }, (_, j) => doc('routine', U(i + j), kaki())));
  for (let i = 1; i <= 50; i++) eq((await w.kirim(a, U(i))).s, 200);
  eq((await w.kirim(a, U(51))).b.error, 'too_many'); eq((await w.kirim(a, U(50))).s, 200);
});
