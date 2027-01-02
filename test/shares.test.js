import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal, U = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const kaki = (x = {}) => ({ routineId: U(1), name: 'Kaki', items: [{ exercise: 'Leg press', sets: 3, reps: 12, rest: 90 }, { exercise: 'Lompat kotak', sets: 3, reps: 10 }], exercises: [{ name: 'Lompat kotak', equipment: 'Tanpa alat', muscle: 'Paha depan', pattern: 'squat' }], ...x });
async function dunia(t) {
  const w = await setup(); t.after(w.close);
  const member = async (name, phone, gym = 'contoh') => {
    const adm = await w.login(gym === 'contoh' ? 'dewi.admin' : 'pemilik', gym), g = gym === 'contoh' ? w.a : w.other;
    const m = (await w.call(adm, 'POST', '/members', { name, phone, branchId: g.branches[0], privacyAccepted: true })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: g.packages.bulanan })).b;
    await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-' + phone }); const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, gym, l.temporaryPassword);
    await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-' + phone }); return tok;
  };
  return { ...w, member };
}
test('rutinitas dikirim lewat kode, teman membaca isinya, dan kirim ulang memperbarui tanpa mengganti kode', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), b = await w.member('Rani Puspita', '081233334444');
  const s = await w.call(a, 'POST', '/my/routine-shares', kaki()); eq(s.s, 200, JSON.stringify(s.b)); assert.match(s.b.code, /^[A-Z2-9]{10}$/);
  const ketik = s.b.code.toLowerCase().replace(/^(.{5})/, '$1-'), r = await w.call(b, 'GET', '/my/routine-shares/' + ketik);
  eq(r.s, 200); eq(r.b.by, 'Bagas'); eq(r.b.mine, false); eq(r.b.name, 'Kaki'); eq(r.b.items[0].rest, 90); eq(r.b.exercises[0].startKg, 0); eq(r.b.code, s.b.code); eq('routineId' in r.b, false);
  eq((await w.call(a, 'GET', '/my/routine-shares/' + s.b.code)).b.mine, true);
  w.plus(6e4); const u = await w.call(a, 'POST', '/my/routine-shares', kaki({ name: 'Kaki berat', exercises: [], items: [{ exercise: 'Squat', sets: 5, reps: 5 }] })); eq(u.b.code, s.b.code);
  const r2 = (await w.call(b, 'GET', '/my/routine-shares/' + s.b.code)).b; eq(r2.name, 'Kaki berat'); eq(r2.exercises.length, 0);
  assert.deepEqual((await w.call(a, 'GET', '/my/routine-shares')).b.map(x => [x.routineId, x.code]), [[U(1), s.b.code]]); eq((await w.call(b, 'GET', '/my/routine-shares')).b.length, 0);
});
test('isi yang salah ditolak', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), kirim = x => w.call(a, 'POST', '/my/routine-shares', x);
  eq((await kirim(kaki({ exercises: [{ name: 'Tidak dipakai', equipment: 'Tanpa alat', muscle: 'Perut', pattern: 'plank' }] }))).s, 400);
  eq((await kirim(kaki({ folder: 'Mandiri' }))).s, 400); eq((await kirim(kaki({ items: [] }))).s, 400); eq((await kirim(kaki({ routineId: 'bukan' }))).s, 400);
  const dobel = kaki(); dobel.exercises.push(dobel.exercises[0]); eq((await kirim(dobel)).s, 400);
});
test('berhenti berbagi, rutinitas dihapus, gym lain, dan staf', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222'), b = await w.member('Rani Puspita', '081233334444'), lain = await w.member('Orang Lain', '081255556666', 'gymlain');
  const k1 = (await w.call(a, 'POST', '/my/routine-shares', kaki())).b.code, k2 = (await w.call(a, 'POST', '/my/routine-shares', kaki({ routineId: U(2) }))).b.code;
  eq((await w.call(lain, 'GET', '/my/routine-shares/' + k1)).s, 404); eq((await w.call(await w.login('dewi.admin'), 'GET', '/my/routine-shares/' + k1)).s, 403);
  eq((await w.call(b, 'GET', '/my/routine-shares/SALAH')).s, 404); eq((await w.call(b, 'DELETE', '/my/routine-shares/' + k1)).s, 404); eq((await w.call(b, 'GET', '/my/routine-shares/' + k1)).s, 200);
  eq((await w.call(a, 'DELETE', '/my/routine-shares/' + k1)).s, 200); eq((await w.call(b, 'GET', '/my/routine-shares/' + k1)).b.error, 'not_found');
  // Rutinitas yang dihapus di ponsel lalu tersinkron membuat kodenya berhenti berlaku.
  const at = '2027-01-04T02:50:00Z', rt = { name: 'Kaki', items: [{ exercise: 'Squat', sets: 3, reps: 8 }] };
  await w.call(a, 'POST', '/my/sync', { changes: [{ kind: 'routine', id: U(2), updatedAt: '2027-01-04T02:40:00Z', data: rt }] }); eq((await w.call(b, 'GET', '/my/routine-shares/' + k2)).s, 200);
  eq((await w.call(a, 'POST', '/my/sync', { changes: [{ kind: 'routine', id: U(2), updatedAt: at, deleted: true }] })).s, 200); eq((await w.call(b, 'GET', '/my/routine-shares/' + k2)).s, 404);
});
test('jumlah kode per member dibatasi', async t => {
  const w = await dunia(t), a = await w.member('Bagas Pratama', '081211112222');
  for (let i = 1; i <= 50; i++) eq((await w.call(a, 'POST', '/my/routine-shares', kaki({ routineId: U(i) }))).s, 200);
  eq((await w.call(a, 'POST', '/my/routine-shares', kaki({ routineId: U(51) }))).b.error, 'too_many'); eq((await w.call(a, 'POST', '/my/routine-shares', kaki({ routineId: U(50), name: 'Baru' }))).s, 200);
});
