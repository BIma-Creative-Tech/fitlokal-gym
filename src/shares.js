import { z } from 'zod';
import { lockMember } from './billing.js';
import { KINDS } from './training.js';
import { Reject, randomCode } from './util.js';

/** Batas kode aktif per member, supaya tabel ini tidak dipakai sebagai tempat menyimpan data. */
export const MAX_SHARES = 50;
const gone = () => new Reject(404, 'not_found', 'Kode rutinitas tidak ditemukan. Periksa lagi, atau minta kode baru ke pengirimnya.');
/** Kode boleh diketik dengan huruf kecil, spasi, atau strip. Huruf dan angka yang mirip (I, L, O, 0, 1) tidak dipakai. */
export const cleanCode = s => String(s ?? '').toUpperCase().replace(/[\s-]/g, '');
const valid = c => /^[A-Z2-9]{10}$/.test(c);

export const shareBody = z.strictObject({
  routineId: z.uuid(), name: KINDS.routine.shape.name, items: KINDS.routine.shape.items,
  exercises: z.array(KINDS.exercise).max(40).default([]),
}).refine(b => { const used = new Set(b.items.map(x => x.exercise)), names = b.exercises.map(e => e.name); return names.every(n => used.has(n)) && new Set(names).size === names.length; }, 'Gerakan sendiri yang dikirim harus dipakai di rutinitas itu, dan tidak boleh ganda.');

/** Membuat kode, atau memperbarui isi kode yang sudah ada untuk rutinitas itu. Kodenya tetap, jadi yang sudah dibagikan tetap berlaku. */
export async function shareRoutine(q, ctx, b) {
  const m = ctx.member.id, data = { name: b.name, items: b.items, exercises: b.exercises }, R = 'returning code, updated_at as "updatedAt"';
  await lockMember(q, m);
  const old = await q.one(`update routine_share set data = $3, updated_at = $4 where member_id = $1 and routine_id = $2 ${R}`, [m, b.routineId, data, ctx.now]);
  if (old) return old;
  if ((await q.one('select count(*)::int as n from routine_share where member_id = $1', [m])).n >= MAX_SHARES) throw new Reject(409, 'too_many', `Paling banyak ${MAX_SHARES} rutinitas bisa dibagikan. Hentikan berbagi rutinitas yang tidak dipakai lagi.`);
  let code; do code = randomCode(10).toUpperCase(); while (await q.one('select 1 from routine_share where code = $1', [code]));
  return q.one(`insert into routine_share (gym_id, code, member_id, routine_id, data, created_at, updated_at) values ($1,$2,$3,$4,$5,$6,$6) ${R}`, [ctx.gym.id, code, m, b.routineId, data, ctx.now]);
}

/** Isi rutinitas dari kodenya, hanya untuk member gym yang sama. Pengirim tampil dengan nama depan saja. */
export async function readShare(q, ctx, raw) {
  const code = cleanCode(raw); if (!valid(code)) throw gone();
  const r = await q.one(`select s.code, s.data, s.updated_at as "updatedAt", split_part(m.name, ' ', 1) as "by", s.member_id = $2 as mine
    from routine_share s join member m on m.id = s.member_id where s.code = $1`, [code, ctx.member.id]);
  if (!r) throw gone();
  const { data, ...x } = r; return { ...x, ...data };
}

export const myShares = (q, ctx) => q.rows('select routine_id as "routineId", code, updated_at as "updatedAt" from routine_share where member_id = $1 order by created_at', [ctx.member.id]);

/** Berhenti berbagi. Salinan yang sudah ditambahkan teman tetap milik mereka. */
export async function stopShare(q, ctx, raw) {
  const code = cleanCode(raw); if (!valid(code)) throw gone();
  if (!await q.one('delete from routine_share where code = $1 and member_id = $2 returning 1', [code, ctx.member.id])) throw gone();
  return { ok: true };
}
