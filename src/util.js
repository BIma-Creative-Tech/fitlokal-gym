import { isIP } from 'node:net';
import { createHash, createHmac, randomBytes, randomInt, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
const kdf = promisify(scrypt), OPT = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };

export class Reject extends Error { constructor(status, code, message, extra) { super(message); Object.assign(this, { status, code, extra }); } }
export const hashPassword = async pw => { const salt = randomBytes(16); return `s1$${salt.toString('base64')}$${(await kdf(pw, salt, 32, OPT)).toString('base64')}`; };
export const checkPassword = async (pw, stored) => { const [, s, h] = stored.split('$'), a = Buffer.from(h, 'base64'); return timingSafeEqual(a, await kdf(pw, Buffer.from(s, 'base64'), 32, OPT)); };
/** NUL dan emoji yang terpotong ditolak PostgreSQL, jadi disaring saat validasi. */
export const storable = s => s.isWellFormed() && !s.includes('\0');
export const sha = x => createHash('sha256').update(x).digest('base64url');
const ABC = 'abcdefghjkmnpqrstuvwxyz23456789';
export const randomCode = n => Array.from({ length: n }, () => ABC[randomInt(ABC.length)]).join('');
export const tempPassword = () => randomCode(12);

export const phone = v => { let d = String(v).replace(/[^\d+]/g, ''); if (d.startsWith('0')) d = '+62' + d.slice(1); else if (d.startsWith('62')) d = '+' + d; else if (!d.startsWith('+')) d = '+62' + d; return d; };
export const maskPhone = p => p.slice(0, 5) + '••••' + p.slice(-3);
export const localDate = (now, tz) => new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
export const ageOn = (born, today) => +today.slice(0, 4) - +born.slice(0, 4) - (today.slice(5) < born.slice(5) ? 1 : 0);
export const daysBetween = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / 864e5);

// QR member berganti tiap 30 detik. Kode sebelumnya masih diterima supaya tidak gagal di pergantian.
const STEP = 30_000, sign = (secret, gym, id, n) => createHmac('sha256', secret).update(`${gym}.${id}.${n}`).digest('base64url').slice(0, 22);
export const qrToken = (secret, gym, id, now) => { const n = Math.floor(now / STEP); return { token: `${id}.${n}.${sign(secret, gym, id, n)}`, expiresIn: Math.ceil(((n + 1) * STEP - now) / 1000) }; };
export function readQr(secret, gym, token, now) {
  const [id, n, mac] = String(token).split('.'), cur = Math.floor(now / STEP); if (!mac || !/^[0-9a-f-]{36}$/.test(id) || ![cur, cur - 1].includes(+n)) return null;
  const a = Buffer.from(mac), b = Buffer.from(sign(secret, gym, id, +n)); return a.length === b.length && timingSafeEqual(a, b) ? id : null;
}

/** Selisih zona waktu gym dari UTC dalam menit, supaya aplikasi menampilkan jam gym walaupun zona ponselnya berbeda. */
export const offsetOf = (t, tz) => { const x = new Date(Math.floor(+t / 6e4) * 6e4); return Math.round((Date.parse(x.toLocaleString('sv-SE', { timeZone: tz }).replace(' ', 'T') + 'Z') - +x) / 6e4); };
/** Alamat proxy yang boleh mengisi X-Forwarded-For: IP atau CIDR, dipisah koma. Angka ditolak, karena Fastify mengabaikannya dan semua pengguna jadi terbaca sebagai satu IP. */
export const proxies = v => {
  const list = (v ?? '').split(',').map(x => x.trim()).filter(Boolean);
  for (const x of list) { const [ip, n, lebih] = x.split('/'), jenis = isIP(ip); if (!jenis || lebih !== undefined || n !== undefined && (!/^[0-9]{1,3}$/.test(n) || +n < 1 || +n > (jenis === 4 ? 32 : 128))) throw new Error(`TRUST_PROXY berisi "${x}". Isi dengan IP atau CIDR reverse proxy, misalnya 10.0.0.0/24`); }
  return list.length ? list : false;
};
