import { createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { openSession } from './auth.js';
import { audit, lockMember } from './billing.js';
import { setLogin } from './members.js';
import { phoneProven, recoveryPhone, savePin, unlockSession } from './photos.js';
import { Reject, maskPhone, phone as clean, sha } from './util.js';

// Jatah login dan foto terpisah, dan satu alamat jaringan tidak bisa menghabiskan jatah login seseorang.
const MINUTES = 10, TRIES = 5, PER_DAY = { login: 10, photo: 5 }, PER_ORIGIN = 4, ALL = 30, FAILED_ORIGIN = 10, GAP = 60_000;
const mac = (secret, id, code) => createHmac('sha256', secret).update(`otp|${id}|${code}`).digest('base64url');
const SALAH = () => new Reject(422, 'bad_code', 'Kode salah atau sudah tidak berlaku. Cek lagi, atau minta kode baru.');

/** Membuat kode, atau menyebut batas yang tercapai. `id` dibuat aplikasi, jadi jawaban yang hilang di jaringan tidak menghilangkan kodenya. Baris member sudah dikunci. */
async function create(q, ctx, secret, { id, memberId, purpose, phone, ip }) {
  const day = new Date(+ctx.now - 864e5), origin = sha('otp|' + ip), r = await q.one('select count(*)::int as total, count(*) filter (where origin = $4 and unsent)::int as failed, count(*) filter (where not unsent)::int as n, count(*) filter (where origin = $4 and not unsent)::int as mine, max(created_at) filter (where not unsent) as last from otp where member_id = $1 and created_at > $2 and purpose = $3', [memberId, day, purpose, origin]);
  if (r.last && ctx.now - r.last < GAP) return { limit: 'wait' }; if (r.total >= ALL || r.n >= PER_DAY[purpose] || purpose === 'login' && (r.mine >= PER_ORIGIN || r.failed >= FAILED_ORIGIN)) return { limit: 'day' };
  await q.query("select pg_advisory_xact_lock(hashtext('otp'), hashtext($1))", [ctx.gym.id]);
  const g = await q.one('select count(*)::int as n, count(*) filter (where origin = $2)::int as mine from otp where created_at > $1 and not unsent', [day, origin]); if (g.n >= ctx.gym.rules.otpPerDay || g.mine >= ctx.gym.rules.otpPerDay / 2) return { limit: 'gym' };
  const code = String(randomInt(1e6)).padStart(6, '0'), x = await q.one('insert into otp (gym_id, id, member_id, purpose, phone, origin, code_mac, created_at, expires_at) values ($1,$2,$3,$4,$5,$6,$7,$8,$9) on conflict do nothing returning id', [ctx.gym.id, id, memberId, purpose, phone, origin, mac(secret, id, code), ctx.now, new Date(+ctx.now + MINUTES * 6e4)]);
  return x ? { id, code } : { limit: 'wait' };
}
/** Kode yang pasti tidak terkirim langsung batal dan tidak memakai jatah, kecuali sudah dipakai menebak. */
export const dropCode = (q, id, now) => q.query('update otp set expires_at = $2, unsent = tries = 0 where id = $1 and used_at is null', [id, now]);
/** Percobaan dihitung sebelum kodenya dibandingkan. */
async function use(q, ctx, secret, id, purpose, memberId, code) {
  const r = await q.one('update otp set tries = tries + 1 where id = $1 and purpose = $2 and member_id = $3 and used_at is null and not unsent and tries < $4 and expires_at > $5 returning *', [id, purpose, memberId, TRIES, ctx.now]); if (!r) return null;
  const a = Buffer.from(mac(secret, id, code)), b = Buffer.from(r.code_mac); if (a.length !== b.length || !timingSafeEqual(a, b)) return null;
  await q.query('update otp set used_at = $2 where id = $1', [id, ctx.now]); return r;
}

/** Mengembalikan kiriman, batas yang tercapai, atau null. Pemanggil menjawab sama untuk semuanya, supaya keanggotaan seseorang tidak bisa ditebak dari nomornya. */
export async function requestLogin(q, ctx, secret, { phone, ticket, ip }) {
  const m = await q.one("select id from member where phone = $1 and status = 'joined'", [clean(phone)]); if (!m) return null;
  const l = await lockMember(q, m.id); if (l.phone !== clean(phone) || l.account_id && !(await q.one('select active from account where id = $1', [l.account_id])).active) return null;
  const c = await create(q, ctx, secret, { id: ticket, memberId: l.id, purpose: 'login', phone: l.phone, ip }); return c.limit ? c : { id: c.id, phone: l.phone, code: c.code };
}
/** Semua tiket yang dipegang aplikasi dicoba, karena kode dari kiriman sebelumnya masih berlaku. Mengembalikan null bila kodenya salah, dan pemanggil menolaknya setelah transaksi selesai supaya percobaannya tetap terhitung. */
export async function confirmLogin(q, ctx, secret, { tickets, code, next }) {
  const o = await q.one("select member_id from otp where id = any($1) and purpose = 'login' order by created_at desc limit 1", [tickets]); if (!o) return null;
  const m = await lockMember(q, o.member_id); let r = null; for (const t of tickets) r ??= await use(q, ctx, secret, t, 'login', m.id, code);
  if (!r || r.phone !== m.phone || m.status !== 'joined') return null; // nomornya diganti setelah kode dikirim
  const a = await setLogin(q, ctx, m, next, null); if (!a.active) return null;
  await phoneProven(q, m.id, r.phone); await audit(q, ctx, 'member.login_by_code', 'member', m.id);
  return { ...await openSession(q, ctx.gym.id, a, ctx.now, r.phone), username: a.username };
}

const LIMIT = { wait: 'Kode baru saja dikirim. Tunggu 1 menit sebelum meminta lagi.', day: 'Sudah terlalu banyak kode dalam 24 jam. Coba lagi besok.', gym: 'Batas kode gym hari ini sudah tercapai. Coba lagi besok.' };
/** PIN foto yang lupa. Kode selalu ke nomor yang tercatat saat PIN dibuat, bukan ke nomor sekarang yang bisa diganti staf. */
export async function requestPhoto(q, ctx, keys, secret, { ticket, ip }) {
  const to = await recoveryPhone(q, ctx, keys), c = await create(q, ctx, secret, { id: ticket, memberId: ctx.member.id, purpose: 'photo', phone: to, ip });
  if (c.limit) throw new Reject(429, 'code_limit', LIMIT[c.limit]); return { to: maskPhone(to), send: { id: c.id, phone: to, code: c.code } };
}
export async function confirmPhoto(q, ctx, keys, secret, { tickets, code, pin }) {
  const to = await recoveryPhone(q, ctx, keys); let r = null; for (const t of tickets) r ??= await use(q, ctx, secret, t, 'photo', ctx.member.id, code); if (r?.phone !== to) return () => { throw SALAH(); };
  await unlockSession(q, ctx); await savePin(q, ctx, pin, to); return { ok: true };
}
export const badCode = SALAH;
export const cleanOtp = (q, now) => q.query('delete from otp where created_at < $1', [new Date(+now - 2 * 864e5)]);
export const otpMinutes = MINUTES;
