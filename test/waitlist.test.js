import test from 'node:test'; import assert from 'node:assert/strict'; import { setup } from './helpers.js'; import { eachGym, fillWaiting } from '../src/jobs.js';
const eq = assert.equal; let n = 0;
/** Senin 4 Jan 2027 pukul 10.00 WIB. Coach Arga bertugas di Cabang A, Senin sampai Jumat 08.00 sampai 12.00. */
async function dunia(t) {
  const w = await setup(); t.after(w.close); const s = { adm: await w.login('dewi.admin'), budi: await w.login('budi.admin'), own: await w.login('pemilik'), arga: await w.login('coach.arga') }, { packages: p, accounts: acc, branches: br } = w.a;
  const hours = (list = [0, 1, 2, 3, 4], start = '08:00', end = '12:00') => w.call(s.adm, 'PUT', `/trainers/${acc['coach.arga']}/hours`, { hours: list.map(weekday => ({ weekday, branchId: br[0], start, end })) });
  const beli = async (id, packageId) => { const i = (await w.call(s.adm, 'POST', `/members/${id}/invoices`, { packageId })).b; eq((await w.call(s.adm, 'POST', `/invoices/${i.id}/payments`, { amount: i.amount, method: 'cash', key: 'kunci-tunggu-' + ++n })).s, 200); return i; };
  const member = async (...paket) => {
    const m = (await w.call(s.adm, 'POST', '/members', { name: 'Member ' + ++n, phone: '08180000' + (1000 + n), branchId: br[0], privacyAccepted: true })).b; for (const k of paket) await beli(m.id, p[k]);
    const l = (await w.call(s.adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword); await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-uji' }); return { id: m.id, tok, user: l.username };
  };
  const kelas = (x = {}, tok = s.adm) => w.call(tok, 'POST', '/events', { kind: 'class', name: 'Yoga', branchId: br[0], trainerId: acc['coach.arga'], date: '2027-01-06', start: '18:00', minutes: 60, capacity: 10, ...x });
  const masukLagi = async (...m) => { s.adm = await w.login('dewi.admin'); s.arga = await w.login('coach.arga'); for (const x of m) x.tok = await w.login(x.user, 'contoh', 'password-baru-uji'); };
  const kuota = async id => (await w.call(await w.login('dewi.admin'), 'GET', '/members/' + id)).b.quota, pesan = (m, eventId) => w.call(m.tok, 'POST', '/my/bookings', { eventId }), pt = (m, date, start, x = {}) => w.call(m.tok, 'POST', '/my/pt', { trainerId: acc['coach.arga'], branchId: br[0], date, start, ...x });
  const batal = (m, id) => w.call(m.tok, 'POST', `/my/bookings/${id}/cancel`), kal = (tok, url = '/calendar') => w.call(tok, 'GET', url + '?from=2027-01-04&to=2027-02-10').then(r => r.b), kabar = async m => (await w.call(m.tok, 'GET', '/my')).b.notices.filter(x => x.kind === 'schedule');
  const tunggu = (m, id) => w.call(m.tok, 'POST', '/my/waitlist', { eventId: id }), keluar = (m, id) => w.call(m.tok, 'DELETE', '/my/waitlist/' + id), lihat = async (m, id) => (await kal(m.tok, '/my/calendar')).events.find(e => e.id === id);
  const gym = (await w.exec('select gym_id from account where id = $1', [acc['coach.arga']])).rows[0].gym_id, berkala = () => fillWaiting(w.db, gym, new Date(w.clock.t));
  return { gym, tunggu, keluar, lihat, berkala, ...w, s, p, br, masukLagi, arga: acc['coach.arga'], hours, beli, member, kelas, kuota, pesan, pt, batal, kal, kabar };
}

test('yang menunggu paling lama otomatis dapat tempat saat ada yang batal', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0]; eq((await w.tunggu(a, e)).b.error, 'not_full'); const k = (await w.pesan(a, e)).b.id; eq((await w.tunggu(a, e)).b.error, 'booked');
  eq((await w.tunggu(b, e)).s, 200); w.plus(1000); eq((await w.tunggu(c, e)).s, 200); eq((await w.tunggu(b, e)).s, 200); let x = await w.lihat(c, e); eq(x.place, 2); eq(x.waiting, 2); eq((await w.lihat(a, e)).place, null); assert.deepEqual((await w.call(w.s.adm, 'GET', '/events/' + e)).b.waiting.map(m => m.id), [b.id, c.id]);
  eq((await w.batal(a, k)).b.returned, true); x = await w.lihat(b, e); eq(x.booking.status, 'booked'); eq(x.place, null); eq(x.taken, 1); eq((await w.lihat(c, e)).place, 1); eq((await w.kuota(b.id)).class, 3); eq((await w.kabar(b))[0].title, 'Anda dapat tempat di Yoga'); eq((await w.kabar(c)).length, 0); eq((await w.batal(b, x.booking.id)).b.returned, true); eq((await w.lihat(c, e)).booking.status, 'booked');
});

