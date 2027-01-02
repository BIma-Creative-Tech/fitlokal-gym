import { z } from 'zod';
import { lockMember } from './billing.js';
import { Reject, randomCode } from './util.js';

/** Batas kode aktif per member. */
export const MAX_SHARES = 50;
const gone = () => new Reject(404, 'not_found', 'Kode rutinitas tidak ditemukan. Periksa lagi, atau minta kode baru ke pengirimnya.');
/** Kode boleh diketik dengan huruf kecil, spasi, atau strip. Huruf dan angka yang mirip (I, L, O, 0, 1) tidak dipakai. */
export const cleanCode = s => String(s ?? '').toUpperCase().replace(/[\s-]/g, '');
const valid = c => /^[A-Z2-9]{10}$/.test(c);
const LIVE = "select data from training_doc where member_id = $1 and kind = 'routine' and id = $2 and not deleted";

export const shareBody = z.strictObject({ routineId: z.uuid() });

/**
 * Kode untuk rutinitas yang sudah tersimpan di server. Rutinitas yang sama selalu mendapat kode yang sama.
 * Isinya tidak dikirim ponsel, supaya yang dibagikan sama dengan yang tersimpan dan tidak bisa dipakai menyimpan data lain.
 */
export async function shareRoutine(q, ctx, { routineId }) {
  const m = ctx.member.id; await lockMember(q, m);
  if (!await q.one(LIVE, [m, routineId])) throw new Reject(404, 'not_synced', 'Rutinitas ini belum tersimpan di server. Sambungkan internet, tunggu sebentar, lalu coba lagi.');
  const old = await q.one('select code from routine_share where member_id = $1 and routine_id = $2', [m, routineId]);
  if (old) return old;
  if ((await q.one('select count(*)::int as n from routine_share where member_id = $1', [m])).n >= MAX_SHARES) throw new Reject(409, 'too_many', `Paling banyak ${MAX_SHARES} rutinitas bisa dibagikan. Hentikan berbagi rutinitas yang tidak dipakai lagi.`);
  let code; do code = randomCode(10).toUpperCase(); while (await q.one('select 1 from routine_share where code = $1', [code]));
  return q.one('insert into routine_share (gym_id, code, member_id, routine_id, created_at) values ($1,$2,$3,$4,$5) returning code', [ctx.gym.id, code, m, routineId, ctx.now]);
}

/**
 * Isi rutinitas dari kodenya, hanya untuk member gym yang sama. Pengirim tampil dengan nama depan saja.
 * Gerakan sendiri pengirim yang dipakai ikut, tanpa beban awalnya.
 */
export async function readShare(q, ctx, raw) {
  const code = cleanCode(raw); if (!valid(code)) throw gone();
  const s = await q.one(`select s.code, s.member_id, s.routine_id, split_part(m.name, ' ', 1) as "by" from routine_share s join member m on m.id = s.member_id where s.code = $1`, [code]);
  const r = s && await q.one(LIVE, [s.member_id, s.routine_id]); if (!r) throw gone();
  const { name, items } = r.data, used = [...new Set(items.map(x => x.exercise))];
  const exercises = (await q.rows("select distinct on (data->>'name') data from training_doc where member_id = $1 and kind = 'exercise' and not deleted and data->>'name' = any($2) order by data->>'name', updated_at desc", [s.member_id, used]))
    .map(({ data: { startKg, ...e } }) => e);
  return { code, by: s.by, mine: s.member_id === ctx.member.id, name, items, exercises };
}

/** Berhenti berbagi. Salinan yang sudah ditambahkan teman tetap milik mereka. */
export async function stopShare(q, ctx, raw) {
  const code = cleanCode(raw); if (!valid(code)) throw gone();
  if (!await q.one('delete from routine_share where code = $1 and member_id = $2 returning 1', [code, ctx.member.id])) throw gone();
  return { ok: true };
}
