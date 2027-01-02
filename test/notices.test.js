import test from 'node:test';
import assert from 'node:assert/strict';
import { setup } from './helpers.js';
import { dateText, rupiah } from '../src/notices.js';
const eq = assert.equal;
async function dunia(t) {
  const w = await setup(); t.after(w.close); const adm = await w.login('dewi.admin'); let n = 0;
  const member = async (name, phone, extra = {}) => (await w.call(adm, 'POST', '/members', { name, phone, branchId: w.a.branches[0], privacyAccepted: true, ...extra })).b.id;
  const tagih = async id => (await w.call(adm, 'POST', `/members/${id}/invoices`, { packageId: w.a.packages.bulanan })).b, bayar = (i, amount) => w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount, method: 'cash', key: 'bayar-notif-' + n++ });
  const masuk = async id => { const l = (await w.call(adm, 'POST', `/members/${id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return tok; };
  return { ...w, adm, member, tagih, bayar, masuk, kotak: async tok => (await w.call(tok, 'GET', '/my')).b.notices };
}
test('format rupiah dan tanggal', () => { eq(rupiah(1350000), 'Rp1.350.000'); eq(rupiah(500), 'Rp500'); eq(dateText('2027-05-04'), '4 Mei 2027'); });
test('tagihan, pembayaran, dan pembatalan masuk kotak pemberitahuan', async t => {
  const w = await dunia(t), a = await w.member('Rani Puspita', '081211110001'), i = await w.tagih(a); await w.bayar(i, 100000); await w.bayar(i, 250000); const tok = await w.masuk(a);
  let l = await w.kotak(tok); assert.deepEqual(l.map(x => x.title), ['Pembayaran lunas', 'Pembayaran diterima', 'Tagihan baru']); assert.match(l[1].body, /Rp100\.000 .* Sisa Rp250\.000/); assert.ok(l.every(x => !x.read));
  eq((await w.call(tok, 'POST', '/my/notices/read', { upTo: l[1].id })).s, 200); l = await w.kotak(tok); assert.deepEqual(l.map(x => x.read), [false, true, true]); eq((await w.call(tok, 'POST', '/my/notices/read', { upTo: 'x' })).s, 400);
  const baru = (await w.call(tok, 'POST', '/my/invoices', { packageId: w.a.packages.bulanan })).b; eq((await w.kotak(tok)).length, 3, 'tagihan yang dibuat member sendiri tidak diberitahukan'); await w.call(w.adm, 'POST', `/invoices/${baru.id}/void`, { reason: 'Salah pilih paket' }); eq((await w.kotak(tok))[0].title, 'Tagihan dibatalkan');
});
test('kotak hanya berisi milik sendiri, dan ajakan memberi tahu pengajak', async t => {
  const w = await dunia(t), a = await w.member('Rani Puspita', '081211110001'); await w.bayar(await w.tagih(a), 350000); const ta = await w.masuk(a), kode = (await w.call(ta, 'GET', '/my')).b.rewards.referral.code;
  const b = await w.member('Budi Santoso', '081211110002', { referralCode: kode }); await w.bayar(await w.tagih(b), 350000); const tb = await w.masuk(b), la = await w.kotak(ta), lb = await w.kotak(tb);
  eq(la[0].title, 'Anda mendapat 150 poin'); assert.ok(!la[0].body.includes('Budi')); eq(lb.length, 2); await w.call(tb, 'POST', '/my/notices/read', { upTo: 999999 }); assert.ok((await w.kotak(ta)).every(x => !x.read)); eq((await w.call(w.adm, 'POST', '/my/notices/read', { upTo: 1 })).s, 403);
});
test('pengaturan pengingat diperiksa', async t => {
  const w = await dunia(t), a = await w.member('Rani Puspita', '081211110001'); await w.bayar(await w.tagih(a), 350000); const tok = await w.masuk(a);
  const kirim = async remind => (await w.call(tok, 'POST', '/my/sync', { since: 0, changes: [{ kind: 'prefs', id: '00000000-0000-4000-8000-000000000000', updatedAt: '2027-01-04T02:00:00Z', data: { remind } }] })).b;
  assert.deepEqual((await kirim({ workout: '18:30', due: true, rest: false })).docs[0].data.remind, { workout: '18:30', due: true, rest: false }); eq((await kirim({ workout: null, due: true, rest: true })).docs[0].data.remind.workout, null); eq((await kirim({ workout: '25:00', due: true, rest: true })).rejected.length, 1);
});
