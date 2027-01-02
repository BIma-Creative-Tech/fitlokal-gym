import { z } from 'zod';
import { Reject, storable } from './util.js';
import { audit } from './billing.js';
import { tell } from './notices.js';
import { freezeAhead } from './freeze.js';
import { dropPt, inBranch, lockBooking, returnQuota, when } from './calendar.js';

/** Lewat dari ini tanpa jawaban member, sesi masuk daftar yang diputuskan admin. Member tetap boleh menjawab selama admin belum memutuskan. */
export const ANSWER_HOURS = 24;
/** Coach melihat rata-ratanya per kelipatan ini. Bila berubah setiap satu penilaian, nilai tiap member bisa dihitung dari selisihnya. */
export const BLOCK = 5;
const RATING_DAYS = 90, text = n => z.string().trim().min(3).max(n).refine(storable, 'Ada karakter yang tidak didukung.');
export const answerBody = z.discriminatedUnion('ok', [z.strictObject({ ok: z.literal(true), rating: z.number().int().min(1).max(5).optional(), note: text(300).optional() }), z.strictObject({ ok: z.literal(false), note: text(300) })]);

const SESSION = 'k.id, e.id as event_id, e.name, b.name as branch, t.name as trainer, lower(e.during) as start, upper(e.during) as ends', JOIN = "from booking k join event e on e.id = k.event_id and e.kind = 'pt' join branch b on b.id = e.branch_id join account t on t.id = e.trainer_id";
export const toConfirm = (q, memberId) => q.rows(`select ${SESSION} ${JOIN} where k.member_id = $1 and k.status = 'attended' and k.review is null order by lower(e.during) limit 20`, [memberId]);

const session = async (q, id) => { const x = await lockBooking(q, id); if (x.e.kind !== 'pt') throw new Reject(404, 'not_found', 'Sesi tidak ditemukan.'); return x; };
export async function answer(q, ctx, id, b) {
  if (b.ok && b.note && !b.rating) throw new Reject(400, 'invalid', 'Pilih nilainya dulu sebelum menulis catatan.'); const { k } = await session(q, id); if (k.member_id !== ctx.member.id) throw new Reject(404, 'not_found', 'Sesi tidak ditemukan.');
  if (k.status !== 'attended') throw new Reject(409, 'not_attended', 'Kehadiran sesi ini belum atau tidak lagi dicatat.'); if (k.review) throw new Reject(409, 'answered', 'Sesi ini sudah dijawab.');
  await q.query('update booking set review = $2, reviewed_at = $3, reviewed_by = $4, review_note = $5, rating = $6, rating_note = $7 where id = $1', [id, b.ok ? 'confirmed' : 'disputed', ctx.now, ctx.actorId, b.ok ? null : b.note, b.ok ? b.rating ?? null : null, b.ok && b.rating ? b.note ?? null : null]);
  await audit(q, ctx, b.ok ? 'session.confirm' : 'session.dispute', 'booking', id, { rating: b.ok ? b.rating ?? null : null }); return { ok: true };
}
/** Sesi yang dibantah, atau tidak dijawab lewat batas waktunya. */
export const toReview = (q, ctx) => q.rows(`select ${SESSION}, k.review, k.review_note, k.asked_at, c.name as marked_by, m.id as member_id, m.name as member, m.code from (select * from booking where status = 'attended' and (review = 'disputed' or review is null and asked_at < $2)) k
  ${JOIN.replace('from booking k ', '')} join member m on m.id = k.member_id left join account c on c.id = k.closed_by where ($1::uuid[] is null or e.branch_id = any($1)) order by lower(e.during) limit 200`, [ctx.me.branches, new Date(+ctx.now - ANSWER_HOURS * 36e5)]);
/** Disetujui berarti sesinya terjadi dan komisinya dihitung. Ditolak berarti tidak terjadi, jadi kuotanya kembali. */
export async function decide(q, ctx, id, { approve, note }) {
  const { e, k } = await session(q, id); inBranch(ctx, e); if (k.status !== 'attended' || k.review && k.review !== 'disputed') throw new Reject(409, 'decided', 'Sesi ini sudah diputuskan atau dikonfirmasi.');
  if (!k.review && ctx.now - k.asked_at < ANSWER_HOURS * 36e5) throw new Reject(409, 'waiting', `Member punya waktu ${ANSWER_HOURS} jam untuk menjawab.`);
  await q.query('update booking set review = $2, reviewed_at = $3, reviewed_by = $4, decision_note = $5 where id = $1', [id, approve ? 'approved' : 'rejected', ctx.now, ctx.actorId, note ?? null]); let back = false;
  if (!approve) { const f = await freezeAhead(q, k.member_id, ctx.today); back = await returnQuota(q, ctx, k, f?.now ? f.ends : undefined); await dropPt(q, e, 'Sesi tidak terjadi'); }
  await audit(q, ctx, approve ? 'session.approve' : 'session.reject', 'booking', id, { from: k.review, note: note ?? null, returned: back });
  if (!approve || k.review) await tell(q, ctx, k.member_id, 'schedule', approve ? 'Sesi PT dinyatakan terjadi' : 'Sesi PT dibatalkan', `${e.name}, ${when(ctx, e.start)}.${back ? ' Kuota Anda sudah kembali.' : ''}${note ? ` Catatan: ${note}` : ''}`); return { ok: true, returned: back };
}

/** Coach hanya melihat rata-ratanya sendiri. Nama dan komentar member hanya untuk admin dan pemilik. */
export async function ratings(q, ctx) {
  const since = new Date(+ctx.now - RATING_DAYS * 864e5), p = [since, ctx.me.branches], W = 'where k.rating is not null and k.reviewed_at >= $1 and ($2::uuid[] is null or e.branch_id = any($2))';
  if (ctx.me.role === 'trainer') return { days: RATING_DAYS, block: BLOCK, latest: [], coaches: await q.rows(`select id, name, count(*)::int as n, round(avg(rating), 1)::float8 as avg from (select id, name, rating, count(*) over w as size, max(at) over w as last
    from (select t.id, t.name, k.rating, k.reviewed_at as at, (row_number() over (order by k.reviewed_at, k.id) - 1) / $3::int as block ${JOIN} where k.rating is not null and e.trainer_id = $2) r window w as (partition by block)) r where size = $3 and last >= $1 group by id, name`, [since, ctx.me.id, BLOCK]) };
  return { days: RATING_DAYS, coaches: await q.rows(`select t.id, t.name, count(*)::int as n, round(avg(k.rating), 1)::float8 as avg ${JOIN} ${W} group by t.id, t.name order by t.name`, p), latest: await q.rows(`select ${SESSION}, k.rating, k.rating_note, m.name as member ${JOIN} join member m on m.id = k.member_id ${W} order by k.reviewed_at desc limit 50`, p) };
}
