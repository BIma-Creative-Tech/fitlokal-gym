import { randomBytes } from 'node:crypto';
import { z } from 'zod';
import { Reject, storable } from './util.js';
import { audit } from './billing.js';
import { seal, unseal } from './photos.js';
import { mimeOf } from './vision.js';

/** Foto dan titik lokasi karyawan tidak disimpan lebih lama dari kebutuhan pemeriksaan. */
export const KEEP_DAYS = 90;
const LONG_MS = 16 * 36e5; // lewat dari ini dianggap lupa absen pulang
const WEAK = 100; // ketelitian GPS dalam meter yang masih bisa dipercaya
const POINT = 50; // titik cabang dipakai semua karyawan, jadi harus lebih teliti
const lat = z.number().min(-90).max(90), lon = z.number().min(-180).max(180), text = (n, min) => z.string().trim().min(min).max(n).refine(storable, 'Ada karakter yang tidak didukung.');
export const punchBody = z.strictObject({ branchId: z.uuid(), fix: z.strictObject({ lat, lon, accuracy: z.number().min(0).max(1e5), mocked: z.boolean().default(false) }).nullable(), image: z.base64().min(100).max(950_000, 'Foto terlalu besar.'), reason: text(200, 5).optional() });
export const pointBody = z.strictObject({ lat, lon, accuracy: z.number().min(0).max(1e5), mocked: z.boolean().default(false) });
export const listQuery = z.object({ from: z.iso.date(), to: z.iso.date(), branchId: z.uuid().optional(), accountId: z.uuid().optional() }).refine(r => r.to >= r.from && Date.parse(r.to) - Date.parse(r.from) <= 92 * 864e5, 'Rentang tanggal paling lama 92 hari.');

