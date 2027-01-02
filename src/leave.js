import { z } from 'zod';
import { Reject, storable } from './util.js';
import { audit } from './billing.js';
import { tell } from './notices.js';
import { cancelEvent, editEvent, freeCoaches, sessionsIn, spanOf, when } from './calendar.js';

const day = z.iso.date(), time = z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/, 'Jam ditulis seperti 18:30.'), MAX_DAYS = 31;
const range = { from: day, to: day, start: time.optional(), end: time.optional() };
const valid = s => s.refine(b => b.to >= b.from, 'Tanggal selesai harus sama atau setelah tanggal mulai.').refine(b => Date.parse(b.to) - Date.parse(b.from) < MAX_DAYS * 864e5, `Satu pengajuan paling lama ${MAX_DAYS} hari.`)
  .refine(b => !b.start === !b.end && (!b.start || b.from === b.to && b.end > b.start), 'Cuti per jam berlaku untuk satu hari, dan jam selesai harus setelah jam mulai.');
export const planBody = z.array(z.discriminatedUnion('action', [
  z.strictObject({ eventId: z.uuid(), action: z.literal('swap'), trainerId: z.uuid() }), z.strictObject({ eventId: z.uuid(), action: z.literal('move'), date: day, start: time }), z.strictObject({ eventId: z.uuid(), action: z.literal('cancel') }),
])).max(300).refine(l => new Set(l.map(x => x.eventId)).size === l.length, 'Satu jadwal hanya punya satu penyelesaian.');
export const rangeBody = valid(z.strictObject(range));
export const leaveBody = valid(z.strictObject({ ...range, reason: z.string().trim().min(3, 'Isi alasan cuti.').max(200).refine(storable, 'Ada karakter yang tidak didukung.'), plan: planBody.default([]) }));

const COLS = 'l.id, l.account_id, a.name, a.role, lower(l.during) as start, upper(l.during) as ends, l.full_day, l.reason, l.status, l.requested_at, l.decided_at, l.note', FROM = 'from leave_request l join account a on a.id = l.account_id';
const overlap = (a, b) => a.start < b.ends && b.start < a.ends;

async function read(q, ctx, b) {
  const r = b.start ? { start: (await spanOf(q, ctx, b.from, b.start)).start, ends: (await spanOf(q, ctx, b.from, b.end)).start } : { start: (await spanOf(q, ctx, b.from, '00:00')).start, ends: (await spanOf(q, ctx, new Date(Date.parse(b.to) + 864e5).toISOString().slice(0, 10), '00:00')).start };
  if (r.ends <= ctx.now) throw new Reject(422, 'past', 'Waktu cuti sudah lewat.'); return r;
}
/** Jadwal yang terdampak dan coach yang kosong di jam itu. */
async function affected(q, ctx, accountId, r) {
  const l = await sessionsIn(q, ctx, accountId, r.start, r.ends), free = await freeCoaches(q, ctx, l.map(e => e.id)); return l.map(e => ({ ...e, coaches: free.get(e.id) ?? [] }));
}
/** Setiap jadwal harus punya penyelesaian yang masih bisa dilakukan. Yang sudah dibatalkan sejak pengajuan dibuang dari rencana. */
async function check(q, ctx, accountId, r, plan) {
  const list = await affected(q, ctx, accountId, r), todo = list.map(e => ({ e, p: plan.find(p => p.eventId === e.id) })), none = todo.filter(x => !x.p), at = e => `${e.name}, ${when(ctx, e.start)}`;
  if (none.length) throw new Reject(409, 'need_plan', `${none.length} jadwal belum punya penyelesaian: ${none.slice(0, 3).map(x => at(x.e)).join('; ')}${none.length > 3 ? ', dan lainnya' : ''}.`, { eventIds: none.map(x => x.e.id) });
  const no = (e, why) => new Reject(409, 'bad_plan', `${at(e)}: ${why}`, { eventIds: [e.id] }), moved = [];
  for (const { e, p } of todo) {
    if (p.action === 'swap' && !e.coaches.some(c => c.id === p.trainerId)) throw no(e, 'coach pengganti sudah punya jadwal atau tidak bertugas di cabang itu.'); if (p.action !== 'move') continue;
    const start = (await spanOf(q, ctx, p.date, p.start)).start, to = { start, ends: new Date(+start + (e.ends - e.start)) };
    if (to.start <= ctx.now) throw no(e, 'waktu barunya sudah lewat.'); if (overlap(to, r)) throw no(e, 'waktu barunya masih di dalam cuti.'); if (moved.some(m => overlap(m, to))) throw no(e, 'waktu barunya sama dengan jadwal lain di pengajuan ini.');
    if (await q.one("select 1 from event where id <> $1 and status = 'planned' and during && tstzrange($2::timestamptz, $3::timestamptz) and (trainer_id = $4 or room_id = $5)", [e.id, to.start, to.ends, accountId, e.room_id])) throw no(e, 'coach atau ruangnya sudah terisi di waktu baru.');
    if (e.kind === 'pt' && await q.one("select 1 from booking k join booking o on o.member_id = k.member_id and o.id <> k.id and o.status not in ('cancelled', 'moved') and o.during && tstzrange($2::timestamptz, $3::timestamptz) where k.event_id = $1 and k.status = 'booked'", [e.id, to.start, to.ends])) throw no(e, 'member sudah punya jadwal lain di waktu baru.');
    if (await q.one("select 1 from leave_request where account_id = $1 and status in ('pending', 'approved') and during && tstzrange($2::timestamptz, $3::timestamptz)", [accountId, to.start, to.ends])) throw no(e, 'waktu barunya masih di dalam cuti.'); moved.push(to);
  }
  return todo;
}
const inform = async (q, ctx, events, title, body) => { for (const e of events) for (const k of await q.rows("select member_id from booking where event_id = $1 and status = 'booked' order by member_id", [e.id])) await tell(q, ctx, k.member_id, 'schedule', title, `${e.name}, ${when(ctx, e.start)}. ${body}`); };
/** Akun dikunci, supaya jadwal baru dan cuti tidak disimpan bersamaan. */
const lockAccount = (q, id) => q.one('select id, name, role, active from account where id = $1 for update', [id]);

