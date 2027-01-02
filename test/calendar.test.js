import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js'; import { makeDb } from '../src/db.js';
const eq = assert.equal; let n = 0;
/** Senin 4 Jan 2027 pukul 10.00 WIB. Coach Arga bertugas di Cabang A, Senin sampai Jumat 08.00 sampai 12.00. */
async function dunia(t) {
  const w = await setup(); t.after(w.close); const s = { adm: await w.login('dewi.admin'), budi: await w.login('budi.admin'), own: await w.login('pemilik'), arga: await w.login('coach.arga') }, { packages: p, accounts: acc, branches: br } = w.a;
  const hours = (list = [0, 1, 2, 3, 4], start = '08:00', end = '12:00') => w.call(s.adm, 'PUT', `/trainers/${acc['coach.arga']}/hours`, { hours: list.map(weekday => ({ weekday, branchId: br[0], start, end })) });
  const beli = async (id, packageId) => { const i = (await w.call(s.adm, 'POST', `/members/${id}/invoices`, { packageId })).b; eq((await w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-kalender-' + ++n })).s, 200); return i; };
  const member = async (...paket) => {
    const m = (await w.call(s.adm, 'POST', '/members', { name: 'Member ' + ++n, phone: '08130000' + (1000 + n), branchId: br[0], privacyAccepted: true })).b; for (const k of paket) await beli(m.id, p[k]);
    const l = (await w.call(s.adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return { id: m.id, tok, user: l.username };
  };
  const kelas = (x = {}, tok = s.adm) => w.call(tok, 'POST', '/events', { kind: 'class', name: 'Yoga', branchId: br[0], trainerId: acc['coach.arga'], date: '2027-01-06', start: '18:00', minutes: 60, capacity: 10, ...x });
  const masukLagi = async (...m) => { s.adm = await w.login('dewi.admin'); s.arga = await w.login('coach.arga'); for (const x of m) x.tok = await w.login(x.user, 'contoh', 'password-baru-uji'); };
  const kuota = async id => (await w.call(await w.login('dewi.admin'), 'GET', '/members/' + id)).b.quota, pesan = (m, eventId) => w.call(m.tok, 'POST', '/my/bookings', { eventId }), pt = (m, date, start, x = {}) => w.call(m.tok, 'POST', '/my/pt', { trainerId: acc['coach.arga'], branchId: br[0], date, start, ...x });
  const batal = (m, id) => w.call(m.tok, 'POST', `/my/bookings/${id}/cancel`), kal = (tok, url = '/calendar') => w.call(tok, 'GET', url + '?from=2027-01-04&to=2027-02-10').then(r => r.b), kabar = async m => (await w.call(m.tok, 'GET', '/my')).b.notices.filter(x => x.kind === 'schedule');
  return { ...w, s, p, br, masukLagi, arga: acc['coach.arga'], hours, beli, member, kelas, kuota, pesan, pt, batal, kal, kabar };
}

test('memesan kelas memotong kuota, membatalkan tepat waktu mengembalikannya, dan yang terlambat hangus', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), e = (await w.kelas()).b.ids[0];
  const b = (await w.pesan(m, e)).b.id; assert.ok(b); eq((await w.kuota(m.id)).class, 3); eq((await w.pesan(m, e)).b.error, 'clash');
  const mine = (await w.kal(m.tok, '/my/calendar')); eq(mine.events[0].booking.id, b); eq(mine.events[0].taken, 1); eq(mine.events[0].booking.free, true); eq(mine.rules.cancelHours, 12);
  eq((await w.batal(m, b)).b.returned, true); eq((await w.kuota(m.id)).class, 4); eq((await w.batal(m, b)).b.error, 'closed'); eq((await w.kuota(m.id)).class, 4);
  const c = (await w.pesan(m, e)).b.id; w.to('2027-01-05T23:00:00Z'); eq((await w.batal(m, c)).b.returned, true); // tepat 12 jam sebelumnya masih boleh
  const d = (await w.pesan(m, e)).b.id; w.to('2027-01-05T23:00:01Z'); eq((await w.kal(m.tok, '/my/calendar')).events[0].booking.free, false); eq((await w.batal(m, d)).b.returned, false); eq((await w.kuota(m.id)).class, 3);
});

test('kelas penuh ditolak, dan dua orang tidak bisa mengambil tempat terakhir bersamaan', async t => {
  const w = await dunia(t), a = await w.member('bulanan'), b = await w.member('bulanan'), c = await w.member('bulanan'), e = (await w.kelas({ capacity: 2 })).b.ids[0]; await w.pesan(a, e);
  const r = await Promise.all([w.pesan(b, e), w.pesan(c, e)]); assert.deepEqual(r.map(x => x.s).sort(), [200, 409]); eq(r.find(x => x.s === 409).b.error, 'full');
  eq((await w.kuota((r[0].s === 409 ? b : c).id)).class, 4); eq((await w.call(w.s.adm, 'PATCH', '/events/' + e, { capacity: 1 })).b.error, 'too_small');
});

test('membership harus aktif dan kuota harus berlaku di tanggal jadwal', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), baru = await w.member(), jauh = (await w.kelas({ date: '2027-02-10' })).b.ids[0], dekat = (await w.kelas()).b.ids[0];
  eq((await w.pesan(m, jauh)).b.error, 'too_far'); eq((await w.call(w.s.adm, 'POST', `/events/${dekat}/bookings`, { memberId: baru.id })).b.error, 'inactive'); w.to('2027-01-20T03:00:00Z'); await w.masukLagi(m); eq((await w.pesan(m, jauh)).b.error, 'inactive');
  await w.beli(m.id, w.p.bulanan); eq((await w.pesan(m, jauh)).s, 200);
  // kuota bulan pertama berakhir 3 Feb, jadi yang terpakai kuota perpanjangan
  w.to('2027-02-04T03:00:00Z'); eq((await w.kuota(m.id)).class, 3);
});

test('kelas tanpa kuota saat aturannya gratis', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), e = (await w.kelas()).b.ids[0]; eq((await w.call(w.s.own, 'PATCH', '/rules', { classQuota: 'free' })).s, 200);
  const b = (await w.pesan(m, e)).b.id; eq((await w.kuota(m.id)).class, 4); eq((await w.batal(m, b)).b.returned, false); eq((await w.kuota(m.id)).class, 4);
});

