import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal, PW = 'contoh-password'; let n = 0;
/** Mulai Senin 4 Jan 2027 pukul 10.00 WIB. Skema coach: pokok 2 juta, uang hadir 50 ribu, komisi 100 ribu per sesi. */
async function dunia(t, { skema = true } = {}) {
  const w = await setup(); t.after(w.close); const s = {}, br = w.a.branches[0], arga = w.a.accounts['coach.arga'], g = (await w.exec('select gym_id from account where id = $1', [arga])).rows[0].gym_id;
  const masuk = async () => { for (const [k, u] of [['adm', 'dewi.admin'], ['own', 'pemilik'], ['arga', 'coach.arga']]) s[k] = await w.login(u); }; await masuk();
  const m = (await w.call(s.adm, 'POST', '/members', { name: 'Member ' + ++n, phone: '08170000' + (1000 + n), branchId: br, privacyAccepted: true })).b;
  for (const k of ['bulanan', 'pt8']) { const i = (await w.call(s.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages[k] })).b; eq((await w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-gaji-' + ++n })).s, 200); }
  /** Sesi dipesan, waktunya dilewati, lalu dicatat hadir dan disahkan admin 25 jam kemudian. */
  const sesi = async (date, { sah = true } = {}) => { const k = await w.call(s.adm, 'POST', `/members/${m.id}/pt`, { trainerId: arga, branchId: br, date, start: '11:00' }); eq(k.s, 200, k.b.message); w.to(date + 'T05:30:00Z'); await masuk(); eq((await w.call(s.arga, 'POST', `/bookings/${k.b.id}/mark`, { status: 'attended' })).s, 200); if (sah) { w.plus(25 * 36e5); await masuk(); eq((await w.call(s.adm, 'POST', `/sessions/${k.b.id}/decide`, { approve: true })).s, 200); } return k.b.id; };
  const scheme = (b, id = arga, tok = s.own) => w.call(tok, 'PUT', `/payroll/${id}/scheme`, { month: '2027-01', ...b }), rekap = async (m, tok = s.own) => (await w.call(tok, 'GET', '/payroll?month=' + m)).b, orang = async m => (await rekap(m)).people.find(x => x.id === arga);
  const setuju = (month, total, tok = s.own) => w.call(tok, 'POST', '/payroll/approve', { accountId: arga, month, total }), koreksi = (month, amount, reason = 'Alasan uji', key = 'kunci-koreksi-' + ++n) => w.call(s.own, 'POST', '/payroll/adjust', { accountId: arga, month, amount, reason, key }), slip = (password = PW, tok = s.arga) => w.call(tok, 'POST', '/my/payslips', { password });
  if (skema) eq((await scheme({ base: 2e6, daily: 5e4, perSession: 1e5 })).s, 200); return { ...w, s, br, arga, g, m, masuk, sesi, scheme, rekap, orang, setuju, koreksi, slip };
}

test('komisi sesi gratis 50%, sesi yang belum disahkan tidak dihitung', async t => {
  const w = await dunia(t); await w.sesi('2027-01-05'); await w.sesi('2027-01-08'); await w.sesi('2027-01-12', { sah: false }); const x = await w.orang('2027-01');
  eq(x.sessions + x.free_sessions, 2); eq(x.sessions_open, 1); eq(x.per_free, 5e4); assert.ok(x.free_sessions > 0); eq(x.total, 2e6 + x.sessions * 1e5 + x.free_sessions * 5e4); eq(x.approved, false);
});

test('disetujui lalu terkunci, dan coach melihat slipnya dengan password', async t => {
  const w = await dunia(t), id = await w.sesi('2027-01-05'); eq((await w.koreksi('2027-01', 2e5, 'Bonus member baru')).s, 200); const a = (await w.koreksi('2027-01', -3e4, 'Terlambat')).b.id; eq((await w.call(w.s.own, 'DELETE', '/payroll/adjust/' + a)).s, 200); await w.koreksi('2027-01', -25e3, 'Terlambat');
  const x = await w.orang('2027-01'); eq((await w.setuju('2027-01', x.total + 1)).b.error, 'changed'); eq((await w.setuju('2027-01', x.total)).s, 200); eq((await w.setuju('2027-01', x.total)).b.error, 'locked');
  eq((await w.koreksi('2027-01', 1e5)).b.error, 'locked'); eq((await w.scheme({ base: 9e6, daily: 0, perSession: 0 })).b.error, 'locked'); const y = await w.orang('2027-01'); eq(y.approved, true); eq(y.total, x.total); eq(y.base, 2e6);
  eq((await w.call(w.s.adm, 'POST', `/bookings/${id}/mark`, { status: 'no_show' })).b.error, 'paid'); const l = await w.slip(); eq(l.s, 200); eq(l.b.length, 1); eq(l.b[0].total, x.total); eq(l.b[0].month, '2027-01'); assert.deepEqual(l.b[0].adjust.map(j => j.amount), [2e5, -25e3]);
});

test('yang disahkan setelah slip disetujui masuk ke bulan berikutnya, sekali saja', async t => {
  const w = await dunia(t); await w.sesi('2027-01-05'); eq((await w.setuju('2027-01', (await w.orang('2027-01')).total)).s, 200); await w.sesi('2027-01-20'); w.to('2027-02-02T03:00:00Z'); await w.masuk();
  const x = await w.orang('2027-02'); eq(x.sessions + x.free_sessions, 1); eq((await w.setuju('2027-02', x.total)).s, 200); w.to('2027-03-02T03:00:00Z'); await w.masuk(); const y = await w.orang('2027-03'); eq(y.sessions + y.free_sessions, 0);
});

test('bulan lama tanpa slip tidak terbawa, bulan depan belum bisa disetujui', async t => {
  const w = await dunia(t); await w.sesi('2027-01-05'); w.to('2027-02-02T03:00:00Z'); await w.masuk(); const x = await w.orang('2027-02'); eq(x.sessions + x.free_sessions, 0); eq((await w.setuju('2027-03', 2e6)).b.error, 'future'); eq((await w.koreksi('2027-03', 1e5)).b.error, 'future'); eq((await w.orang('2027-01')).sessions + (await w.orang('2027-01')).free_sessions, 1);
});

test('uang hadir dihitung per hari, absen yang ditolak atau belum diperiksa tidak ikut', async t => {
  const w = await dunia(t), isi = (hari, jam, status, keluar = true) => w.db.gym(w.g, q => q.query("insert into attendance (gym_id, account_id, work_on, in_branch, in_at, out_branch, out_at, status) values ($1,$2,$3,$4,$5,$6,$7,$8)", [w.g, w.arga, hari, w.br, new Date(`${hari}T0${jam}:00:00Z`), keluar ? w.br : null, keluar ? new Date(`${hari}T0${jam + 1}:00:00Z`) : null, status]));
  await isi('2027-01-01', 1, 'ok'); await isi('2027-01-01', 5, 'approved'); await isi('2027-01-02', 1, 'rejected'); await isi('2027-01-03', 1, 'review'); let x = await w.orang('2027-01'); eq(x.days, 1); eq(x.days_open, 1); eq(x.total, 2e6 + 5e4);
  eq((await w.setuju('2027-01', x.total)).s, 200); await isi('2027-01-01', 8, 'ok'); await isi('2027-01-04', 1, 'ok'); w.to('2027-02-02T03:00:00Z'); await w.masuk(); x = await w.orang('2027-02'); eq(x.days, 1); // tanggal 4, bukan tanggal 1 yang sudah dibayar
});

test('hanya pemilik yang melihat dan mengatur gaji', async t => {
  const w = await dunia(t); for (const tok of [w.s.adm, w.s.arga]) { eq((await w.call(tok, 'GET', '/payroll?month=2027-01')).s, 403); eq((await w.setuju('2027-01', 2e6, tok)).s, 403); eq((await w.scheme({ base: 1, daily: 0, perSession: 0 }, w.arga, tok)).s, 403); }
  const lain = await w.login('pemilik', 'gymlain'); eq((await w.setuju('2027-01', 2e6, lain)).s, 404); eq((await w.scheme({ base: 1, daily: 0, perSession: 0 }, w.arga, lain)).s, 404); eq((await w.slip(PW, w.s.own)).s, 403);
  const dewi = w.a.accounts['dewi.admin']; eq((await w.scheme({ base: 3e6, daily: 0, perSession: 1e5 }, dewi)).b.error, 'not_trainer'); eq((await w.scheme({ base: 3e6, daily: 0, perSession: 0 }, dewi)).s, 200); await w.setuju('2027-01', 2e6); eq((await w.slip(PW, w.s.adm)).b.length, 0);
});

test('password gaji yang salah lima kali dikunci 15 menit', async t => {
  const w = await dunia(t); for (let i = 0; i < 5; i++) eq((await w.slip('salah-terus')).b.error, 'bad_password'); eq((await w.slip()).b.error, 'locked'); w.plus(16 * 6e4); eq((await w.slip()).s, 200);
});

test('skema yang belum diisi dan potongan yang terlalu besar ditolak', async t => {
  const w = await dunia(t, { skema: false }); eq((await w.orang('2027-01')).has_scheme, false); eq((await w.setuju('2027-01', 0)).b.error, 'no_scheme'); await w.scheme({ base: 1e5, daily: 0, perSession: 0 }); await w.koreksi('2027-01', -2e5); eq((await w.setuju('2027-01', -1e5)).b.error, 'negative');
});

test('karyawan nonaktif dibayar susulannya saja, tanpa gaji pokok', async t => {
  const w = await dunia(t); await w.sesi('2027-01-05'); eq((await w.setuju('2027-01', (await w.orang('2027-01')).total)).s, 200); await w.sesi('2027-01-20'); eq((await w.call(w.s.own, 'PATCH', `/staff/${w.arga}`, { active: false })).s, 200); w.to('2027-02-02T03:00:00Z'); w.s.own = await w.login('pemilik');
  const x = await w.orang('2027-02'); eq(x.base, 0); eq(x.active, false); eq(x.total, 1e5); eq((await w.setuju('2027-02', 1e5)).s, 200); w.to('2027-03-02T03:00:00Z'); w.s.own = await w.login('pemilik'); eq(await w.orang('2027-03'), undefined);
});

test('skema baru tidak mengubah bulan lama, dan bulan sebelum skema pertama tidak bisa disetujui', async t => {
  const w = await dunia(t); w.to('2027-02-02T03:00:00Z'); await w.masuk(); eq((await w.scheme({ month: '2027-02', base: 3e6, daily: 0, perSession: 0 })).s, 200); eq((await w.orang('2027-01')).total, 2e6); eq((await w.orang('2027-02')).total, 3e6); eq((await w.orang('2026-12')).has_scheme, false); eq((await w.setuju('2026-12', 0)).b.error, 'no_scheme'); eq((await w.scheme({ month: '2027-03', base: 1, daily: 0, perSession: 0 })).b.error, 'future');
});

test('bonus yang dikirim ulang tidak tercatat dua kali', async t => {
  const w = await dunia(t), a = await w.koreksi('2027-01', 5e5, 'Bonus', 'kunci-sama-1'), b = await w.koreksi('2027-01', 5e5, 'Bonus', 'kunci-sama-1'); eq(a.b.id, b.b.id); eq((await w.koreksi('2027-01', 6e5, 'Bonus', 'kunci-sama-1')).b.error, 'saved'); eq((await w.orang('2027-01')).total, 25e5);
});

test('sesi dan absensi yang belum sah saat disetujui tidak hilang', async t => {
  const w = await dunia(t), id = await w.sesi('2027-01-05', { sah: false }); await w.db.gym(w.g, q => q.query("insert into attendance (gym_id, account_id, work_on, in_branch, in_at, missed, status) values ($1,$2,'2027-01-04',$3,'2027-01-04T01:00:00Z',true,'review')", [w.g, w.arga, w.br]));
  await w.db.gym(w.g, q => q.query("insert into attendance (gym_id, account_id, work_on, in_branch, in_at, status) values ($1,$2,'2027-01-05',$3,'2027-01-05T01:00:00Z','ok')", [w.g, w.arga, w.br])); let x = await w.orang('2027-01'); eq(x.total, 2e6); eq(x.days_open, 2); eq(x.sessions_open, 1); eq((await w.setuju('2027-01', 2e6)).s, 200);
  w.to('2027-02-02T03:00:00Z'); await w.masuk(); eq((await w.call(w.s.adm, 'POST', `/sessions/${id}/decide`, { approve: true })).s, 200); const a = (await w.call(w.s.own, 'GET', '/attendance/pending')).b[0].id; eq((await w.call(w.s.own, 'POST', `/attendance/${a}/decide`, { approve: true })).s, 200);
  x = await w.orang('2027-02'); eq(x.days, 1); eq(x.sessions + x.free_sessions, 1); eq((await w.setuju('2027-02', x.total)).s, 200); eq((await w.call(w.s.own, 'POST', `/attendance/${a}/decide`, { approve: false, note: 'Berubah pikiran' })).b.error, 'paid');
});

test('sesi yang dibantah tidak dihitung, dan batas bulan memakai jam gym', async t => {
  const w = await dunia(t), id = await w.sesi('2027-01-05', { sah: false }); await w.exec("update booking set review = 'disputed', reviewed_at = now() where id = $1", [id]); let x = await w.orang('2027-01'); eq(x.sessions + x.free_sessions, 0); eq(x.sessions_open, 1);
  await w.exec("update booking set review = 'approved', during = '[2027-01-31T22:00:00Z,2027-01-31T23:00:00Z)' where id = $1", [id]); await w.exec("update event set during = '[2027-01-31T22:00:00Z,2027-01-31T23:00:00Z)' where id = (select event_id from booking where id = $1)", [id]); w.to('2027-02-02T03:00:00Z'); await w.masuk(); // 1 Feb pukul 05.00 WIB
  x = await w.orang('2027-01'); eq(x.sessions + x.free_sessions, 0); x = await w.orang('2027-02'); eq(x.sessions + x.free_sessions, 1);
});

test('menebak password lewat ganti password ikut dihitung, dan pindah jaringan tidak membuka kunci', async t => {
  const w = await dunia(t), ganti = (current, next = 'password-tebakan-1') => w.call(w.s.arga, 'POST', '/password', { current, next }); eq((await ganti(PW, PW)).b.error, 'same_password'); for (let i = 0; i < 5; i++) eq((await ganti('salah-terus')).b.error, 'bad_password'); eq((await ganti(PW)).b.error, 'locked'); eq((await w.slip()).b.error, 'locked');
  eq((await w.app.inject({ method: 'POST', url: '/v1/my/payslips', payload: { password: PW }, remoteAddress: '10.9.8.7', headers: { authorization: 'Bearer ' + w.s.arga } })).statusCode, 429); assert.ok(await w.login('coach.arga'), 'login tidak ikut terkunci');
});
