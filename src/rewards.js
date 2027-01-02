import { Reject, randomCode } from './util.js';
import { audit, lockMember } from './billing.js';
import { tell } from './notices.js';
const DAY = 864e5, back = (d, n) => new Date(Date.parse(d) - n * DAY).toISOString().slice(0, 10);
/** Minggu dihitung dari Senin. */
export const monday = d => back(d, (new Date(d).getUTCDay() + 6) % 7);

/** Satu sebab hanya memberi poin sekali, walaupun dipanggil berulang. */
async function give(q, ctx, memberId, points, reason, key) {
  if (!points) return 0;
  return (await q.one('insert into point_entry (gym_id, member_id, delta, reason, cause_key, expires_on, at) values ($1,$2,$3,$4,$5,$6::date + $7::int,$8) on conflict (gym_id, member_id, cause_key) do nothing returning delta', [ctx.gym.id, memberId, points, reason, key, ctx.today, ctx.gym.rules.pointDays, ctx.now]))?.delta ?? 0;
}

/** `marks` berisi minggu yang memenuhi syarat, `since` jumlah minggu sejak bonus terakhir atau awal streak. */
export function countStreak(marks, today) {
  const by = new Map(marks.map(x => [x.week, x.bonus])), now = monday(today), safe = by.has(now); let weeks = 0, since = 0, counting = true;
  for (let w = safe ? now : back(now, 7); by.has(w); w = back(w, 7)) { weeks++; if (by.get(w)) counting = false; if (counting) since++; }
  return { weeks, since, safe };
}
const marksOf = (q, id) => q.rows('select week, bonus from streak_week where member_id = $1', [id]);
const daysSince = (q, id, from) => q.rows('select in_on - (extract(isodow from in_on)::int - 1) as week, count(distinct in_on)::int as days from visit where member_id = $1 and in_on >= $2::date group by 1', [id, from]);
async function streakOf(q, ctx, id) {
  const now = monday(ctx.today), marks = await marksOf(q, id), { weeks, since, safe } = countStreak(marks, ctx.today), ok = new Set(marks.map(x => x.week)), from = back(now, 49), by = new Map((await daysSince(q, id, from)).map(x => [x.week, x.days]));
  return { weeks, safe, thisWeek: by.get(now) ?? 0, bonusIn: Math.max(1, ctx.gym.rules.streakWeeks - since), recent: Array.from({ length: 8 }, (_, i) => { const w = back(now, 7 * (7 - i)); return { week: w, days: by.get(w) ?? 0, ok: ok.has(w) }; }) };
}

/** Dipanggil pada check-in pertama setiap hari, dengan baris member sudah terkunci. */
export async function afterVisit(q, ctx, memberId) {
  const r = ctx.gym.rules, n = await give(q, ctx, memberId, r.pointVisit, 'visit', 'visit:' + ctx.today), w = monday(ctx.today), marks = await marksOf(q, memberId);
  if (marks.some(x => x.week === w) || ((await daysSince(q, memberId, w))[0]?.days ?? 0) < r.streakDays) return n;
  const bonus = countStreak([...marks, { week: w, bonus: false }], ctx.today).since >= r.streakWeeks;
  await q.query('insert into streak_week (gym_id, member_id, week, bonus) values ($1,$2,$3,$4)', [ctx.gym.id, memberId, w, bonus]);
  const extra = bonus ? await give(q, ctx, memberId, r.pointStreak, 'streak', 'streak:' + w) : 0;
  if (extra) await tell(q, ctx, memberId, 'reward', `Bonus streak ${extra} poin`, `Anda datang ${r.streakWeeks} minggu berturut-turut.`);
  return n + extra;
}

