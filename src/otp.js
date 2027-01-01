import { createHmac, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { openSession } from './auth.js';
import { audit, lockMember } from './billing.js';
import { setLogin } from './members.js';
import { phoneProven, recoveryPhone, savePin, unlockSession } from './photos.js';
import { Reject, maskPhone, phone as clean } from './util.js';

const MINUTES = 10, TRIES = 5, PER_DAY = 5, GAP = 60_000;
const mac = (secret, id, code) => createHmac('sha256', secret).update(`otp|${id}|${code}`).digest('base64url');
const SALAH = () => new Reject(422, 'bad_code', 'Kode salah atau sudah tidak berlaku. Cek lagi, atau minta kode baru.');

/** Membuat kode, atau menyebut batas yang tercapai. Baris member sudah dikunci, jadi dua permintaan bersamaan tidak melewati batas. */
async function create(q, ctx, secret, memberId, purpose, phone) {
  const day = new Date(+ctx.now - 864e5), r = await q.one('select count(*)::int as n, max(created_at) as last from otp where member_id = $1 and created_at > $2', [memberId, day]);
  if (r.last && ctx.now - r.last < GAP) return { limit: 'wait' }; if (r.n >= PER_DAY) return { limit: 'day' };
  await q.query("select pg_advisory_xact_lock(hashtext('otp'), hashtext($1))", [ctx.gym.id]);
  if ((await q.one('select count(*)::int as n from otp where created_at > $1', [day])).n >= ctx.gym.rules.otpPerDay) return { limit: 'gym' };
  const id = randomUUID(), code = String(randomInt(1e6)).padStart(6, '0');
  await q.query('insert into otp (gym_id, id, member_id, purpose, phone, code_mac, created_at, expires_at) values ($1,$2,$3,$4,$5,$6,$7,$8)', [ctx.gym.id, id, memberId, purpose, phone, mac(secret, id, code), ctx.now, new Date(+ctx.now + MINUTES * 6e4)]);
  return { id, code };
}
/** Percobaan dihitung sebelum kodenya dibandingkan. */
async function use(q, ctx, secret, id, purpose, memberId, code) {
  const r = await q.one('update otp set tries = tries + 1 where id = $1 and purpose = $2 and member_id = $3 and used_at is null and tries < $4 and expires_at > $5 returning *', [id, purpose, memberId, TRIES, ctx.now]); if (!r) return null;
  const a = Buffer.from(mac(secret, id, code)), b = Buffer.from(r.code_mac); if (a.length !== b.length || !timingSafeEqual(a, b)) return null;
  await q.query('update otp set used_at = $2 where id = $1', [id, ctx.now]); return r;
}

/** Jawabannya selalu sama, supaya keanggotaan seseorang tidak bisa ditebak dari nomornya. */
export async function requestLogin(q, ctx, secret, phone) {
  const m = await q.one("select id from member where phone = $1 and status = 'joined'", [clean(phone)]), none = { ticket: randomUUID() }; if (!m) return none;
  const l = await lockMember(q, m.id); if (l.phone !== clean(phone) || l.account_id && !(await q.one('select active from account where id = $1', [l.account_id])).active) return none;
  const c = await create(q, ctx, secret, l.id, 'login', l.phone); return c.limit ? none : { ticket: c.id, send: { phone: l.phone, code: c.code } };
}
/** Mengembalikan null bila kodenya salah. Pemanggil menolaknya setelah transaksi selesai, supaya percobaannya tetap terhitung. */
export async function confirmLogin(q, ctx, secret, { ticket, code, next }) {
  const o = await q.one("select member_id from otp where id = $1 and purpose = 'login'", [ticket]); if (!o) return null;
  const m = await lockMember(q, o.member_id), r = await use(q, ctx, secret, ticket, 'login', m.id, code);
  if (!r || r.phone !== m.phone || m.status !== 'joined') return null; // nomornya diganti setelah kode dikirim
  const a = await setLogin(q, ctx, m, next, null); if (!a.active) return null;
  await phoneProven(q, m.id, r.phone); await audit(q, ctx, 'member.login_by_code', 'member', m.id);
  return { ...await openSession(q, ctx.gym.id, a, ctx.now), username: a.username };
}

const LIMIT = { wait: 'Kode baru saja dikirim. Tunggu 1 menit sebelum meminta lagi.', day: 'Sudah 5 kode dalam 24 jam. Coba lagi besok.', gym: 'Batas kode gym hari ini sudah tercapai. Coba lagi besok.' };
/** PIN foto yang lupa. Kode selalu ke nomor yang tercatat saat PIN dibuat, bukan ke nomor sekarang yang bisa diganti staf. */
export async function requestPhoto(q, ctx, keys, secret) {
  const to = await recoveryPhone(q, ctx, keys), c = await create(q, ctx, secret, ctx.member.id, 'photo', to);
  if (c.limit) throw new Reject(429, 'code_limit', LIMIT[c.limit]); return { ticket: c.id, to: maskPhone(to), send: { phone: to, code: c.code } };
}
export async function confirmPhoto(q, ctx, keys, secret, { ticket, code, pin }) {
  const to = await recoveryPhone(q, ctx, keys), r = await use(q, ctx, secret, ticket, 'photo', ctx.member.id, code); if (r?.phone !== to) return () => { throw SALAH(); };
  await unlockSession(q, ctx); await savePin(q, ctx, pin, to); return { ok: true };
}
export const badCode = SALAH;
export const cleanOtp = (q, now) => q.query('delete from otp where created_at < $1', [new Date(+now - 2 * 864e5)]);
export const otpMinutes = MINUTES;
