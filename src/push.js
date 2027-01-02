import { createSign } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { z } from 'zod';
import { sha } from './util.js';

/**
 * Teks push per jenis pemberitahuan. Sengaja umum: tanpa nominal, nama paket, atau data kesehatan, karena tampil di layar kunci.
 * Isi lengkapnya tetap dibaca di kotak pemberitahuan aplikasi.
 */
export const PUSH_TEXT = {
  invoice: ['Tagihan baru', 'Buka aplikasi untuk melihat tagihan Anda.'],
  payment: ['Pembayaran diterima', 'Buka aplikasi untuk melihat rinciannya.'],
  refund: ['Pengembalian uang', 'Buka aplikasi untuk melihat rinciannya.'],
  reward: ['Poin baru', 'Buka aplikasi untuk melihat poin Anda.'],
  account: ['Akun Anda', 'Ada perubahan pada akun Anda.'],
  training: ['Kabar dari coach', 'Buka aplikasi untuk melihatnya.'],
  freeze: ['Freeze membership', 'Ada kabar tentang pengajuan freeze Anda.'],
  schedule: ['Jadwal', 'Ada kabar tentang jadwal kelas atau PT Anda.'],
};
const OTHER = ['Ada pemberitahuan baru', 'Buka aplikasi untuk melihatnya.'];
const WAIT = [1, 5, 30, 120]; // menit sebelum mencoba lagi
const DAY = 864e5;

export const tokenBody = z.strictObject({ token: z.string().trim().min(20).max(4096).regex(/^[\w:.-]+$/, 'Token tidak valid.') });

/** Token ponsel ini untuk sesi yang sedang dipakai. Token yang sebelumnya milik akun lain di ponsel yang sama dipindahkan. */
export async function saveToken(q, ctx, { token }) {
  await q.query(`insert into push_token (gym_id, token, session_hash, account_id, updated_at) values ($1,$2,$3,$4,$5)
    on conflict (gym_id, token) do update set session_hash = excluded.session_hash, account_id = excluded.account_id, updated_at = excluded.updated_at`, [ctx.gym.id, token, sha(ctx.token), ctx.me.id, ctx.now]);
  await q.query('delete from push_token where session_hash = $1 and token <> $2', [sha(ctx.token), token]); // satu token per sesi
  return { ok: true };
}
export const dropToken = async (q, ctx) => { await q.query('delete from push_token where session_hash = $1', [sha(ctx.token)]); return { ok: true }; };

export class PushError extends Error {
  /** `gone`: token tidak berlaku lagi dan dihapus. `retry`: coba lagi nanti. */
  constructor(message, { gone = false, retry = false } = {}) { super(message); this.gone = gone; this.retry = retry; }
}