/** Jarak dua titik di permukaan bumi, dalam meter. */
export function distance(a, b) {
  const r = Math.PI / 180, x = Math.sin((b.lat - a.lat) * r / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin((b.lon - a.lon) * r / 2) ** 2;
  return Math.round(2 * 6371e3 * Math.asin(Math.min(1, Math.sqrt(x))));
}

const COLS = `t.id, t.account_id, a.name, a.role, t.work_on, t.in_at, t.in_distance, t.in_accuracy, t.in_reason, t.in_flags, ib.name as in_branch, t.out_at, t.out_distance, t.out_accuracy, t.out_reason, t.out_flags, ob.name as out_branch, t.missed, t.status, t.note, t.decided_at,
  array(select p.phase from attendance_photo p where p.attendance_id = t.id order by p.phase) as photos`, FROM = 'from attendance t join account a on a.id = t.account_id join branch ib on ib.id = t.in_branch left join branch ob on ob.id = t.out_branch';
const openRow = (q, id, lock = '') => q.one(`select * from attendance where account_id = $1 and out_at is null and not missed ${lock}`, [id]);
const stale = (ctx, r) => ctx.now - r.in_at > LONG_MS;
const miss = (q, id) => q.query("update attendance set missed = true, status = 'review' where id = $1", [id]);

export async function mine(q, ctx) {
  const open = await openRow(q, ctx.me.id);
  return { open: open && !stale(ctx, open) ? { id: open.id, at: open.in_at, branchId: open.in_branch } : null, radius: ctx.gym.rules.radius, keepDays: KEEP_DAYS,
    branches: await q.rows('select b.id, b.name, b.lat is not null as located from branch b where b.active and b.id = any($1) order by b.name', [ctx.me.branches ?? []]),
    history: await q.rows(`select ${COLS} ${FROM} where t.account_id = $1 and t.work_on > $2::date - 62 order by t.in_at desc`, [ctx.me.id, ctx.today]) };
}

/** Yang meragukan tetap diterima dengan alasan, lalu diperiksa pemilik. Karyawan tidak pernah gagal absen karena GPS. */
async function punch(q, ctx, keys, b) {
  if (!keys.length) throw new Reject(503, 'photo_off', 'Penyimpanan foto belum diaktifkan di gym ini, jadi absensi belum bisa dipakai.'); ctx.mine(b.branchId);
  const br = await q.one('select * from branch where id = $1 and active', [b.branchId]); if (!br) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.');
  const img = Buffer.from(b.image, 'base64'); if (!mimeOf(img)) throw new Reject(400, 'bad_image', 'Foto harus JPEG atau PNG.');
  const radius = ctx.gym.rules.radius, f = b.fix, m = !f || br.lat === null ? null : distance(f, br), flags = f ? [...m !== null && m > radius ? ['outside'] : [], ...f.accuracy > Math.max(WEAK, radius) ? ['weak'] : [], ...m === null ? ['no_point'] : [], ...f.mocked ? ['mocked'] : []] : ['no_gps'];
  if (flags.some(x => ['outside', 'weak', 'no_gps'].includes(x)) && !b.reason) throw new Reject(422, 'need_reason', flags.includes('outside') ? `Anda ${m.toLocaleString('id-ID')} meter dari ${br.name}. Batasnya ${radius} meter.` : f ? 'Lokasi dari ponsel kurang tepat.' : 'Lokasi ponsel tidak ditemukan.', { distance: m, radius, flags });
  return { img, flags, distance: m, lat: f?.lat ?? null, lon: f?.lon ?? null, accuracy: f ? Math.round(f.accuracy) : null, reason: flags.length ? b.reason ?? null : null };
}
const about = (gymId, id, phase) => `absen|${gymId}|${id}|${phase}`, aboutKey = (gymId, id, phase) => `kunci-absen|${gymId}|${id}|${phase}`;
async function keep(q, ctx, keys, id, phase, img) {
  const key = randomBytes(32), g = ctx.gym.id; await q.query('insert into attendance_photo (gym_id, attendance_id, phase, taken_at, master_id, wrapped, data) values ($1,$2,$3,$4,$5,$6,$7)', [g, id, phase, ctx.now, keys[0].id, seal(keys[0].key, aboutKey(g, id, phase), key), seal(key, about(g, id, phase), img)]);
}
/** Baris akun dikunci, supaya dua ketukan tidak menghasilkan dua absen. */
const lockMe = (q, ctx) => q.query('select 1 from account where id = $1 for update', [ctx.me.id]);

export async function checkIn(q, ctx, keys, b) {
  await lockMe(q, ctx); const open = await openRow(q, ctx.me.id);
  if (open) { if (!stale(ctx, open)) throw new Reject(409, 'already_in', 'Anda sudah absen masuk.'); await miss(q, open.id); }
  const p = await punch(q, ctx, keys, b), r = await q.one(`insert into attendance (gym_id, account_id, work_on, in_branch, in_at, in_lat, in_lon, in_accuracy, in_distance, in_reason, in_flags, status) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) returning id, status`,
    [ctx.gym.id, ctx.me.id, ctx.today, b.branchId, ctx.now, p.lat, p.lon, p.accuracy, p.distance, p.reason, p.flags, p.flags.length ? 'review' : 'ok']);
  await keep(q, ctx, keys, r.id, 'in', p.img); return { id: r.id, review: r.status === 'review', missed: !!open };
}
export async function checkOut(q, ctx, keys, b) {
  await lockMe(q, ctx); const open = await openRow(q, ctx.me.id, 'for update'); // `tidy` bisa menutupnya di saat yang sama
  if (!open || stale(ctx, open)) throw new Reject(409, 'not_in', open ? 'Absen masuk terakhir sudah lebih dari 16 jam dan tercatat lupa absen pulang. Absen masuk lagi bila Anda sedang bekerja.' : 'Anda belum absen masuk.');
  const p = await punch(q, ctx, keys, b), review = open.status === 'review' || p.flags.length > 0;
  await q.query(`update attendance set out_branch = $2, out_at = $3, out_lat = $4, out_lon = $5, out_accuracy = $6, out_distance = $7, out_reason = $8, out_flags = $9, status = case when $10 then 'review' else status end where id = $1`,
    [open.id, b.branchId, ctx.now, p.lat, p.lon, p.accuracy, p.distance, p.reason, p.flags, review]);
  await keep(q, ctx, keys, open.id, 'out', p.img); return { id: open.id, review };
}

// ---- pemilik
export const list = (q, { from, to, branchId, accountId }) => q.rows(`select ${COLS} ${FROM} where t.work_on between $1 and $2 and ($3::uuid is null or t.in_branch = $3) and ($4::uuid is null or t.account_id = $4) order by t.in_at desc limit 500`, [from, to, branchId ?? null, accountId ?? null]);
/** Yang masih berjalan belum perlu diputuskan: absen pulangnya bisa menambah hal yang harus diperiksa. */
export const pending = q => q.rows(`select ${COLS} ${FROM} where t.status = 'review' and (t.out_at is not null or t.missed) order by t.in_at limit 200`);
export async function decide(q, ctx, id, { approve, note }) {
  const r = await q.one('select * from attendance where id = $1 for update', [id]); if (!r) throw new Reject(404, 'not_found', 'Absensi tidak ditemukan.');
  if (r.status === 'ok') throw new Reject(409, 'not_pending', 'Absensi ini tidak perlu diperiksa.'); if (!r.out_at && !r.missed) throw new Reject(409, 'still_open', 'Karyawan belum absen pulang.'); if (r.payslip_id) throw new Reject(409, 'paid', 'Absensi ini sudah masuk slip gaji. Koreksinya dicatat sebagai bonus atau potongan di gaji berikutnya.');
  await q.query('update attendance set status = $2, decided_by = $3, decided_at = $4, note = $5 where id = $1', [id, approve ? 'approved' : 'rejected', ctx.actorId, ctx.now, note ?? null]);
  await audit(q, ctx, approve ? 'attendance.approve' : 'attendance.reject', 'attendance', id, { from: r.status, note: note ?? null }); return { ok: true };
}
/** Foto hanya untuk pemilik gym dan orangnya sendiri. */
export async function photo(q, ctx, keys, id, phase) {
  const r = await q.one('select p.*, t.account_id from attendance_photo p join attendance t on t.id = p.attendance_id where p.attendance_id = $1 and p.phase = $2', [id, phase]);
  if (!r || ctx.me.role !== 'owner' && r.account_id !== ctx.me.id) throw new Reject(404, 'not_found', 'Foto tidak ada atau sudah dihapus.');
  return { image: unseal(openKey(r, keys), about(r.gym_id, id, phase), r.data).toString('base64') };
}
function openKey(r, keys) { const m = keys.find(k => k.id === r.master_id); if (!m) throw new Error('Kunci utama foto ' + r.master_id + ' tidak ada di PHOTO_KEY'); return unseal(m.key, aboutKey(r.gym_id, r.attendance_id, r.phase), r.wrapped); }
/** Dipakai scripts/rotate-photo-key.js bersama kunci foto member. */
export async function rewrapAttendance(q, keys) {
  const n = { total: 0, changed: 0, failed: 0 };
  for (const r of await q.rows('select gym_id, attendance_id, phase, master_id, wrapped from attendance_photo order by attendance_id, phase for update')) {
    n.total++; if (r.master_id === keys[0].id) continue; let key; try { key = openKey(r, keys); } catch { n.failed++; continue; }
    await q.query('update attendance_photo set master_id = $3, wrapped = $4 where attendance_id = $1 and phase = $2', [r.attendance_id, r.phase, keys[0].id, seal(keys[0].key, aboutKey(r.gym_id, r.attendance_id, r.phase), key)]); n.changed++;
  }
  return n;
}
export async function setPoint(q, ctx, id, b) {
  if (b.mocked) throw new Reject(422, 'mocked', 'Ponsel memakai lokasi palsu. Matikan dulu, lalu coba lagi.'); if (b.accuracy > POINT) throw new Reject(422, 'weak', `Ketelitian GPS ${Math.round(b.accuracy).toLocaleString('id-ID')} meter, paling jauh ${POINT} meter. Coba lagi di dekat jendela atau pintu masuk.`);
  const r = await q.one('update branch set lat = $2, lon = $3 where id = $1 returning id, name, lat, lon', [id, b.lat, b.lon]); if (!r) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.'); await audit(q, ctx, 'branch.point', 'branch', id, b); return r;
}
export const points = q => q.rows('select id, name, lat, lon from branch where active order by name');

/** Dijalankan berkala oleh server. */
export async function tidy(q, now) {
  await q.query("update attendance set missed = true, status = 'review' where out_at is null and not missed and in_at < $1", [new Date(+now - LONG_MS)]);
  const old = new Date(+now - KEEP_DAYS * 864e5); await q.query('delete from attendance_photo where taken_at < $1', [old]);
  await q.query('update attendance set in_lat = null, in_lon = null, out_lat = null, out_lon = null where in_at < $1 and in_lat is not null', [old]);
}