export async function preview(q, ctx, b) { const r = await read(q, ctx, b); return { ...r, events: await affected(q, ctx, ctx.me.id, r) }; }
export async function request(q, ctx, b) {
  const r = await read(q, ctx, b); await lockAccount(q, ctx.me.id);
  if (await q.one("select 1 from leave_request where account_id = $1 and status in ('pending', 'approved') and during && tstzrange($2::timestamptz, $3::timestamptz)", [ctx.me.id, r.start, r.ends])) throw new Reject(409, 'leave_overlap', 'Anda sudah mengajukan cuti di waktu itu.');
  const todo = await check(q, ctx, ctx.me.id, r, b.plan), l = await q.one('insert into leave_request (gym_id, account_id, during, full_day, reason, plan, requested_at) values ($1, $2, tstzrange($3::timestamptz, $4::timestamptz), $5, $6, $7, $8) returning id, status', [ctx.gym.id, ctx.me.id, r.start, r.ends, !b.start, b.reason, JSON.stringify(todo.map(x => x.p)), ctx.now]);
  await inform(q, ctx, todo.map(x => x.e), `${ctx.me.name} mengajukan cuti`, 'Jadwal ini bisa berubah bila cutinya disetujui. Anda akan diberi tahu.'); await audit(q, ctx, 'leave.request', 'leave', l.id, { from: b.from, to: b.to, events: todo.length }); return l;
}
export const mine = (q, ctx) => q.rows(`select ${COLS} ${FROM} where l.account_id = $1 order by l.during desc limit 50`, [ctx.me.id]);
export const list = q => q.rows(`select ${COLS} ${FROM} where l.status <> 'pending' order by l.during desc limit 100`);
export async function pending(q, ctx) {
  const l = await q.rows(`select ${COLS}, l.plan, array(select b.name from account_branch x join branch b on b.id = x.branch_id where x.account_id = l.account_id order by b.name) as branches ${FROM} where l.status = 'pending' order by l.during limit 50`);
  for (const x of l) x.events = await affected(q, ctx, x.account_id, x); return l;
}

