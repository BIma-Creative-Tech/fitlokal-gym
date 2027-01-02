import { z } from 'zod';
import { Reject, storable } from './util.js';
import { audit, lockMember } from './billing.js';
import { dateText, tell } from './notices.js';
import { releaseRange } from './calendar.js';

/** Nilai awal. Pemilik bisa mengubahnya di menu Aturan. */
export const FREEZE_RULES = { freezeMinDays: 7, freezeMaxDays: 30, freezeDaysPerYear: 60, freezeAheadDays: 60 };
export const freezeRules = { freezeMinDays: z.number().int().min(1).max(90), freezeMaxDays: z.number().int().min(1).max(180), freezeDaysPerYear: z.number().int().min(0).max(365), freezeAheadDays: z.number().int().min(0).max(365) };
const text = n => z.string().trim().min(3).max(n).refine(storable, 'Ada karakter yang tidak didukung.');
export const freezeBody = z.strictObject({ start: z.iso.date(), days: z.number().int().min(1).max(365), reason: text(120), note: text(300).optional() });

const COLS = "id, member_id, lower(during) as start, (upper(during) - 1) as ends, upper(during) - lower(during) as days, planned_end, reason, note, status, requested_by, requested_at, decided_by, decided_at, decision_note";
const one = (q, id) => q.one(`select ${COLS} from member_freeze where id = $1`, [id]);
const plus = (d, n) => new Date(Date.parse(d) + n * 864e5).toISOString().slice(0, 10);

/** Freeze yang sedang berjalan atau yang terdekat berikutnya. */
export const freezeAhead = (q, memberId, today) => q.one(`select ${MINE}, lower(during) <= $2::date as now from member_freeze where member_id = $1 and status = 'approved' and upper(during) > $2::date order by lower(during) limit 1`, [memberId, today]);
const MINE = COLS.replace(', requested_by', '').replace(', decided_by', ''); // member tidak perlu melihat akun staf
export const freezes = (q, memberId, own = false) => q.rows(`select ${own ? MINE : COLS} from member_freeze where member_id = $1 order by requested_at desc limit 20`, [memberId]);
export const pending = (q, branches) => q.rows(`select f.id, f.member_id, m.name, m.code, b.name as branch, lower(f.during) as start, upper(f.during) - lower(f.during) as days, f.reason, f.note, f.requested_at from member_freeze f join member m on m.id = f.member_id join branch b on b.id = m.branch_id where f.status = 'pending' ${branches ? 'and m.branch_id = any($1)' : ''} order by f.requested_at`, branches ? [branches] : []);