test('yang kuotanya habis dilewati, diberi tahu sekali, dan tetap menunggu', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); w.plus(1000); await w.tunggu(c, e);
  for (const d of [7, 8, 11, 12]) { const r = await w.pesan(b, (await w.kelas({ date: `2027-01-${String(d).padStart(2, '0')}` })).b.ids[0]); eq(r.s, 200, r.b.message); } await w.batal(a, k); eq((await w.lihat(c, e)).booking.status, 'booked'); eq((await w.lihat(b, e)).place, 1); eq((await w.kabar(b))[0].title, 'Giliran Anda di Yoga terlewat');
  eq(await w.berkala(), 0); eq((await w.kabar(b)).length, 1); eq((await w.tunggu(b, (await w.kelas({ date: '2027-01-13', capacity: 1 })).b.ids[0])).b.error, 'not_full');
});

test('lewat batas pembatalan tidak dipesankan otomatis, semua yang menunggu diberi tahu', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); await w.tunggu(c, e); w.to('2027-01-06T05:00:00Z'); await w.masukLagi(a, b, c);
  eq((await w.batal(a, k)).b.returned, false); for (const m of [b, c]) { eq((await w.kabar(m))[0].title, 'Ada tempat kosong di Yoga'); eq((await w.lihat(m, e)).booking, null); } eq((await w.pesan(c, e)).s, 200); eq((await w.lihat(c, e)).place, null); eq((await w.pesan(b, e)).b.error, 'full'); eq(await w.berkala(), 0); w.to('2027-01-06T12:00:00Z'); await w.berkala(); eq((await w.exec('select 1 from waitlist')).rows.length, 0);
});

test('tempat bertambah, kelas dipindah, dan kelas dibatalkan', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0]; await w.pesan(a, e); await w.tunggu(b, e); w.plus(1000); await w.tunggu(c, e);
  eq((await w.call(w.s.adm, 'PATCH', '/events/' + e, { capacity: 2 })).s, 200); eq((await w.lihat(b, e)).booking.status, 'booked'); eq((await w.lihat(c, e)).place, 1); await w.call(w.s.adm, 'PATCH', '/events/' + e, { start: '19:00' }); eq((await w.kabar(c))[0].title, 'Yoga dipindah'); await w.call(w.s.adm, 'POST', `/events/${e}/cancel`, { reason: 'Coach sakit.' }); eq((await w.kabar(c))[0].title, 'Yoga dibatalkan'); eq((await w.exec('select 1 from waitlist')).rows.length, 0);
});

test('tempat yang kosong karena freeze diisi pekerjaan berkala, dan member bisa keluar dari daftar', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0]; await w.pesan(a, e); await w.tunggu(b, e); w.plus(1000); await w.tunggu(c, e); eq((await w.keluar(b, e)).s, 200); eq((await w.lihat(c, e)).place, 1);
  await w.call(w.s.adm, 'POST', `/members/${a.id}/freezes`, { start: '2027-01-05', days: 7, reason: 'Sakit' }); const f = (await w.call(w.s.adm, 'GET', '/freezes')).b[0]; if (f) await w.call(w.s.own, 'POST', `/freezes/${f.id}/decide`, { approve: true }); eq((await w.lihat(c, e)).taken, 0); eq(await w.berkala(), 1); eq((await w.lihat(c, e)).booking.status, 'booked');
});

