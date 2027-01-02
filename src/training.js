import { z } from 'zod';
import { lockMember } from './billing.js';
import { hasConsent } from './members.js';
import { storable } from './util.js';

export const EQUIPMENT = ['Barbell', 'Dumbbell', 'Kettlebell', 'Cable machine', 'Smith machine', 'Leg press', 'Lat pulldown', 'Chest press', 'Treadmill', 'Sepeda statis', 'Rowing machine', 'Elliptical'];
const MUSCLES = ['Dada', 'Bahu', 'Bisep', 'Trisep', 'Perut', 'Punggung', 'Punggung bawah', 'Glute', 'Paha depan', 'Paha belakang', 'Betis'];
const PATTERNS = ['squat', 'legpress', 'lunge', 'hinge', 'thrust', 'calf', 'bench', 'pushup', 'press', 'raise', 'pulldown', 'row', 'curl', 'pushdown', 'plank', 'crunch'];
const text = (n, min = 1) => z.string().trim().min(min).max(n).refine(storable, 'Ada karakter yang tidak didukung.'), num = (a, b) => z.number().min(a).max(b), int = (a, b) => z.number().int().min(a).max(b), cm = num(10, 250).optional();
const exercise = text(40), name = text(40), rest = int(0, 900).optional(), days = z.array(int(0, 6)).max(7).default([]);
const set = z.strictObject({ type: z.enum(['N', 'P', 'D', 'G']).default('N'), kg: num(0, 600).default(0), reps: int(0, 3600), rir: int(0, 10).optional() });
export const KINDS = {
  workout: z.strictObject({
    name, startedAt: z.iso.datetime(), endedAt: z.iso.datetime(), outside: z.boolean().default(false), light: z.boolean().default(false),
    items: z.array(z.strictObject({ exercise, unit: z.enum(['repetisi', 'detik', 'menit']), note: text(120).optional(), superset: z.boolean().default(false), sets: z.array(set).min(1).max(40) })).min(1).max(40),
  }).refine(w => { const d = Date.parse(w.endedAt) - Date.parse(w.startedAt); return d >= 0 && d <= 864e5; }, 'Durasi latihan tidak masuk akal.'),
  routine: z.strictObject({ name, folder: text(20).default('Mandiri'), days, items: z.array(z.strictObject({ exercise, sets: int(1, 20), reps: int(1, 3600), rest })).min(1).max(40) }),
  exercise: z.strictObject({ name: exercise, equipment: z.enum(['Tanpa alat', ...EQUIPMENT]), muscle: z.enum(MUSCLES), pattern: z.enum(PATTERNS), startKg: num(0, 300).default(0) }),
  measure: z.strictObject({ on: z.iso.date(), weight: num(20, 350).optional(), waist: cm, hip: cm, chest: cm, arm: cm, thigh: cm, neck: cm }).refine(m => Object.keys(m).length > 1, 'Isi minimal satu ukuran.'),
  food: z.strictObject({ on: z.iso.date(), meal: z.enum(['Sarapan', 'Siang', 'Malam', 'Camilan']), name: text(80), serving: text(40).optional(), qty: num(0.05, 50), kcal: num(0, 5000), protein: num(0, 500), carbs: num(0, 1000), fat: num(0, 500), source: z.enum(['daftar', 'scan', 'sendiri']) }),
  water: z.strictObject({ on: z.iso.date(), glasses: int(0, 30) }),
  prefs: z.strictObject({
    goal: z.enum(['otot', 'kuat', 'kurus', 'sehat']).optional(), level: int(1, 3).optional(), heightCm: num(80, 250).optional(), injury: z.array(z.enum(['lutut', 'punggung', 'bahu'])).max(3).optional(),
    rir: z.boolean().optional(), autoRest: z.boolean().optional(), restCompound: rest, restIsolation: rest, favorites: z.array(exercise).max(200).optional(), hidden: z.array(exercise).max(200).optional(),
    nutrition: z.strictObject({ kcal: int(800, 8000), protein: int(0, 500), carbs: int(0, 2000), fat: int(0, 400), manual: z.boolean().default(false) }).optional(),
    welcomed: z.boolean().optional(), targetKg: num(20, 350).optional(), healthUpTo: z.iso.datetime().optional(), // batas berat badan dari Health Connect yang sudah diproses
    quiz: z.strictObject({ on: z.iso.date(), goal: z.enum(['kurus', 'otot', 'sehat', 'pulih']), obstacle: z.enum(['waktu', 'bingung', 'bosan', 'makan']), cardio: z.enum(['ya', 'sedikit', 'tidak']), time: z.enum(['pagi', 'siang', 'malam', 'bebas']), days: int(2, 5), minutes: int(30, 90), priority: z.enum(MUSCLES).optional() }).optional(),
    remind: z.strictObject({ workout: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/).nullable(), due: z.boolean(), booking: z.boolean().optional(), rest: z.boolean() }).optional(),
    plan: z.strictObject({ startedOn: z.iso.date(), weeks: int(2, 16), progressive: z.boolean(), deload: z.boolean() }).optional(),
  }),
};
/** Pengaturan dikirim per field. Null berarti field itu dihapus, dan field yang tidak dikirim tidak berubah. */
const PREFS_PATCH = z.strictObject(Object.fromEntries(Object.entries(KINDS.prefs.shape).map(([k, v]) => [k, v.nullable()])));
/** Data kesehatan, hanya disimpan setelah member mengizinkan dan dihapus saat izinnya dicabut. */
const HEALTH_PREFS = ['heightCm', 'injury', 'nutrition', 'targetKg', 'healthUpTo'], HEALTH_KINDS = ['measure', 'food', 'water'];
const change = z.strictObject({ kind: z.enum(Object.keys(KINDS)), id: z.uuid(), updatedAt: z.iso.datetime(), deleted: z.boolean().default(false), data: z.unknown().optional() });
export const syncBody = z.strictObject({ since: int(0, Number.MAX_SAFE_INTEGER).default(0), changes: z.array(z.unknown()).max(100).default([]), healthEpoch: int(0, Number.MAX_SAFE_INTEGER).default(0) });
const PAGE = 500;
/**
 * Berubah setiap kali izin data kesehatan dicabut. Ponsel mengirim nilai yang terakhir ia ketahui. Bila berbeda, catatan kesehatannya
 * berasal dari sebelum pencabutan dan tidak diterima, walaupun izinnya sudah diberikan lagi. Jam ponsel tidak dipakai karena bisa salah.
 */
