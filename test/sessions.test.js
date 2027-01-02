import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal; let n = 0;
/** Senin 4 Jan 2027 pukul 10.00 WIB. Satu sesi PT member dengan Coach Arga pukul 11.00, lalu waktunya dimajukan ke 12.30. */
async function dunia(t, { hadir = true } = {}) {
  const w = await setup(); t.after(w.close); const s = {}, br = w.a.branches[0], arga = w.a.accounts['coach.arga'], PW = 'password-baru-uji'; let user;
  const masuk = async () => { for (const [k, u] of [['adm', 'dewi.admin'], ['budi', 'budi.admin'], ['own', 'pemilik'], ['arga', 'coach.arga']]) s[k] = await w.login(u); if (user) s.m = await w.login(user, 'contoh', PW); }; await masuk();
  const m = (await w.call(s.adm, 'POST', '/members', { name: 'Member ' + ++n, phone: '08160000' + (1000 + n), branchId: br, privacyAccepted: true })).b;
  for (const k of ['bulanan', 'pt8']) { const i = (await w.call(s.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages[k] })).b; eq((await w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-sesi-' + ++n })).s, 200); }
  const l = (await w.call(s.adm, 'POST', `/members/${m.id}/login`)).b, x = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(x, 'POST', '/password', { current: l.temporaryPassword, next: PW }); user = l.username; await masuk();
  const k = (await w.call(s.adm, 'POST', `/members/${m.id}/pt`, { trainerId: arga, branchId: br, date: '2027-01-04', start: '11:00' })).b; w.to('2027-01-04T05:30:00Z');
  const catat = (status, tok = s.arga) => w.call(tok, 'POST', `/bookings/${k.id}/mark`, { status }), jawab = b => w.call(s.m, 'POST', `/my/sessions/${k.id}`, b), putus = (b, tok = s.adm) => w.call(tok, 'POST', `/sessions/${k.id}/decide`, b), cek = async (tok = s.adm) => (await w.call(tok, 'GET', '/sessions/review')).b;
  const saya = async () => (await w.call(s.m, 'GET', '/my')).b, nilai = async tok => (await w.call(tok, 'GET', '/ratings')).b, besok = async () => { w.plus(864e5 + 1000); await masuk(); }, kuota = async () => { const c = (await saya()).quota; return c.pt + c.free; }; if (hadir) eq((await catat('attended')).s, 200);
  const detail = async tok => (await w.call(tok, 'GET', `/events/${k.eventId}`)).b; return { ...w, s, k, br, m, arga, masuk, detail, catat, jawab, putus, cek, saya, nilai, besok, kuota };
}

test('member mengonfirmasi dan memberi nilai, coach hanya melihat rata-ratanya', async t => {
  const w = await dunia(t), y = await w.saya(); eq(y.toConfirm.length, 1); eq(y.toConfirm[0].id, w.k.id); eq(y.notices[0].title, 'Konfirmasi sesi PT'); eq((await w.jawab({ ok: true, rating: 6 })).s, 400); eq((await w.jawab({ ok: true, rating: 4, note: 'Penjelasannya jelas' })).s, 200);
  eq((await w.jawab({ ok: true })).b.error, 'answered'); eq((await w.saya()).toConfirm.length, 0); const c = await w.nilai(w.s.arga); eq(c.coaches.length, 0); eq(c.latest.length, 0); const a = await w.nilai(w.s.own); eq(a.latest[0].rating_note, 'Penjelasannya jelas'); eq((await w.nilai(w.s.budi)).coaches.length, 0);
  const p = (await w.detail(w.s.arga)).people[0]; eq(p.review, 'answered'); assert.ok(!('rating' in p) && !JSON.stringify(p).includes('Penjelasannya')); eq((await w.catat('attended')).s, 200); eq((await w.nilai(w.s.own)).latest.length, 1);
  eq((await w.catat('no_show')).b.error, 'answered'); await w.besok(); eq((await w.cek()).length, 0); eq((await w.putus({ approve: false, note: 'Salah' })).b.error, 'decided');
});

test('sesi yang dibantah langsung masuk daftar admin, ditolak berarti kuota kembali', async t => {
  const w = await dunia(t), awal = await w.kuota(); eq((await w.jawab({ ok: false })).s, 400); eq((await w.jawab({ ok: false, note: 'Saya tidak datang hari itu' })).s, 200); const l = await w.cek(); eq(l.length, 1); eq(l[0].review_note, 'Saya tidak datang hari itu'); eq(l[0].marked_by, 'Coach Arga'); eq((await w.cek(w.s.budi)).length, 0);
  eq((await w.putus({ approve: false, note: 'Coach salah catat' }, w.s.budi)).s, 403); eq((await w.putus({ approve: true }, w.s.arga)).s, 403); eq((await w.putus({ approve: false })).s, 400); const r = await w.putus({ approve: false, note: 'Coach salah catat' }); eq(r.s, 200); eq(r.b.returned, true); const b = (await w.exec('select review_note, decision_note from booking where id = $1', [w.k.id])).rows[0]; eq(b.review_note, 'Saya tidak datang hari itu'); eq(b.decision_note, 'Coach salah catat');
  eq(await w.kuota(), awal + 1); eq((await w.putus({ approve: true })).b.error, 'decided'); eq((await w.cek()).length, 0); eq((await w.saya()).notices[0].title, 'Sesi PT dibatalkan'); eq((await w.catat('attended')).b.error, 'closed'); eq(await w.kuota(), awal + 1);
});

test('tidak dijawab 24 jam: admin memutuskan, dan member masih bisa menjawab sebelum itu', async t => {
  const w = await dunia(t); eq((await w.cek()).length, 0); eq((await w.putus({ approve: true })).b.error, 'waiting'); await w.besok(); eq((await w.cek()).length, 1); eq((await w.saya()).toConfirm.length, 1);
  eq((await w.putus({ approve: true })).s, 200); eq((await w.saya()).toConfirm.length, 0); eq((await w.jawab({ ok: false, note: 'Terlambat menjawab' })).b.error, 'answered'); eq((await w.cek()).length, 0); eq((await w.saya()).notices[0].title, 'Konfirmasi sesi PT'); // tidak ada kabar tambahan bila tidak dibantah
});

test('admin membetulkan kehadiran: jawaban lama dihapus dan ditanyakan lagi', async t => {
  const w = await dunia(t, { hadir: false }); eq((await w.jawab({ ok: true })).b.error, 'not_attended'); await w.catat('attended'); await w.catat('attended'); eq((await w.saya()).notices.filter(x => x.title === 'Konfirmasi sesi PT').length, 1); await w.jawab({ ok: true, rating: 2 });
  eq((await w.catat('no_show', w.s.adm)).s, 200); eq((await w.nilai(w.s.own)).coaches.length, 0); eq((await w.catat('attended', w.s.adm)).s, 200); eq((await w.saya()).toConfirm.length, 1);
});

test('member lain dan gym lain tidak bisa menjawab atau memutuskan', async t => {
  const w = await dunia(t), lain = await w.login('pemilik', 'gymlain'); eq((await w.putus({ approve: true }, lain)).s, 404); eq((await w.call(w.s.adm, 'POST', `/my/sessions/${w.k.id}`, { ok: true })).s, 403); eq((await w.call(w.s.arga, 'GET', '/sessions/review')).s, 403); eq((await w.call(w.s.m, 'GET', '/ratings')).s, 403);
});

test('mengubah kehadiran bolak-balik tidak mengulang batas 24 jam', async t => {
  const w = await dunia(t); w.plus(23 * 36e5); await w.masuk(); await w.catat('booked'); await w.catat('attended'); eq((await w.saya()).notices.filter(x => x.title === 'Konfirmasi sesi PT').length, 1); w.plus(2 * 36e5); await w.masuk(); eq((await w.cek()).length, 1); await w.catat('no_show'); await w.catat('attended'); eq((await w.cek()).length, 1); eq((await w.putus({ approve: true })).s, 200);
});

test('sesi yang dibantah hanya bisa diselesaikan lewat keputusan admin', async t => {
  const w = await dunia(t); await w.jawab({ ok: false, note: 'Saya tidak datang' }); eq((await w.catat('no_show', w.s.adm)).b.error, 'disputed'); eq((await w.catat('no_show')).b.error, 'answered'); eq((await w.cek()).length, 1); eq((await w.jawab({ ok: true, note: 'Tanpa nilai' })).s, 400);
});

test('member tidak bisa menjawab sesi member lain', async t => {
  const w = await dunia(t), m = (await w.call(w.s.adm, 'POST', '/members', { name: 'Member Lain', phone: '081699990000', branchId: w.br, privacyAccepted: true })).b, i = (await w.call(w.s.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b; await w.call(w.s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-sesi-lain' });
  const l = (await w.call(w.s.adm, 'POST', `/members/${m.id}/login`)).b, x = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(x, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); const y = await w.login(l.username, 'contoh', 'password-baru-uji');
  eq((await w.call(y, 'GET', '/my')).b.toConfirm.length, 0); eq((await w.call(y, 'POST', `/my/sessions/${w.k.id}`, { ok: true, rating: 1 })).s, 404); eq((await w.saya()).toConfirm.length, 1);
});

test('rata-rata coach hanya berubah per lima penilaian', async t => {
  const w = await dunia(t); await w.jawab({ ok: true, rating: 5 }); const jam = ['12:30', '13:30', '14:30', '15:30', '16:30', '17:30'], nilai = [5, 4, 4, 2, 1, 1];
  for (const [i, j] of jam.entries()) { const k = (await w.call(w.s.adm, 'POST', `/members/${w.m.id}/pt`, { trainerId: w.arga, branchId: w.br, date: '2027-01-05', start: j })).b; assert.ok(k.id, k.message); w.ids = [...w.ids ?? [], k.id]; }
  w.to('2027-01-05T12:30:00Z'); await w.masuk(); const lihat = []; for (const [i, id] of w.ids.entries()) { await w.call(w.s.arga, 'POST', `/bookings/${id}/mark`, { status: 'attended' }); eq((await w.call(w.s.m, 'POST', `/my/sessions/${id}`, { ok: true, rating: nilai[i] })).s, 200); w.plus(1000); lihat.push((await w.nilai(w.s.arga)).coaches.map(c => [c.n, c.avg])[0] ?? null); }
  assert.deepEqual(lihat, [null, null, null, [5, 4], [5, 4], [5, 4]]); eq((await w.nilai(w.s.own)).coaches[0].n, 7);
});

test('kuota yang kembali saat freeze dihitung dari akhir freeze', async t => {
  const w = await dunia(t); await w.jawab({ ok: false, note: 'Saya tidak datang' }); eq((await w.call(w.s.adm, 'POST', `/members/${w.m.id}/freezes`, { start: '2027-01-04', days: 20, reason: 'Sakit' })).s, 200); eq((await w.call(w.s.own, 'PATCH', '/rules', { quotaReturnDays: 60 })).s, 200);
  const f = (await w.call(w.s.adm, 'GET', '/freezes')).b[0]; if (f) eq((await w.call(w.s.own, 'POST', `/freezes/${f.id}/decide`, { approve: true })).s, 200); eq((await w.putus({ approve: false, note: 'Salah catat' })).b.returned, true);
  const r = (await w.exec("select to_char(expires_on, 'YYYY-MM-DD') as d from quota_entry where reason = 'return'")).rows; eq(r.length, 1); eq(r[0].d, '2027-03-24'); // freeze selesai 23 Jan, lalu 60 hari
});
