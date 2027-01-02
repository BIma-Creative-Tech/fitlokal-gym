import { Reject } from './util.js';
import { activeUntil, audit, lockMember, quotas } from './billing.js';
import { hasConsent } from './members.js';
import { tell } from './notices.js';
import { KINDS } from './training.js';

/** Trainer aktif yang bertugas di cabang yang sama dengan staf yang bertanya. Pemilik melihat semuanya. */
export const coaches = (q, branches) => q.rows("select a.id, a.name, array(select b.name from account_branch x join branch b on b.id = x.branch_id where x.account_id = a.id order by b.name) as branches, (select count(*)::int from member m where m.coach_id = a.id) as members from account a where a.role = 'trainer' and a.active and ($1::uuid[] is null or exists (select 1 from account_branch x where x.account_id = a.id and x.branch_id = any($1))) order by a.name", [branches]);

export async function setCoach(q, ctx, id, coachId) {
  const m = await lockMember(q, id), c = coachId ? (await coaches(q, ctx.me.branches)).find(x => x.id === coachId) : null;
  if (coachId && !c) throw new Reject(404, 'not_found', 'Coach tidak ditemukan di cabang Anda.'); if (m.coach_id === coachId) return { coach: c };
  await q.query('update member set coach_id = $2 where id = $1', [id, coachId]); await audit(q, ctx, 'member.coach', 'member', id, { from: m.coach_id, to: coachId });
  await tell(q, ctx, id, 'training', c ? `Coach Anda: ${c.name}` : 'Anda tidak didampingi coach lagi', c ? await hasConsent(q, id, 'trainer') ? 'Sesuai izin Anda, coach ini sekarang bisa melihat catatan latihan Anda. Izinnya bisa dimatikan di Profil, Izin data pribadi.' : 'Coach baru bisa melihat catatan latihan Anda setelah Anda mengizinkannya di Profil, Izin data pribadi.' : 'Catatan latihan Anda tidak bisa dilihat coach sebelumnya.');
  return { coach: c };
}

/** Kosong berarti member belum mengizinkan. Nama, masa aktif, dan kunjungan tetap terlihat karena dibutuhkan untuk mendampingi. */
export const myMembers = (q, ctx) => q.rows(`select m.id, m.code, m.name, b.name as branch,
  coalesce((select granted from consent c where c.member_id = m.id and c.kind = 'trainer' order by c.id desc limit 1), false) as allowed,
  (select max(upper(during) - 1) from membership_period p where p.member_id = m.id and p.status = 'active') as until,
  exists (select 1 from membership_period p where p.member_id = m.id and p.status = 'active' and p.during @> $2::date) as active,
  (select v.in_at from visit v where v.member_id = m.id and v.out_at is null and v.in_on = $2::date) as "insideSince",
  (select max(v.in_on) from visit v where v.member_id = m.id) as "lastVisit"
  from member m join branch b on b.id = m.branch_id where m.coach_id = $1 order by m.name`, [ctx.me.id, ctx.today]);

/** Member yang didampingi. Dikunci supaya penugasan dan izinnya tidak berubah di tengah penulisan. */
async function ours(q, ctx, id) { const m = await lockMember(q, id); if (m.coach_id !== ctx.me.id) throw new Reject(404, 'not_found', 'Member tidak ditemukan.'); return m; }
async function allowed(q, ctx, id) { const m = await ours(q, ctx, id); if (!await hasConsent(q, id, 'trainer')) throw new Reject(403, 'no_consent', 'Member belum mengizinkan coach melihat catatan latihannya.'); return m; }

export async function memberDetail(q, ctx, id) {
  const m = await ours(q, ctx, id), ok = await hasConsent(q, id, 'trainer'), health = ok && await hasConsent(q, id, 'health'), st = await activeUntil(q, id, ctx.today);
  const out = { member: { id: m.id, code: m.code, name: m.name, sex: m.sex, branch_id: m.branch_id }, active: st.active, until: st.until, quota: await quotas(q, id, ctx.today), allowed: ok, health };
  if (!ok) return out;
  const docs = async (kind, n) => q.rows("select id, data from training_doc where member_id = $1 and kind = $2 and not deleted order by coalesce(data->>'startedAt', data->>'on', data->>'name') desc limit $3", [id, kind, n]);
  const p = (await docs('prefs', 1))[0]?.data ?? {}, prefs = Object.fromEntries(['goal', 'level', 'rir', 'autoRest', 'restCompound', 'restIsolation', 'hidden', ...(health ? ['injury', 'heightCm', 'targetKg'] : [])].filter(k => k in p).map(k => [k, p[k]]));
  const v = health ? await q.one('select condition from visit where member_id = $1 and in_on = $2::date order by in_at desc limit 1', [id, ctx.today]) : null;
  return { ...out, prefs, workouts: await docs('workout', 60), routines: await docs('routine', 50), exercises: await docs('exercise', 200), measures: health ? await docs('measure', 60) : [], condition: v?.condition ?? null };
}