const clean = c => String(c).toUpperCase().replace(/[^A-Z0-9]/g, '');
export async function findReferrer(q, code) {
  const m = await q.one("select id, name from member where referral_code = $1 and status = 'joined'", [clean(code)]); if (!m) throw new Reject(422, 'bad_referral', 'Kode ajakan tidak ditemukan. Periksa lagi, atau kosongkan.'); return m;
}
/** Ajakan yang diisi staf (ada actorId) langsung dianggap sudah diperiksa. */
export async function addReferral(q, ctx, friendId, referrer) {
  if (await q.one('select 1 from referral where referrer_id = $1 and friend_id = $2', [friendId, referrer.id])) throw new Reject(409, 'referral_loop', 'Pemilik kode ini diajak oleh member tersebut, jadi tidak bisa saling mengajak.');
  await q.query("insert into referral (gym_id, referrer_id, friend_id, verified, created_at) values ($1,$2,$3,$4,$5) on conflict (gym_id, friend_id) do update set referrer_id = excluded.referrer_id, verified = excluded.verified, status = 'pending', created_at = excluded.created_at", [ctx.gym.id, referrer.id, friendId, !!ctx.actorId, ctx.now]);
  await audit(q, ctx, 'referral.set', 'member', friendId, { referrerId: referrer.id });
}
/** Uang yang sudah dikembalikan tidak dihitung, dan paket gratis bukan pembayaran. */
const hasPaid = async (q, id) => !!await q.one("select 1 from payment p join invoice i on i.id = p.invoice_id where i.member_id = $1 and i.status in ('open', 'paid') and not p.excess limit 1", [id]);
/** Mengisi atau mengoreksi kode ajakan. Hanya bisa sebelum pembayaran pertama. */
export async function setReferral(q, ctx, friendId, code) {
  await lockMember(q, friendId); const r = await findReferrer(q, code);
  if (await hasPaid(q, friendId)) throw new Reject(409, 'already_paid', 'Member ini sudah membayar, jadi kode ajakan tidak bisa diisi atau diganti lagi.');
  if (r.id === friendId) throw new Reject(422, 'bad_referral', 'Member tidak bisa memakai kodenya sendiri.');
  await addReferral(q, ctx, friendId, r); return { referrer: r.name };
}

/** Reward keluar saat teman melunasi tagihan membership pertamanya. Paket gratis tidak dihitung. */
export async function rewardReferral(q, ctx, inv) {
  if (!inv.amount || !['membership', 'upgrade'].includes(inv.kind)) return;
  const pts = ctx.gym.rules.pointReferral, r = await q.one("update referral set status = 'rewarded', invoice_id = $2, points = $3, decided_at = $4 where friend_id = $1 and status <> 'rewarded' returning referrer_id", [inv.member_id, inv.id, pts, ctx.now]);
  if (r && await give(q, ctx, r.referrer_id, pts, 'referral', 'referral:' + inv.id)) await tell(q, ctx, r.referrer_id, 'reward', `Anda mendapat ${pts} poin`, 'Teman yang Anda ajak sudah bergabung.');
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
    // Hanya nama depan. Pendaftaran mandiri yang belum membayar tidak ditampilkan, supaya daftar ini
    // tidak bisa dipakai untuk mengecek apakah sebuah nomor sudah terdaftar.
    referral: { code: await codeOf(q, m), friends: await q.rows("select r.id, split_part(f.name, ' ', 1) as name, r.status, r.points, r.created_at from referral r join member f on f.id = r.friend_id where r.referrer_id = $1 and (r.verified or r.status <> 'pending') order by r.created_at desc limit 50", [m.id]) },
    rules: { visit: r.pointVisit, streakDays: r.streakDays, streakWeeks: r.streakWeeks, streak: r.pointStreak, referral: r.pointReferral, days: r.pointDays },
  };
}
export const forStaff = async (q, ctx, m) => ({ points: await balance(q, ctx, m.id), referredBy: await q.one('select p.name, r.status from referral r join member p on p.id = r.referrer_id where r.friend_id = $1', [m.id]) ?? null, canRefer: !await hasPaid(q, m.id) });