/** Semua syarat diperiksa lagi saat disetujui, karena masa aktif bisa berubah sejak pengajuan. */
async function check(q, ctx, memberId, { start, days }, skipId = null) {
  const r = ctx.gym.rules;
  if (days < r.freezeMinDays || days > r.freezeMaxDays) throw new Reject(422, 'freeze_days', `Lama freeze ${r.freezeMinDays} sampai ${r.freezeMaxDays} hari.`, { min: r.freezeMinDays, max: r.freezeMaxDays });
  if (start < ctx.today) throw new Reject(422, 'freeze_past', 'Freeze tidak bisa dimulai di tanggal yang sudah lewat.');
  if (start > plus(ctx.today, r.freezeAheadDays)) throw new Reject(422, 'freeze_ahead', `Freeze paling lambat dimulai ${r.freezeAheadDays} hari dari hari ini.`);
  const per = await q.one("select id from membership_period where member_id = $1 and status = 'active' and during @> $2::date", [memberId, start]);
  if (!per) throw new Reject(409, 'inactive', 'Tanggal mulai freeze harus di dalam masa aktif membership.');
  const end = plus(start, days);
  if (await q.one("select 1 from member_freeze where member_id = $1 and status = 'approved' and during && daterange($2::date, $3::date) and id is distinct from $4", [memberId, start, end, skipId])) throw new Reject(409, 'freeze_overlap', 'Sudah ada freeze di tanggal tersebut.');
  // Freeze hanya ditambahkan di belakang yang sudah disetujui. Bila disisipkan di depan, hari beku yang sudah tercatat di masa aktif lain ikut bergeser dan tidak cocok lagi.
  if (await q.one("select 1 from member_freeze where member_id = $1 and status = 'approved' and lower(during) > $2::date and id is distinct from $3", [memberId, start, skipId])) throw new Reject(409, 'freeze_order', 'Sudah ada freeze yang dijadwalkan sesudah tanggal ini. Batalkan freeze itu dulu.');
  // Jatah per tahun: setiap 365 hari yang memuat tanggal mulai freeze ini tidak boleh melebihi batas.
  const used = (await q.one("select coalesce(sum(upper(during) - lower(during)), 0)::int as n from member_freeze where member_id = $1 and status = 'approved' and lower(during) > $2::date - 365 and id is distinct from $3", [memberId, start, skipId])).n;
  if (used + days > r.freezeDaysPerYear) throw new Reject(422, 'freeze_quota', `Jatah freeze ${r.freezeDaysPerYear} hari per tahun. Sisa ${Math.max(0, r.freezeDaysPerYear - used)} hari.`, { left: Math.max(0, r.freezeDaysPerYear - used) });
  if (await q.one("select 1 from invoice where member_id = $1 and status = 'open' and kind = 'upgrade'", [memberId])) throw new Reject(409, 'open_upgrade', 'Ada tagihan upgrade yang belum dibayar. Bayar atau batalkan dulu.');
  return { periodId: per.id, end };
}

/**
 * Menggeser masa aktif. Masa aktif tempat freeze dimulai diperpanjang `n` hari, yang sesudahnya digeser `n` hari.
 * n negatif mengembalikan hari yang tidak jadi dibekukan. Urutan update menjaga masa aktif tidak pernah bertumpuk.
 */
async function shift(q, memberId, periodId, n) {
  const later = await q.rows(`select id from membership_period where member_id = $1 and status = 'active' and lower(during) > (select lower(during) from membership_period where id = $2) order by lower(during) ${n > 0 ? 'desc' : 'asc'}`, [memberId, periodId]);
  const grow = () => q.query('update membership_period set during = daterange(lower(during), upper(during) + $2::int), frozen_days = frozen_days + $2::int where id = $1', [periodId, n]);
  if (n < 0) await grow();
  for (const p of later) await q.query('update membership_period set during = daterange(lower(during) + $2::int, upper(during) + $2::int) where id = $1', [p.id, n]);
  if (n > 0) await grow();
}

async function approve(q, ctx, f) {
  const c = await check(q, ctx, f.member_id, f, f.id);
  await shift(q, f.member_id, c.periodId, f.days);
  await q.query("update member_freeze set status = 'approved', period_id = $2, decided_by = $3, decided_at = $4 where id = $1", [f.id, c.periodId, ctx.actorId, ctx.now]);
  const released = await releaseRange(q, ctx, f.member_id, f.start, f.ends, 'Membership sedang freeze', { since: f.ends });
  await audit(q, ctx, 'freeze.approve', 'freeze', f.id, { start: f.start, days: f.days, released });
  await tell(q, ctx, f.member_id, 'freeze', 'Freeze disetujui', `${dateText(f.start)} sampai ${dateText(f.ends)}. Masa aktif diperpanjang ${f.days} hari.`);
  return one(q, f.id);
}

/** Member mengajukan dan menunggu persetujuan. Staf yang mencatat langsung berlaku. */
export async function requestFreeze(q, ctx, memberId, b) {
  await lockMember(q, memberId); await check(q, ctx, memberId, b);
  if (await q.one("select 1 from member_freeze where member_id = $1 and status = 'pending'", [memberId])) throw new Reject(409, 'pending', 'Masih ada pengajuan freeze yang menunggu persetujuan.');
  const end = plus(b.start, b.days), r = await q.one("insert into member_freeze (gym_id, member_id, during, planned_end, reason, note, requested_by, requested_at) values ($1,$2,daterange($3::date,$4::date),($4::date - 1),$5,$6,$7,$8) returning id", [ctx.gym.id, memberId, b.start, end, b.reason, b.note ?? null, ctx.actorId, ctx.now]);
  await audit(q, ctx, 'freeze.request', 'freeze', r.id, { start: b.start, days: b.days });
  return ctx.member ? one(q, r.id) : approve(q, ctx, await one(q, r.id));
}

