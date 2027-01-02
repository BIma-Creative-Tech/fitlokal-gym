import { readFileSync } from 'node:fs';
import { z } from 'zod';
import { Reject } from './util.js';

/** `permanent` berarti percuma dicoba lagi. `unsent` berarti pengirim pasti belum mengirimnya. Nomor dan isi pesan tidak pernah ikut di pesan error. */
export const sendError = (message, permanent = false, unsent = permanent) => Object.assign(new Error(message), { permanent, unsent });
const oneLine = s => String(s).replace(/\s+/g, ' ').trim().slice(0, 60);
const post = async (url, token, body, timeoutMs) => {
  try { return await fetch(url, { method: 'POST', redirect: 'error', signal: AbortSignal.timeout(timeoutMs), headers: { 'content-type': 'application/json', authorization: 'Bearer ' + token }, body: JSON.stringify(body) }); }
  catch (e) { throw sendError('Pengirim WhatsApp tidak bisa dihubungi.', false, ['ECONNREFUSED', 'ENOTFOUND', 'EAI_AGAIN', 'UND_ERR_CONNECT_TIMEOUT'].includes(e.cause?.code)); }
};

/** Nomor WhatsApp biasa lewat service di folder wa/. */
function gateway({ url, token }) {
  /** Service membuang pesan yang menunggu lebih lama dari `waitMs`, dan tidak mengirim `id` yang sama dua kali. */
  const send = async (id, to, kind, text, waitMs = 15_000) => {
    const r = await post(url.replace(/\/+$/, '') + '/send', token, { id, to, kind, text, waitMs }, waitMs + 30_000); await r.body?.cancel(); if (r.ok) return;
    throw r.status === 422 ? sendError('Nomor ini tidak terdaftar di WhatsApp.', true) : r.status === 410 ? sendError('Member meminta berhenti menerima pesan.', true) : sendError('Pengirim WhatsApp menjawab status ' + r.status + '.', false, r.status !== 502);
  };
  return {
    otp: (to, { id, code, gym, minutes, waitMs }) => send(id, to, 'otp', `${code} adalah kode verifikasi ${oneLine(gym)}. Berlaku ${minutes} menit. Jangan berikan kode ini ke siapa pun, termasuk staf gym.`, waitMs),
    invite: (to, { id, name, gym }) => send(id, to, 'info', `Halo ${oneLine(name)}, membership Anda di ${oneLine(gym)} sudah aktif.\n\nUntuk login, buka aplikasi ${oneLine(gym)}, pilih "Login pertama atau lupa password", lalu masukkan nomor WhatsApp ini. Anda akan menerima kode untuk membuat password sendiri.\n\nStaf gym tidak pernah meminta kode atau password Anda. Balas STOP bila tidak ingin menerima pemberitahuan.`),
  };
}
/** WhatsApp resmi dari Meta. Kode verifikasi wajib memakai template kategori authentication, dan kodenya ditulis dua kali: di isi dan di tombol salin. */
function cloud({ phoneNumberId, token, version = 'v27.0', language = 'id', templates, timeoutMs = 20_000, base = 'https://graph.facebook.com' }) {
  const text = t => ({ type: 'text', text: t }), send = async (to, name, components) => {
    const r = await post(`${base}/${version}/${phoneNumberId}/messages`, token, { messaging_product: 'whatsapp', recipient_type: 'individual', to: to.replace('+', ''), type: 'template', template: { name, language: { code: language }, components } }, timeoutMs);
    if (r.ok) { await r.body?.cancel(); return; } const code = (await r.json().catch(() => null))?.error?.code;
    throw sendError(`Meta menolak pesan, status ${r.status}${Number.isInteger(code) ? ', kode ' + code : ''}.`, false, r.status < 500);
  };
  return {
    otp: (to, { code }) => send(to, templates.otp, [{ type: 'body', parameters: [text(code)] }, { type: 'button', sub_type: 'url', index: '0', parameters: [text(code)] }]),
    invite: (to, { name, gym }) => send(to, templates.invite, [{ type: 'body', parameters: [text(oneLine(name)), text(oneLine(gym))] }]),
  };
}
const config = z.record(z.string(), z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('gateway'), url: z.url(), token: z.string().min(32) }),
  z.strictObject({ kind: z.literal('cloud'), phoneNumberId: z.string().regex(/^\d+$/), token: z.string().min(20), version: z.string().regex(/^v\d+\.\d+$/).optional(), language: z.string().min(2).max(10).optional(), templates: z.strictObject({ otp: z.string().min(1), invite: z.string().min(1) }) }),
]));
export const makeSender = c => c.kind === 'cloud' ? cloud(c) : gateway(c);
/** Satu nomor per gym, dari file JSON {"kode-gym": {...}}. File ini berisi token, jadi disimpan sebagai secret. */
export function readSenders(file) {
  if (!file) return new Map(); const r = config.safeParse(JSON.parse(readFileSync(file, 'utf8')));
  if (!r.success) throw new Error('WA_FILE tidak valid di ' + (r.error.issues[0].path.join('.') || 'isi file')); return new Map(Object.entries(r.data).map(([slug, c]) => [slug, makeSender(c)]));
}

