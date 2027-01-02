import { Reject } from './util.js';
import { activeUntil, audit, lockMember } from './billing.js';
import { afterVisit } from './rewards.js';
import { dateText } from './notices.js';
const DOUBLE_SCAN_MS = 60_000;
// Scan pulang setelah tengah malam tetap dihitung pulang, selama masuknya belum lewat 4 jam.
const LATE_MS = 4 * 36e5, stale = (ctx, v) => v.in_on !== ctx.today && ctx.now - v.in_at > LATE_MS;

/** Satu scan dipakai untuk masuk dan pulang. Scan lagi dalam 1 menit setelah masuk atau pulang dianggap scan ganda. */
export async function scan(q, ctx, { memberId, branchId, manual }) {
  const m = await lockMember(q, memberId), who = { id: m.id, name: m.name, code: m.code }, st = await activeUntil(q, m.id, ctx.today), open = await q.one('select * from visit where member_id = $1 and out_at is null', [m.id]);
  if (open) {
    if (stale(ctx, open)) await closeOne(q, ctx, open);
    else {
      if (ctx.now - open.in_at < DOUBLE_SCAN_MS) return { result: 'already_in', member: who, visitId: open.id, until: st.until };
      if (open.branch_id !== branchId) throw new Reject(409, 'other_branch', 'Member masih tercatat di cabang lain. Check-out di cabang tersebut dulu.');
      const v = await q.one('update visit set out_at = $2, out_by = $3 where id = $1 returning *', [open.id, ctx.now, ctx.actorId]);
      await audit(q, ctx, 'visit.out', 'visit', v.id, { manual }); return { result: 'out', member: who, visitId: v.id, minutes: Math.round((v.out_at - v.in_at) / 6e4), until: st.until };
    }
  }
  const last = await q.one('select id, out_at from visit where member_id = $1 and not estimated order by out_at desc limit 1', [m.id]);
  if (last && ctx.now - last.out_at < DOUBLE_SCAN_MS) return { result: 'already_out', member: who, visitId: last.id, until: st.until };
  if (st.frozen) throw new Reject(409, 'membership_frozen', `Membership sedang freeze sampai ${dateText(st.freeze.ends)}.`, { member: who });
  if (!st.active) throw new Reject(409, 'membership_inactive', st.until ? 'Membership belum mulai berlaku.' : 'Membership tidak aktif.', { member: who });
  const first = !await q.one('select 1 from visit where member_id = $1 and in_on = $2::date', [m.id, ctx.today]);
  const v = await q.one('insert into visit (gym_id, member_id, branch_id, in_at, in_on, in_by, manual) values ($1,$2,$3,$4,$5,$6,$7) returning *', [ctx.gym.id, m.id, branchId, ctx.now, ctx.today, ctx.actorId, manual]);
  await audit(q, ctx, 'visit.in', 'visit', v.id, { manual, branchId }); return { result: 'in', member: who, visitId: v.id, until: st.until, firstToday: first, points: first ? await afterVisit(q, ctx, m.id) : 0 };
}
const closeOne = (q, ctx, v) => q.query('update visit set estimated = true, out_at = greatest(visit.in_at, (visit.in_on + b.closes_at) at time zone $2) from branch b where visit.id = $1 and b.id = visit.branch_id', [v.id, ctx.gym.timezone]);
/** Kunjungan dari hari sebelumnya yang lupa check-out ditutup di jam tutup cabang dan ditandai perkiraan. */
export async function closeStale(q, ctx) { const l = await q.rows('select id from visit where out_at is null and in_on < $1::date and in_at < $2 for update skip locked', [ctx.today, new Date(ctx.now - LATE_MS)]); for (const v of l) await closeOne(q, ctx, v); return l.length; }