async function lockFreeze(q, id, memberId) {
  const x = await q.one('select member_id from member_freeze where id = $1', [id]); if (!x || (memberId && x.member_id !== memberId)) throw new Reject(404, 'not_found', 'Freeze tidak ditemukan.');
  await lockMember(q, x.member_id); return one(q, id);
}
export const memberOf = async (q, id) => (await q.one('select member_id from member_freeze where id = $1', [id]))?.member_id;

export async function decideFreeze(q, ctx, id, { approve: yes, note }) {
  const f = await lockFreeze(q, id); if (f.status !== 'pending') throw new Reject(409, 'decided', 'Pengajuan ini sudah diputuskan.');
  if (yes) { const r = await approve(q, ctx, f); if (note) await q.query('update member_freeze set decision_note = $2 where id = $1', [id, note]); return { ...r, decision_note: note ?? null }; }
  await audit(q, ctx, 'freeze.reject', 'freeze', id, { note });
  await tell(q, ctx, f.member_id, 'freeze', 'Freeze ditolak', note);
  await q.query("update member_freeze set status = 'rejected', decided_by = $2, decided_at = $3, decision_note = $4 where id = $1", [id, ctx.actorId, ctx.now, note]);
  return one(q, id);
}

/**
 * Pengajuan yang belum diputuskan dibatalkan. Freeze yang belum mulai dibatalkan seluruhnya.
 * Freeze yang sedang berjalan dihentikan: member aktif lagi hari ini dan sisa harinya dikembalikan.
 */
export async function endFreeze(q, ctx, id) {
  const f = await lockFreeze(q, id, ctx.member?.id);
  if (f.status === 'pending') { await q.query("update member_freeze set status = 'cancelled', decided_by = $2, decided_at = $3 where id = $1", [id, ctx.actorId, ctx.now]); await audit(q, ctx, 'freeze.cancel', 'freeze', id); return one(q, id); }
  if (f.status !== 'approved' || f.ends < ctx.today) throw new Reject(409, 'freeze_done', 'Freeze ini sudah selesai, ditolak, atau dibatalkan.');
  if (ctx.member) throw new Reject(403, 'forbidden', 'Freeze yang sudah disetujui hanya bisa dihentikan oleh staf.');
  if (await q.one("select 1 from member_freeze where member_id = $1 and status = 'approved' and lower(during) > $2::date", [f.member_id, f.start])) throw new Reject(409, 'freeze_order', 'Ada freeze lain yang dijadwalkan sesudahnya. Batalkan freeze itu dulu.');
  const started = f.start < ctx.today, back = started ? f.days - (Date.parse(ctx.today) - Date.parse(f.start)) / 864e5 : f.days;
  if (started) await q.query('update member_freeze set during = daterange(lower(during), $2::date) where id = $1', [id, ctx.today]);
  else await q.query("update member_freeze set status = 'cancelled' where id = $1", [id]);
  await shift(q, f.member_id, (await q.one('select period_id from member_freeze where id = $1', [id])).period_id, -back);
  await releaseRange(q, ctx, f.member_id, ctx.today, '9999-01-01', 'Masa aktif memendek karena freeze tidak jadi dipakai penuh', { uncovered: true });
  await audit(q, ctx, started ? 'freeze.end' : 'freeze.cancel', 'freeze', id, { back });
  await tell(q, ctx, f.member_id, 'freeze', started ? 'Freeze dihentikan' : 'Freeze dibatalkan', started ? `Membership aktif lagi mulai ${dateText(ctx.today)}.` : `Freeze ${dateText(f.start)} tidak jadi dipakai.`);
  return one(q, id);
}
