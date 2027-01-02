import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { z } from 'zod';
import { lockMember } from './billing.js';
import { Reject, ageOn, checkPassword, hashPassword, maskPhone, sha } from './util.js';
import { mimeOf } from './vision.js';

const IV = 12, TAG = 16;
/** AES-256-GCM. `about` ikut diperiksa saat dibuka, jadi isi yang dipindah ke member atau foto lain tidak bisa dibaca. */
export function seal(key, about, plain) {
  const iv = randomBytes(IV), c = createCipheriv('aes-256-gcm', key, iv, { authTagLength: TAG }); c.setAAD(Buffer.from(about));
  const body = Buffer.concat([c.update(plain), c.final()]); return Buffer.concat([iv, c.getAuthTag(), body]);
}
export function unseal(key, about, sealed) {
  const b = Buffer.from(sealed), d = createDecipheriv('aes-256-gcm', key, b.subarray(0, IV), { authTagLength: TAG }); d.setAAD(Buffer.from(about)); d.setAuthTag(b.subarray(IV, IV + TAG));
  return Buffer.concat([d.update(b.subarray(IV + TAG)), d.final()]);
}

/** Kunci pertama dipakai untuk member baru. Kunci lama ditulis setelahnya, dipisah koma, supaya foto lama tetap terbaca. */
export function readKeys(text) {
  return String(text ?? '').split(',').map(s => s.trim()).filter(Boolean).map(s => {
    const key = Buffer.from(s, 'base64'); if (key.length !== 32) throw new Error('PHOTO_KEY harus 32 byte dalam base64: openssl rand -base64 32');
    return { key, id: createHash('sha256').update(key).digest('hex').slice(0, 12) };
  });
}

const aboutKey = (gymId, memberId) => `kunci|${gymId}|${memberId}`, aboutPhoto = (ctx, id) => `foto|${ctx.gym.id}|${ctx.member.id}|${id}`;
/** Kunci member, dibuat saat foto pertama disimpan. */
async function memberKey(q, ctx, keys) {
  const r = await q.one('select * from photo_key where member_id = $1', [ctx.member.id]); if (r) return openKey(q, r, keys);
  const key = randomBytes(32); await q.query('insert into photo_key (gym_id, member_id, master_id, wrapped, created_at) values ($1,$2,$3,$4,$5)', [ctx.gym.id, ctx.member.id, keys[0].id, seal(keys[0].key, aboutKey(ctx.gym.id, ctx.member.id), key), ctx.now]); return key;
}
/** Kunci member dari bungkusnya. Bila masih memakai kunci utama lama, dibungkus ulang dengan yang baru. */
async function openKey(q, r, keys) {
  const now = keys[0], m = keys.find(k => k.id === r.master_id); if (!m) throw new Error('Kunci utama foto ' + r.master_id + ' tidak ada di PHOTO_KEY');
  const about = aboutKey(r.gym_id, r.member_id), key = unseal(m.key, about, r.wrapped);
  if (m !== now) await q.query('update photo_key set master_id = $2, wrapped = $3 where member_id = $1', [r.member_id, now.id, seal(now.key, about, key)]);
  return key;
}
/** Membungkus ulang semua kunci satu gym. Dipakai scripts/rotate-photo-key.js. */
export async function rewrapAll(q, keys) {
  const n = { total: 0, changed: 0, failed: 0 };
  for (const r of await q.rows('select * from photo_key order by member_id for update')) {
    n.total++; if (r.master_id === keys[0].id) continue;
    try { await openKey(q, r, keys); n.changed++; } catch (e) { if (e.severity) throw e; n.failed++; } // kesalahan database tetap menghentikan proses
  }
  return n;
}

export const photoBody = z.strictObject({ epoch: z.number().int().min(0), on: z.iso.date(), pose: z.enum(['depan', 'samping', 'belakang']), image: z.base64().min(100).max(950_000, 'Foto terlalu besar.') });
export const pinBody = z.strictObject({ pin: z.string().regex(/^[0-9]{6}$/, 'PIN harus 6 angka.') });
const mask = p => p ? maskPhone(p) : null;
const pinRow = (q, ctx) => q.one('select * from photo_pin where member_id = $1', [ctx.member.id]);
const sessionOk = async (q, ctx) => (await q.one('select photo_ok from session where token_hash = $1', [sha(ctx.token)]))?.photo_ok === true;
async function notLocked(q, ctx, r) { if (r?.locked && !await sessionOk(q, ctx)) throw new Reject(423, 'photo_locked', 'Foto terkunci. Masukkan PIN foto untuk membukanya.', { recovery: mask(r.recovery_phone) }); }
/** Hanya untuk pemilik foto. Tidak ada jalur untuk staf, dan isinya tidak pernah masuk log. Mengembalikan baris PIN member, atau undefined bila PIN belum dibuat. */
async function check(q, ctx, keys, { pass = false } = {}) {
  if (!keys.length) throw new Reject(503, 'photo_off', 'Penyimpanan foto belum diaktifkan di gym ini.');
  const { born } = ctx.member; if (!born || ageOn(born, ctx.today) < 18) throw new Reject(403, 'adult_only', 'Foto perkembangan hanya untuk usia 18 tahun ke atas.');
  await lockMember(q, ctx.member.id); // izin tidak bisa dicabut di tengah penyimpanan
  if (!(await q.one("select granted from consent where member_id = $1 and kind = 'photo' order by id desc limit 1", [ctx.member.id]))?.granted) throw new Reject(403, 'no_consent', 'Izinkan penyimpanan foto dulu.');
  const r = await pinRow(q, ctx); if (!pass) await notLocked(q, ctx, r); return r;
}

