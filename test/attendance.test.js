import test from 'node:test'; import assert from 'node:assert/strict'; import { randomBytes } from 'node:crypto'; import { setup } from './helpers.js'; import { readKeys } from '../src/photos.js'; import { distance, rewrapAttendance, tidy } from '../src/attendance.js';
const eq = assert.equal, jpg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200, 7)]).toString('base64'), baru = () => randomBytes(32).toString('base64');
const DI = { lat: -6.2, lon: 106.8, accuracy: 12 }, JAUH = { lat: -6.21, lon: 106.8, accuracy: 12 }; // sekitar 1,1 km ke selatan
async function dunia(t, { titik = true, kunci = baru() } = {}) {
  const w = await setup({ photoKeys: kunci ? readKeys(kunci) : [] }); t.after(w.close); const s = {}, masuk = async () => { for (const [k, u] of [['own', 'pemilik'], ['adm', 'dewi.admin'], ['budi', 'budi.admin'], ['arga', 'coach.arga']]) s[k] = await w.login(u); }; await masuk(); const a = w.a.branches[0];
  if (titik) eq((await w.call(s.own, 'PUT', `/branches/${a}/point`, { lat: -6.2, lon: 106.8, accuracy: 8 })).s, 200);
  const absen = (phase, { reason, branchId = a, image = jpg, fix, ...x } = {}, tok = s.arga) => w.call(tok, 'POST', '/my/attendance/' + phase, { branchId, image, reason, fix: fix === null ? null : { ...DI, ...x } }), saya = async (tok = s.arga) => (await w.call(tok, 'GET', '/my/attendance')).b, tunggu = async () => (await w.call(s.own, 'GET', '/attendance/pending')).b;
  const putus = (id, b, tok = s.own) => w.call(tok, 'POST', `/attendance/${id}/decide`, b), foto = (id, phase, tok) => w.call(tok, 'GET', `/attendance/${id}/photo/${phase}`);
  return { ...w, s, masuk, cab: a, b2: w.a.branches[1], absen, saya, tunggu, putus, foto, kunci };
}

test('jarak dihitung dalam meter', () => { eq(distance({ lat: -6.2, lon: 106.8 }, { lat: -6.2, lon: 106.8, accuracy: 8 }), 0); const d = distance(DI, JAUH); assert.ok(d > 1100 && d < 1125, d); });

test('masuk dan pulang di dalam radius langsung tercatat, foto hanya untuk pemilik dan orangnya', async t => {
  const w = await dunia(t), r = (await w.absen('in')).b; eq(r.review, false); eq((await w.absen('in')).b.error, 'already_in'); const m = await w.saya(); eq(m.open.id, r.id); eq(m.branches.length, 1); w.plus(8 * 36e5); eq((await w.absen('out')).b.review, false); eq((await w.absen('out')).b.error, 'not_in');
  const h = (await w.saya()).history; eq(h.length, 1); eq(h[0].in_distance, 0); eq(h[0].status, 'ok'); assert.deepEqual(h[0].photos, ['in', 'out']); eq((await w.tunggu()).length, 0);
  eq((await w.foto(r.id, 'in', w.s.arga)).b.image, jpg); eq((await w.foto(r.id, 'out', w.s.own)).b.image, jpg); eq((await w.foto(r.id, 'in', w.s.adm)).s, 404); eq((await w.foto(r.id, 'lain', w.s.own)).s, 400);
  const raw = (await w.exec('select data from attendance_photo')).rows; eq(raw.length, 2); for (const x of raw) assert.ok(!Buffer.from(x.data).includes(Buffer.alloc(20, 7))); eq((await w.putus(r.id, { approve: false, note: 'Iseng' })).b.error, 'not_pending');
});

test('di luar radius wajib memberi alasan, lalu diperiksa pemilik setelah pulang', async t => {
  const w = await dunia(t), no = await w.absen('in', JAUH); eq(no.s, 422); eq(no.b.error, 'need_reason'); assert.match(no.b.message, /meter dari Cabang A/); eq((await w.saya()).open, null);
  const r = (await w.absen('in', { ...JAUH, reason: 'Antar member ke klinik' })).b; eq(r.review, true); eq((await w.tunggu()).length, 0); eq((await w.putus(r.id, { approve: true })).b.error, 'still_open'); w.plus(36e5); await w.absen('out');
  const p = await w.tunggu(); eq(p.length, 1); assert.deepEqual(p[0].in_flags, ['outside']); eq(p[0].in_reason, 'Antar member ke klinik'); eq((await w.putus(r.id, { approve: false })).s, 400); eq((await w.putus(r.id, { approve: false, note: 'Tidak ada izin' })).s, 200);
  const h = (await w.saya()).history[0]; eq(h.status, 'rejected'); eq(h.note, 'Tidak ada izin'); eq((await w.putus(r.id, { approve: true })).s, 200); eq((await w.saya()).history[0].status, 'approved'); eq((await w.exec("select count(*)::int as n from audit_log where entity = 'attendance'")).rows[0].n, 2);
});

