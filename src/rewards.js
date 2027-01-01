import { Reject, randomCode } from './util.js';
import { audit, lockMember } from './billing.js';
const DAY = 864e5, back = (d, n) => new Date(Date.parse(d) - n * DAY).toISOString().slice(0, 10);
/** Minggu dihitung dari Senin. */
export const monday = d => back(d, (new Date(d).getUTCDay() + 6) % 7);

/** Satu sebab hanya memberi poin sekali, walaupun dipanggil berulang. */
async function give(q, ctx, memberId, points, reason, key) {
  if (!points) return 0;
  return (await q.one('insert into point_entry (gym_id, member_id, delta, reason, cause_key, expires_on, at) values ($1,$2,$3,$4,$5,$6::date + $7::int,$8) on conflict (gym_id, member_id, cause_key) do nothing returning delta', [ctx.gym.id, memberId, points, reason, key, ctx.today, ctx.gym.rules.pointDays, ctx.now]))?.delta ?? 0;
}

/** Streak: jumlah minggu berturut-turut dengan cukup hari kunjungan. Minggu ini baru memutus streak setelah lewat. */
export function countStreak(weeks, today, need) {
  const by = new Map(weeks.map(x => [x.week, x.days])), ok = w => (by.get(w) ?? 0) >= need, now = monday(today); let n = ok(now) ? 1 : 0;
  for (let w = back(now, 7); ok(w); w = back(w, 7)) n++;
  return { weeks: n, thisWeek: by.get(now) ?? 0, recent: Array.from({ length: 8 }, (_, i) => { const w = back(now, 7 * (7 - i)); return { week: w, days: by.get(w) ?? 0 }; }) };
}
const streakOf = async (q, ctx, id) => countStreak(await q.rows('select in_on - (extract(isodow from in_on)::int - 1) as week, count(distinct in_on)::int as days from visit where member_id = $1 group by 1', [id]), ctx.today, ctx.gym.rules.streakDays);

/** Dipanggil pada check-in pertama setiap hari, dengan baris member sudah terkunci. */
export async function afterVisit(q, ctx, memberId) {
  const r = ctx.gym.rules; let n = await give(q, ctx, memberId, r.pointVisit, 'visit', 'visit:' + ctx.today);
  const s = await streakOf(q, ctx, memberId), w = monday(ctx.today);
  // Bila pemilik mengubah aturan di tengah jalan, jarak antar bonus tetap dijaga.
  if (s.thisWeek >= r.streakDays && s.weeks % r.streakWeeks === 0 && !await q.one("select 1 from point_entry where member_id = $1 and reason = 'streak' and cause_key > $2", [memberId, 'streak:' + back(w, 7 * r.streakWeeks)])) n += await give(q, ctx, memberId, r.pointStreak, 'streak', 'streak:' + w);
  return n;
}

const clean = c => String(c).toUpperCase().replace(/[^A-Z0-9]/g, '');
export async function findReferrer(q, code) {
  const m = await q.one("select id, name from member where referral_code = $1 and status = 'joined'", [clean(code)]); if (!m) throw new Reject(422, 'bad_referral', 'Kode ajakan tidak ditemukan. Periksa lagi, atau kosongkan.'); return m;
}
export async function addReferral(q, ctx, friendId, referrer) {
  await q.query('insert into referral (gym_id, referrer_id, friend_id, created_at) values ($1,$2,$3,$4)', [ctx.gym.id, referrer.id, friendId, ctx.now]);
  await audit(q, ctx, 'referral.create', 'member', friendId, { referrerId: referrer.id });
}
/** Untuk teman yang lupa menyebut kode saat mendaftar. Hanya bisa sebelum pembayaran pertama. */
export async function setReferral(q, ctx, friendId, code) {
  const m = await lockMember(q, friendId);
  if (m.status === 'joined') throw new Reject(409, 'already_member', 'Member ini sudah pernah membayar, jadi kode ajakan tidak berlaku lagi.');
  if (await q.one('select 1 from referral where friend_id = $1', [friendId])) throw new Reject(409, 'referral_set', 'Kode ajakan member ini sudah diisi.');
  const r = await findReferrer(q, code); await addReferral(q, ctx, friendId, r); return { referrer: r.name };
}

