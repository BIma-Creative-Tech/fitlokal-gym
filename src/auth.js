import { randomBytes } from 'node:crypto';
import { Reject, checkPassword, hashPassword, phone, sha } from './util.js';
import { audit } from './billing.js';
const MAX_FAIL = 5, LOCK_MS = 15 * 6e4, H = 36e5, TTL = { member: 60 * 24 * H, trainer: 30 * 24 * H, admin: 12 * H, owner: 12 * H };
const DUMMY = await hashPassword('tidak-ada-akun');
export const COOKIE = 'gym_session';

const SALAH = 'Username atau password salah. Setelah 5 kali salah, tunggu 15 menit.';

export async function openSession(q, gymId, a, now, phone = null) {
  const token = `${gymId}.${randomBytes(32).toString('base64url')}`, exp = new Date(+now + TTL[a.role]);
  await q.query('insert into session (gym_id, token_hash, account_id, expires_at, created_at, phone) values ($1,$2,$3,$4,$5,$6)', [gymId, sha(token), a.id, exp, now, phone]);
  return { token, expiresAt: exp, role: a.role, name: a.name, mustChange: a.must_change, maxAge: TTL[a.role] / 1000 };
}

/** Memeriksa password dan menghitung yang salah per akun dan asal. Akun dikunci pemanggil. Hasil: 'ok', 'bad', atau 'locked'. */
async function tryPassword(q, gymId, a, password, now, o) {
  const f = await q.one('select * from login_fail where account_id = $1 and origin = $2', [a.id, o]); if (f?.locked_until > now) return 'locked';
  if (await checkPassword(password, a.password_hash)) { await q.query('delete from login_fail where account_id = $1 and origin = $2', [a.id, o]); return 'ok'; }
  const n = (f?.failed ?? 0) + 1, lock = n >= MAX_FAIL;
  await q.query('insert into login_fail (gym_id, account_id, origin, failed, locked_until) values ($1,$2,$3,$4,$5) on conflict (gym_id, account_id, origin) do update set failed = excluded.failed, locked_until = excluded.locked_until', [gymId, a.id, o, lock ? 0 : n, lock ? new Date(+now + LOCK_MS) : null]); return 'bad';
}
/** Untuk bagian yang diminta password lagi walaupun sudah login. Hasilnya dikembalikan, supaya hitungan gagal tidak ikut dibatalkan bersama transaksinya. */
export async function confirmPassword(q, ctx, password, wrong = 'Password salah.') {
  // Dihitung per akun, bukan per IP, supaya pindah jaringan tidak memberi percobaan baru. Login tidak ikut terkunci.
  const a = await q.one('select * from account where id = $1 for update', [ctx.actorId]), r = await tryPassword(q, ctx.gym.id, a, password, ctx.now, 'sudah-login');
  return r === 'ok' ? null : () => { throw r === 'locked' ? new Reject(429, 'locked', 'Sudah 5 kali salah. Coba lagi 15 menit lagi.') : new Reject(422, 'bad_password', wrong); };
}

export async function login(db, gym, username, password, now, origin) {
  const o = sha(String(origin));
  // Hasil dikembalikan dulu supaya hitungan gagal tetap tersimpan, baru ditolak di luar transaksi.
  const r = gym && await db.gym(gym.id, async q => {
    // Nomor WhatsApp juga diterima. Username yang sama persis selalu didahulukan.
    const u = username.trim().toLowerCase(), a = await q.one('select * from account where username = $1 or id = (select account_id from member where phone = $2) order by username = $1 desc limit 1 for update', [u, /^\+?[0-9][0-9 -]{7,}$/.test(u) ? phone(u) : null]); if (!a || !a.active) return null;
    const p = await tryPassword(q, gym.id, a, password, now, o); if (p === 'locked') return null; if (p === 'bad') return { bad: true };
    if (a.must_change && a.temp_expires_at && a.temp_expires_at < now) return { expired: true };
    await q.query('delete from session where account_id = $1 and expires_at < $2', [a.id, now]);
    return openSession(q, gym.id, a, now);
  });
  if (!r) await checkPassword(password, DUMMY); // akun tidak ada dan akun terkunci dijawab sama
  if (!r || r.bad) throw new Reject(401, 'bad_login', SALAH);
  if (r.expired) throw new Reject(401, 'temp_expired', 'Password sementara sudah kedaluwarsa. Minta yang baru ke admin.');
  return r;
}
export function readToken(req) {
  const h = req.headers.authorization; if (h?.startsWith('Bearer ')) return h.slice(7);
  const c = req.headers.cookie?.split(/; */).find(x => x.startsWith(COOKIE + '='))?.slice(COOKIE.length + 1); if (!c) return null;
  if (!['GET', 'HEAD'].includes(req.method) && req.headers['x-requested-with'] !== 'gym') throw new Reject(403, 'csrf', 'Permintaan ditolak.');
  return c;
}
export async function loadSession(q, token, now) {
  const a = await q.one('select a.id, a.role, a.name, a.must_change from session s join account a on a.gym_id = s.gym_id and a.id = s.account_id where s.token_hash = $1 and s.expires_at > $2 and a.active', [sha(token), now]);
  if (!a) throw new Reject(401, 'no_session', 'Silakan login lagi.');
  a.branches = a.role === 'owner' ? null : (await q.rows('select branch_id from account_branch where account_id = $1', [a.id])).map(x => x.branch_id);
  return a;
}
export async function changePassword(q, ctx, token, { current, next }) {
  if (current === next) throw new Reject(422, 'same_password', 'Password baru harus berbeda.'); const no = await confirmPassword(q, ctx, current, 'Password sekarang salah.'); if (no) return no;
  await q.query('update account set password_hash = $2, must_change = false, temp_expires_at = null where id = $1', [ctx.actorId, await hashPassword(next)]);
  await q.query('delete from session where account_id = $1 and token_hash <> $2', [ctx.actorId, sha(token)]); await audit(q, ctx, 'account.password', 'account', ctx.actorId); return null;
}
