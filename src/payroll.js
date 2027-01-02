import { z } from 'zod';
import { Reject, storable } from './util.js';
import { audit } from './billing.js';

const rp = z.number().int().min(0).max(1e9);
export const month = z.string().regex(/^20\d\d-(0[1-9]|1[0-2])$/, 'Bulan tidak valid.');
export const schemeBody = z.strictObject({ month, base: rp, daily: rp, perSession: rp });
export const adjustBody = z.strictObject({ accountId: z.uuid(), month, key: z.string().min(8).max(80), amount: z.number().int().min(-1e9).max(1e9).refine(x => x !== 0, 'Jumlah tidak boleh nol.'), reason: z.string().trim().min(3).max(200).refine(storable, 'Ada karakter yang tidak didukung.') });
export const approveBody = z.strictObject({ accountId: z.uuid(), month, total: z.number().int() });

const first = m => m + '-01', nextMonth = m => { const d = new Date(first(m) + 'T00:00:00Z'); d.setUTCMonth(d.getUTCMonth() + 1); return d.toISOString().slice(0, 10); };
const notFuture = (ctx, m) => { if (m > ctx.today.slice(0, 7)) throw new Reject(422, 'future', 'Bulan itu belum mulai.'); };
/** Karyawannya dikunci, jadi dua persetujuan atau koreksi tidak berjalan bersamaan. */
async function employee(q, id) { const a = await q.one("select id, name, role from account where id = $1 and role in ('admin', 'trainer') for update", [id]); if (!a) throw new Reject(404, 'not_found', 'Karyawan tidak ditemukan.'); return a; }
const slipOf = (q, id, m) => q.one('select * from payslip where account_id = $1 and month = $2', [id, first(m)]);
const notPaid = async (q, id, m) => { if (await slipOf(q, id, m)) throw new Reject(409, 'locked', 'Gaji bulan ini sudah disetujui dan terkunci. Koreksi dicatat di bulan berikutnya.'); };

/** Milik bulan itu, atau milik bulan yang slipnya sudah disetujui tetapi baru disahkan setelahnya. Bulan lama tanpa slip tidak ikut. */
const DUE = d => `(${d} >= $1::date and ${d} < $2::date or ${d} < $1::date and exists (select 1 from payslip s where s.account_id = a.id and s.month = date_trunc('month', ${d})::date))`;
const DAY = '(lower(e.during) at time zone $3)::date';
const SESSION = `from event e join booking k on k.event_id = e.id where e.kind = 'pt' and e.trainer_id = a.id and k.status = 'attended' and k.payslip_id is null and ${DUE(DAY)}`;
// Dua kali absen di hari yang sama tetap satu hari, termasuk bila salah satunya sudah dibayar.
const WORK = `from attendance t where t.account_id = a.id and t.payslip_id is null and ${DUE('t.work_on')}`, PAID_DAY = 'not exists (select 1 from attendance o where o.account_id = a.id and o.work_on = t.work_on and o.payslip_id is not null)';
const params = (ctx, m) => [first(m), nextMonth(m), ctx.gym.timezone];

