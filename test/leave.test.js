import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js';
const eq = assert.equal; let n = 0;
/** Senin 4 Jan 2027 pukul 10.00 WIB. Coach Arga dan Coach Nia bertugas di Cabang A, 08.00 sampai 12.00. */
async function dunia(t) {
  const w = await setup(); t.after(w.close); const s = {}, br = w.a.branches, arga = w.a.accounts['coach.arga'], masuk = async () => { for (const [k, u] of [['adm', 'dewi.admin'], ['budi', 'budi.admin'], ['own', 'pemilik'], ['arga', 'coach.arga']]) s[k] = await w.login(u); }; await masuk();
  const staf = (await w.call(s.own, 'POST', '/staff', { name: 'Coach Nia', username: 'coach.nia', role: 'trainer', branchIds: [br[0], br[1]] })).b, nia = (await w.call(s.own, 'GET', '/staff')).b.find(x => x.username === 'coach.nia').id;
  const tk = await w.login('coach.nia', 'contoh', staf.temporaryPassword); eq((await w.call(tk, 'POST', '/password', { current: staf.temporaryPassword, next: 'password-baru-uji' })).s, 200); s.nia = await w.login('coach.nia', 'contoh', 'password-baru-uji');
  for (const id of [arga, nia]) eq((await w.call(s.own, 'PUT', `/trainers/${id}/hours`, { hours: [0, 1, 2, 3, 4].map(weekday => ({ weekday, branchId: br[0], start: '08:00', end: '12:00' })) })).s, 200);
  const member = async () => { const m = (await w.call(s.adm, 'POST', '/members', { name: 'Member ' + ++n, phone: '08150000' + (1000 + n), branchId: br[0], privacyAccepted: true })).b;
    for (const k of ['bulanan', 'pt8']) { const i = (await w.call(s.adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages[k] })).b; eq((await w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-cuti-' + ++n })).s, 200); }
    const l = (await w.call(s.adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return { id: m.id, tok }; };
  const kelas = async (x = {}) => { const r = await w.call(s.adm, 'POST', '/events', { kind: 'class', name: 'Yoga', branchId: br[0], trainerId: arga, date: '2027-01-06', start: '18:00', minutes: 60, capacity: 10, ...x }); eq(r.s, 200, r.b.message); return r.b.ids[0]; };
  const pt = (m, date, start, trainerId = arga) => w.call(m.tok, 'POST', '/my/pt', { trainerId, branchId: br[0], date, start }), ikut = async (m, eventId) => eq((await w.call(m.tok, 'POST', '/my/bookings', { eventId })).s, 200);
  const cuti = (x = {}, tok = s.arga) => w.call(tok, 'POST', '/my/leaves', { from: '2027-01-06', to: '2027-01-06', reason: 'Acara keluarga', ...x }), tunggu = async () => (await w.call(s.own, 'GET', '/leaves/pending')).b, putus = (id, x = { approve: true }, tok = s.own) => w.call(tok, 'POST', `/leaves/${id}/decide`, x), batal = (id, tok = s.arga) => w.call(tok, 'POST', `/leaves/${id}/cancel`);
  const kal = async (tok = s.own, x = '') => (await w.call(tok, 'GET', '/calendar?from=2027-01-04&to=2027-02-10' + x)).b, kabar = async m => (await w.call(m.tok, 'GET', '/my')).b.notices.filter(x => x.kind === 'schedule').map(x => x.title), slot = async date => (await w.call(s.nia, 'GET', `/trainers/${arga}/slots?date=${date}`)).b.length;
  return { ...w, s, br, id: { arga, nia }, masuk, member, kelas, pt, ikut, cuti, tunggu, putus, batal, kal, kabar, slot };
}

test('cuti tanpa jadwal: disetujui pemilik, lalu waktunya tertutup di kalender', async t => {
  const w = await dunia(t); eq(await w.slot('2027-01-06'), 4); const r = await w.cuti(); eq(r.s, 200); eq(r.b.status, 'pending'); eq(await w.slot('2027-01-06'), 0); // jamnya tidak ditawarkan selama menunggu
  eq((await w.cuti()).b.error, 'leave_overlap'); const p = await w.tunggu(); eq(p.length, 1); eq(p[0].name, 'Coach Arga'); eq(p[0].start, '2027-01-05T17:00:00.000Z'); eq(p[0].ends, '2027-01-06T17:00:00.000Z'); eq(p[0].events.length, 0);
  eq((await w.putus(r.b.id)).s, 200); eq((await w.putus(r.b.id)).b.error, 'decided'); const e = (await w.kal()).filter(x => x.leave); eq(e.length, 1); eq(e[0].name, 'Cuti'); eq((await w.kal(w.s.arga)).length, 1); eq((await w.kal(w.s.budi)).length, 0);
  eq((await w.call(w.s.adm, 'POST', '/events', { kind: 'class', name: 'Yoga', branchId: w.br[0], trainerId: w.id.arga, date: '2027-01-06', start: '18:00', minutes: 60 })).b.error, 'clash');
  eq((await w.call(w.s.own, 'POST', `/events/${e[0].id}/cancel`, { reason: 'Dibuka lagi' })).b.error, 'leave'); eq((await w.call(w.s.own, 'PATCH', `/events/${e[0].id}`, { start: '10:00' })).b.error, 'leave'); eq((await w.call(w.s.arga, 'GET', '/my/leaves')).b[0].status, 'approved'); eq((await w.call(w.s.own, 'GET', '/leaves')).b.length, 1);
});

test('jadwal yang bentrok wajib punya penyelesaian, lalu diganti, dipindah, atau dibatalkan saat disetujui', async t => {
  const w = await dunia(t), a = await w.member(), b = await w.member(), y = await w.kelas(), z = await w.kelas({ name: 'HIIT', start: '20:00' }); await w.ikut(a, y); await w.ikut(b, z); const s = (await w.pt(a, '2027-01-06', '09:00')).b.eventId; assert.ok(s);
  const c = (await w.call(w.s.arga, 'POST', '/my/leaves/check', { from: '2027-01-06', to: '2027-01-06' })).b.events; assert.deepEqual(c.map(x => [x.name, x.taken, x.coaches.map(k => [k.name, k.inside])]), [['PT bersama Coach Arga', 1, [['Coach Nia', true]]], ['Yoga', 1, [['Coach Nia', false]]], ['HIIT', 1, [['Coach Nia', false]]]]);
  const no = await w.cuti({ plan: [{ eventId: y, action: 'cancel' }] }); eq(no.b.error, 'need_plan'); eq(no.b.eventIds.length, 2);
  const plan = [{ eventId: s, action: 'move', date: '2027-01-07', start: '09:00' }, { eventId: y, action: 'swap', trainerId: w.id.nia }, { eventId: z, action: 'cancel' }], r = await w.cuti({ plan }); eq(r.s, 200, r.b.message);
  assert.ok((await w.kabar(a)).filter(x => x === 'Coach Arga mengajukan cuti').length === 2); eq((await w.tunggu())[0].events.length, 3); eq((await w.kal()).find(x => x.id === y).trainer, 'Coach Arga'); // belum berubah
  const d = await w.putus(r.b.id); eq(d.s, 200, d.b.message); eq(d.b.changed, 3); const k = await w.kal(); eq(k.find(x => x.id === y).trainer, 'Coach Nia'); eq(k.find(x => x.id === s).start, '2027-01-07T02:00:00.000Z'); eq(k.find(x => x.id === z), undefined);
  eq(k.filter(x => x.leave).length, 1); assert.ok((await w.kabar(b)).includes('HIIT dibatalkan')); const mine = (await w.call(a.tok, 'GET', '/my/calendar?from=2027-01-04&to=2027-01-20')).b.events.filter(x => x.booking); eq(mine.length, 2); assert.ok(mine.every(x => x.booking.free)); // boleh batal tanpa hangus
});

test('penyelesaian yang tidak mungkin ditolak dengan nama jadwalnya', async t => {
  const w = await dunia(t), m = await w.member(), s = (await w.pt(m, '2027-01-06', '09:00')).b.eventId, coba = (x, y = {}) => w.cuti({ plan: [{ eventId: s, ...x }], ...y }); await w.kelas({ name: 'Zumba', date: '2027-01-07', start: '08:30' });
  for (const [x, pesan] of [[{ action: 'move', date: '2027-01-06', start: '15:00' }, /di dalam cuti/], [{ action: 'move', date: '2027-01-07', start: '09:00' }, /terisi/], [{ action: 'move', date: '2027-01-04', start: '09:00' }, /lewat/], [{ action: 'swap', trainerId: w.id.arga }, /pengganti/]]) { const r = await coba(x); eq(r.b.error, 'bad_plan'); assert.match(r.b.message, pesan); assert.match(r.b.message, /PT bersama Coach Arga/); }
  await w.kelas({ name: 'Pilates', trainerId: w.id.nia, start: '09:30' }); eq((await coba({ action: 'swap', trainerId: w.id.nia })).b.error, 'bad_plan'); eq((await w.call(w.s.own, 'GET', '/leaves/pending')).b.length, 0); eq((await w.kabar(m)).length, 0);
  for (const x of [{ from: '2027-01-08', to: '2027-01-06' }, { from: '2027-01-06', to: '2027-03-06' }, { start: '10:00' }, { start: '10:00', end: '09:00' }, { to: '2027-01-07', start: '09:00', end: '10:00' }, { reason: '' }]) eq((await w.cuti(x)).s, 400); eq((await w.cuti({ from: '2027-01-03', to: '2027-01-03' })).b.error, 'past');
});

test('jadwal baru sejak pengajuan harus diselesaikan, dan pemilik bisa mengganti rencananya', async t => {
  const w = await dunia(t), m = await w.member(), y = await w.kelas(), r = (await w.cuti({ plan: [{ eventId: y, action: 'swap', trainerId: w.id.nia }] })).b.id; eq((await w.pt(m, '2027-01-06', '09:00')).b.error, 'taken');
  const baru = await w.call(w.s.adm, 'POST', `/members/${m.id}/pt`, { trainerId: w.id.arga, branchId: w.br[0], date: '2027-01-06', start: '09:00' }); eq(baru.s, 200); assert.ok(baru.b.warnings.some(x => /mengajukan cuti/.test(x))); await w.kelas({ name: 'Pilates', trainerId: w.id.nia });
  eq((await w.putus(r)).b.error, 'need_plan'); const plan = [{ eventId: baru.b.eventId, action: 'swap', trainerId: w.id.nia }, { eventId: y, action: 'swap', trainerId: w.id.nia }]; eq((await w.putus(r, { approve: true, plan })).b.error, 'bad_plan'); eq((await w.kal()).find(x => x.id === baru.b.eventId).trainer, 'Coach Arga');
  plan[1] = { eventId: y, action: 'cancel' }; const d = await w.putus(r, { approve: true, plan }); eq(d.s, 200, d.b.message); eq((await w.kal()).find(x => x.id === baru.b.eventId).name, 'PT bersama Coach Nia');
});

test('ditolak atau dibatalkan: jadwal tetap dan member diberi tahu', async t => {
  const w = await dunia(t), m = await w.member(), y = await w.kelas(); await w.ikut(m, y); const plan = [{ eventId: y, action: 'cancel' }], a = (await w.cuti({ plan })).b.id; eq((await w.putus(a, { approve: false })).s, 400); eq((await w.putus(a, { approve: false, note: 'Terlalu mendadak' })).s, 200);
  const l = (await w.call(w.s.arga, 'GET', '/my/leaves')).b[0]; eq(l.status, 'rejected'); eq(l.note, 'Terlalu mendadak'); eq((await w.kabar(m))[0], 'Coach Arga tidak jadi cuti'); const b = (await w.cuti({ plan })).b.id; eq((await w.batal(b, w.s.nia)).s, 404); eq((await w.batal(b)).s, 200); eq((await w.batal(b)).b.error, 'decided'); eq((await w.putus(b)).b.error, 'decided');
  eq((await w.kal()).find(x => x.id === y).taken, 1); eq(await w.slot('2027-01-06'), 4);
});

test('cuti per jam, cuti yang sudah ditutup sebagian, dan diakhiri lebih awal', async t => {
  const w = await dunia(t); eq((await w.call(w.s.adm, 'POST', '/events', { kind: 'block', name: 'Rapat', branchId: w.br[0], trainerId: w.id.arga, date: '2027-01-06', start: '09:00', minutes: 60 })).s, 200);
  const a = (await w.cuti({ start: '08:00', end: '11:00' })).b.id; eq((await w.putus(a)).s, 200); assert.deepEqual((await w.kal()).map(x => [x.name, x.start.slice(11, 16), x.ends.slice(11, 16)]), [['Cuti', '01:00', '02:00'], ['Rapat', '02:00', '03:00'], ['Cuti', '03:00', '04:00']]); eq(await w.slot('2027-01-06'), 1);
  eq((await w.batal(a)).b.ended, false); eq((await w.kal()).length, 1); const b = (await w.cuti({ from: '2027-01-11', to: '2027-01-15' })).b.id; await w.putus(b); w.to('2027-01-13T03:00:00Z'); await w.masuk(); eq((await w.batal(b)).b.ended, true);
  const l = (await w.call(w.s.arga, 'GET', '/my/leaves')).b.find(x => x.id === b); eq(l.status, 'approved'); eq(l.ends, '2027-01-13T03:00:00.000Z'); eq((await w.kal()).find(x => x.leave).ends, '2027-01-13T03:00:00.000Z'); eq((await w.batal(b)).b.error, 'past'); w.s.nia = await w.login('coach.nia', 'contoh', 'password-baru-uji'); eq(await w.slot('2027-01-14'), 4);
});

test('cuti hari ini hanya menyentuh jadwal yang belum mulai', async t => {
  const w = await dunia(t), y = await w.kelas({ date: '2027-01-04', start: '11:00' }), z = await w.kelas({ name: 'HIIT', date: '2027-01-04', start: '18:00' }); w.to('2027-01-04T04:30:00Z'); const r = await w.cuti({ from: '2027-01-04', to: '2027-01-04', plan: [{ eventId: z, action: 'cancel' }] }); eq(r.s, 200, r.b.message);
  eq((await w.putus(r.b.id)).s, 200); const k = await w.kal(); eq(k.find(x => x.id === y).status, 'planned'); assert.deepEqual(k.filter(x => x.leave).map(x => x.start), ['2027-01-04T05:00:00.000Z']);
});

test('admin juga bisa cuti, dan hanya pemilik yang memutuskan', async t => {
  const w = await dunia(t), r = await w.cuti({}, w.s.adm); eq(r.s, 200); for (const k of ['adm', 'arga']) { eq((await w.putus(r.b.id, { approve: true }, w.s[k])).s, 403); eq((await w.call(w.s[k], 'GET', '/leaves/pending')).s, 403); eq((await w.call(w.s[k], 'GET', '/leaves')).s, 403); }
  eq((await w.cuti({}, w.s.own)).s, 403); eq((await w.putus(r.b.id)).s, 200); eq((await w.kal()).length, 0); eq((await w.batal(r.b.id, w.s.own)).s, 200); const lain = await w.login('pemilik', 'gymlain'); eq((await w.batal(r.b.id, lain)).s, 404);
  const nia = (await w.cuti({}, w.s.nia)).b.id; await w.putus(nia); eq((await w.kal(w.s.adm)).length, 1); eq((await w.kal(w.s.budi)).length, 1); eq((await w.kal(w.s.own, '&branchId=' + w.br[1])).length, 1);
});

test('cuti panjang tampil di setiap minggu yang dilewatinya', async t => {
  const w = await dunia(t), r = (await w.cuti({ from: '2027-01-07', to: '2027-01-20' })).b.id; await w.putus(r); const minggu = async (a, b, tok = w.s.adm) => (await w.call(tok, 'GET', `/calendar?from=${a}&to=${b}`)).b.length;
  eq(await minggu('2027-01-04', '2027-01-06'), 0); for (const [a, b] of [['2027-01-04', '2027-01-10'], ['2027-01-11', '2027-01-17'], ['2027-01-18', '2027-01-24']]) { eq(await minggu(a, b), 1); eq(await minggu(a, b, w.s.arga), 1); } eq(await minggu('2027-01-21', '2027-01-24'), 0);
});

test('waktu cuti tetap tertutup walaupun rapat di dalamnya dibatalkan', async t => {
  const w = await dunia(t), m = await w.member(), rapat = (await w.call(w.s.adm, 'POST', '/events', { kind: 'block', name: 'Rapat', branchId: w.br[0], trainerId: w.id.arga, date: '2027-01-06', start: '09:00', minutes: 60 })).b.ids[0], lain = await w.kelas({ date: '2027-01-08', start: '09:00' }); await w.putus((await w.cuti()).b.id);
  eq((await w.call(w.s.adm, 'POST', `/events/${rapat}/cancel`, { reason: 'Rapat batal' })).s, 200); eq((await w.call(w.s.adm, 'POST', '/events', { kind: 'class', name: 'Yoga', branchId: w.br[0], trainerId: w.id.arga, date: '2027-01-06', start: '09:00', minutes: 60 })).b.error, 'clash');
  eq((await w.call(w.s.adm, 'PATCH', `/events/${lain}`, { date: '2027-01-06' })).b.error, 'leave'); eq((await w.call(w.s.adm, 'POST', `/members/${m.id}/pt`, { trainerId: w.id.arga, branchId: w.br[0], date: '2027-01-06', start: '09:00' })).b.error, 'leave');
});

test('sesi PT tidak dipindah ke jam member yang sudah terisi', async t => {
  const w = await dunia(t), m = await w.member(), s = (await w.pt(m, '2027-01-06', '09:00')).b.eventId, y = await w.kelas({ name: 'Pilates', trainerId: w.id.nia, date: '2027-01-07', start: '09:00' }); await w.ikut(m, y);
  const r = await w.cuti({ plan: [{ eventId: s, action: 'move', date: '2027-01-07', start: '09:00' }] }); eq(r.b.error, 'bad_plan'); assert.match(r.b.message, /member sudah punya/);
});

test('peserta kelas yang terlepas saat dipindah dilaporkan ke pemilik', async t => {
  const w = await dunia(t), m = await w.member(), y = await w.kelas(), p = await w.kelas({ name: 'Pilates', trainerId: w.id.nia, date: '2027-01-07' }); await w.ikut(m, y); await w.ikut(m, p); const r = (await w.cuti({ plan: [{ eventId: y, action: 'move', date: '2027-01-07', start: '18:00' }] })).b.id; const d = await w.putus(r); eq(d.s, 200, d.b.message); assert.ok(d.b.warnings.some(x => /Yoga: 1 peserta dilepas/.test(x)));
});
