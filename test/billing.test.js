import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js'; import { upgradeCredit } from '../src/billing.js';
const eq = assert.equal; let n = 0;
const key = () => 'kunci-uji-' + ++n;
async function dunia(t) {
  const w = await setup(); t.after(w.close); const adm = await w.login('dewi.admin'), own = await w.login('pemilik'), p = w.a.packages;
  const baru = async (name = 'Rani Puspita', phone = '08120000' + (1000 + ++n), consents = { health: true }) => (await w.call(adm, 'POST', '/members', { name, phone, branchId: w.a.branches[0], privacyAccepted: true, consents })).b;
  const tagih = (id, packageId = p.bulanan, x = {}) => w.call(adm, 'POST', `/members/${id}/invoices`, { packageId, ...x });
  const bayar = (i, amount = i.amount, x = {}) => w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount, method: 'cash', key: key(), ...x });
  const lihat = async id => (await w.call(adm, 'GET', '/members/' + id)).b;
  return { ...w, adm, own, p, baru, tagih, bayar, lihat };
}
test('bayar penuh mengaktifkan membership, kuota, dan satu kiriman ke Odoo', async t => {
  const w = await dunia(t), m = await w.baru(); eq(m.code, 'GM00001'); eq((await w.lihat(m.id)).membership.active, false);
  const i = (await w.tagih(m.id)).b; eq(i.number, 'INV-2027-000001'); eq((await w.tagih(m.id)).b.error, 'open_invoice');
  eq((await w.bayar(i, 350001)).b.error, 'too_much'); eq((await w.bayar(i, 100000)).b.invoice.status, 'open'); eq((await w.lihat(m.id)).membership.active, false);
  eq((await w.bayar(i, 250000)).b.invoice.status, 'paid'); const v = await w.lihat(m.id); eq(v.membership.until, '2027-02-03'); assert.deepEqual(v.quota, { pt: 0, class: 4, free: 1 });
  eq((await w.bayar(i, 1000)).b.error, 'not_open'); eq((await w.exec("select count(*)::int as n from outbox where topic = 'invoice.paid'")).rows[0].n, 1);
});
test('pembayaran dengan kode sama hanya dihitung sekali', async t => {
  const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b, k = key();
  const r = await Promise.all([1, 2, 3].map(() => w.bayar(i, 350000, { key: k }))); eq(r.filter(x => x.s === 200 && !x.b.duplicate).length, 1); eq(r.filter(x => x.b.duplicate).length, 2);
  eq((await w.exec('select sum(amount)::int as n from payment')).rows[0].n, 350000); eq((await w.bayar(i, 1, { key: k })).b.error, 'key_reused');
});
test('dua pembayaran bersamaan tidak bisa melebihi tagihan', async t => {
  const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b, r = await Promise.all([1, 2, 3, 4].map(() => w.bayar(i))); eq(r.filter(x => x.s === 200).length, 1); eq((await w.exec("select count(*)::int as n from membership_period")).rows[0].n, 1);
});
test('perpanjangan menyambung, bayar beberapa bulan, dan sesi gratis hanya sekali', async t => {
  const w = await dunia(t), m = await w.baru(); await w.bayar((await w.tagih(m.id)).b); const i = (await w.tagih(m.id, w.p.bulanan, { qty: 3 })).b; eq(i.amount, 1050000); await w.bayar(i);
  const v = await w.lihat(m.id); eq(v.membership.until, '2027-05-03'); eq(v.membership.periods[1].start, '2027-02-04'); eq(v.quota.free, 1); eq(v.quota.class, 16);
  w.to('2027-06-10T03:00:00Z'); const adm = await w.login('dewi.admin'), j = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.p.bulanan })).b; await w.call(adm, 'POST', `/invoices/${j.id}/payments`, { amount: 350000, method: 'cash', key: key() });
  const z = (await w.call(adm, 'GET', '/members/' + m.id)).b; eq(z.membership.until, '2027-07-09'); eq(z.quota.class, 4);
});
test('akhir bulan tidak melompat', async t => { const w = await dunia(t); w.to('2027-01-31T03:00:00Z'); w.adm = await w.login('dewi.admin'); const m = (await w.call(w.adm, 'POST', '/members', { name: 'Akhir Bulan', phone: '081299990000', branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(w.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.p.bulanan })).b; await w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: key() }); eq((await w.call(w.adm, 'GET', '/members/' + m.id)).b.membership.until, '2027-02-27'); });
test('upgrade memotong sisa nilai per hari dan bisa dimatikan pemilik', async t => {
  const w = await dunia(t), m = await w.baru(); await w.bayar((await w.tagih(m.id)).b); w.plus(10 * 864e5); w.adm = await w.login('dewi.admin'); w.own = await w.login('pemilik');
  const buat = async () => (await w.call(w.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.p.tahunan, upgrade: true })).b; let i = await buat(); eq(i.credit, 237000); eq(i.amount, 3363000); // 21 dari 31 hari
  await w.call(w.adm, 'POST', `/invoices/${i.id}/void`, { reason: 'uji aturan' }); eq((await w.call(w.adm, 'PATCH', '/rules', { upgradeCredit: 'none' })).s, 403); eq((await w.call(w.own, 'PATCH', '/rules', { upgradeCredit: 'none', radius: 150 })).b.radius, 150); i = await buat(); eq(i.credit, 0);
  await w.call(w.adm, 'POST', `/invoices/${i.id}/void`, { reason: 'uji aturan' }); await w.call(w.own, 'PATCH', '/rules', { upgradeCredit: 'per_day' }); i = await buat(); const pay = a => w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: a, method: 'cash', key: key() }); eq((await pay(1000)).b.error, 'full_only'); eq((await pay(i.amount)).s, 200);
  const v = (await w.call(w.adm, 'GET', '/members/' + m.id)).b; eq(v.membership.until, '2028-01-13'); eq(v.membership.periods.length, 1);
  const r = (await w.call(w.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah pilih paket' })).b; eq((await w.call(w.own, 'POST', `/refunds/${r.id}/decide`, { approve: true })).s, 200); eq((await w.call(w.adm, 'GET', '/members/' + m.id)).b.membership.until, '2027-02-03');
});
test('tagihan upgrade kedaluwarsa besoknya', async t => { const w = await dunia(t), m = await w.baru(); await w.bayar((await w.tagih(m.id)).b); const i = (await w.tagih(m.id, w.p.tahunan, { upgrade: true })).b; w.plus(864e5); w.adm = await w.login('dewi.admin'); eq((await w.call(w.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: key() })).b.error, 'stale'); });
test('harga paket berubah tidak mengubah tagihan lama', async t => { const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b; eq((await w.call(w.adm, 'PATCH', '/packages/' + w.p.bulanan, { price: 500000 })).b.price, 500000); eq((await w.bayar(i)).b.invoice.amount, 350000); });
test('salah paket membatalkan tagihan, hanya lewat persetujuan pemilik', async t => {
  const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b, minta = x => w.call(w.adm, 'POST', `/invoices/${i.id}/refund`, { note: 'Salah pilih paket', ...x }), putus = (r, x) => w.call(w.own, 'POST', `/refunds/${r.id}/decide`, x); eq((await minta({ reason: 'wrong_package' })).b.error, 'nothing_paid'); await w.bayar(i);
  eq((await minta({ reason: 'berubah_pikiran' })).s, 400); eq((await w.call(w.adm, 'POST', `/invoices/${i.id}/void`, { reason: 'coba batal' })).b.error, 'not_open');
  const r = (await minta({ reason: 'wrong_package' })).b; eq(r.amount, 350000); eq((await w.call(w.adm, 'POST', `/refunds/${r.id}/decide`, { approve: true })).s, 403); eq((await putus(r, { approve: false })).s, 400); eq((await putus(r, { approve: true })).b.status, 'approved'); eq((await putus(r, { approve: true })).b.error, 'decided');
  const v = await w.lihat(m.id); eq(v.membership.active, false); assert.deepEqual(v.quota, { pt: 0, class: 0, free: 0 }); eq(v.invoices[0].status, 'refunded'); eq((await w.call(w.adm, 'GET', '/summary')).b[0].received, 0);
});
test('terbayar dua kali hanya mengembalikan kelebihannya, membership tetap aktif', async t => {
  const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b, minta = x => w.call(w.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'paid_twice', note: 'Transfer dua kali', ...x }); await w.bayar(i); eq((await minta()).b.error, 'nothing_paid');
  const excess = { amount: 350000, method: 'transfer', reference: 'BCA-2', key: key() }, r = (await minta({ excess })).b; eq(r.scope, 'excess'); eq(r.amount, 350000); eq((await w.call(w.adm, 'GET', '/summary')).b[0].received, 700000); eq((await w.call(w.own, 'POST', `/refunds/${r.id}/decide`, { approve: true })).s, 200);
  const v = await w.lihat(m.id); eq(v.membership.until, '2027-02-03'); eq(v.quota.class, 4); eq(v.invoices[0].status, 'paid'); eq(v.invoices[0].paid, 350000); eq((await w.call(w.adm, 'GET', '/summary')).b[0].received, 350000); eq((await minta()).b.error, 'nothing_paid'); eq((await minta({ excess })).b.error, 'key_reused');
});
test('upgrade tidak menggandakan kuota dan tidak menghanguskan sisa nilai', async t => {
  const w = await dunia(t), m = await w.baru(), up = pk => w.tagih(m.id, pk, { upgrade: true }); await w.bayar((await w.tagih(m.id)).b); const u = (await up(w.p.tahunan)).b; await w.bayar(u); let v = await w.lihat(m.id); eq(v.quota.class, 48); eq(v.quota.free, 1);
  eq((await up(w.p.tahunan)).b.error, 'same_package'); eq((await up(w.p.bulanan)).b.error, 'credit_exceeds'); eq((await w.lihat(m.id)).membership.until, '2028-01-03');
  const r = (await w.call(w.adm, 'POST', `/invoices/${u.id}/refund`, { reason: 'wrong_package', note: 'Salah paket' })).b; eq((await w.call(w.own, 'POST', `/refunds/${r.id}/decide`, { approve: true })).s, 200); v = await w.lihat(m.id); eq(v.quota.class, 4); eq(v.membership.until, '2027-02-03');
});
test('sisa nilai dihitung ulang saat upgrade dibayar', async t => { const w = await dunia(t), m = await w.baru(), a = (await w.tagih(m.id)).b; await w.bayar(a); const u = (await w.tagih(m.id, w.p.tahunan, { upgrade: true })).b; eq(u.amount, 3250000); const r = (await w.call(w.adm, 'POST', `/invoices/${a.id}/refund`, { reason: 'wrong_package', note: 'Salah paket' })).b; eq((await w.call(w.own, 'POST', `/refunds/${r.id}/decide`, { approve: true })).s, 200); eq((await w.bayar(u)).b.error, 'stale'); });
test('sisa nilai penuh selalu sama dengan harga', () => { for (let days = 28; days <= 366; days++) for (const value of [275000, 350000, 999000, 3600000]) { const ends = new Date(Date.UTC(2027, 0, days)).toISOString().slice(0, 10); eq(upgradeCredit([{ start: '2027-01-01', ends, days, value }], '2027-01-01', 'per_day'), value); } });
test('paket PT butuh membership aktif', async t => { const w = await dunia(t), m = await w.baru(); eq((await w.tagih(m.id, w.p.pt8)).b.error, 'inactive'); await w.bayar((await w.tagih(m.id)).b); const i = (await w.tagih(m.id, w.p.pt8)).b; eq((await w.tagih(m.id, w.p.pt8)).b.error, 'open_invoice'); await w.bayar(i); eq((await w.lihat(m.id)).quota.pt, 8); });