/** Tanggal berhentinya tidak dicatat, jadi gaji pokok karyawan nonaktif tidak dihitung otomatis. Haknya di bulan terakhir ditambahkan pemilik sebagai bonus. */
async function rows(q, ctx, m, id = null) {
  const free = ctx.gym.rules.freeCommission, l = await q.rows(`select a.id, a.name, a.role, a.active, p.account_id is not null as has_scheme, case when a.active then coalesce(p.base, 0) else 0 end::float8 as base, coalesce(p.base, 0)::float8 as scheme_base, to_char(p.starts, 'YYYY-MM') as scheme_from, coalesce(p.daily, 0)::float8 as daily, coalesce(p.per_session, 0)::float8 as per_session,
    (select count(distinct t.work_on)::int ${WORK} and t.status in ('ok', 'approved') and (t.out_at is not null or t.missed) and ${PAID_DAY}) as days, (select count(*)::int ${WORK} and (t.status = 'review' or t.status = 'ok' and t.out_at is null and not t.missed)) as days_open,
    (select count(*)::int ${SESSION} and k.review in ('confirmed', 'approved') and k.quota_kind is distinct from 'free') as sessions, (select count(*)::int ${SESSION} and k.review in ('confirmed', 'approved') and k.quota_kind = 'free') as free_sessions, (select count(*)::int ${SESSION} and (k.review is null or k.review = 'disputed')) as sessions_open,
    coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'amount', j.amount, 'reason', j.reason) order by j.created_at, j.amount desc, j.id) from pay_adjust j where j.account_id = a.id and j.month = $1::date), '[]') as adjust
    from account a left join lateral (select * from pay_scheme s where s.account_id = a.id and s.starts <= $1::date order by s.starts desc limit 1) p on true where a.role in ('admin', 'trainer') and ($4::uuid is null or a.id = $4) order by a.name`, [...params(ctx, m), id]);
  return l.map(x => { const per_free = Math.round(x.per_session * free / 100); return { ...x, per_free, total: x.base + x.days * x.daily + x.sessions * x.per_session + x.free_sessions * per_free + x.adjust.reduce((n, j) => n + j.amount, 0) }; });
}
const SLIP = `s.id, s.account_id, a.name, a.role, to_char(s.month, 'YYYY-MM') as month, s.base::float8 as base, s.days, s.daily::float8 as daily, s.sessions, s.per_session::float8 as per_session, s.free_sessions, s.per_free::float8 as per_free, s.adjust, s.total::float8 as total, s.approved_at, b.name as approved_by`, JOIN = 'from payslip s join account a on a.id = s.account_id left join account b on b.id = s.approved_by';