test('jam kosong coach mengikuti jam kerja, dan bentrok ditolak', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'), o = await w.member('bulanan', 'pt8'); eq((await w.hours()).s, 200);
  const jam = async d => (await w.call(m.tok, 'GET', `/trainers/${w.arga}/slots?date=${d}`)).b.map(x => x.start); assert.deepEqual(await jam('2027-01-06'), ['08:00', '09:00', '10:00', '11:00']); assert.deepEqual(await jam('2027-01-04'), ['11:00']); assert.deepEqual(await jam('2027-01-09'), []);
  eq((await w.pt(m, '2027-01-06', '09:00')).s, 200); assert.deepEqual(await jam('2027-01-06'), ['08:00', '10:00', '11:00']); eq((await w.pt(o, '2027-01-06', '09:00')).b.error, 'taken'); eq((await w.pt(o, '2027-01-06', '13:00')).b.error, 'taken');
  const r = await Promise.all([w.pt(m, '2027-01-07', '10:00'), w.pt(o, '2027-01-07', '10:00')]); assert.deepEqual(r.map(x => x.s).sort(), [200, 409]);
  // sesi gratis habis lebih dulu karena berlaku lebih singkat dari paket PT
  const q = await w.kuota(m.id); eq(q.free, 0); eq(q.pt, r[0].s === 200 ? 7 : 8);
  const c = await w.kelas({ date: '2027-01-06', start: '09:30' }); eq(c.b.error, 'clash'); assert.match(c.b.message, /6 Jan 2027/);
});