// --- antrean pesan yang tidak rahasia
const WAIT = [1, 5, 30, 120], DAY = 864e5;
/** Petunjuk login tanpa password. Member membuat password sendiri setelah menerima kode. */
export const queueInvite = (q, ctx, m) => q.query("insert into wa_message (gym_id, member_id, kind, phone, next_at, created_at) values ($1,$2,'invite',$3,$4,$4)", [ctx.gym.id, m.id, m.phone, ctx.now]);
export const lastMessage = (q, memberId) => q.one('select status, error, created_at as at, sent_at as "sentAt" from wa_message where member_id = $1 order by id desc limit 1', [memberId]);
export async function inviteAgain(q, ctx, m) {
  if (m.status !== 'joined') throw new Reject(409, 'not_joined', 'Petunjuk login dikirim setelah pembayaran pertama lunas.');
  const l = await lastMessage(q, m.id); if (l && l.status !== 'failed' && ctx.now - l.at < 10 * 6e4) throw new Reject(429, 'just_sent', 'Petunjuk login baru saja dikirim. Tunggu 10 menit sebelum mengirim lagi.');
  await queueInvite(q, ctx, m); return { ok: true };
}
/** Mengirim antrean satu gym, satu per satu. Pesan yang pasti belum terkirim dicoba lagi sampai 24 jam, sedangkan yang tidak jelas nasibnya paling banyak 5 kali. Jadwal coba lagi disimpan sebelum mengirim, jadi proses yang mati di tengah jalan tidak mengulang terus. */
export async function sendQueue(db, gym, sender, clock, stop = () => false, max = 20) {
  let sent = 0;
  for (let i = 0; i < max && !stop(); i++) {
    const now = clock(), x = await db.gym(gym.id, q => q.one(`update wa_message w set attempts = attempts + 1, next_at = $1::timestamptz + make_interval(mins => ($2::int[])[least(w.attempts + 1, 4)]) from member m
      where w.id = (select id from wa_message where status = 'queued' and next_at <= $1 order by next_at, id limit 1 for update skip locked) and m.id = w.member_id returning w.id, w.phone, w.attempts, w.created_at, m.name`, [now, WAIT]));
    if (!x) break; let e = null;
    try { if (now - x.created_at > DAY) throw sendError('Tidak terkirim dalam 24 jam.', true); await sender.invite(x.phone, { id: `petunjuk-${gym.id}-${x.id}`, name: x.name, gym: gym.name }); sent++; } catch (y) { e = y; }
    await db.gym(gym.id, q => e && !e.permanent && e.unsent ? q.query("update wa_message set attempts = attempts - 1, next_at = $2::timestamptz + interval '10 minutes', error = $3 where id = $1", [x.id, clock(), e.message])
      : e ? q.query("update wa_message set status = case when $2 then 'failed' else status end, error = $3 where id = $1", [x.id, !!e.permanent || x.attempts > WAIT.length, e.message]) : q.query("update wa_message set status = 'sent', sent_at = $2, error = null where id = $1", [x.id, clock()]));
  }
  return sent;
}