/** Pengirim FCM HTTP v1 dari file service account. Kuncinya hanya dibaca dari file, tidak pernah dari environment atau log. */
export function readFcm(file, { fetch: f = globalThis.fetch, clock = () => Date.now() } = {}) {
  if (!file) return null;
  const sa = JSON.parse(readFileSync(file, 'utf8'));
  if (sa.type !== 'service_account' || !sa.project_id || !sa.client_email || !sa.private_key) throw new Error('FCM_CREDENTIALS_FILE bukan file service account');
  const tokenUri = sa.token_uri || 'https://oauth2.googleapis.com/token';
  let cached = null;
  const b64 = x => Buffer.from(typeof x === 'string' ? x : JSON.stringify(x)).toString('base64url');
  async function access() {
    const now = Math.floor(clock() / 1000);
    if (cached && cached.exp - 60 > now) return cached.token;
    const head = b64({ alg: 'RS256', typ: 'JWT' }), body = b64({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: tokenUri, iat: now, exp: now + 3600 });
    const sig = createSign('RSA-SHA256').update(`${head}.${body}`).sign(sa.private_key).toString('base64url');
    const r = await f(tokenUri, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${body}.${sig}` }) });
    if (!r.ok) throw new PushError(`Login FCM gagal (${r.status}).`, { retry: true });
    const j = await r.json(); cached = { token: j.access_token, exp: now + (j.expires_in || 3600) }; return cached.token;
  }
  return {
    project: sa.project_id,
    async send(token, { title, body, data }) {
      const message = { token, notification: { title, body }, data, android: { priority: 'HIGH', notification: { channel_id: 'pemberitahuan', tag: 'pemberitahuan' } } };
      let r;
      try {
        r = await f(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, { method: 'POST', headers: { authorization: `Bearer ${await access()}`, 'content-type': 'application/json' }, body: JSON.stringify({ message }) });
      } catch (e) { if (e instanceof PushError) throw e; throw new PushError('FCM tidak bisa dihubungi.', { retry: true }); }
      if (r.ok) return;
      const e = await r.json().catch(() => ({})), code = e.error?.details?.find(d => d.errorCode)?.errorCode ?? e.error?.status ?? '';
      if (r.status === 401) cached = null;
      if (code === 'UNREGISTERED' || r.status === 404 || (code === 'INVALID_ARGUMENT' && /token/i.test(e.error?.message ?? ''))) throw new PushError(`Token tidak berlaku (${code || r.status}).`, { gone: true });
      throw new PushError(`FCM menolak (${code || r.status}).`, { retry: r.status === 401 || r.status === 429 || r.status >= 500 });
    },
  };
}

/**
 * Mengirim antrean satu gym. Setiap kiriman dikunci dulu supaya dua proses tidak mengirim yang sama. Token yang tidak berlaku dihapus.
 * Kiriman yang lebih tua dari sehari tidak dikirim lagi, karena kabarnya sudah basi dan tetap ada di kotak pemberitahuan.
 */
export async function sendPush(db, gym, fcm, clock, stop = () => false, max = 50) {
  let sent = 0;
  for (let i = 0; i < max && !stop(); i++) {
    const now = clock(), x = await db.gym(gym.id, q => q.one(`update push_out p set attempts = attempts + 1, next_at = $1::timestamptz + make_interval(mins => ($2::int[])[least(p.attempts + 1, 4)])
      where p.id = (select id from push_out where status = 'queued' and next_at <= $1 order by next_at, id limit 1 for update skip locked) returning p.id, p.notice_id, p.member_id, p.kind, p.attempts, p.created_at`, [now, WAIT]));
    if (!x) break;
    const tokens = await db.gym(gym.id, q => q.rows(`select t.token from push_token t join member m on m.gym_id = t.gym_id and m.account_id = t.account_id
      join session s on s.gym_id = t.gym_id and s.token_hash = t.session_hash where m.id = $1 and s.expires_at > $2`, [x.member_id, now]));
    const [title, body] = PUSH_TEXT[x.kind] ?? OTHER, errors = []; let ok = 0, retry = false;
    if (now - x.created_at <= DAY) {
      for (const { token } of tokens) {
        try { await fcm.send(token, { title, body, data: { kind: x.kind, notice: String(x.notice_id) } }); ok++; } catch (e) {
          errors.push(e.message);
          if (e.gone) await db.gym(gym.id, q => q.query('delete from push_token where token = $1', [token]));
          else if (e.retry) retry = true;
        }
      }
    } else errors.push('Lebih dari sehari, tidak dikirim.');
    sent += ok;
    const again = retry && !ok && x.attempts <= WAIT.length && now - x.created_at <= DAY;
    await db.gym(gym.id, q => again ? q.query('update push_out set error = $2 where id = $1', [x.id, errors.join('; ')])
      : q.query("update push_out set status = $2, sent_at = case when $2 = 'sent' then $3::timestamptz end, error = $4 where id = $1", [x.id, ok || !errors.length ? 'sent' : 'failed', clock(), errors.join('; ') || null]));
  }
  return sent;
}