test('sesi yang dipesan di jam kelas lain milik member ditolak', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'); await w.hours();
  const mia = (await w.call(w.s.own, 'POST', '/staff', { name: 'Coach Mia', username: 'coach.mia', role: 'trainer', branchIds: [w.br[0]] })).b, e = (await w.kelas({ trainerId: mia.id, start: '09:00' })).b.ids[0]; eq((await w.pesan(m, e)).s, 200);
  const r = await w.pt(m, '2027-01-06', '09:00'); eq(r.b.error, 'clash'); assert.match(r.b.message, /Member sudah punya jadwal/); eq((await w.kuota(m.id)).pt, 8); eq((await w.kal(w.s.arga)).length, 0);
});

test('tukar hari: kuota ikut pindah, dibatasi per bulan, dan tidak bisa setelah batas waktu', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), ids = (await w.kelas({ weeks: 4 })).b.ids; eq(ids.length, 4); const ke = (b, eventId) => w.call(m.tok, 'POST', `/my/bookings/${b}/move`, { eventId });
  let b = (await w.pesan(m, ids[0])).b.id, r = await ke(b, ids[1]); eq(r.b.left, 1); r = await ke(r.b.id, ids[2]); eq(r.b.left, 0); eq((await w.kuota(m.id)).class, 3); eq((await ke(r.b.id, ids[3])).b.error, 'swap_limit'); eq((await ke(b, ids[3])).b.error, 'closed');
  eq((await w.batal(m, r.b.id)).b.returned, true); eq((await w.kuota(m.id)).class, 4);
  b = (await w.pesan(m, ids[0])).b.id; w.to('2027-01-06T05:00:00Z'); await w.masukLagi(m); eq((await ke(b, ids[1])).b.error, 'late');
});

test('tukar hari yang gagal tidak menghilangkan jadwal lama', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), o = await w.member('bulanan'), [a, b] = (await w.kelas({ weeks: 2, capacity: 1 })).b.ids; await w.pesan(o, b); const k = (await w.pesan(m, a)).b.id;
  eq((await w.call(m.tok, 'POST', `/my/bookings/${k}/move`, { eventId: b })).b.error, 'full'); const mine = (await w.kal(m.tok, '/my/calendar')).events; eq(mine.find(x => x.id === a).booking.id, k); eq((await w.kuota(m.id)).class, 3);
});

test('tukar hari PT boleh bergeser ke jam yang bersinggungan dengan jadwal lamanya', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'); await w.hours(); const k = (await w.pt(m, '2027-01-06', '09:00')).b.id;
  const r = await w.call(m.tok, 'POST', `/my/bookings/${k}/move`, { trainerId: w.arga, branchId: w.br[0], date: '2027-01-06', start: '10:00' }); eq(r.s, 200, JSON.stringify(r.b)); const c = await w.kal(w.s.arga); eq(c.length, 1); eq(c[0].start, '2027-01-06T03:00:00.000Z');
});

test('gym memindahkan kelas: peserta diberi tahu dan boleh batal tanpa kehilangan kuota', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), e = (await w.kelas()).b.ids[0], b = (await w.pesan(m, e)).b.id;
  const r = await w.call(w.s.adm, 'PATCH', '/events/' + e, { start: '19:00' }); eq(r.b.told, 1); assert.match((await w.kabar(m))[0].body, /6 Jan 2027 pukul 19\.00/);
  w.to('2027-01-06T11:00:00Z'); await w.masukLagi(m); eq((await w.batal(m, b)).b.returned, true); const lagi = (await w.pesan(m, e)).b.id; eq((await w.batal(m, lagi)).b.returned, false); // dipesan setelah dipindah, jadi batas waktu berlaku lagi
});

test('kelas yang dipindah ke jam jadwal lain peserta: pemesanannya dilepas dan kuota kembali', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), mia = (await w.call(w.s.own, 'POST', '/staff', { name: 'Coach Mia', username: 'coach.mia', role: 'trainer', branchIds: [w.br[0]] })).b;
  const a = (await w.kelas()).b.ids[0], b = (await w.kelas({ trainerId: mia.id, start: '20:00' })).b.ids[0]; await w.pesan(m, a); await w.pesan(m, b); eq((await w.kuota(m.id)).class, 2);
  const r = await w.call(w.s.adm, 'PATCH', '/events/' + a, { start: '20:00' }); eq(r.b.released, 1); eq((await w.kuota(m.id)).class, 3); const mine = (await w.kal(m.tok, '/my/calendar')).events; eq(mine.find(x => x.id === a).booking, null); assert.ok(mine.find(x => x.id === b).booking);
});

