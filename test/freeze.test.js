import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal; let n = 0;
async function dunia(t) {
  const w = await setup(); t.after(w.close); const s = { adm: await w.login('dewi.admin'), own: await w.login('pemilik') }, p = w.a.packages;
  const baru = async () => (await w.call(s.adm, 'POST', '/members', { name: 'Rani Puspita', phone: '08120000' + (2000 + ++n), branchId: w.a.branches[0], privacyAccepted: true })).b;
  const tagih = (id, packageId = p.bulanan, x = {}) => w.call(s.adm, 'POST', `/members/${id}/invoices`, { packageId, ...x });
  const bayar = i => w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-freeze-' + ++n });
  const aktif = async (qty = 1) => { const m = await baru(); await bayar((await tagih(m.id, p.bulanan, { qty })).b); return m; };
  const dua = async () => { const m = await aktif(); await bayar((await tagih(m.id)).b); return m; }; // dua masa aktif terpisah
  const freeze = (id, start, days, x = {}) => w.call(s.adm, 'POST', `/members/${id}/freezes`, { start, days, reason: 'Dinas luar kota', ...x });
  const lihat = async id => (await w.call(s.adm, 'GET', '/members/' + id)).b;
  const hari = async iso => { w.to(iso + 'T03:00:00Z'); s.adm = await w.login('dewi.admin'); s.own = await w.login('pemilik'); };
  const masuk = async id => { const l = (await w.call(s.adm, 'POST', `/members/${id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return tok; };
  const scan = id => w.call(s.adm, 'POST', '/visits/scan', { memberId: id, branchId: w.a.branches[0] });
  return { ...w, s, p, baru, tagih, bayar, aktif, dua, freeze, lihat, hari, masuk, scan };
}

test('freeze dari staf langsung berlaku: masuk ditolak, masa aktif dan kuota ikut mundur', async t => {
  const w = await dunia(t), m = await w.aktif(), f = (await w.freeze(m.id, '2027-01-10', 14)).b; eq(f.status, 'approved'); eq(f.ends, '2027-01-23');
  let v = await w.lihat(m.id); eq(v.membership.until, '2027-02-17'); eq(v.membership.active, true); eq(v.membership.freeze.start, '2027-01-10');
  await w.hari('2027-01-12'); v = await w.lihat(m.id); eq(v.membership.active, false); eq(v.membership.frozen, true);
  const r = await w.scan(m.id); eq(r.b.error, 'membership_frozen'); assert.match(r.b.message, /23 Jan 2027/);
  await w.hari('2027-01-24'); eq((await w.lihat(m.id)).membership.active, true); eq((await w.scan(m.id)).b.result, 'in');
  await w.hari('2027-02-10'); v = await w.lihat(m.id); eq(v.membership.active, true); eq(v.quota.class, 4); // kuota kelas mengikuti masa aktif yang diperpanjang
  await w.hari('2027-02-18'); v = await w.lihat(m.id); eq(v.membership.active, false); eq(v.quota.class, 0);
});

test('perpanjangan yang sudah dibayar di muka ikut bergeser, dan perpanjangan baru menyambung', async t => {
  const w = await dunia(t), m = await w.dua(); await w.freeze(m.id, '2027-01-10', 10);
  let v = await w.lihat(m.id); eq(v.membership.periods.length, 2); eq(v.membership.periods[0].ends, '2027-02-13'); eq(v.membership.periods[1].start, '2027-02-14'); eq(v.membership.until, '2027-03-13');
  // freeze di masa aktif kedua hanya menggeser yang kedua
  eq((await w.freeze(m.id, '2027-02-20', 7)).s, 200); v = await w.lihat(m.id); eq(v.membership.periods[0].ends, '2027-02-13'); eq(v.membership.until, '2027-03-20');
  await w.bayar((await w.tagih(m.id)).b); eq((await w.lihat(m.id)).membership.until, '2027-04-20');
});

test('pengajuan member menunggu persetujuan admin cabangnya', async t => {
  const w = await dunia(t), m = await w.aktif(), tok = await w.masuk(m.id), minta = x => w.call(tok, 'POST', '/my/freezes', { start: '2027-01-11', days: 7, reason: 'Sakit', ...x });
  const f = (await minta()).b; eq(f.status, 'pending'); eq((await minta()).b.error, 'pending'); eq((await w.lihat(m.id)).membership.until, '2027-02-03');
  eq((await w.call(w.s.adm, 'GET', '/freezes')).b.length, 1); const budi = await w.login('budi.admin'); eq((await w.call(budi, 'GET', '/freezes')).b.length, 0);
  eq((await w.call(budi, 'POST', `/freezes/${f.id}/decide`, { approve: true })).b.error, 'other_branch'); eq((await w.call(tok, 'POST', `/freezes/${f.id}/decide`, { approve: true })).s, 403);
  eq((await w.call(w.s.adm, 'POST', `/freezes/${f.id}/decide`, { approve: false })).s, 400);
  eq((await w.call(w.s.adm, 'POST', `/freezes/${f.id}/decide`, { approve: true })).b.status, 'approved'); eq((await w.call(w.s.adm, 'POST', `/freezes/${f.id}/decide`, { approve: true })).b.error, 'decided');
  eq((await w.lihat(m.id)).membership.until, '2027-02-10'); const my = (await w.call(tok, 'GET', '/my')).b; eq(my.notices[0].kind, 'freeze'); eq(my.notices[0].title, 'Freeze disetujui'); eq(my.membership.freeze.id, f.id);
  eq((await w.call(tok, 'POST', `/my/freezes/${f.id}/cancel`)).s, 403); // yang sudah disetujui hanya dihentikan staf
  const g = (await minta({ start: '2027-01-25' })).b; eq((await w.call(tok, 'POST', `/my/freezes/${g.id}/cancel`)).b.status, 'cancelled');
  const h = (await minta({ start: '2027-01-25' })).b; eq((await w.call(w.s.adm, 'POST', `/freezes/${h.id}/decide`, { approve: false, note: 'Lampirkan surat dokter' })).b.status, 'rejected');
  eq((await w.call(tok, 'GET', '/my')).b.notices[0].body, 'Lampirkan surat dokter'); eq((await w.call(tok, 'GET', '/my/freezes')).b.length, 3);
  const lain = await w.aktif(), tok2 = await w.masuk(lain.id); eq((await w.call(tok2, 'POST', `/my/freezes/${h.id}/cancel`)).b.error, 'not_found');
});

test('aturan freeze: lama, tanggal, masa aktif, tumpang tindih, dan jatah per tahun', async t => {
  const w = await dunia(t), m = await w.aktif(12), err = async (...a) => (await w.freeze(m.id, ...a)).b.error;
  eq(await err('2027-01-10', 6), 'freeze_days'); eq(await err('2027-01-10', 31), 'freeze_days'); eq(await err('2027-01-03', 7), 'freeze_past'); eq(await err('2027-03-06', 7), 'freeze_ahead');
  const b = await w.aktif(); eq((await w.freeze(b.id, '2027-02-04', 7)).b.error, 'inactive'); eq((await w.freeze((await w.baru()).id, '2027-01-04', 7)).b.error, 'inactive');
  eq((await w.freeze(m.id, '2027-01-04', 30)).s, 200); eq(await err('2027-01-20', 7), 'freeze_overlap');
  eq((await w.freeze(m.id, '2027-02-03', 30)).s, 200); const q = (await w.freeze(m.id, '2027-03-05', 7)).b; eq(q.error, 'freeze_quota'); eq(q.left, 0);
  eq((await w.call(w.s.adm, 'PATCH', '/rules', { freezeDaysPerYear: 90 })).s, 403); eq((await w.call(w.s.own, 'PATCH', '/rules', { freezeDaysPerYear: 90, freezeMinDays: 3 })).b.freezeDaysPerYear, 90);
  eq((await w.freeze(m.id, '2027-03-05', 3)).s, 200);
  await w.hari('2028-01-06'); eq((await w.freeze(m.id, '2028-01-06', 30)).s, 200); // freeze Januari 2027 sudah lewat 365 hari
});

test('dihentikan lebih awal mengembalikan sisa hari, yang belum mulai dibatalkan seluruhnya', async t => {
  const w = await dunia(t), m = await w.dua(), f = (await w.freeze(m.id, '2027-01-10', 20)).b; eq((await w.lihat(m.id)).membership.until, '2027-03-23');
  await w.hari('2027-01-15'); eq((await w.scan(m.id)).b.error, 'membership_frozen');
  const e = (await w.call(w.s.adm, 'POST', `/freezes/${f.id}/end`)).b; eq(e.ends, '2027-01-14'); eq(e.days, 5); eq(e.planned_end, '2027-01-29');
  let v = await w.lihat(m.id); eq(v.membership.active, true); eq(v.membership.periods[0].ends, '2027-02-08'); eq(v.membership.until, '2027-03-08'); eq((await w.scan(m.id)).b.result, 'in');
  eq((await w.call(w.s.adm, 'POST', `/freezes/${f.id}/end`)).b.error, 'freeze_done');
  const g = (await w.freeze(m.id, '2027-01-20', 10)).b; eq((await w.lihat(m.id)).membership.until, '2027-03-18');
  eq((await w.call(w.s.adm, 'POST', `/freezes/${g.id}/end`)).b.status, 'cancelled'); v = await w.lihat(m.id); eq(v.membership.until, '2027-03-08'); eq(v.membership.freeze ?? null, null);
  eq((await w.freeze(m.id, '2027-01-20', 10)).s, 200); // hari yang dibatalkan tidak memakai jatah
  const audit = (await w.exec("select action from audit_log where entity = 'freeze' order by id")).rows.map(x => x.action); assert.deepEqual(audit, ['freeze.request', 'freeze.approve', 'freeze.end', 'freeze.request', 'freeze.approve', 'freeze.cancel', 'freeze.request', 'freeze.approve']);
});

test('upgrade dan pengembalian uang menunggu freeze selesai, sisa nilai dihitung dari hari yang dibayar', async t => {
  const w = await dunia(t), m = await w.baru(), i = (await w.tagih(m.id)).b; await w.bayar(i); const up = () => w.tagih(m.id, w.p.tahunan, { upgrade: true });
  const u = (await up()).b; eq((await w.freeze(m.id, '2027-01-10', 10)).b.error, 'open_upgrade'); await w.call(w.s.adm, 'POST', `/invoices/${u.id}/void`, { reason: 'uji freeze' });
  eq((await w.freeze(m.id, '2027-01-10', 10)).s, 200); eq((await up()).b.error, 'frozen');
  const r = (await w.call(w.s.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah paket' })).b; eq((await w.call(w.s.own, 'POST', `/refunds/${r.id}/decide`, { approve: true })).b.error, 'frozen');
  await w.call(w.s.own, 'POST', `/refunds/${r.id}/decide`, { approve: false, note: 'Uji freeze' });
  await w.hari('2027-01-25'); const v = (await up()).b; eq(v.credit, 225000); // 20 dari 31 hari yang dibayar, bukan dari 41 hari
});

test('freeze hanya ditambahkan di belakang, supaya hari beku tidak berpindah masa aktif', async t => {
  const w = await dunia(t), m = await w.dua(), later = (await w.freeze(m.id, '2027-02-20', 7)).b; eq((await w.freeze(m.id, '2027-01-10', 20)).b.error, 'freeze_order');
  const x = await w.masuk(m.id), p = (await w.call(x, 'POST', '/my/freezes', { start: '2027-01-10', days: 7, reason: 'Sakit' })).b; eq(p.error, 'freeze_order');
  const v = await w.lihat(m.id); eq(v.membership.periods[0].ends, '2027-02-03'); eq(v.membership.until, '2027-03-10');
  // yang di depan bisa dibatalkan, lalu urutannya dibuat ulang
  eq((await w.call(w.s.adm, 'POST', `/freezes/${later.id}/end`)).b.status, 'cancelled'); const a = (await w.freeze(m.id, '2027-01-10', 20)).b; eq((await w.freeze(m.id, '2027-02-27', 7)).s, 200);
  await w.hari('2027-01-15'); eq((await w.call(w.s.adm, 'POST', `/freezes/${a.id}/end`)).b.error, 'freeze_order');
  eq(JSON.stringify((await w.call(x, 'GET', '/my/freezes')).b).includes(w.a.accounts['dewi.admin']), false);
  eq((await w.call(x, 'POST', `/my/freezes/${later.id}/cancel`)).b.error, 'freeze_done');
});

test('perpanjangan yang dibayar saat freeze ikut mundur bila freeze dihentikan, begitu juga kuotanya', async t => {
  const w = await dunia(t), m = await w.aktif(), f = (await w.freeze(m.id, '2027-01-10', 20)).b; await w.hari('2027-01-12'); await w.bayar((await w.tagih(m.id)).b);
  eq((await w.lihat(m.id)).membership.until, '2027-03-23'); await w.hari('2027-01-15'); await w.call(w.s.adm, 'POST', `/freezes/${f.id}/end`);
  let v = await w.lihat(m.id); eq(v.membership.until, '2027-03-08'); eq(v.membership.periods[1].start, '2027-02-09');
  await w.hari('2027-03-09'); v = await w.lihat(m.id); eq(v.membership.active, false); eq(v.quota.class, 0);
});

test('sesi gratis tetap mengikuti masa aktif yang diperpanjang freeze setelah upgrade', async t => {
  const w = await dunia(t), m = await w.aktif(), sisa = async () => (await w.call(await w.login('dewi.admin'), 'GET', '/members/' + m.id)).b.quota.free; const awal = await sisa(); assert.ok(awal > 0); await w.freeze(m.id, '2027-01-05', 20); w.to('2027-01-28T03:00:00Z'); w.s.adm = await w.login('dewi.admin');
  await w.bayar((await w.tagih(m.id, w.p.tahunan, { upgrade: true })).b); w.to('2027-02-05T03:00:00Z'); eq(await sisa(), awal); w.to('2027-02-24T03:00:00Z'); eq(await sisa(), 0);
});
