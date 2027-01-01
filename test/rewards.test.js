import test from 'node:test';
import assert from 'node:assert/strict';
import { setup } from './helpers.js';
import { countStreak, monday } from '../src/rewards.js';
const eq = assert.equal; let n = 0;

async function dunia(t) {
  const w = await setup(); t.after(w.close); const s = { adm: await w.login('dewi.admin'), own: await w.login('pemilik') }, p = w.a.packages;
  const staf = async (method, url, body) => { const r = await w.call(s.adm, method, url, body); if (r.s !== 401) return r; s.adm = await w.login('dewi.admin'); return w.call(s.adm, method, url, body); };
  const daftar = (name, x = {}) => staf('POST', '/members', { name, phone: '08120000' + (2000 + ++n), branchId: w.a.branches[0], privacyAccepted: true, ...x });
  const beli = async (id, packageId = p.bulanan, x = {}) => { const i = (await staf('POST', `/members/${id}/invoices`, { packageId, ...x })).b; if (i.amount && i.status === 'open') eq((await staf('POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-poin-' + ++n })).s, 200); return i; };
  const masuk = async id => { const l = (await staf('POST', `/members/${id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return tok; };
  const scan = async id => (await staf('POST', '/visits/scan', { branchId: w.a.branches[0], memberId: id })).b, my = async tok => (await w.call(tok, 'GET', '/my')).b.rewards;
  const aturan = async r => eq((await w.call(await w.login('pemilik'), 'PATCH', '/rules', r)).s, 200);
  const kembalikan = async i => { const r = (await staf('POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah pilih paket' })).b; return w.call(await w.login('pemilik'), 'POST', `/refunds/${r.id}/decide`, { approve: true }); };
  return { ...w, s, p, staf, daftar, beli, masuk, scan, my, aturan, kembalikan };
}

test('minggu dimulai Senin dan minggu berjalan belum memutus streak', () => {
  eq(monday('2027-01-04'), '2027-01-04'); eq(monday('2027-01-10'), '2027-01-04'); eq(monday('2027-01-03'), '2026-12-28');
  const w = [['2026-12-21', 1], ['2026-12-28', 2], ['2026-12-07', 3]].map(([week, days]) => ({ week, days }));
  eq(countStreak(w, '2027-01-05', 1).weeks, 2); eq(countStreak(w, '2027-01-05', 2).weeks, 1); eq(countStreak(w, '2027-01-12', 1).weeks, 0);
  eq(countStreak([...w, { week: '2027-01-04', days: 1 }], '2027-01-05', 1).weeks, 3); assert.deepEqual(countStreak(w, '2027-01-05', 1).recent.at(-2), { week: '2026-12-28', days: 2 }); eq(countStreak([], '2027-01-05', 1).weeks, 0);
});
test('satu kunjungan per hari memberi poin sekali, dan bonus keluar tiap empat minggu', async t => {
  const w = await dunia(t), m = (await w.daftar('Rani Puspita')).b; await w.beli(m.id, w.p.tahunan); const tok = await w.masuk(m.id);
  eq((await w.scan(m.id)).points, 20); w.plus(36e5); eq((await w.scan(m.id)).result, 'out'); w.plus(36e5); const dua = await w.scan(m.id); eq(dua.result, 'in'); eq(dua.points, 0); eq((await w.my(tok)).points, 20);
  const dapat = []; for (let i = 1; i < 9; i++) { w.plus(7 * 864e5); dapat.push((await w.scan(m.id)).points); } assert.deepEqual(dapat, [20, 20, 70, 20, 20, 20, 70, 20]);
  const r = (await w.call(await w.login('rani.puspita', 'contoh', 'password-baru-uji'), 'GET', '/my')).b.rewards; eq(r.streak.weeks, 9); eq(r.streak.thisWeek, 1); eq(r.points, 280); eq(r.history[0].reason, 'visit');
});
test('mengubah aturan tidak memberi bonus dua kali berdekatan, dan poin kedaluwarsa hilang dari saldo', async t => {
  const w = await dunia(t), m = (await w.daftar('Rani Puspita')).b; await w.beli(m.id, w.p.tahunan); await w.aturan({ streakWeeks: 2, pointDays: 30 });
  await w.scan(m.id); w.plus(7 * 864e5); eq((await w.scan(m.id)).points, 70); await w.aturan({ streakWeeks: 3 }); w.plus(7 * 864e5); eq((await w.scan(m.id)).points, 20);
  const tok = await w.masuk(m.id), a = await w.my(tok); eq(a.points, 110); assert.deepEqual(a.expiring, { on: '2027-02-03', points: 20 }); w.to('2027-02-04T03:00:00Z'); eq((await w.staf('GET', '/members/' + m.id)).b.rewards.points, 90); w.to('2027-04-04T03:00:00Z'); eq((await w.staf('GET', '/members/' + m.id)).b.rewards.points, 0);
  eq((await w.call(await w.login('pemilik'), 'PATCH', '/rules', { streakWeeks: 0 })).s, 400);
});
test('reward ajakan keluar sekali setelah pembayaran pertama teman', async t => {
  const w = await dunia(t), a = (await w.daftar('Rani Puspita')).b; await w.beli(a.id); const tok = await w.masuk(a.id), kode = (await w.my(tok)).referral.code; assert.match(kode, /^RANI[A-Z2-9]{4}$/); eq((await w.my(tok)).referral.code, kode);
  eq((await w.daftar('Budi Santoso', { referralCode: 'SALAH123' })).b.error, 'bad_referral'); const b = (await w.daftar('Budi Santoso', { referralCode: ` ${kode.toLowerCase().slice(0, 4)}-${kode.slice(4)} ` })).b;
  let r = await w.my(tok); eq(r.points, 0); eq(r.referral.friends.length, 1); eq(r.referral.friends[0].name, 'Budi'); eq(r.referral.friends[0].status, 'pending');
  const i = (await w.staf('POST', `/members/${b.id}/invoices`, { packageId: w.p.bulanan })).b; await w.staf('POST', `/invoices/${i.id}/payments`, { amount: 100000, method: 'cash', key: 'sebagian-1' }); eq((await w.my(tok)).points, 0);
  await w.staf('POST', `/invoices/${i.id}/payments`, { amount: 250000, method: 'cash', key: 'sebagian-2' }); r = await w.my(tok); eq(r.points, 150); eq(r.referral.friends[0].status, 'rewarded'); await w.beli(b.id); eq((await w.my(tok)).points, 150);
  eq((await w.staf('GET', '/members/' + b.id)).b.rewards.referredBy.name, 'Rani Puspita'); eq((await w.staf('POST', `/members/${b.id}/referral`, { code: kode })).b.error, 'already_member');
});
test('pembayaran teman dikembalikan membatalkan reward, lalu keluar lagi bila dibayar dengan benar', async t => {
  const w = await dunia(t), a = (await w.daftar('Rani Puspita')).b; await w.beli(a.id); const tok = await w.masuk(a.id), kode = (await w.my(tok)).referral.code, b = (await w.daftar('Budi Santoso')).b;
  eq((await w.staf('POST', `/members/${b.id}/referral`, { code: kode })).b.referrer, 'Rani Puspita'); eq((await w.staf('POST', `/members/${b.id}/referral`, { code: kode })).b.error, 'referral_set');
  const i = await w.beli(b.id); eq((await w.my(tok)).points, 150); eq((await w.kembalikan(i)).s, 200); let r = await w.my(tok); eq(r.points, 0); eq(r.referral.friends[0].status, 'cancelled'); eq(r.history[0].delta, -150);
  await w.beli(b.id, w.p.tahunan); r = await w.my(tok); eq(r.points, 150); eq(r.referral.friends[0].status, 'rewarded');
});
test('paket gratis tidak memberi reward, dan pendaftaran mandiri tidak membocorkan nomor yang terdaftar', async t => {
  const w = await dunia(t), a = (await w.daftar('Rani Puspita')).b; await w.beli(a.id); const tok = await w.masuk(a.id), kode = (await w.my(tok)).referral.code;
  const gratis = (await w.staf('POST', '/packages', { kind: 'membership', name: 'Coba Gratis', price: 0, months: 1 })).b, b = (await w.daftar('Budi Santoso', { referralCode: kode })).b; await w.beli(b.id, gratis.id); eq((await w.my(tok)).points, 0); await w.beli(b.id); eq((await w.my(tok)).points, 150);
  const reg = (phone, referralCode) => w.call(null, 'POST', '/register', { gym: 'contoh', name: 'Tono Baru', phone, branchId: w.a.branches[0], privacyAccepted: true, referralCode });
  assert.deepEqual((await reg(b.phone, kode)).b, (await reg('081299990000', kode)).b); eq((await reg(b.phone, 'NGAWUR22')).b.error, 'bad_referral'); eq((await w.my(tok)).referral.friends.length, 2);
  eq((await w.daftar('Budi Lagi', { phone: b.phone, referralCode: kode })).b.error, 'phone_used');
  const lain = await w.login('pemilik', 'gymlain'); eq((await w.call(lain, 'POST', '/members', { name: 'Orang Lain', phone: '081277778888', branchId: w.other.branches[0], privacyAccepted: true, referralCode: kode })).b.error, 'bad_referral');
});