test('gym membatalkan seluruh seri: kuota selalu kembali walaupun sudah lewat batas', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), ids = (await w.kelas({ weeks: 3 })).b.ids; for (const e of ids) await w.pesan(m, e); eq((await w.kuota(m.id)).class, 1); w.to('2027-01-06T10:30:00Z'); w.s.adm = await w.login('dewi.admin');
  const r = await w.call(w.s.adm, 'POST', `/events/${ids[0]}/cancel`, { reason: 'Instruktur sakit', series: true }); eq(r.b.cancelled, 3); eq(r.b.people, 3); eq((await w.kuota(m.id)).class, 4); eq((await w.kabar(m)).length, 3); eq((await w.kal(w.s.adm)).length, 0);
});

test('kelas mingguan menandai minggu yang bentrok dan bisa melewatinya', async t => {
  const w = await dunia(t); await w.kelas({ date: '2027-01-13' }); const r = await w.kelas({ weeks: 4 }); eq(r.b.error, 'clash'); assert.deepEqual(r.b.clash, ['2027-01-13']); eq(r.b.free, 3); eq((await w.kal(w.s.adm)).length, 1);
  const s = await w.kelas({ weeks: 4, skip: true }); eq(s.b.ids.length, 3); assert.deepEqual(s.b.skipped, ['2027-01-13']); eq(s.b.warnings.length, 3); assert.match(s.b.warnings[0], /di luar jam kerja/);
});

test('ruang yang sama tidak bisa dipakai dua jadwal', async t => {
  const w = await dunia(t), room = (await w.call(w.s.adm, 'POST', '/rooms', { branchId: w.br[0], name: 'Studio 1' })).b, mia = (await w.call(w.s.own, 'POST', '/staff', { name: 'Coach Mia', username: 'coach.mia', role: 'trainer', branchIds: [w.br[0]] })).b;
  const a = (await w.kelas({ roomId: room.id })).b.ids[0]; eq((await w.kelas({ roomId: room.id, trainerId: mia.id, start: '18:30' })).b.error, 'clash'); const b = (await w.kelas({ trainerId: mia.id, start: '18:30' })).b.ids[0];
  const r = await w.call(w.s.adm, 'PATCH', '/events/' + b, { roomId: room.id }); eq(r.b.error, 'clash'); assert.match(r.b.message, /Ruang/); eq((await w.call(w.s.adm, 'PATCH', '/rooms/' + room.id, { active: false })).b.error, 'in_use'); eq((await w.call(w.s.budi, 'PATCH', '/rooms/' + room.id, { name: 'X1' })).b.error, 'other_branch');
  eq((await w.call(w.s.adm, 'POST', `/events/${a}/cancel`, { reason: 'Studio diperbaiki' })).s, 200); eq((await w.call(w.s.adm, 'PATCH', '/rooms/' + room.id, { active: false })).s, 200);
});

test('jam kerja tidak bisa diubah selama ada sesi PT di jam itu', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'); await w.hours(); const k = (await w.pt(m, '2027-01-06', '08:00')).b; eq((await w.hours([0, 1, 2, 3, 4], '09:00')).b.error, 'has_schedule'); eq((await w.call(m.tok, 'GET', `/trainers/${w.arga}/slots?date=2027-01-07`)).b.length, 4);
  // admin boleh menaruh sesi di luar jam kerja, dengan peringatan, dan sesi itu tidak menahan perubahan jam kerja
  const r = await w.call(w.s.adm, 'PATCH', '/events/' + k.eventId, { start: '15:00' }); eq(r.b.warnings.length, 1); eq((await w.hours([0, 1, 2, 3, 4], '09:00')).s, 200); eq((await w.call(w.s.adm, 'PUT', `/trainers/${w.arga}/hours`, { hours: [{ weekday: 0, branchId: w.br[0], start: '08:00', end: '10:00' }, { weekday: 0, branchId: w.br[0], start: '09:00', end: '11:00' }] })).b.error, 'overlap');
});