test('tukar hari mengisi tempat yang ditinggalkan, jadwal bentrok tidak bisa menunggu, dan paling banyak lima', async t => {
  const w = await dunia(t), [a, b] = [await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], lain = (await w.kelas({ date: '2027-01-07' })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); eq((await w.call(a.tok, 'POST', `/my/bookings/${k}/move`, { eventId: lain })).s, 200); eq((await w.lihat(b, e)).booking.status, 'booked');
  const nia = w.a.accounts['coach.nia'] ?? null, sama = (await w.kelas({ trainerId: nia ?? undefined, ...(nia ? {} : { name: 'Pilates', start: '18:30', trainerId: undefined }), capacity: 1 })); if (sama.s === 200) { const d = await w.member('bulanan'); await w.pesan(d, sama.b.ids[0]); eq((await w.tunggu(b, sama.b.ids[0])).b.error, 'clash'); }
  const penuh = await w.member('tahunan'); for (let i = 0; i < 6; i++) { const x = (await w.kelas({ date: `2027-01-${String(11 + i).padStart(2, '0')}`, capacity: 1 })).b.ids[0]; eq((await w.pesan(penuh, x)).s, 200); const r = await w.tunggu(b, x); i < 5 ? eq(r.s, 200, r.b.message) : eq(r.b.error, 'too_many'); }
});

test('keluar setelah dipesankan diberi tahu, bukan dianggap berhasil', async t => {
  const w = await dunia(t), [a, b] = [await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); await w.batal(a, k); eq((await w.keluar(b, e)).b.error, 'booked'); eq((await w.lihat(b, e)).booking.status, 'booked'); eq((await w.keluar(a, e)).s, 200);
});

test('tempat dari freeze milik yang menunggu, bukan pemesan berikutnya', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0]; await w.pesan(a, e); await w.tunggu(b, e); await w.call(w.s.adm, 'POST', `/members/${a.id}/freezes`, { start: '2027-01-05', days: 7, reason: 'Sakit' }); eq((await w.lihat(c, e)).taken, 0);
  eq((await w.pesan(c, e)).b.error, 'full'); eq(await w.berkala(), 1); eq((await w.lihat(b, e)).booking.status, 'booked'); eq((await w.kuota(c.id)).class, 4);
  const x = (await w.kelas({ date: '2027-01-08', capacity: 1 })).b.ids[0], d = await w.member('bulanan'); await w.pesan(d, x); await w.tunggu(b, x); await w.call(w.s.adm, 'POST', `/members/${d.id}/freezes`, { start: '2027-01-07', days: 7, reason: 'Sakit' }); eq((await w.pesan(b, x)).s, 200); eq((await w.kuota(b.id)).class, 2);
});

test('mendekati batas pembatalan hanya diumumkan, dan diumumkan lagi bila kosong lagi', async t => {
  const w = await dunia(t), [a, b, c] = [await w.member('bulanan'), await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); w.to('2027-01-05T22:00:00Z'); await w.masukLagi(a, b, c); // 13 jam sebelum kelas, batasnya 12 jam
  eq((await w.batal(a, k)).b.returned, true); eq((await w.lihat(b, e)).booking, null); const n = async () => (await w.kabar(b)).filter(x => x.title === 'Ada tempat kosong di Yoga').length; eq(await n(), 1); await w.berkala(); eq(await n(), 1); const l = (await w.pesan(c, e)).b.id; eq((await w.batal(c, l)).s, 200); eq(await n(), 2);
});

test('peserta yang dikeluarkan admin digantikan yang menunggu', async t => {
  const w = await dunia(t), [a, b] = [await w.member('bulanan'), await w.member('bulanan')], e = (await w.kelas({ capacity: 1 })).b.ids[0], k = (await w.pesan(a, e)).b.id; await w.tunggu(b, e); eq((await w.call(w.s.adm, 'POST', `/bookings/${k}/cancel`, { giveBack: true })).s, 200); eq((await w.lihat(b, e)).booking.status, 'booked');
});

test('satu kelas atau satu gym yang gagal tidak menahan yang lain', async () => {
  const log = [], salah = [], db = { gyms: async () => [{ id: 'g1' }, { id: 'g2' }], gym: async (id, fn) => { const q = { query: async () => {}, rows: async () => [{ event_id: 'e1' }, { event_id: 'e2' }], one: async () => { log.push(id); throw new Error('putus'); } }; return fn(q); } };
  await eachGym(db, [async g => { if (g.id === 'g1') throw new Error('gagal'); log.push('lain ' + g.id); }, g => fillWaiting(db, g.id, new Date(), x => salah.push(x.message))], x => salah.push(x.message)); assert.deepEqual(log, ['g1', 'g1', 'lain g2', 'g2', 'g2']); eq(salah.length, 5);
});