/** Rekap sebulan: slip yang sudah disetujui apa adanya, sisanya dihitung dari catatan terbaru. */
export async function recap(q, ctx, m) {
  const slips = new Map((await q.rows(`select ${SLIP} ${JOIN} where s.month = $1`, [first(m)])).map(s => [s.account_id, s])), list = await rows(q, ctx, m);
  return { month: m, running: m === ctx.today.slice(0, 7), freeCommission: ctx.gym.rules.freeCommission,
    people: list.map(x => { const s = slips.get(x.id); return s ? { ...s, id: x.id, slip: s.id, approved: true } : { ...x, approved: false }; }).filter(x => x.approved || x.active || x.days || x.sessions || x.free_sessions || x.days_open || x.sessions_open || x.adjust.length) };
}
export async function setScheme(q, ctx, id, b) {
  notFuture(ctx, b.month); const a = await employee(q, id); await notPaid(q, id, b.month); if (a.role !== 'trainer' && b.perSession) throw new Reject(422, 'not_trainer', 'Komisi sesi hanya untuk coach.'); const old = await q.one('select base::float8 as base, daily::float8 as daily, per_session::float8 as "perSession" from pay_scheme where account_id = $1 and starts <= $2 order by starts desc limit 1', [id, first(b.month)]);
  await q.query('insert into pay_scheme (gym_id, account_id, starts, base, daily, per_session, updated_at) values ($1,$2,$3,$4,$5,$6,$7) on conflict (gym_id, account_id, starts) do update set base = excluded.base, daily = excluded.daily, per_session = excluded.per_session, updated_at = excluded.updated_at', [ctx.gym.id, id, first(b.month), b.base, b.daily, b.perSession, ctx.now]);
  await audit(q, ctx, 'pay.scheme', 'account', id, { from: old, to: b }); return { ok: true };
}
export async function addAdjust(q, ctx, b) {
  notFuture(ctx, b.month); await employee(q, b.accountId); await notPaid(q, b.accountId, b.month); const same = await q.one("select id, amount::float8 as amount, reason, to_char(month, 'YYYY-MM') as m from pay_adjust where account_id = $1 and key = $2", [b.accountId, b.key]); // dikirim ulang karena jawabannya hilang
  if (same) { if (same.amount !== b.amount || same.reason !== b.reason || same.m !== b.month) throw new Reject(409, 'saved', 'Isian sebelumnya ternyata sudah tersimpan. Periksa daftarnya dulu.'); return { id: same.id }; }
  if ((await q.one('select count(*)::int as n from pay_adjust where account_id = $1 and month = $2', [b.accountId, first(b.month)])).n >= 30) throw new Reject(422, 'too_many', 'Paling banyak 30 bonus dan potongan dalam sebulan.');
  const r = await q.one('insert into pay_adjust (gym_id, account_id, month, amount, reason, key, created_by, created_at) values ($1,$2,$3,$4,$5,$6,$7,$8) returning id', [ctx.gym.id, b.accountId, first(b.month), b.amount, b.reason, b.key, ctx.actorId, ctx.now]); await audit(q, ctx, 'pay.adjust', 'account', b.accountId, { month: b.month, amount: b.amount, reason: b.reason }); return r;
}
export async function dropAdjust(q, ctx, id) {
  const j = await q.one("select *, to_char(month, 'YYYY-MM') as m from pay_adjust where id = $1", [id]); if (!j) throw new Reject(404, 'not_found', 'Bonus atau potongan tidak ditemukan.'); await employee(q, j.account_id); await notPaid(q, j.account_id, j.m);
  await q.query('delete from pay_adjust where id = $1', [id]); await audit(q, ctx, 'pay.adjust_drop', 'account', j.account_id, { month: j.m, amount: Number(j.amount), reason: j.reason }); return { ok: true };
}
/** `total` adalah angka yang dilihat pemilik. Bila catatannya sudah berubah sejak itu, persetujuan ditolak. */
export async function approve(q, ctx, { accountId, month: m, total }) {
  notFuture(ctx, m); await employee(q, accountId); await notPaid(q, accountId, m);
  // Dikunci dulu baru dihitung, supaya kehadiran atau keputusan yang masuk bersamaan tidak terlewat di antara keduanya.
  const p = [...params(ctx, m), accountId], books = await q.rows(`select k.id from account a join event e on e.trainer_id = a.id and e.kind = 'pt' join booking k on k.event_id = e.id where a.id = $4 and k.status = 'attended' and k.payslip_id is null and ${DUE(DAY)} order by k.id for update of k`, p);
  const works = await q.rows(`select t.id from account a join attendance t on t.account_id = a.id where a.id = $3 and t.payslip_id is null and ${DUE('t.work_on')} order by t.id for update of t`, [p[0], p[1], accountId]);
  const [x] = await rows(q, ctx, m, accountId); if (!x.has_scheme) throw new Reject(422, 'no_scheme', `Skema gaji ${x.name} belum diisi untuk bulan ini.`); if (x.total !== total) throw new Reject(409, 'changed', 'Hitungannya baru saja berubah. Periksa lagi sebelum menyetujui.'); if (x.total < 0) throw new Reject(422, 'negative', 'Potongan lebih besar dari gajinya.');
  const s = await q.one('insert into payslip (gym_id, account_id, month, base, days, daily, sessions, per_session, free_sessions, per_free, adjust, total, approved_by, approved_at) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) returning id',
    [ctx.gym.id, accountId, first(m), x.base, x.days, x.daily, x.sessions, x.per_session, x.free_sessions, x.per_free, JSON.stringify(x.adjust.map(({ amount, reason }) => ({ amount, reason }))), x.total, ctx.actorId, ctx.now]);
  await q.query("update booking set payslip_id = $1 where id = any($2) and review in ('confirmed', 'approved')", [s.id, books.map(k => k.id)]); await q.query("update attendance set payslip_id = $1 where id = any($2) and status in ('ok', 'approved') and (out_at is not null or missed)", [s.id, works.map(k => k.id)]);
  await audit(q, ctx, 'pay.approve', 'payslip', s.id, { accountId, month: m, total: x.total }); return { id: s.id };
}
export const mySlips = (q, ctx) => q.rows(`select ${SLIP} ${JOIN} where s.account_id = $1 order by s.month desc limit 60`, [ctx.me.id]);