test('lokasi palsu, GPS lemah, dan cabang tanpa titik selalu diperiksa', async t => {
  const w = await dunia(t, { titik: false }); eq((await w.absen('in')).b.review, true); w.plus(36e5); eq((await w.absen('out')).b.review, true); await w.call(w.s.own, 'PUT', `/branches/${w.cab}/point`, { lat: -6.2, lon: 106.8, accuracy: 8 });
  eq((await w.absen('in', { mocked: true })).b.review, true); w.plus(36e5); eq((await w.absen('out')).b.review, true); eq((await w.absen('in', { accuracy: 900 })).b.error, 'need_reason'); eq((await w.absen('in', { accuracy: 900, reason: 'Di lantai bawah' })).s, 200); w.plus(36e5); await w.absen('out');
  assert.deepEqual((await w.tunggu()).map(x => x.in_flags), [['no_point'], ['mocked'], ['weak']]);
});

test('lupa absen pulang: besoknya tetap bisa masuk dan yang lama diperiksa', async t => {
  const w = await dunia(t), a = (await w.absen('in')).b.id; w.plus(17 * 36e5); await w.masuk(); eq((await w.saya()).open, null); eq((await w.absen('out')).b.error, 'not_in'); eq((await w.absen('in')).b.missed, true); const p = await w.tunggu(); eq(p.length, 1); eq(p[0].id, a); eq(p[0].missed, true); eq(p[0].out_at, null); eq((await w.putus(a, { approve: true })).s, 200);
  w.plus(17 * 36e5); await w.db.gym(w.a.gym, q => tidy(q, new Date(w.clock.t))); await w.masuk(); eq((await w.tunggu()).length, 1);
});

test('dua ketukan bersamaan hanya menjadi satu absen', async t => { const w = await dunia(t), r = await Promise.all([w.absen('in'), w.absen('in')]); assert.deepEqual(r.map(x => x.s).sort(), [200, 409]); eq((await w.saya()).history.length, 1); });

test('hak akses absensi', async t => {
  const w = await dunia(t); eq((await w.absen('in', { branchId: w.b2 })).b.error, 'other_branch'); eq((await w.absen('in', {}, w.s.own)).s, 403); eq((await w.absen('in', {}, w.s.adm)).s, 200);
  for (const u of ['/attendance?from=2027-01-01&to=2027-01-31', '/attendance/pending', '/branches/points']) { eq((await w.call(w.s.adm, 'GET', u)).s, 403); eq((await w.call(w.s.arga, 'GET', u)).s, 403); eq((await w.call(w.s.own, 'GET', u)).s, 200); }
  eq((await w.call(w.s.adm, 'PUT', `/branches/${w.cab}/point`, { lat: 0, lon: 0, accuracy: 5 })).s, 403); eq((await w.saya()).history.length, 0); eq((await w.call(w.s.own, 'GET', '/attendance?from=2027-01-01&to=2027-01-31')).b.length, 1); eq((await w.absen('in', { image: Buffer.alloc(200, 1).toString('base64') })).b.error, 'bad_image');
});

test('tanpa PHOTO_KEY absensi ditolak dengan penjelasan', async t => { const w = await dunia(t, { kunci: null }); eq((await w.absen('in')).b.error, 'photo_off'); });

test('foto dan titik lokasi dihapus setelah 90 hari, catatan jamnya tetap', async t => {
  const w = await dunia(t), id = (await w.absen('in')).b.id; w.plus(36e5); await w.absen('out'); w.plus(91 * 864e5); await w.db.gym(w.a.gym, q => tidy(q, new Date(w.clock.t))); await w.masuk();
  eq((await w.foto(id, 'in', w.s.own)).s, 404); const r = (await w.exec('select * from attendance')).rows[0]; eq(r.in_lat, null); eq(r.out_lat, null); eq(r.in_distance, 0); assert.ok(r.out_at);
});

test('kunci foto absensi ikut dibungkus ulang saat kunci utama diganti', async t => {
  const w = await dunia(t); await w.absen('in'); const keys = readKeys(baru() + ',' + w.kunci), n = await w.db.gym(w.a.gym, q => rewrapAttendance(q, keys)); assert.deepEqual(n, { total: 1, changed: 1, failed: 0 }); assert.deepEqual(await w.db.gym(w.a.gym, q => rewrapAttendance(q, keys)), { total: 1, changed: 0, failed: 0 });
});

test('tanpa GPS tetap bisa absen dengan alasan, dan titik cabang harus teliti', async t => {
  const w = await dunia(t), no = await w.absen('in', { fix: null }); eq(no.b.error, 'need_reason'); assert.match(no.b.message, /tidak ditemukan/); eq((await w.absen('in', { fix: null, reason: 'Di lantai bawah' })).b.review, true); w.plus(36e5); await w.absen('out');
  const p = (await w.tunggu())[0]; assert.deepEqual(p.in_flags, ['no_gps']); eq(p.in_distance, null); eq(p.in_accuracy, null); const titik = x => w.call(w.s.own, 'PUT', `/branches/${w.cab}/point`, { lat: -6.3, lon: 106.8, accuracy: 8, ...x });
  eq((await titik({ accuracy: 51 })).b.error, 'weak'); eq((await titik({ mocked: true })).b.error, 'mocked'); eq((await w.call(w.s.own, 'GET', '/branches/points')).b[0].lat, -6.2); eq((await titik({ accuracy: 50 })).s, 200);
});