test('kehadiran dicatat coach setelah jadwal mulai', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'); await w.hours(); const k = (await w.pt(m, '2027-01-05', '08:00')).b, mark = (status, tok = w.s.arga) => w.call(tok, 'POST', `/bookings/${k.id}/mark`, { status });
  eq((await mark('attended')).b.error, 'not_started'); w.to('2027-01-05T02:00:00Z'); await w.masukLagi(m); eq((await mark('no_show')).s, 200); eq((await w.batal(m, k.id)).b.error, 'closed'); eq((await mark('attended')).s, 200); eq((await w.call(w.s.arga, 'GET', '/events/' + k.eventId)).b.people[0].status, 'attended'); eq((await w.kuota(m.id)).free, 0);
  w.to('2027-01-13T03:00:00Z'); w.s.arga = await w.login('coach.arga'); eq((await mark('no_show')).b.error, 'too_late');
});

test('coach hanya mengurus jadwalnya sendiri', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'), e = (await w.kelas()).b.ids[0]; await w.hours(); const body = { trainerId: w.arga, branchId: w.br[0], date: '2027-01-07', start: '08:00' }, pt = tok => w.call(tok, 'POST', `/members/${m.id}/pt`, body);
  eq((await pt(w.s.arga)).s, 403); await w.call(w.s.adm, 'PUT', `/members/${m.id}/coach`, { coachId: w.arga }); const k = (await pt(w.s.arga)).b; assert.ok(k.id); eq((await w.kabar(m)).length, 1);
  await w.call(w.s.own, 'POST', '/staff', { name: 'Coach Mia', username: 'coach.mia', role: 'trainer', branchIds: [w.br[0]] }).then(async r => { const tmp = await w.login('coach.mia', 'contoh', r.b.temporaryPassword); await w.call(tmp, 'POST', '/password', { current: r.b.temporaryPassword, next: 'password-baru-uji' }); w.s.mia = tmp; });
  eq((await w.kal(w.s.mia)).length, 0); eq((await w.call(w.s.mia, 'GET', '/events/' + k.eventId)).s, 403); eq((await w.call(w.s.mia, 'POST', `/events/${k.eventId}/cancel`, { reason: 'Iseng saja' })).s, 403);
  eq((await w.call(w.s.arga, 'PATCH', '/events/' + e, { start: '17:00' })).s, 403); eq((await w.call(w.s.arga, 'PATCH', '/events/' + k.eventId, { start: '10:00' })).s, 200); eq((await w.call(w.s.arga, 'POST', '/events', {})).s, 403); eq((await w.call(w.s.arga, 'POST', `/events/${k.eventId}/cancel`, { reason: 'Coach sakit' })).s, 200); eq((await w.kuota(m.id)).free, 1);
});

test('admin cabang lain dan member lain tidak bisa mengubah jadwal', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), o = await w.member('bulanan'), e = (await w.kelas()).b.ids[0], b = (await w.pesan(m, e)).b.id;
  eq((await w.kelas({}, w.s.budi)).b.error, 'other_branch'); eq((await w.call(w.s.budi, 'GET', '/events/' + e)).s, 403); eq((await w.call(w.s.budi, 'POST', `/bookings/${b}/cancel`, { giveBack: true })).s, 403); eq((await w.kal(w.s.budi)).length, 0);
  eq((await w.batal(o, b)).s, 404); eq((await w.call(o.tok, 'POST', `/my/bookings/${b}/move`, { eventId: e })).s, 404); eq((await w.call(o.tok, 'GET', '/events/' + e)).s, 403); const lihat = JSON.stringify(await w.kal(o.tok, '/my/calendar')); assert.ok(!lihat.includes(m.id) && !lihat.includes(b));
  eq((await w.call(w.s.adm, 'POST', `/events/${e}/bookings`, { memberId: o.id })).s, 200); eq((await w.call(w.s.adm, 'POST', `/bookings/${b}/cancel`, { giveBack: false })).b.error, 'in_time'); eq((await w.call(w.s.adm, 'GET', '/events/' + e)).b.people[0].late, false);
  w.to('2027-01-06T01:00:00Z'); await w.masukLagi(m); eq((await w.call(w.s.adm, 'GET', '/events/' + e)).b.people[0].late, true); eq((await w.call(w.s.adm, 'POST', `/bookings/${b}/cancel`, { giveBack: false })).b.returned, false); eq((await w.kuota(m.id)).class, 3);
});