const TRIES = 5;
/** Nomor member yang sudah dibuktikan dengan kode di sesi ini, atau null. Nomor yang hanya tercatat tidak cukup, karena staf bisa mengubahnya. */
const provenPhone = async (q, ctx) => (await q.one('select phone from session where token_hash = $1 and phone = $2', [sha(ctx.token), ctx.member.phone]))?.phone ?? null;
export async function setPin(q, ctx, keys, { pin }) { const r = await check(q, ctx, keys); await savePin(q, ctx, pin, r?.recovery_phone ?? await provenPhone(q, ctx)); return { ok: true }; }
/** `phone` menjadi nomor pemulihan. Mengganti PIN tidak mengganti nomor itu, karena nomor member bisa diubah staf. Hanya dipanggil setelah sesinya terbukti boleh membuka foto. */
export async function savePin(q, ctx, pin, phone) {
  const [y, m, d] = ctx.member.born.split('-');
  if (/^(.)\1+$/.test(pin) || '01234567890 09876543210'.includes(pin) || [d + m + y.slice(2), y.slice(2) + m + d, m + d + y.slice(2)].includes(pin)) throw new Reject(422, 'weak_pin', 'PIN ini mudah ditebak. Jangan pakai tanggal lahir atau angka berurutan.');
  await q.query('insert into photo_pin (gym_id, member_id, pin_hash, recovery_phone) values ($1,$2,$3,$4) on conflict (gym_id, member_id) do update set pin_hash = excluded.pin_hash, recovery_phone = excluded.recovery_phone, tries = 0', [ctx.gym.id, ctx.member.id, await hashPassword(pin), phone]);
}
export const unlockSession = (q, ctx) => q.query('update session set photo_ok = true where token_hash = $1', [sha(ctx.token)]);
/** Nomor untuk memulihkan PIN yang lupa. */
export async function recoveryPhone(q, ctx, keys) {
  const r = await check(q, ctx, keys, { pass: true }); if (!r?.recovery_phone) throw new Reject(409, 'no_recovery', 'PIN ini belum punya nomor pemulihan, jadi tidak bisa dipulihkan lewat WhatsApp.'); return r.recovery_phone;
}
/** Member masuk dengan kode ke nomornya. Foto terbuka hanya bila nomor itu sama dengan yang tercatat saat PIN dibuat, karena staf bisa mengganti nomor member. */
export const phoneProven = (q, memberId, phone) => q.query('update photo_pin set locked = recovery_phone is distinct from $2 where member_id = $1', [memberId, phone]);

/** Membuka kunci untuk sesi ini saja. Penolakan dilempar setelah transaksi selesai, supaya hitungan percobaannya tersimpan. */
export async function unlock(q, ctx, keys, { pin }) {
  const r = await check(q, ctx, keys, { pass: true }); if (!r || !r.locked) return { ok: true };
  const used = r.tries_on === ctx.today ? r.tries : 0; if (used >= TRIES) throw new Reject(429, 'pin_limit', 'PIN salah 5 kali. Coba lagi besok.');
  if (await checkPassword(pin, r.pin_hash)) { await unlockSession(q, ctx); await q.query('update photo_pin set tries = 0 where member_id = $1', [ctx.member.id]);
    // Nomor baru terbukti dengan kode dan PIN-nya benar, jadi nomor itu yang dipakai untuk pemulihan berikutnya.
    await q.query('update photo_pin p set recovery_phone = s.phone, locked = false from session s where p.member_id = $1 and s.token_hash = $2 and s.phone = $3', [ctx.member.id, sha(ctx.token), ctx.member.phone]); return { ok: true }; }
  await q.query('update photo_pin set tries = $2, tries_on = $3 where member_id = $1', [ctx.member.id, used + 1, ctx.today]);
  return () => { throw new Reject(422, 'bad_pin', `PIN salah. Sisa ${TRIES - used - 1} percobaan hari ini.`); };
}
/** Dipanggil saat staf membuat ulang password member. */
export const lockPhotos = (q, memberId) => q.query('update photo_pin set locked = true where member_id = $1', [memberId]);
/** Member yang sudah memasukkan PIN lalu mengganti password sendiri. Sesi lain sudah dihapus dan staf tidak tahu password barunya. */
export const passwordChanged = (q, ctx) => q.query('update photo_pin set locked = false where member_id = $1 and exists (select 1 from session where token_hash = $2 and photo_ok)', [ctx.member.id, sha(ctx.token)]);

