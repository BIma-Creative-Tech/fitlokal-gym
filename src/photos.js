import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { z } from 'zod';
import { lockMember } from './billing.js';
import { Reject, ageOn } from './util.js';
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

const aboutKey = ctx => `kunci|${ctx.gym.id}|${ctx.member.id}`, aboutPhoto = (ctx, id) => `foto|${ctx.gym.id}|${ctx.member.id}|${id}`;
/** Kunci milik satu member. Bila masih dibungkus kunci utama lama, dibungkus ulang dengan yang baru. */
async function memberKey(q, ctx, keys, create) {
  const r = await q.one('select master_id, wrapped from photo_key where member_id = $1', [ctx.member.id]), now = keys[0];
  if (!r) {
    if (!create) return null; const key = randomBytes(32);
    await q.query('insert into photo_key (gym_id, member_id, master_id, wrapped, created_at) values ($1,$2,$3,$4,$5)', [ctx.gym.id, ctx.member.id, now.id, seal(now.key, aboutKey(ctx), key), ctx.now]); return key;
  }
  const m = keys.find(k => k.id === r.master_id); if (!m) throw new Error('Kunci utama foto ' + r.master_id + ' tidak ada di PHOTO_KEY');
  const key = unseal(m.key, aboutKey(ctx), r.wrapped);
  if (m !== now) await q.query('update photo_key set master_id = $2, wrapped = $3 where member_id = $1', [ctx.member.id, now.id, seal(now.key, aboutKey(ctx), key)]);
  return key;
}

export const photoBody = z.strictObject({ on: z.iso.date(), pose: z.enum(['depan', 'samping', 'belakang']), image: z.base64().min(100).max(950_000, 'Foto terlalu besar.') });
/** Hanya untuk pemilik foto. Tidak ada jalur untuk staf, dan isinya tidak pernah masuk log. */
async function check(q, ctx, keys) {
  if (!keys.length) throw new Reject(503, 'photo_off', 'Penyimpanan foto belum diaktifkan di gym ini.');
  const { born } = ctx.member; if (!born || ageOn(born, ctx.today) < 18) throw new Reject(403, 'adult_only', 'Foto perkembangan hanya untuk usia 18 tahun ke atas.');
  await lockMember(q, ctx.member.id); // izin tidak bisa dicabut di tengah penyimpanan
  if (!(await q.one("select granted from consent where member_id = $1 and kind = 'photo' order by id desc limit 1", [ctx.member.id]))?.granted) throw new Reject(403, 'no_consent', 'Izinkan penyimpanan foto dulu.');
}

/** `epoch` berubah setiap izin dicabut, supaya ponsel lain tahu foto lamanya harus dihapus dan tidak dikirim lagi. */
export async function listPhotos(q, ctx, keys) {
  await check(q, ctx, keys);
  return { epoch: (await q.one("select coalesce(max(id), 0)::bigint as n from consent where member_id = $1 and kind = 'photo' and not granted", [ctx.member.id])).n, limit: ctx.gym.rules.photoMax, photos: await q.rows('select id, taken_on as "on", pose from photo where member_id = $1 order by taken_on, created_at', [ctx.member.id]) };
}
export async function savePhoto(q, ctx, keys, id, { on, pose, image }) {
  await check(q, ctx, keys); const buf = Buffer.from(image, 'base64'); if (!mimeOf(buf)) throw new Reject(400, 'bad_image', 'Foto harus JPEG atau PNG.');
  if (on > ctx.today) throw new Reject(422, 'bad_date', 'Tanggal foto tidak boleh setelah hari ini.');
  if (await q.one('select 1 from photo where id = $1 and member_id = $2', [id, ctx.member.id])) return { ok: true }; // kiriman ulang setelah koneksi putus
  if ((await q.one('select count(*)::int as n from photo where member_id = $1', [ctx.member.id])).n >= ctx.gym.rules.photoMax) throw new Reject(409, 'photo_full', `Batas ${ctx.gym.rules.photoMax} foto sudah tercapai. Hapus foto lama dulu.`);
  const r = await q.one('insert into photo (gym_id, id, member_id, taken_on, pose, data, created_at) values ($1,$2,$3,$4,$5,$6,$7) on conflict do nothing returning id', [ctx.gym.id, id, ctx.member.id, on, pose, seal(await memberKey(q, ctx, keys, true), aboutPhoto(ctx, id), buf), ctx.now]);
  if (!r) throw new Reject(409, 'bad_id', 'Foto tidak bisa disimpan. Ambil ulang fotonya.'); return { ok: true };
}
export async function readPhoto(q, ctx, keys, id) {
  await check(q, ctx, keys); const r = await q.one('select data from photo where id = $1 and member_id = $2', [id, ctx.member.id]); if (!r) throw new Reject(404, 'not_found', 'Foto tidak ditemukan.');
  return { image: unseal(await memberKey(q, ctx, keys, false), aboutPhoto(ctx, id), r.data).toString('base64') };
}
export async function deletePhoto(q, ctx, id) { await q.query('delete from photo where id = $1 and member_id = $2', [id, ctx.member.id]); return { ok: true }; }
/** Izin dicabut: semua foto dihapus beserta kuncinya. */
export async function wipePhotos(q, memberId) { await q.query('delete from photo where member_id = $1', [memberId]); await q.query('delete from photo_key where member_id = $1', [memberId]); }
