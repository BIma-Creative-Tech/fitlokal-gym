import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal, U = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const latihan = (kg = 20) => ({ name: 'Badan atas', startedAt: '2027-01-04T01:00:00Z', endedAt: '2027-01-04T02:00:00Z', items: [{ exercise: 'Lat pulldown', unit: 'repetisi', sets: [{ kg, reps: 12 }, { kg, reps: 10, rir: 1 }] }] });
async function dunia(t) {
  const w = await setup(); t.after(w.close); const adm = await w.login('dewi.admin');
  const member = async (phone, consents = {}) => {
    const m = (await w.call(adm, 'POST', '/members', { name: 'Rani Puspita', phone, branchId: w.a.branches[0], privacyAccepted: true, consents })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b;
    await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-' + phone }); const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword);
    await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-rani' }); return tok;
  };
  const sync = async (tok, since, ...changes) => { const r = await w.call(tok, 'POST', '/my/sync', { since, changes }); eq(r.s, 200, JSON.stringify(r.b)); return r.b; };
  return { ...w, adm, member, sync };
}
test('latihan dari satu ponsel sampai ke ponsel lain, dan kirim ulang tidak menggandakan', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), c = { kind: 'workout', id: U(1), updatedAt: '2027-01-04T02:00:00Z', data: latihan() };
  const a = await w.sync(tok, 0, c), b = await w.sync(tok, 0, c); eq(a.docs.length, 1); eq(b.docs.length, 1); eq(b.cursor, a.cursor); eq(a.docs[0].data.items[0].sets[1].rir, 1); eq(a.docs[0].data.items[0].sets[0].type, 'N');
  eq((await w.sync(tok, a.cursor)).docs.length, 0);
});
test('perubahan terakhir menang, dan ponsel yang kalah menerima versi server', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), c = (kg, at, x = {}) => ({ kind: 'workout', id: U(1), updatedAt: at, data: latihan(kg), ...x });
  const a = await w.sync(tok, 0, c(30, '2027-01-04T02:30:00Z')), b = await w.sync(tok, a.cursor, c(20, '2027-01-04T02:10:00Z')); eq(b.docs[0].data.items[0].sets[0].kg, 30); eq(b.cursor, a.cursor);
  const h = await w.sync(tok, a.cursor, { kind: 'workout', id: U(1), updatedAt: '2027-01-04T02:40:00Z', deleted: true }); eq(h.docs[0].deleted, true); eq(h.docs[0].data, null);
  // Jam ponsel yang maju setahun tidak boleh membuat catatan itu menang selamanya.
  await w.sync(tok, 0, c(40, '2028-01-04T02:00:00Z')); w.plus(6e4); eq((await w.sync(tok, 0, c(50, '2027-01-04T03:01:00Z'))).docs[0].data.items[0].sets[0].kg, 50);
});
test('catatan yang salah ditolak tanpa menggagalkan yang lain', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), at = '2027-01-04T02:00:00Z', s = latihan(); s.items[0].sets[0].kg = 9999;
  const r = await w.sync(tok, 0, { kind: 'workout', id: U(1), updatedAt: at, data: s }, { kind: 'aneh', id: U(2), updatedAt: at }, null, { kind: 'routine', id: U(3), updatedAt: at, data: { name: 'Perut', items: [{ exercise: 'Plank', sets: 3, reps: 40 }] } });
  eq(r.rejected.length, 3); eq(r.docs.length, 1); eq(r.docs[0].data.folder, 'Mandiri');
});
test('ukuran badan butuh izin, dan dihapus saat izin dicabut', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), at = '2027-01-04T02:00:00Z', u = { kind: 'measure', id: U(1), updatedAt: at, data: { on: '2027-01-04', weight: 68.5, waist: 80 } }, p = { kind: 'prefs', id: U(0), updatedAt: at, data: { goal: 'otot', heightCm: 165, injury: ['lutut'] } };
  const a = await w.sync(tok, 0, u, p); eq(a.rejected.length, 1); eq(a.rejected[0].error, 'no_consent'); assert.deepEqual(a.docs.map(d => d.data), [{ goal: 'otot' }]); await w.call(tok, 'PATCH', '/my/consents', { health: true }); const b = await w.sync(tok, 0, u, p); eq(b.docs.length, 2);
  w.plus(6e4); await w.call(tok, 'PATCH', '/my/consents', { health: false }); const c = await w.sync(tok, b.cursor); eq(c.docs.find(d => d.kind === 'measure').data, null); assert.deepEqual(c.docs.find(d => d.kind === 'prefs').data, { goal: 'otot' });
});
test('catatan latihan member lain tidak terlihat', async t => {
  const w = await dunia(t), a = await w.member('081211112222'), b = await w.member('081233334444'); await w.sync(a, 0, { kind: 'workout', id: U(1), updatedAt: '2027-01-04T02:00:00Z', data: latihan() });
  eq((await w.sync(b, 0, { kind: 'workout', id: U(1), updatedAt: '2027-01-04T02:05:00Z', data: latihan(99) })).docs[0].data.items[0].sets[0].kg, 99); eq((await w.sync(a, 0)).docs[0].data.items[0].sets[0].kg, 20); eq((await w.call(w.adm, 'POST', '/my/sync', {})).s, 403);
});
test('alat per cabang diatur admin cabang itu', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), [a, b] = w.a.branches, d = { equipment: 'Leg press', status: 'perbaikan' }; eq((await w.call(w.adm, 'PUT', `/branches/${a}/equipment`, d)).s, 200); eq((await w.call(w.adm, 'PUT', `/branches/${b}/equipment`, d)).s, 403); eq((await w.call(tok, 'PUT', `/branches/${a}/equipment`, d)).s, 403);
  assert.deepEqual((await w.call(tok, 'GET', '/equipment')).b, [{ branchId: a, equipment: 'Leg press', status: 'perbaikan' }]); await w.call(w.adm, 'PUT', `/branches/${a}/equipment`, { ...d, status: 'ada' }); eq((await w.call(tok, 'GET', '/equipment')).b.length, 0);
});
test('pengaturan dari dua ponsel digabung per field', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), p = (data, at) => ({ kind: 'prefs', id: U(0), updatedAt: at, data });
  await w.sync(tok, 0, p({ goal: 'otot', favorites: ['Plank'], rir: true }, '2027-01-04T02:00:00Z')); const r = await w.sync(tok, 0, p({ level: 2, rir: null }, '2027-01-04T01:00:00Z'));
  assert.deepEqual(r.docs[0].data, { goal: 'otot', favorites: ['Plank'], level: 2 }); eq((await w.sync(tok, 0, p({ aneh: 1 }, '2027-01-04T02:00:00Z'))).rejected[0].error, 'invalid');
});
test('batas impor Health Connect disimpan di pengaturan dan ikut terhapus saat izin kesehatan dicabut', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), p = x => ({ kind: 'prefs', id: U(0), updatedAt: new Date(+w.clock.t).toISOString(), data: x });
  eq((await w.sync(tok, 0, p({ healthUpTo: '2027-01-03T13:00:00Z' }))).docs[0].data.healthUpTo, undefined, 'tanpa izin tidak disimpan');
  await w.call(tok, 'PATCH', '/my/consents', { health: true }); w.plus(1000);
  eq((await w.sync(tok, 0, p({ healthUpTo: '2027-01-03T13:00:00Z', goal: 'otot' }))).docs[0].data.healthUpTo, '2027-01-03T13:00:00Z');
  w.plus(6e4); await w.call(tok, 'PATCH', '/my/consents', { health: false }); assert.deepEqual((await w.sync(tok, 0)).docs[0].data, { goal: 'otot' });
});