export const healthEpoch = async (q, memberId) => (await q.one("select coalesce(max(id), 0)::bigint as n from consent where member_id = $1 and kind = 'health' and not granted", [memberId])).n;

/**
 * Kirim perubahan dan ambil yang baru dalam satu panggilan. Perubahan terakhir menang (pengaturan digabung per field), dan jam ponsel yang terlalu maju
 * dipotong ke jam server. Satu catatan yang ditolak tidak menggagalkan catatan lain.
 */
export async function sync(q, ctx, { since, changes, healthEpoch: known }) {
  const mId = ctx.member.id; await lockMember(q, mId); // satu antrean per member, supaya urutan rev tidak meloncat
  const epoch = await healthEpoch(q, mId);
  const health = await hasConsent(q, mId, 'health'), rejected = [], lost = [];
  for (const raw of changes) {
    const c = change.safeParse(raw), ref = { kind: raw?.kind, id: raw?.id };
    if (!c.success) { rejected.push({ ...ref, error: 'invalid', message: 'Catatan tidak valid.' }); continue; }
    const d = c.data, allowed = health && known === epoch; let body = null;
    if (!d.deleted) {
      const p = (d.kind === 'prefs' ? PREFS_PATCH : KINDS[d.kind]).safeParse(d.data); if (!p.success) { rejected.push({ ...ref, error: 'invalid', message: 'Catatan tidak valid: ' + (p.error.issues[0].path.join('.') || p.error.issues[0].message) }); continue; }
      body = p.data; if (!allowed && HEALTH_KINDS.includes(d.kind)) { rejected.push({ ...ref, error: 'no_consent', message: 'Izinkan pencatatan data kesehatan dulu di menu Privasi.' }); continue; }
    }
    const at = new Date(Math.min(Date.parse(d.updatedAt), +ctx.now));
    if (d.kind === 'prefs' && body) {
      if (!allowed) for (const k of HEALTH_PREFS) delete body[k]; // sisanya tetap disimpan, dan ponsel menerima versi tanpa data kesehatan
      const gone = Object.keys(body).filter(k => body[k] === null), keep = Object.fromEntries(Object.entries(body).filter(([, v]) => v !== null));
      await q.query(`insert into training_doc (gym_id, member_id, kind, id, data, deleted, updated_at) values ($1,$2,'prefs',$3,$4,false,$5)
        on conflict (gym_id, member_id, kind, id) do update set data = (coalesce(training_doc.data, '{}'::jsonb) - $6::text[]) || excluded.data, deleted = false,
        updated_at = greatest(training_doc.updated_at, excluded.updated_at), rev = nextval('training_rev')`, [ctx.gym.id, mId, d.id, keep, at, gone]);
      continue;
    }
    const saved = await q.one(`insert into training_doc (gym_id, member_id, kind, id, data, deleted, updated_at) values ($1,$2,$3,$4,$5,$6,$7)
      on conflict (gym_id, member_id, kind, id) do update set data = excluded.data, deleted = excluded.deleted, updated_at = excluded.updated_at, rev = nextval('training_rev')
      where training_doc.updated_at < excluded.updated_at returning 1`, [ctx.gym.id, mId, d.kind, d.id, body, d.deleted, at]);
    if (!saved) lost.push(d.id); // server punya versi yang lebih baru, kirim balik supaya ponsel ikut
    else if (d.kind === 'routine' && d.deleted) await q.query('delete from routine_share where member_id = $1 and routine_id = $2', [mId, d.id]); // kodenya tidak dipakai lagi (membaca kode juga memeriksa rutinitasnya)
  }
  const COLS = 'select kind, id, data, deleted, updated_at as "updatedAt", rev from training_doc where member_id = $1';
  const docs = await q.rows(COLS + ' and rev > $2 order by rev limit $3', [mId, since, PAGE]), old = lost.length ? await q.rows(COLS + ' and rev <= $2 and id = any($3)', [mId, since, lost]) : [];
  return { docs: [...old, ...docs].map(({ rev, ...d }) => d), cursor: docs.at(-1)?.rev ?? since, more: docs.length === PAGE, rejected, healthEpoch: epoch };
}

/** Dipanggil saat izin data kesehatan dicabut. Ponsel menerima tanda hapus saat sinkronisasi berikutnya. */
export async function wipeHealth(q, memberId, now) {
  await q.query("update training_doc set data = null, deleted = true, updated_at = $2, rev = nextval('training_rev') where member_id = $1 and kind = any($3) and not deleted", [memberId, now, HEALTH_KINDS]);
  await q.query("update training_doc set data = data - $3::text[], updated_at = $2, rev = nextval('training_rev') where member_id = $1 and kind = 'prefs' and data ?| $3::text[]", [memberId, now, HEALTH_PREFS]);
}
export const equipment = (q, branches) => q.rows("select branch_id as \"branchId\", equipment, status from branch_equipment where status <> 'ada' and ($1::uuid[] is null or branch_id = any($1))", [branches]);
export const equipmentBody = z.strictObject({ equipment: z.enum(EQUIPMENT), status: z.enum(['ada', 'perbaikan', 'tidak_ada']) });