test('kuota yang kembali menjelang habis mendapat masa berlaku baru', async t => {
  const w = await dunia(t), m = await w.member('bulanan'); await w.beli(m.id, w.p.bulanan); w.to('2027-02-01T03:00:00Z'); await w.masukLagi(m);
  const e = (await w.kelas({ date: '2027-02-03' })).b.ids[0], b = (await w.pesan(m, e)).b.id; eq((await w.kuota(m.id)).class, 7); eq((await w.batal(m, b)).b.returned, true); w.to('2027-02-20T03:00:00Z'); await w.masukLagi(m); eq((await w.kuota(m.id)).class, 5); // 4 dari perpanjangan dan 1 yang kembali
  const lagi = (await w.kelas({ date: '2027-02-24' })).b.ids[0], c = (await w.pesan(m, lagi)).b.id; assert.ok(c); w.to('2027-03-05T03:00:00Z'); w.s.adm = await w.login('dewi.admin'); eq((await w.kuota(m.id)).class, 0);
});

test('freeze melepas jadwal di rentangnya, dan memesan di tanggal freeze ditolak', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), ids = (await w.kelas({ weeks: 3 })).b.ids; for (const e of ids) await w.pesan(m, e); eq((await w.kuota(m.id)).class, 1);
  eq((await w.call(w.s.adm, 'POST', `/members/${m.id}/freezes`, { start: '2027-01-10', days: 7, reason: 'Dinas luar kota' })).s, 200); eq((await w.kuota(m.id)).class, 2); eq((await w.pesan(m, ids[1])).b.error, 'frozen'); assert.ok((await w.kal(m.tok, '/my/calendar')).events.find(x => x.id === ids[2]).booking);
});

test('tagihan yang sesinya sudah dipesan tidak bisa dikembalikan sampai jadwalnya dibatalkan', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), i = await w.beli(m.id, w.p.pt8); await w.hours(); await w.pt(m, '2027-01-06', '08:00'); const k = (await w.pt(m, '2027-01-07', '08:00')).b.id; eq((await w.kuota(m.id)).pt, 7);
  const f = (await w.call(w.s.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah pilih paket' })).b, setuju = () => w.call(w.s.own, 'POST', `/refunds/${f.id}/decide`, { approve: true }); eq((await setuju()).b.error, 'quota_used');
  await w.batal(m, k); eq((await setuju()).s, 200); eq((await w.kuota(m.id)).pt, 0);
});