/** Reward keluar saat teman melunasi tagihan membership pertamanya. Paket gratis tidak dihitung. */
export async function rewardReferral(q, ctx, inv) {
  if (!inv.amount || !['membership', 'upgrade'].includes(inv.kind)) return;
  const pts = ctx.gym.rules.pointReferral, r = await q.one("update referral set status = 'rewarded', invoice_id = $2, points = $3, decided_at = $4 where friend_id = $1 and status <> 'rewarded' returning referrer_id", [inv.member_id, inv.id, pts, ctx.now]);
  if (r) await give(q, ctx, r.referrer_id, pts, 'referral', 'referral:' + inv.id);
}
/** Pembayaran teman dikembalikan, jadi rewardnya ditarik. Teman yang membayar lagi dengan benar tetap menghasilkan reward. */
export async function cancelReferral(q, ctx, invoiceId) {
  const r = await q.one("update referral set status = 'cancelled', invoice_id = null, points = 0, decided_at = $2 where invoice_id = $1 and status = 'rewarded' returning referrer_id", [invoiceId, ctx.now]);
  if (r) await q.query("insert into point_entry (gym_id, member_id, delta, reason, cause_key, expires_on, at) select gym_id, member_id, -delta, 'referral_cancel', 'referral_cancel:' || $2, expires_on, $3 from point_entry where member_id = $1 and cause_key = 'referral:' || $2", [r.referrer_id, invoiceId, ctx.now]);
}

async function codeOf(q, m) {
  if (m.referral_code || m.status !== 'joined') return m.referral_code ?? null;
  const base = m.name.normalize('NFKD').split(/\s+/)[0].toUpperCase().replace(/[^A-Z]/g, '').slice(0, 8) || 'GYM'; let c;
  do c = base + randomCode(4).toUpperCase(); while (await q.one('select 1 from member where referral_code = $1', [c]));
  return (await q.one('update member set referral_code = coalesce(referral_code, $2) where id = $1 returning referral_code', [m.id, c])).referral_code;
}
export const balance = async (q, ctx, id) => (await q.one('select coalesce(sum(delta), 0)::int as n from point_entry where member_id = $1 and expires_on >= $2::date', [id, ctx.today])).n;

export async function rewards(q, ctx, m) {
  const r = ctx.gym.rules;
  return {
    points: await balance(q, ctx, m.id),
    expiring: await q.one('select expires_on as on, sum(delta)::int as points from point_entry where member_id = $1 and expires_on between $2::date and $2::date + 30 group by expires_on having sum(delta) > 0 order by expires_on limit 1', [m.id, ctx.today]) ?? null,
    streak: await streakOf(q, ctx, m.id),
    history: await q.rows('select id, delta, reason, at, expires_on from point_entry where member_id = $1 order by id desc limit 30', [m.id]),
    // Hanya nama depan, supaya data teman tidak terbuka.
    referral: { code: await codeOf(q, m), friends: await q.rows("select r.id, split_part(f.name, ' ', 1) as name, r.status, r.points, r.created_at from referral r join member f on f.id = r.friend_id where r.referrer_id = $1 order by r.created_at desc limit 50", [m.id]) },
    rules: { visit: r.pointVisit, streakDays: r.streakDays, streakWeeks: r.streakWeeks, streak: r.pointStreak, referral: r.pointReferral, days: r.pointDays },
  };
}
export const forStaff = async (q, ctx, m) => ({ points: await balance(q, ctx, m.id), referredBy: await q.one('select p.name, r.status from referral r join member p on p.id = r.referrer_id where r.friend_id = $1', [m.id]) ?? null });