const FOLDER = 'Coach';
/** Rutinitas dari coach masuk ke folder Coach di ponsel member. Rutinitas buatan member sendiri tidak bisa diubah coach. */
export async function saveRoutine(q, ctx, id, docId, data) {
  await allowed(q, ctx, id); const old = await q.one("select data, deleted from training_doc where member_id = $1 and kind = 'routine' and id = $2", [id, docId]);
  if (old?.deleted) throw new Reject(409, 'gone', 'Rutinitas ini sudah dihapus.'); if (old && old.data.folder !== FOLDER) throw new Reject(403, 'own_routine', 'Rutinitas buatan member tidak bisa diubah.');
  await put(q, ctx, id, 'routine', docId, { ...data, folder: FOLDER }); await audit(q, ctx, 'coach.routine', 'member', id, { routine: docId });
  if (!old) await tell(q, ctx, id, 'training', `Rutinitas baru dari ${ctx.me.name}`, `${data.name}, ${data.items.length} gerakan. Buka Latihan, Rutinitas.`); return { ok: true };
}
export async function removeRoutine(q, ctx, id, docId) {
  await allowed(q, ctx, id); const r = await q.one("update training_doc set data = null, deleted = true, updated_at = $3, rev = nextval('training_rev') where member_id = $1 and kind = 'routine' and id = $2 and not deleted and data->>'folder' = $4 returning 1", [id, docId, ctx.now, FOLDER]);
  if (!r) throw new Reject(404, 'not_found', 'Rutinitas tidak ditemukan.'); await audit(q, ctx, 'coach.routine_removed', 'member', id, { routine: docId }); return { ok: true };
}
/** Latihan yang dicatat coach. Nama coach diisi server. Kiriman ulang dari coach yang sama memperbarui isinya, karena jawaban pertama bisa hilang di jalan. */
export async function saveWorkout(q, ctx, id, docId, data) {
  await allowed(q, ctx, id); if (Date.parse(data.endedAt) > +ctx.now + 3e5) throw new Reject(422, 'bad_time', 'Waktu latihan ada di masa depan. Cek jam di ponsel Anda.');
  const old = await q.one("select data, deleted from training_doc where member_id = $1 and kind = 'workout' and id = $2", [id, docId]), next = { ...data, coach: ctx.me.name, coachId: ctx.me.id };
  if (old?.deleted) return { ok: true, duplicate: true }; if (old && (old.data.coachId !== ctx.me.id || +ctx.now - Date.parse(old.data.endedAt) > 864e5)) throw new Reject(409, 'exists', 'Latihan ini sudah tersimpan dan tidak bisa diubah lagi.');
  await put(q, ctx, id, 'workout', docId, next); if (old) { await audit(q, ctx, 'coach.workout_updated', 'member', id, { workout: docId }); return { ok: true, duplicate: true }; } await audit(q, ctx, 'coach.workout', 'member', id, { workout: docId });
  await tell(q, ctx, id, 'training', 'Latihan Anda sudah dicatat', `${data.name} bersama ${ctx.me.name}. Lihat di Progres, Riwayat.`); return { ok: true };
}
const put = (q, ctx, id, kind, docId, data) => q.query("insert into training_doc (gym_id, member_id, kind, id, data, deleted, updated_at) values ($1,$2,$3,$4,$5,false,$6) on conflict (gym_id, member_id, kind, id) do update set data = excluded.data, updated_at = greatest(training_doc.updated_at, excluded.updated_at), rev = nextval('training_rev')", [ctx.gym.id, id, kind, docId, data, ctx.now]);
export const routineBody = KINDS.routine, workoutBody = KINDS.workout;