test('mengembalikan membership melepas jadwal yang tidak lagi tertutup masa aktif', async t => {
  const w = await dunia(t); await w.hours(); const m = await w.member('bulanan', 'pt8'), i = (await w.call(w.s.adm, 'GET', '/members/' + m.id)).b.invoices.find(x => x.kind === 'membership');
  await w.pt(m, '2027-01-06', '08:00'); const k = (await w.pt(m, '2027-01-07', '08:00')).b.id; const c = (await w.kal(w.s.arga)); eq(c.length, 2); assert.ok(k);
  const first = (await w.kal(m.tok, '/my/calendar')).events.find(x => x.booking?.quota === 'free'); if (first) await w.batal(m, first.booking.id); const r = await w.call(w.s.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah pilih paket' }); eq(r.s, 200, JSON.stringify(r.b)); eq((await w.call(w.s.own, 'POST', `/refunds/${r.b.id}/decide`, { approve: true })).s, 200);
  eq((await w.kal(w.s.arga)).length, 0); eq((await w.kuota(m.id)).pt, 8);
});

// ---- temuan review
const isi = (w, m) => w.exec("select k.status, k.quota_kind from booking k where member_id = $1 order by lower(k.during)", [m.id]).then(r => r.rows.map(x => x.status));
const upgrade = async (w, m, packageId) => { const i = (await w.call(w.s.adm, 'POST', `/members/${m.id}/invoices`, { packageId, upgrade: true })).b; eq((await w.call(w.s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-upgrade-' + ++n })).s, 200); return i; };
const paket = async (w, isi) => (await w.exec("insert into package (gym_id, kind, name, price, months, pt_sessions, class_sessions, free_sessions) values ($1, 'membership', $2, 1500000, 1, 0, $3, 0) returning id", [w.a.gym, 'Paket ' + ++n, isi])).rows[0].id;

test('upgrade memindahkan jadwal ke kuota paket baru, dan refund mengembalikan kuota lama', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), ids = (await w.kelas({ weeks: 4 })).b.ids, b = []; for (const e of ids) b.push((await w.pesan(m, e)).b.id); eq((await w.kuota(m.id)).class, 0);
  const i = await upgrade(w, m, w.p.tahunan), penuh = (await w.exec('select class_sessions as n from package where id = $1', [w.p.tahunan])).rows[0].n; eq((await w.kuota(m.id)).class, penuh - 4); for (const k of b) eq((await w.batal(m, k)).b.returned, true); eq((await w.kuota(m.id)).class, penuh);
  const r = (await w.call(w.s.adm, 'POST', `/invoices/${i.id}/refund`, { reason: 'wrong_package', note: 'Salah pilih paket' })); eq(r.s, 200); eq((await w.call(w.s.own, 'POST', `/refunds/${r.b.id}/decide`, { approve: true })).s, 200); eq((await w.kuota(m.id)).class, 4);
});

test('upgrade: jadwal di luar masa aktif atau kuota baru dilepas', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'bulanan'), ids = (await w.kelas({ weeks: 7 })).b.ids; for (const e of [ids[0], ids[1], ids[6]]) eq((await w.call(w.s.adm, 'POST', `/events/${e}/bookings`, { memberId: m.id })).s, 200);
  await upgrade(w, m, await paket(w, 1)); assert.deepEqual(await isi(w, m), ['booked', 'cancelled', 'cancelled']); eq((await w.kuota(m.id)).class, 0); const k = (await w.kabar(m)).map(x => x.body).join(' '); assert.match(k, /Kuota di paket baru tidak cukup/); assert.match(k, /Masa aktif berubah setelah upgrade/);
});

test('freeze yang dibatalkan melepas jadwal di luar masa aktif', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), f = (await w.call(w.s.adm, 'POST', `/members/${m.id}/freezes`, { start: '2027-01-10', days: 14, reason: 'Dinas luar' })).b, [a] = (await w.kelas()).b.ids, [b] = (await w.kelas({ date: '2027-02-12' })).b.ids;
  for (const e of [a, b]) eq((await w.call(w.s.adm, 'POST', `/events/${e}/bookings`, { memberId: m.id })).s, 200); eq((await w.call(w.s.adm, 'POST', `/freezes/${f.id}/end`)).s, 200); assert.deepEqual(await isi(w, m), ['booked', 'cancelled']); eq((await w.kuota(m.id)).class, 3);
});

test('jadwal yang dipindah ke tanggal freeze atau di luar masa aktif melepas pesertanya', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'pt8'), o = await w.member('tahunan'), [e, f] = (await w.kelas({ weeks: 2 })).b.ids; for (const x of [e, f]) for (const y of [m, o]) eq((await w.pesan(y, x)).s, 200);
  eq((await w.call(w.s.adm, 'POST', `/members/${m.id}/freezes`, { start: '2027-01-16', days: 7, reason: 'Dinas luar' })).s, 200); eq((await w.call(w.s.adm, 'PATCH', '/events/' + e, { date: '2027-01-18' })).b.released, 1); eq((await w.call(w.s.adm, 'PATCH', '/events/' + f, { date: '2027-03-10' })).b.released, 1);
  assert.deepEqual(await isi(w, m), ['cancelled', 'cancelled']); assert.deepEqual(await isi(w, o), ['booked', 'booked']); assert.match((await w.kabar(m)).map(x => x.body).join(' '), /sedang freeze di/);
  await w.hours(); const k = (await w.pt(m, '2027-01-07', '09:00')).b; const pindah = await w.call(w.s.adm, 'PATCH', '/events/' + k.eventId, { date: '2027-01-18' }); eq(pindah.b.error, 'frozen'); eq((await w.call(w.s.adm, 'GET', '/events/' + k.eventId)).b.people.length, 1);
});