/** `epoch` berubah setiap izin dicabut, supaya ponsel lain tahu foto lamanya harus dihapus dan tidak dikirim lagi. */
export const photoEpoch = async (q, memberId) => (await q.one("select coalesce(max(id), 0)::bigint as n from consent where member_id = $1 and kind = 'photo' and not granted", [memberId])).n;
export async function listPhotos(q, ctx, keys) {
  const r = await check(q, ctx, keys);
  return { epoch: await photoEpoch(q, ctx.member.id), pin: !!r, recovery: mask(r?.recovery_phone ?? await provenPhone(q, ctx)), limit: ctx.gym.rules.photoMax, photos: await q.rows('select id, taken_on as "on", pose from photo where member_id = $1 order by taken_on, created_at', [ctx.member.id]) };
}
export async function savePhoto(q, ctx, keys, id, { epoch, on, pose, image }) {
  const r = await check(q, ctx, keys), buf = Buffer.from(image, 'base64'); if (epoch !== await photoEpoch(q, ctx.member.id)) throw new Reject(409, 'photo_epoch', 'Izin foto sudah berubah. Muat ulang daftar foto.');
  if (!r) throw new Reject(409, 'need_pin', 'Buat PIN foto dulu.'); if (!mimeOf(buf)) throw new Reject(400, 'bad_image', 'Foto harus JPEG atau PNG.');
  if (on > ctx.today) throw new Reject(422, 'bad_date', 'Tanggal foto tidak boleh setelah hari ini.');
  if (await q.one('select 1 from photo_gone where id = $1 and member_id = $2', [id, ctx.member.id])) throw new Reject(410, 'photo_gone', 'Foto ini sudah dihapus.');
  if (await q.one('select 1 from photo where id = $1 and member_id = $2', [id, ctx.member.id])) return { ok: true }; // kiriman ulang setelah koneksi putus
  if ((await q.one('select count(*)::int as n from photo where member_id = $1', [ctx.member.id])).n >= ctx.gym.rules.photoMax) throw new Reject(409, 'photo_full', `Batas ${ctx.gym.rules.photoMax} foto sudah tercapai. Hapus foto lama dulu.`);
  const x = await q.one('insert into photo (gym_id, id, member_id, taken_on, pose, data, created_at) values ($1,$2,$3,$4,$5,$6,$7) on conflict do nothing returning id', [ctx.gym.id, id, ctx.member.id, on, pose, seal(await memberKey(q, ctx, keys), aboutPhoto(ctx, id), buf), ctx.now]);
  if (!x) throw new Reject(409, 'bad_id', 'Foto tidak bisa disimpan. Ambil ulang fotonya.'); return { ok: true };
}
export async function readPhoto(q, ctx, keys, id) {
  await check(q, ctx, keys); const r = await q.one('select data from photo where id = $1 and member_id = $2', [id, ctx.member.id]); if (!r) throw new Reject(404, 'not_found', 'Foto tidak ditemukan.');
  return { image: unseal(await memberKey(q, ctx, keys), aboutPhoto(ctx, id), r.data).toString('base64') };
}
/** Dicatat walaupun fotonya belum ada, karena kiriman yang lambat bisa tiba setelah penghapusannya. */
export async function deletePhoto(q, ctx, id) {
  await lockMember(q, ctx.member.id); const r = await pinRow(q, ctx); await notLocked(q, ctx, r); if (!r) return { ok: true };
  await q.query('delete from photo where id = $1 and member_id = $2', [id, ctx.member.id]); await q.query('insert into photo_gone (gym_id, member_id, id) values ($1,$2,$3) on conflict do nothing', [ctx.gym.id, ctx.member.id, id]); return { ok: true };
}
/** Izin dicabut: semua foto dan kuncinya dihapus. PIN sengaja tetap ada. Bila ikut terhapus, staf yang membuat ulang password bisa memasang PIN sendiri. */
export async function wipePhotos(q, memberId) { for (const t of ['photo', 'photo_gone', 'photo_key']) await q.query(`delete from ${t} where member_id = $1`, [memberId]); }