const locked = async (q, id) => { const l = await q.one('select *, lower(during) as start, upper(during) as ends from leave_request where id = $1 for update', [id]); if (!l) throw new Reject(404, 'not_found', 'Cuti tidak ditemukan.'); return l; };
const STAY = 'Jadwal Anda tidak berubah.';
/** Pemilik boleh mengganti penyelesaian jadwalnya saat menyetujui. */
export async function decide(q, ctx, id, { approve, note, plan }) {
  const l = await locked(q, id); if (l.status !== 'pending') throw new Reject(409, 'decided', 'Pengajuan ini sudah diputuskan atau dibatalkan.'); const a = await lockAccount(q, l.account_id); let done = l.plan; const warnings = [];
  if (approve) {
    const todo = await check(q, ctx, a.id, l, plan ?? l.plan); done = todo.map(x => x.p);
    for (const { e, p } of todo) {
      try { const r = p.action === 'cancel' ? await cancelEvent(q, ctx, e.id, { reason: 'Coach sedang cuti.', series: false }) : await editEvent(q, ctx, e.id, p.action === 'swap' ? { trainerId: p.trainerId } : { date: p.date, start: p.start }); if (r.released) warnings.push(`${e.name}: ${r.released} peserta dilepas karena tidak bisa ikut di waktu baru. Kuotanya kembali.`); warnings.push(...r.warnings ?? []); }
      catch (x) { if (x instanceof Reject) throw new Reject(409, 'bad_plan', `${e.name}, ${when(ctx, e.start)}: ${x.message}`, { eventIds: [e.id] }); throw x; }
    }
    if (a.role === 'trainer') await closeTime(q, ctx, l);
  } else await inform(q, ctx, await sessionsIn(q, ctx, a.id, l.start, l.ends), `${a.name} tidak jadi cuti`, STAY);
  await q.query('update leave_request set status = $2, plan = $3, decided_by = $4, decided_at = $5, note = $6 where id = $1', [id, approve ? 'approved' : 'rejected', JSON.stringify(done), ctx.actorId, ctx.now, note ?? null]);
  await audit(q, ctx, approve ? 'leave.approve' : 'leave.reject', 'leave', id, { note: note ?? null, plan: done }); return { ok: true, changed: approve ? done.length : 0, warnings: warnings.slice(0, 10) };
}
/** Sisa waktu cuti ditutup di kalender. Bagian yang sudah ditutup admin, misalnya untuk rapat, dilewati. */
const closeTime = (q, ctx, l) => q.query(`insert into event (gym_id, kind, name, branch_id, trainer_id, during, created_by, created_at, leave_id)
  select $1, 'block', 'Cuti', (select branch_id from account_branch where account_id = $2 order by branch_id limit 1), $2, r, $3, $4, $5
  from unnest(tstzmultirange(tstzrange(greatest($6::timestamptz, $4::timestamptz), $7::timestamptz)) - coalesce((select range_agg(during) from event where trainer_id = $2 and status = 'planned' and during && tstzrange($6::timestamptz, $7::timestamptz)), '{}'::tstzmultirange)) r where $7::timestamptz > $4::timestamptz`,
[ctx.gym.id, l.account_id, ctx.actorId, ctx.now, l.id, l.start, l.ends]);

/** Dibatalkan pemohon atau pemilik. Cuti yang sudah berjalan diakhiri sekarang. Jadwal yang telanjur dipindah tidak kembali. */
export async function cancel(q, ctx, id) {
  const l = await locked(q, id); if (ctx.me.role !== 'owner' && l.account_id !== ctx.me.id) throw new Reject(404, 'not_found', 'Cuti tidak ditemukan.');
  if (!['pending', 'approved'].includes(l.status)) throw new Reject(409, 'decided', 'Pengajuan ini sudah ditolak atau dibatalkan.'); const a = await lockAccount(q, l.account_id), running = l.status === 'approved' && l.start < ctx.now;
  if (running && l.ends <= ctx.now) throw new Reject(409, 'past', 'Cuti ini sudah selesai.');
  if (l.status === 'pending') await inform(q, ctx, await sessionsIn(q, ctx, a.id, l.start, l.ends), `${a.name} tidak jadi cuti`, STAY);
  await q.query("update event set status = 'cancelled', cancel_reason = 'Cuti dibatalkan' where leave_id = $1 and status = 'planned' and lower(during) >= $2", [id, ctx.now]); await q.query("update event set during = tstzrange(lower(during), $2::timestamptz) where leave_id = $1 and status = 'planned' and upper(during) > $2", [id, ctx.now]);
  if (running) await q.query('update leave_request set during = tstzrange(lower(during), $2::timestamptz) where id = $1', [id, ctx.now]); else await q.query("update leave_request set status = 'cancelled' where id = $1", [id]);
  await audit(q, ctx, running ? 'leave.end' : 'leave.cancel', 'leave', id, { from: l.status }); return { ok: true, ended: running };
}