test('kuota yang kembali karena freeze berlaku sejak freeze selesai', async t => {
  const w = await dunia(t), m = await w.member('bulanan', 'bulanan', 'pt8'); await w.exec("delete from quota_entry where kind = 'free'"); w.to('2027-02-20T03:00:00Z'); await w.masukLagi(m);
  eq((await w.call(w.s.adm, 'POST', `/members/${m.id}/pt`, { trainerId: w.arga, branchId: w.br[0], date: '2027-02-25', start: '09:00' })).s, 200); eq((await w.call(w.s.adm, 'POST', `/members/${m.id}/freezes`, { start: '2027-02-24', days: 30, reason: 'Dinas luar' })).s, 200);
  eq((await w.exec("select expires_on::text as d from quota_entry where member_id = $1 and reason = 'return'", [m.id])).rows[0].d, '2027-04-24');
});

test('nama sesi PT mengikuti coach yang baru', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), mia = (await w.call(w.s.own, 'POST', '/staff', { name: 'Coach Mia', username: 'coach.mia', role: 'trainer', branchIds: [w.br[0]] })).b; await w.hours(); const k = (await w.pt(m, '2027-01-06', '09:00')).b;
  eq((await w.call(w.s.adm, 'PATCH', '/events/' + k.eventId, { trainerId: mia.id })).s, 200); eq((await w.call(m.tok, 'GET', '/my')).b.schedule[0].name, 'PT bersama Coach Mia'); eq((await w.kabar(m))[0].title, 'Coach PT diganti');
});

test('tukar hari lama tetap dihitung walaupun kelas asalnya baru diubah kemudian', async t => {
  const w = await dunia(t), m = await w.member('bulanan'), ids = (await w.kelas({ weeks: 4 })).b.ids, k = (await w.pesan(m, ids[0])).b.id, r = await w.call(m.tok, 'POST', `/my/bookings/${k}/move`, { eventId: ids[1] }); eq(r.s, 200); const sisa = async () => (await w.kal(m.tok, '/my/calendar')).rules.swapLeft, awal = await sisa();
  w.plus(6e4); eq((await w.call(w.s.adm, 'PATCH', '/events/' + ids[0], { start: '19:00' })).s, 200); eq(await sisa(), awal);
});

test('admin hanya melihat jam kosong di cabangnya, dan aplikasi menerima zona waktu gym', async t => {
  const w = await dunia(t); await w.hours(); const u = `/trainers/${w.arga}/slots?date=2027-01-06`; eq((await w.call(w.s.adm, 'GET', u)).b.length, 4); eq((await w.call(w.s.budi, 'GET', u)).b.length, 0); eq((await w.call(w.s.adm, 'GET', '/me')).b.gym.utcOffset, 420);
});

test('transaksi yang kalah deadlock diulang, kesalahan lain tidak', async () => {
  let n = 0; const db = makeDb({ tx: async fn => { n++; if (n < 3) throw Object.assign(new Error('deadlock'), { code: '40P01' }); return fn({ query: async () => ({ rows: [] }) }); } }); eq(await db.gym('x', async () => 'ok'), 'ok'); eq(n, 3);
  n = 0; const lain = makeDb({ tx: async () => { n++; throw Object.assign(new Error('ganda'), { code: '23505' }); } }); await assert.rejects(lain.gym('x', async () => 1), /ganda/); eq(n, 1);
});
