import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { Reject, localDate, storable } from './util.js';
import { audit, lockMember, lots } from './billing.js';
import { dateText, tell } from './notices.js';

/** Nilai awal. Pemilik bisa mengubahnya di menu Aturan. */
export const CALENDAR_RULES = { sessionMinutes: 60, classQuota: 'quota', bookAheadDays: 30 };
export const calendarRules = { sessionMinutes: z.number().int().min(15).max(240), classQuota: z.enum(['quota', 'free']), bookAheadDays: z.number().int().min(1).max(180) };

const id = z.uuid(), text = (n, min = 1) => z.string().trim().min(min).max(n).refine(storable, 'Ada karakter yang tidak didukung.'), time = z.string().regex(/^([01][0-9]|2[0-3]):[0-5][0-9]$/, 'Jam ditulis seperti 18:30.'), day = z.iso.date(), minutes = z.number().int().min(15).max(480);
export const body = {
  room: z.strictObject({ branchId: id, name: text(40, 2) }), roomEdit: z.strictObject({ name: text(40, 2).optional(), active: z.boolean().optional() }).refine(x => Object.keys(x).length, 'Tidak ada yang diubah.'),
  hours: z.strictObject({ hours: z.array(z.strictObject({ weekday: z.number().int().min(0).max(6), branchId: id, start: time, end: time }).refine(h => h.end > h.start, 'Jam selesai harus setelah jam mulai.')).max(50) }),
  event: z.strictObject({ kind: z.enum(['class', 'block']), name: text(60, 2), branchId: id, roomId: id.optional(), trainerId: id.optional(), date: day, start: time, minutes, capacity: z.number().int().min(1).max(500).default(1), weeks: z.number().int().min(1).max(26).default(1), skip: z.boolean().default(false) }),
  eventEdit: z.strictObject({ name: text(60, 2), date: day, start: time, minutes, trainerId: id, roomId: id.nullable(), capacity: z.number().int().min(1).max(500) }).partial().refine(x => Object.keys(x).length, 'Tidak ada yang diubah.'),
  cancel: z.strictObject({ reason: text(200, 5), series: z.boolean().default(false) }),
  pt: z.strictObject({ trainerId: id, branchId: id, date: day, start: time }),
  move: z.union([z.strictObject({ eventId: id }), z.strictObject({ trainerId: id, branchId: id, date: day, start: time })]),
  release: z.strictObject({ giveBack: z.boolean() }), mark: z.strictObject({ status: z.enum(['attended', 'no_show', 'booked']) }),
  range: z.object({ from: day, to: day, branchId: id.optional() }).refine(r => r.to >= r.from && Date.parse(r.to) - Date.parse(r.from) <= 45 * 864e5, 'Rentang tanggal paling lama 45 hari.'),
};
/** Pesan untuk bentrok yang ditolak database. */
export const CLASH = { event_trainer: 'Coach sudah punya jadwal lain di jam itu.', event_room: 'Ruangnya sudah dipakai di jam itu.', booking_member: 'Member sudah punya jadwal lain di jam itu.' };

const TZ = ctx => ctx.gym.timezone;
const clock = (ctx, t) => new Intl.DateTimeFormat('en-GB', { timeZone: TZ(ctx), hour: '2-digit', minute: '2-digit' }).format(t).replace(':', '.');
export const when = (ctx, t) => `${dateText(localDate(t, TZ(ctx)))} pukul ${clock(ctx, t)}`;
const span = async (q, ctx, { date, start, minutes }) => q.one("select s as start, s + make_interval(mins => $4::int) as ends from (select ($1::date + $2::time) at time zone $3 as s) x", [date, start, TZ(ctx), minutes]);
/** Satu titik waktu dari tanggal dan jam setempat gym. */
export const spanOf = (q, ctx, date, start) => span(q, ctx, { date, start, minutes: 0 });
const RANGE = (a, b) => `tstzrange($${a}::timestamptz, $${b}::timestamptz)`, LIVE = "status not in ('cancelled', 'moved')";

const EVENT = `e.id, e.kind, e.name, e.branch_id, b.name as branch, e.room_id, r.name as room, e.trainer_id, t.name as trainer, lower(e.during) as start, upper(e.during) as ends, e.capacity, e.status, e.cancel_reason, e.series_id, e.leave_id is not null as leave,
  (select count(*)::int from booking k where k.event_id = e.id and k.${LIVE}) as taken`, JOIN = 'from event e join branch b on b.id = e.branch_id left join room r on r.id = e.room_id left join account t on t.id = e.trainer_id';
/** Cuti bisa berhari-hari, jadi ikut tampil di setiap minggu yang dilewatinya. */
const INRANGE = "(lower(e.during) >= ($1::date)::timestamp at time zone $3 and lower(e.during) < ($2::date + 1)::timestamp at time zone $3 or e.leave_id is not null and e.during && tstzrange(($1::date)::timestamp at time zone $3, ($2::date + 1)::timestamp at time zone $3))";

/** Cuti berlaku di semua cabang tempat coach bertugas, bukan hanya cabang yang tercatat di jadwalnya. */
const AT = x => `(e.branch_id ${x} or e.leave_id is not null and exists (select 1 from account_branch y where y.account_id = e.trainer_id and y.branch_id ${x}))`;
/** Kalender staf. Admin melihat cabangnya, trainer melihat jadwalnya sendiri di semua cabang. */
export const calendar = (q, ctx, { from, to, branchId }) => q.rows(`select ${EVENT} ${JOIN} where ${INRANGE} and e.status = 'planned' and ($4::uuid[] is null or ${AT('= any($4)')}) and ($5::uuid is null or e.trainer_id = $5) and ($6::uuid is null or ${AT('= $6')}) order by lower(e.during), e.name`,
  [from, to, TZ(ctx), ctx.me.role === 'trainer' ? null : ctx.me.branches, ctx.me.role === 'trainer' ? ctx.me.id : null, branchId ?? null]);

const lockEvent = async (q, i) => { const e = await q.one('select *, lower(during) as start, upper(during) as ends from event where id = $1 for update', [i]); if (!e) throw new Reject(404, 'not_found', 'Jadwal tidak ditemukan.'); return e; };
const notLeave = e => { if (e.leave_id) throw new Reject(409, 'leave', 'Ini waktu cuti. Batalkan dari menu Cuti.'); return e; };
const planned = e => { if (e.status !== 'planned') throw new Reject(409, 'cancelled', 'Jadwal ini sudah dibatalkan.'); return e; };
/** Admin untuk cabangnya, trainer untuk jadwalnya sendiri. */
export const inBranch = (ctx, e) => mineEvent(ctx, e);
const mineEvent = (ctx, e) => { if (ctx.me.role === 'trainer' ? e.trainer_id !== ctx.me.id : ctx.me.branches && !ctx.me.branches.includes(e.branch_id)) throw new Reject(403, 'other_branch', 'Jadwal ini bukan milik Anda.'); return e; };

export async function eventDetail(q, ctx, i) {
  const e = await q.one(`select ${EVENT}, e.moved_at ${JOIN} where e.id = $1`, [i]); if (!e) throw new Reject(404, 'not_found', 'Jadwal tidak ditemukan.'); mineEvent(ctx, e);
  const { moved_at, ...x } = e, waiting = await q.rows('select m.id, m.name, m.code from waitlist w join member m on m.id = w.member_id where w.event_id = $1 order by w.created_at, m.id', [i]), people = await q.rows(`select k.id, k.member_id, m.name, m.code, k.status, k.quota_kind, k.review, k.created_at as at from booking k join member m on m.id = k.member_id where k.event_id = $1 and k.${LIVE} order by m.name`, [i]);
  // Coach cukup tahu sesinya sudah dijawab. Isinya urusan member dan admin.
  return { ...x, waiting, people: people.map(p => ({ ...p, review: p.review && ctx.me.role === 'trainer' ? 'answered' : p.review, late: !inTime(ctx, { start: e.start, moved_at }, { created_at: p.at }) })) };
}

// ---- ruang dan jam kerja
export const rooms = (q, ctx) => q.rows('select r.id, r.branch_id, b.name as branch, r.name, r.active from room r join branch b on b.id = r.branch_id where $1::uuid[] is null or r.branch_id = any($1) order by b.name, r.name', [ctx.me.branches]);
export async function addRoom(q, ctx, b) { ctx.mine(b.branchId); const r = await q.one('insert into room (gym_id, branch_id, name) values ($1,$2,$3) on conflict do nothing returning *', [ctx.gym.id, b.branchId, b.name]); if (!r) throw new Reject(409, 'exists', 'Ruang dengan nama itu sudah ada.'); await audit(q, ctx, 'room.create', 'room', r.id, b); return r; }
export async function editRoom(q, ctx, i, b) {
  const r = await q.one('select * from room where id = $1 for update', [i]); if (!r) throw new Reject(404, 'not_found', 'Ruang tidak ditemukan.'); ctx.mine(r.branch_id);
  if (b.active === false && await q.one("select 1 from event where room_id = $1 and status = 'planned' and upper(during) > $2", [i, ctx.now])) throw new Reject(409, 'in_use', 'Ruang ini masih dipakai di jadwal mendatang. Pindahkan dulu jadwalnya.');
  await audit(q, ctx, 'room.update', 'room', i, b); return q.one('update room set name = $2, active = $3 where id = $1 returning *', [i, b.name ?? r.name, b.active ?? r.active]);
}
const trainerOf = async (q, i, branches) => { const t = await q.one("select a.id, a.name from account a where a.id = $1 and a.role = 'trainer' and a.active and ($2::uuid[] is null or exists (select 1 from account_branch x where x.account_id = a.id and x.branch_id = any($2)))", [i, branches]); if (!t) throw new Reject(404, 'not_found', 'Coach tidak ditemukan di cabang ini.'); return t; };
export const trainers = (q, ctx) => q.rows(`select a.id, a.name, coalesce((select json_agg(json_build_object('weekday', w.weekday, 'branchId', w.branch_id, 'branch', b.name, 'start', to_char(w.starts, 'HH24:MI'), 'end', to_char(w.ends, 'HH24:MI')) order by w.weekday, w.starts) from work_hour w join branch b on b.id = w.branch_id where w.account_id = a.id), '[]') as hours
  from account a where a.role = 'trainer' and a.active and ($1::uuid[] is null or exists (select 1 from account_branch x where x.account_id = a.id and x.branch_id = any($1))) order by a.name`, [ctx.me.role === 'admin' ? ctx.me.branches : null]);
/** Mengganti jam kerja di cabang yang dikelola. Jam di cabang lain tidak berubah. */
export async function setHours(q, ctx, i, { hours }) {
  const t = await trainerOf(q, i, ctx.me.branches), own = (await q.rows('select branch_id from account_branch where account_id = $1', [i])).map(x => x.branch_id); await q.query('select 1 from account where id = $1 for update', [i]);
  for (const h of hours) { ctx.mine(h.branchId); if (!own.includes(h.branchId)) throw new Reject(422, 'bad_branch', `${t.name} tidak bertugas di cabang itu.`); }
  const sessions = () => q.rows(`select e.id, ${INHOURS('$4')} as inside from event e where e.trainer_id = $1 and e.kind = 'pt' and e.status = 'planned' and lower(e.during) > $2 and ($3::uuid[] is null or e.branch_id = any($3))`, [i, ctx.now, ctx.me.branches, TZ(ctx)]), before = new Set((await sessions()).filter(x => x.inside).map(x => x.id));
  await q.query('delete from work_hour where account_id = $1 and ($2::uuid[] is null or branch_id = any($2))', [i, ctx.me.branches]);
  for (const h of hours) {
    if (await q.one('select 1 from work_hour where account_id = $1 and weekday = $2 and starts < $4::time and ends > $3::time', [i, h.weekday, h.start, h.end])) throw new Reject(422, 'overlap', 'Ada jam kerja yang bertumpuk di hari yang sama.');
    await q.query('insert into work_hour (gym_id, account_id, branch_id, weekday, starts, ends) values ($1,$2,$3,$4,$5,$6)', [ctx.gym.id, i, h.branchId, h.weekday, h.start, h.end]);
  }
  const left = (await sessions()).filter(x => !x.inside && before.has(x.id)).length; // sesi yang sejak awal di luar jam kerja tidak menghalangi
  if (left) throw new Reject(409, 'has_schedule', `Masih ada ${left} sesi PT di luar jam kerja yang baru. Pindahkan dulu jadwalnya.`);
  await audit(q, ctx, 'work_hour.update', 'account', i, { hours }); return { ok: true };
}
/** Dikunci sebelum jadwalnya diperiksa, supaya cuti tidak disetujui di saat yang sama. */
const holdTrainer = (q, i) => i && q.query('select 1 from account where id = $1 for share', [i]);
const away = (q, i, s) => i && q.one("select 1 from leave_request where account_id = $1 and status = 'approved' and during && tstzrange($2::timestamptz, $3::timestamptz)", [i, s.start, s.ends]);
const notAway = async (q, i, s) => { if (await away(q, i, s)) throw new Reject(409, 'leave', 'Coach sedang cuti di waktu itu.'); };
const INHOURS = (tz, who = 'e.trainer_id') => `exists (select 1 from work_hour w where w.account_id = ${who} and w.branch_id = e.branch_id and w.weekday = extract(isodow from lower(e.during) at time zone ${tz})::int - 1 and w.starts <= (lower(e.during) at time zone ${tz})::time and (lower(e.during) at time zone ${tz})::date + w.ends >= upper(e.during) at time zone ${tz})`;

/** Jam kosong trainer untuk satu hari, mengikuti jam kerja dan lama sesi. */
export const slots = (q, ctx, trainerId, date) => q.rows(`select w.branch_id, b.name as branch, to_char(s, 'HH24:MI') as start from work_hour w join branch b on b.id = w.branch_id and b.active join account a on a.id = w.account_id and a.active,
  generate_series($2::date + w.starts, $2::date + w.ends - make_interval(mins => $3::int), make_interval(mins => $3::int)) s
  where w.account_id = $1 and w.weekday = extract(isodow from $2::date)::int - 1 and s at time zone $4 > $5 and ($6::uuid[] is null or w.branch_id = any($6))
  and not exists (select 1 from event e where e.trainer_id = $1 and e.status = 'planned' and e.during && tstzrange(s at time zone $4, (s + make_interval(mins => $3::int)) at time zone $4))
  and not exists (select 1 from leave_request l where l.account_id = $1 and l.status in ('pending', 'approved') and l.during && tstzrange(s at time zone $4, (s + make_interval(mins => $3::int)) at time zone $4)) order by s`, [trainerId, date, ctx.gym.rules.sessionMinutes, TZ(ctx), ctx.now, ctx.me.role === 'admin' ? ctx.me.branches : null]);

/** Tidak menghalangi, hanya mengingatkan admin. */
async function warnings(q, ctx, ids) {
  const r = await q.rows(`select lower(e.during) as start, ${INHOURS('$2')} as inside, exists (select 1 from event o where o.trainer_id = e.trainer_id and o.id <> e.id and o.status = 'planned' and o.branch_id <> e.branch_id and o.during && tstzrange(lower(e.during) - interval '30 minutes', upper(e.during) + interval '30 minutes')) as rush, exists (select 1 from leave_request l where l.account_id = e.trainer_id and l.status in ('pending', 'approved') and l.during && e.during) as away from event e where e.id = any($1) and e.trainer_id is not null and e.kind <> 'block' order by 1`, [ids, TZ(ctx)]);
  return r.flatMap(x => [...x.inside ? [] : [`${when(ctx, x.start)}: di luar jam kerja coach.`], ...x.away ? [`${when(ctx, x.start)}: coach mengajukan cuti di waktu itu.`] : [], ...x.rush ? [`${when(ctx, x.start)}: coach harus pindah cabang dengan jeda kurang dari 30 menit.`] : []]).slice(0, 10);
}

// ---- dipakai cuti
/** Kelas dan sesi PT coach yang belum mulai di rentang itu. */
export const sessionsIn = (q, ctx, trainerId, start, ends) => q.rows(`select ${EVENT} ${JOIN} where e.trainer_id = $1 and e.status = 'planned' and e.kind <> 'block' and e.during && ${RANGE(2, 3)} and lower(e.during) > $4 order by lower(e.during)`, [trainerId, start, ends, ctx.now]);
/** Coach lain di cabang yang sama yang kosong di jam setiap jadwal. */
export async function freeCoaches(q, ctx, ids) {
  const r = ids.length ? await q.rows(`select e.id as event_id, a.id, a.name, ${INHOURS('$2', 'a.id')} as inside from event e join account_branch x on x.branch_id = e.branch_id join account a on a.id = x.account_id and a.role = 'trainer' and a.active and a.id <> e.trainer_id where e.id = any($1)
    and not exists (select 1 from event o where o.trainer_id = a.id and o.status = 'planned' and o.during && e.during) and not exists (select 1 from leave_request l where l.account_id = a.id and l.status in ('pending', 'approved') and l.during && e.during) order by a.name`, [ids, TZ(ctx)]) : [];
  const m = new Map(); for (const { event_id, ...c } of r) m.set(event_id, [...m.get(event_id) ?? [], c]); return m;
}

// ---- jadwal
export async function addEvents(q, ctx, b) {
  ctx.mine(b.branchId); if (!await q.one('select 1 from branch where id = $1 and active', [b.branchId])) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.');
  if (b.kind === 'class' && !b.trainerId) throw new Reject(422, 'no_trainer', 'Pilih instruktur kelas.'); if (b.kind === 'block' && !b.trainerId && !b.roomId) throw new Reject(422, 'no_target', 'Pilih coach atau ruang yang ditutup.');
  if (b.trainerId) await trainerOf(q, b.trainerId, [b.branchId]); if (b.roomId && !await q.one('select 1 from room where id = $1 and branch_id = $2 and active', [b.roomId, b.branchId])) throw new Reject(404, 'not_found', 'Ruang tidak ditemukan di cabang ini.');
  await holdTrainer(q, b.trainerId); const list = [], clash = [], series = b.weeks > 1 ? randomUUID() : null;
  for (let w = 0; w < b.weeks; w++) { // tanggalnya ditambah 7 hari setempat, jadi jamnya tetap sama
    const date = new Date(Date.parse(b.date) + w * 7 * 864e5).toISOString().slice(0, 10), s = await span(q, ctx, { ...b, date }); if (s.start <= ctx.now) throw new Reject(422, 'past', 'Jadwal tidak bisa dibuat di waktu yang sudah lewat.');
    if (await q.one(`select 1 from event where status = 'planned' and during && ${RANGE(1, 2)} and (trainer_id = $3 or room_id = $4)`, [s.start, s.ends, b.trainerId ?? null, b.roomId ?? null]) || b.kind === 'class' && await away(q, b.trainerId, s)) clash.push(date); else list.push(s);
  }
  if (clash.length && (!b.skip || !list.length)) throw new Reject(409, 'clash', `Coach sedang cuti, atau coach atau ruangnya sudah terisi, di ${clash.slice(0, 5).map(dateText).join(', ')}${clash.length > 5 ? ` dan ${clash.length - 5} tanggal lain` : ''}.`, { clash, free: list.length });
  const ids = []; for (const s of list) ids.push((await q.one(`insert into event (gym_id, kind, name, branch_id, room_id, trainer_id, during, capacity, series_id, created_by, created_at) values ($3,$4,$5,$6,$7,$8,${RANGE(1, 2)},$9,$10,$11,$12) returning id`, [s.start, s.ends, ctx.gym.id, b.kind, b.name, b.branchId, b.roomId ?? null, b.trainerId ?? null, b.kind === 'class' ? b.capacity : 1, series, ctx.actorId, ctx.now])).id);
  await audit(q, ctx, 'event.create', 'event', ids[0], { kind: b.kind, name: b.name, count: ids.length }); return { ids, skipped: clash, warnings: await warnings(q, ctx, ids) };
}

const active = (q, i) => q.rows(`select * from booking where event_id = $1 and ${LIVE} order by member_id`, [i]);
export async function editEvent(q, ctx, i, b) {
  const e = notLeave(planned(mineEvent(ctx, await lockEvent(q, i)))); if (e.start <= ctx.now) throw new Reject(409, 'started', 'Jadwal yang sudah mulai tidak bisa diubah.');
  if (ctx.me.role === 'trainer' && (e.kind !== 'pt' || b.trainerId || b.roomId !== undefined || b.capacity || b.name)) throw new Reject(403, 'forbidden', 'Coach hanya bisa memindahkan jam sesi PT miliknya.');
  const old = { date: localDate(e.start, TZ(ctx)), start: clock(ctx, e.start).replace('.', ':'), minutes: Math.round((e.ends - e.start) / 6e4) }, s = await span(q, ctx, { ...old, ...b }), moved = +s.start !== +e.start || +s.ends !== +e.ends; if (moved && s.start <= ctx.now) throw new Reject(422, 'past', 'Pilih waktu yang belum lewat.');
  if (b.trainerId) await trainerOf(q, b.trainerId, [e.branch_id]); if (b.roomId && !await q.one('select 1 from room where id = $1 and branch_id = $2 and active', [b.roomId, e.branch_id])) throw new Reject(404, 'not_found', 'Ruang tidak ditemukan di cabang ini.');
  const trainer = b.trainerId ?? e.trainer_id; await holdTrainer(q, trainer); if (e.kind !== 'block') await notAway(q, trainer, s); const people = await active(q, i), swapped = trainer !== e.trainer_id; if (b.capacity && b.capacity < people.length) throw new Reject(409, 'too_small', `Sudah ada ${people.length} peserta.`);
  await q.query(`update event set during = ${RANGE(2, 3)}, trainer_id = $4, room_id = $5, capacity = $6, moved_at = case when $7 then $8::timestamptz else moved_at end where id = $1`, [i, s.start, s.ends, trainer, b.roomId === undefined ? e.room_id : b.roomId, e.kind === 'class' ? b.capacity ?? e.capacity : 1, moved || swapped, ctx.now]);
  const coach = swapped ? (await q.one('select name from account where id = $1', [trainer])).name : null, name = b.name ?? (coach && e.kind === 'pt' ? ptName(coach) : e.name), date = localDate(s.start, TZ(ctx)), newDay = date !== localDate(e.start, TZ(ctx)); let released = 0;
  if (name !== e.name) await q.query('update event set name = $2 where id = $1', [i, name]);
  for (const k of people) {
    await lockMember(q, k.member_id);
    const no = newDay ? await cantAttend(q, k, date) : null;
    if (no) { // sesi PT hanya punya satu peserta, jadi staf diminta memilih tanggal lain
      if (e.kind === 'pt') throw no;
      await close(q, ctx, k, 'cancelled', true); released++; await tell(q, ctx, k.member_id, 'schedule', `${name} dipindah`, `Jadwal baru ${when(ctx, s.start)}. ${no.message} Pemesanan Anda dibatalkan${k.quota_kind ? ' dan kuotanya kembali' : ''}.`); continue;
    }
    if (moved && await q.one(`select 1 from booking where member_id = $1 and id <> $2 and ${LIVE} and during && ${RANGE(3, 4)}`, [k.member_id, k.id, s.start, s.ends])) {
      await close(q, ctx, k, 'cancelled', true); released++; await tell(q, ctx, k.member_id, 'schedule', `${name} dipindah`, `Jadwal baru ${when(ctx, s.start)} bentrok dengan jadwal Anda yang lain, jadi pemesanannya dibatalkan${k.quota_kind ? ' dan kuotanya kembali' : ''}.`); continue;
    }
    if (moved) await q.query(`update booking set during = ${RANGE(2, 3)} where id = $1`, [k.id, s.start, s.ends]);
    if (moved || swapped) await tell(q, ctx, k.member_id, 'schedule', moved ? `${name} dipindah` : `Coach ${e.kind === 'pt' ? 'PT' : name} diganti`, `${when(ctx, s.start)}${coach ? ` bersama ${coach}` : ''}. Bila tidak cocok, batalkan di Jadwal. Kuota Anda kembali.`);
  }
  if (released && e.kind === 'pt') await q.query("update event set status = 'cancelled', cancel_reason = 'Member punya jadwal lain' where id = $1", [i]);
  if (moved) for (const w of await q.rows('update waitlist set told = null where event_id = $1 returning member_id', [i])) await tell(q, ctx, w.member_id, 'schedule', `${name} dipindah`, `Jadwal baru ${when(ctx, s.start)}. Anda masih di daftar tunggu.`);
  await audit(q, ctx, 'event.update', 'event', i, b); await fillSeats(q, ctx, i); return { ok: true, told: moved || swapped ? people.length : 0, released, warnings: await warnings(q, ctx, [i]) };
}
/** Gym yang membatalkan: semua kuota kembali tanpa melihat batas waktu. */
export async function cancelEvent(q, ctx, i, { reason, series }) {
  const e = notLeave(planned(mineEvent(ctx, await lockEvent(q, i)))); if (e.ends <= ctx.now) throw new Reject(409, 'past', 'Jadwal ini sudah selesai.'); if (ctx.me.role === 'trainer' && e.kind !== 'pt') throw new Reject(403, 'forbidden', 'Kelas dibatalkan oleh admin.');
  const all = series && e.series_id ? await q.rows("select *, lower(during) as start from event where series_id = $1 and status = 'planned' and lower(during) >= $2 order by lower(during) for update", [e.series_id, e.start]) : [e]; let people = 0;
  for (const x of all) { for (const k of await active(q, x.id)) { if (k.status === 'no_show' || k.status === 'attended') throw new Reject(409, 'marked', 'Kehadiran di jadwal ini sudah dicatat.'); await lockMember(q, k.member_id); await close(q, ctx, k, 'cancelled', true); people++; await tell(q, ctx, k.member_id, 'schedule', `${x.name} dibatalkan`, `${when(ctx, x.start)}. ${reason}${k.quota_kind ? ' Kuota Anda sudah kembali.' : ''}`); } for (const k of await q.rows('delete from waitlist where event_id = $1 returning member_id', [x.id])) await tell(q, ctx, k.member_id, 'schedule', `${x.name} dibatalkan`, `${when(ctx, x.start)}. ${reason} Anda tidak lagi di daftar tunggu.`); await q.query("update event set status = 'cancelled', cancel_reason = $2 where id = $1", [x.id, reason]); }
  await audit(q, ctx, 'event.cancel', 'event', i, { reason, count: all.length, people }); return { ok: true, cancelled: all.length, people };
}

// ---- pemesanan
const expiry = async (q, memberId, k) => (await lots(q, memberId)).find(l => l.kind === k.quota_kind && l.invoice_id === k.invoice_id && l.lot === k.lot)?.exp ?? null;
/** Menutup pemesanan. Kuota yang kembali berlaku minimal selama `quotaReturnDays` sejak `since`, atau sampai masa berlaku asalnya bila lebih lama. */
async function close(q, ctx, { id }, status, giveBack, since = ctx.today) {
  const k = await q.one('select * from booking where id = $1 for update', [id]); if (['cancelled', 'moved'].includes(k.status)) return false; // sudah ditutup proses lain, misalnya freeze, sebelum member dikunci
  const back = giveBack && !!k.quota_kind && !k.returned;
  if (back) {
    const exp = await expiry(q, k.member_id, k), until = new Date(Date.parse(since) + ctx.gym.rules.quotaReturnDays * 864e5).toISOString().slice(0, 10), same = exp === null || exp >= until;
    await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, delta, reason, cause_id, expires_on, lot, at) values ($1,$2,$3,$4,1,'return',$5,$6,$7,$8)", [ctx.gym.id, k.member_id, k.invoice_id, k.quota_kind, k.id, same ? null : until, same ? k.lot : k.id, ctx.now]);
  }
  await q.query('update booking set status = $2, returned = returned or $3, closed_at = $4, closed_by = $5 where id = $1', [k.id, status, back, ctx.now, ctx.actorId]); return back;
}
export const returnQuota = (q, ctx, k, since) => close(q, ctx, k, 'cancelled', true, since);
/** Membership harus aktif di tanggal jadwalnya, bukan hanya hari ini. */
async function whyNot(q, memberId, date) {
  if (!await q.one("select 1 from membership_period where member_id = $1 and status = 'active' and during @> $2::date", [memberId, date])) return new Reject(409, 'inactive', `Membership tidak aktif di ${dateText(date)}. Perpanjang dulu.`);
  if (await q.one("select 1 from member_freeze where member_id = $1 and status = 'approved' and during @> $2::date", [memberId, date])) return new Reject(409, 'frozen', `Membership sedang freeze di ${dateText(date)}.`);
  return null;
}
const lapsed = async (q, memberId, k, date) => { const exp = k.quota_kind ? await expiry(q, memberId, k) : null; return exp && exp < date ? new Reject(409, 'no_quota', `Kuota berakhir ${dateText(exp)}. Pilih tanggal yang lebih awal.`) : null; };
const cantAttend = async (q, k, date) => await whyNot(q, k.member_id, date) ?? await lapsed(q, k.member_id, k, date);
const ptName = coach => `PT bersama ${coach}`;
const KINDS = e => e.kind === 'pt' ? ['pt', 'free'] : ['class'];
/** Memakai kuota yang paling cepat habis dan masih berlaku di tanggal jadwal. */
async function pick(q, ctx, memberId, e, date) {
  if (e.kind === 'class' && ctx.gym.rules.classQuota === 'free') return null;
  const l = (await lots(q, memberId)).filter(x => KINDS(e).includes(x.kind) && x.n > 0), ok = l.filter(x => x.exp === null || x.exp >= date).sort((a, b) => (a.exp ?? '9').localeCompare(b.exp ?? '9'))[0]; if (ok) return ok;
  throw new Reject(409, 'no_quota', l.length ? `Kuota berakhir sebelum ${dateText(date)}. Pilih tanggal yang lebih awal.` : e.kind === 'pt' ? 'Kuota PT habis. Beli paket PT dulu.' : 'Kuota kelas habis.');
}
const inWindow = (ctx, e) => { if (e.start <= ctx.now) throw new Reject(409, 'started', 'Jadwal ini sudah mulai.'); if (ctx.member && localDate(e.start, TZ(ctx)) > new Date(Date.parse(ctx.today) + ctx.gym.rules.bookAheadDays * 864e5).toISOString().slice(0, 10)) throw new Reject(422, 'too_far', `Pemesanan dibuka ${ctx.gym.rules.bookAheadDays} hari sebelum jadwal.`); };
/** Event sudah dikunci pemanggil, jadi tempat terakhir tidak bisa diambil dua orang. `from` diisi saat tukar hari: kuotanya dibawa, tidak dipotong lagi. */
async function book(q, ctx, e, memberId, from = null) {
  planned(e); inWindow(ctx, e); const m = await lockMember(q, memberId), date = localDate(e.start, TZ(ctx)), no = await whyNot(q, m.id, date); if (no) throw no;
  if ((await active(q, e.id)).length >= e.capacity) throw new Reject(409, 'full', 'Kelas ini sudah penuh. Pilih jadwal lain.');
  let l = null;
  if (from) { const late = await lapsed(q, m.id, from, date); if (late) throw late; l = from.quota_kind ? { kind: from.quota_kind, invoice_id: from.invoice_id, lot: from.lot } : null; } else l = await pick(q, ctx, m.id, e, date);
  const k = await q.one(`insert into booking (gym_id, event_id, member_id, during, quota_kind, invoice_id, lot, moved_from, by_member, created_by, created_at) values ($3,$4,$5,${RANGE(1, 2)},$6,$7,$8,$9,$10,$11,$12) returning *`, [e.start, e.ends, ctx.gym.id, e.id, m.id, l?.kind ?? null, l?.invoice_id ?? null, l?.lot ?? null, from?.id ?? null, !!ctx.member, ctx.actorId, ctx.now]);
  if (l && !from) await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, delta, reason, cause_id, lot, at) values ($1,$2,$3,$4,-1,'booking',$5,$6,$7)", [ctx.gym.id, m.id, l.invoice_id, l.kind, k.id, l.lot, ctx.now]);
  await audit(q, ctx, from ? 'booking.move' : 'booking.create', 'booking', k.id, { eventId: e.id, memberId: m.id, quota: l?.kind ?? null });
  await q.query('delete from waitlist where event_id = $1 and member_id = $2', [e.id, m.id]);
  // Kelas penuh lagi: bila nanti ada tempat kosong, yang menunggu diberi tahu lagi.
  if ((await active(q, e.id)).length >= e.capacity) await q.query("update waitlist set told = null where event_id = $1 and told = 'open'", [e.id]);
  if (ctx.auto) await tell(q, ctx, m.id, 'schedule', `Anda dapat tempat di ${e.name}`, `${when(ctx, e.start)}.${l ? ' 1 kuota kelas terpakai.' : ''} Bila tidak jadi ikut, batalkan paling lambat ${ctx.gym.rules.cancelHours} jam sebelumnya.`);
  else if (!ctx.member) await tell(q, ctx, m.id, 'schedule', `${e.name} sudah dijadwalkan`, `${when(ctx, e.start)}. Lihat di Jadwal.`);
  return k;
}
export async function bookClass(q, ctx, eventId, memberId) { const e = await lockEvent(q, eventId); if (!ctx.member) mineEvent(ctx, e); if (e.kind !== 'class') throw new Reject(404, 'not_found', 'Kelas tidak ditemukan.');
  // Tempat yang baru kosong milik yang menunggu lebih dulu, bukan yang kebetulan membuka kalender.
  await fillSeats(q, ctx, eventId); const mine = (await active(q, eventId)).find(k => k.member_id === memberId && !k.by_member && k.status === 'booked' && +k.created_at === +ctx.now); return { id: (mine ?? await book(q, ctx, e, memberId)).id };
}
/** Member hanya bisa memilih jam kosong di jam kerja. Staf boleh di luar itu, dengan peringatan. */
async function newPt(q, ctx, b) {
  const t = await trainerOf(q, b.trainerId, [b.branchId]); await q.query('select 1 from account where id = $1 for share', [t.id]); // jam kerjanya tidak berubah selama sesi ini disimpan
  if (ctx.member && !(await slots(q, ctx, t.id, b.date)).some(x => x.branch_id === b.branchId && x.start === b.start)) throw new Reject(409, 'taken', 'Jam ini sudah terisi atau di luar jam kerja coach. Pilih jam lain.');
  const s = await span(q, ctx, { ...b, minutes: ctx.gym.rules.sessionMinutes }); await notAway(q, t.id, s); const e = await q.one(`insert into event (gym_id, kind, name, branch_id, trainer_id, during, created_by, created_at) values ($3,'pt',$4,$5,$6,${RANGE(1, 2)},$7,$8) returning *`, [s.start, s.ends, ctx.gym.id, ptName(t.name), b.branchId, t.id, ctx.actorId, ctx.now]); return { ...e, start: s.start, ends: s.ends };
}
export async function bookPt(q, ctx, b, memberId) { const e = await newPt(q, ctx, b), k = await book(q, ctx, e, memberId); return { id: k.id, eventId: e.id, warnings: ctx.member ? [] : await warnings(q, ctx, [e.id]) }; }

/** Pemesanan dan jadwalnya, dikunci dari jadwal dulu, lalu member. Freeze, refund, dan upgrade terpaksa sebaliknya. Bila keduanya saling menunggu, `db.gym` mengulang yang kalah. */
export async function lockBooking(q, i) {
  const a = await q.one('select event_id, member_id from booking where id = $1', [i]); if (!a) throw new Reject(404, 'not_found', 'Pemesanan tidak ditemukan.'); const e = await lockEvent(q, a.event_id); await lockMember(q, a.member_id); return { e, k: await q.one('select * from booking where id = $1 for update', [i]) };
}
const open = k => { if (k.status !== 'booked') throw new Reject(409, 'closed', 'Pemesanan ini sudah selesai atau dibatalkan.'); };
const movedAfter = (e, k) => !!e.moved_at && e.moved_at >= k.created_at;
/** Sebelum batas waktu, atau gym mengubah jadwalnya setelah member memesan. */
const inTime = (ctx, e, k) => e.start - ctx.now >= ctx.gym.rules.cancelHours * 36e5 || movedAfter(e, k);
export const dropPt = (q, e, why) => e.kind === 'pt' ? q.query("update event set status = 'cancelled', cancel_reason = $2 where id = $1", [e.id, why]) : null;
const own = (ctx, k) => { if (k.member_id !== ctx.member.id) throw new Reject(404, 'not_found', 'Pemesanan tidak ditemukan.'); };

export async function cancelMine(q, ctx, i) {
  const { e, k } = await lockBooking(q, i); own(ctx, k); open(k); if (e.start <= ctx.now) throw new Reject(409, 'started', 'Jadwal ini sudah mulai.'); const back = await close(q, ctx, k, 'cancelled', inTime(ctx, e, k)); await dropPt(q, e, 'Dibatalkan member');
  await audit(q, ctx, 'booking.cancel', 'booking', i, { returned: back }); await fillSeats(q, ctx, e.id); return { ok: true, returned: back };
}
export async function moveMine(q, ctx, i, b) {
  const a = await q.one('select event_id from booking where id = $1 and member_id = $2', [i, ctx.member.id]); if (!a) throw new Reject(404, 'not_found', 'Pemesanan tidak ditemukan.'); if (b.eventId === a.event_id) throw new Reject(422, 'same', 'Pilih jadwal yang berbeda.');
  if (b.eventId) for (const x of [a.event_id, b.eventId].sort()) await lockEvent(q, x); // urutan tetap, supaya dua tukar hari tidak saling menunggu
  const { e, k } = await lockBooking(q, i); open(k); if (e.start <= ctx.now) throw new Reject(409, 'started', 'Jadwal ini sudah mulai.'); const free = movedAfter(e, k);
  if (!inTime(ctx, e, k)) throw new Reject(409, 'late', `Tukar hari paling lambat ${ctx.gym.rules.cancelHours} jam sebelum jadwal.`); if ((e.kind === 'pt') !== !b.eventId) throw new Reject(422, 'other_kind', 'Sesi PT hanya bisa ditukar dengan sesi PT, dan kelas dengan kelas.');
  const used = await movesUsed(q, ctx, ctx.member.id); if (!free && used >= ctx.gym.rules.swapPerMonth) throw new Reject(409, 'swap_limit', `Tukar hari maksimal ${ctx.gym.rules.swapPerMonth} kali sebulan. Batalkan saja, kuotanya kembali.`);
  await close(q, ctx, k, 'moved', false); await dropPt(q, e, 'Dipindah member'); const to = b.eventId ? await lockEvent(q, b.eventId) : await newPt(q, ctx, b); if (b.eventId && to.kind !== 'class') throw new Reject(404, 'not_found', 'Kelas tidak ditemukan.');
  if (b.eventId) { await q.query('delete from waitlist where event_id = $1 and member_id = $2', [to.id, ctx.member.id]); await fillSeats(q, ctx, to.id); } const n = await book(q, ctx, to, ctx.member.id, k); await fillSeats(q, ctx, e.id); return { id: n.id, left: free ? undefined : ctx.gym.rules.swapPerMonth - used - 1 };
}
/** Tukar hari karena gym mengubah jadwal tidak dihitung. */
const movesUsed = async (q, ctx, memberId) => (await q.one("select count(*)::int as n from booking k join booking o on o.id = k.moved_from join event e on e.id = o.event_id where k.member_id = $1 and k.by_member and (k.created_at at time zone $2)::date >= date_trunc('month', $3::date)::date and not (e.moved_at is not null and e.moved_at >= o.created_at and e.moved_at <= k.created_at)", [memberId, TZ(ctx), ctx.today])).n;

export async function cancelByStaff(q, ctx, i, { giveBack }) {
  const { e, k } = await lockBooking(q, i); mineEvent(ctx, e); open(k); if (ctx.me.role === 'trainer') throw new Reject(403, 'forbidden', 'Peserta dikeluarkan oleh admin.');
  if (!giveBack && k.quota_kind && inTime(ctx, e, k)) throw new Reject(409, 'in_time', `Kuota hanya bisa hangus bila kurang dari ${ctx.gym.rules.cancelHours} jam sebelum jadwal.`);
  const back = await close(q, ctx, k, 'cancelled', giveBack); await dropPt(q, e, 'Dibatalkan admin');
  await audit(q, ctx, 'booking.remove', 'booking', i, { returned: back }); await tell(q, ctx, k.member_id, 'schedule', `${e.name} dibatalkan`, `${when(ctx, e.start)}.${back ? ' Kuota Anda sudah kembali.' : k.quota_kind ? ' Kuotanya tidak kembali.' : ''}`); await fillSeats(q, ctx, e.id); return { ok: true, returned: back };
}
/** Hadir atau tidak datang. Bisa dibetulkan sampai 7 hari. Kuota sudah terpotong sejak memesan. */
export async function mark(q, ctx, i, { status }) {
  const { e, k } = await lockBooking(q, i); mineEvent(ctx, e); if (['cancelled', 'moved'].includes(k.status)) throw new Reject(409, 'closed', 'Pemesanan ini sudah dibatalkan.'); if (e.start > ctx.now) throw new Reject(409, 'not_started', 'Kehadiran dicatat setelah jadwal mulai.'); if (ctx.now - e.ends > 7 * 864e5) throw new Reject(409, 'too_late', 'Kehadiran hanya bisa diubah sampai 7 hari setelah jadwal.');
  if (status === k.status) return { ok: true }; if (k.payslip_id) throw new Reject(409, 'paid', 'Sesi ini sudah masuk slip gaji. Koreksinya dicatat sebagai bonus atau potongan di gaji berikutnya.');
  if (k.review === 'disputed' && ctx.me.role !== 'trainer') throw new Reject(409, 'disputed', 'Member membantah sesi ini. Putuskan di menu Sesi PT dan nilai.');
  if (k.review && ctx.me.role === 'trainer') throw new Reject(409, 'answered', 'Sesi ini sudah dijawab member atau diputuskan. Hubungi admin untuk mengubahnya.');
  const ask = status === 'attended' && e.kind === 'pt' && (!k.asked_at || k.review); if (ask) await tell(q, ctx, k.member_id, 'schedule', 'Konfirmasi sesi PT', `${e.name}, ${when(ctx, e.start)}. Buka Beranda untuk mengonfirmasi dan memberi nilai.`);
  await q.query('update booking set status = $2, closed_at = $3, closed_by = $4, review = null, reviewed_at = null, reviewed_by = null, review_note = null, rating = null, rating_note = null, decision_note = null, asked_at = $5 where id = $1', [i, status, status === 'booked' ? null : ctx.now, status === 'booked' ? null : ctx.actorId, ask ? ctx.now : k.review ? null : k.asked_at]); await audit(q, ctx, 'booking.mark', 'booking', i, { from: k.status, to: status, review: k.review ?? undefined }); return { ok: true };
}
// ---- daftar tunggu
/** Pemesanan otomatis berhenti sekian jam sebelum batas pembatalan, supaya member masih sempat membatalkan tanpa kehilangan kuota. */
export const MAX_WAIT = 5, GRACE_HOURS = 2;
const clashing = (q, memberId, e) => q.one(`select 1 from booking where member_id = $1 and ${LIVE} and during && ${RANGE(2, 3)}`, [memberId, e.start, e.ends]);
/** Semua syarat memesan diperiksa saat mendaftar, supaya member tahu dari awal kalau tidak bisa ikut. */
export async function joinWait(q, ctx, eventId) {
  const e = await lockEvent(q, eventId), id = ctx.member.id; if (e.kind !== 'class') throw new Reject(404, 'not_found', 'Kelas tidak ditemukan.'); planned(e); inWindow(ctx, e); await lockMember(q, id);
  const people = await active(q, e.id); if (people.some(k => k.member_id === id)) throw new Reject(409, 'booked', 'Anda sudah terdaftar di kelas ini.'); if (people.length < e.capacity) throw new Reject(409, 'not_full', 'Kelas ini masih punya tempat. Langsung pesan saja.');
  const date = localDate(e.start, TZ(ctx)), no = await whyNot(q, id, date); if (no) throw no; await pick(q, ctx, id, e, date); if (await clashing(q, id, e)) throw new Reject(409, 'clash', CLASH.booking_member);
  if ((await q.one('select count(*)::int as n from waitlist w join event e on e.id = w.event_id where w.member_id = $1 and w.event_id <> $2 and lower(e.during) > $3', [id, eventId, ctx.now])).n >= MAX_WAIT) throw new Reject(409, 'too_many', `Paling banyak ${MAX_WAIT} daftar tunggu sekaligus.`);
  await q.query('insert into waitlist (gym_id, event_id, member_id, created_at) values ($1,$2,$3,$4) on conflict do nothing', [ctx.gym.id, eventId, id, ctx.now]); return { ok: true };
}
/** Jadwalnya dikunci, supaya keluar dan mendapat tempat tidak terjadi bersamaan. Yang sudah dipesankan harus tahu, karena kuotanya terpakai. */
export async function leaveWait(q, ctx, eventId) {
  await lockEvent(q, eventId); const r = await q.rows('delete from waitlist where event_id = $1 and member_id = $2 returning 1 as x', [eventId, ctx.member.id]);
  if (!r.length && (await active(q, eventId)).some(k => k.member_id === ctx.member.id)) throw new Reject(409, 'booked', 'Anda sudah mendapat tempat di kelas ini. Bila tidak jadi ikut, batalkan dari Jadwal.'); return { ok: true };
}
/**
 * Mengisi tempat kosong dari daftar tunggu, sesuai urutan. Yang syaratnya belum terpenuhi dilewati dan tetap menunggu.
 * Mendekati dan setelah batas pembatalan tidak ada yang dipesankan otomatis. Semua yang menunggu diberi tahu dan boleh berebut.
 */
export async function fillSeats(q, ctx, eventId) {
  const e = await lockEvent(q, eventId); if (e.kind !== 'class' || e.status !== 'planned' || e.start <= ctx.now) return 0; let left = e.capacity - (await active(q, eventId)).length, n = 0; if (left <= 0) return 0;
  const sys = { ...ctx, member: null, actorId: null, auto: true }, date = localDate(e.start, TZ(ctx)), cancel = ctx.gym.rules.cancelHours * 36e5, late = e.start - ctx.now < cancel + GRACE_HOURS * 36e5, lost = e.start - ctx.now < cancel;
  for (const w of await q.rows('select * from waitlist where event_id = $1 order by created_at, member_id', [eventId])) {
    if (left <= 0) break;
    if (late) { if (w.told !== 'open') { await tell(q, sys, w.member_id, 'schedule', `Ada tempat kosong di ${e.name}`, `${when(ctx, e.start)}. Siapa cepat, dia dapat.${lost ? ' Batas pembatalannya sudah lewat, jadi kuota hangus bila dibatalkan.' : ''}`); await told(q, w, 'open'); } continue; }
    await lockMember(q, w.member_id); let no = await whyNot(q, w.member_id, date); if (!no && await clashing(q, w.member_id, e)) no = new Reject(409, 'clash', 'Anda punya jadwal lain di jam itu.');
    if (!no) try { await pick(q, sys, w.member_id, e, date); } catch (x) { if (!(x instanceof Reject)) throw x; no = x; }
    if (no) { if (w.told !== 'skip') { await tell(q, sys, w.member_id, 'schedule', `Giliran Anda di ${e.name} terlewat`, `${when(ctx, e.start)}. ${no.message} Anda tetap di daftar tunggu.`); await told(q, w, 'skip'); } continue; }
    await book(q, sys, e, w.member_id); left--; n++;
  }
  return n;
}
const told = (q, w, v) => q.query('update waitlist set told = $3 where event_id = $1 and member_id = $2', [w.event_id, w.member_id, v]);
/** Dijalankan berkala, supaya tempat yang kosong karena freeze, pengembalian uang, atau kuota yang baru dibeli ikut terisi. Setiap kelas diisi di transaksinya sendiri. */
export async function waitingClasses(q, now) {
  await q.query("delete from waitlist w using event e where e.id = w.event_id and (lower(e.during) <= $1 or e.status <> 'planned')", [now]); return (await q.rows('select distinct event_id from waitlist order by event_id')).map(x => x.event_id);
}
/** Dipakai freeze dan pengembalian uang: pemesanan di dalam rentang itu dibatalkan dan kuotanya kembali. `uncovered` hanya membatalkan tanggal yang tidak lagi punya membership aktif, `since` awal masa berlaku kuota yang kembali, dan `gone` tagihan yang kuotanya sebentar lagi diganti. Member sudah dikunci. */
export async function releaseRange(q, ctx, memberId, from, to, why, { uncovered = false, since, gone = [] } = {}) {
  const l = await q.rows("select k.*, e.kind, e.name, lower(e.during) as start from booking k join event e on e.id = k.event_id where k.member_id = $1 and k.status = 'booked' and lower(k.during) > $5 and lower(k.during) >= ($2::date)::timestamp at time zone $4 and lower(k.during) < ($3::date + 1)::timestamp at time zone $4 and not ($6 and exists (select 1 from membership_period p where p.member_id = k.member_id and p.status = 'active' and p.during @> (lower(k.during) at time zone $4)::date))", [memberId, from, to, TZ(ctx), ctx.now, uncovered]);
  for (const k of l) { await close(q, ctx, k, 'cancelled', true, since); await dropPt(q, { id: k.event_id, kind: k.kind }, why); await tell(q, ctx, memberId, 'schedule', `${k.name} dibatalkan`, `${when(ctx, k.start)}. ${why}.${k.quota_kind && !replaced(k, gone) ? ' Kuota Anda sudah kembali.' : ''}`); } return l.length;
}
const replaced = (k, old) => old.includes(k.invoice_id) && k.quota_kind !== 'free';
/**
 * Saat upgrade, kuota paket lama diganti. Jadwal mendatang yang memakainya dipindah ke kuota paket baru, supaya kuota lama tidak hidup lagi bila jadwal itu dibatalkan.
 * Dipanggil setelah masa aktif baru dibuat dan sebelum kuota lama dihapus. Hasilnya pemakaian yang harus dipotong dari paket baru.
 */
export async function carryBookings(q, ctx, memberId, old, room, invoiceId) {
  await releaseRange(q, ctx, memberId, ctx.today, '9999-01-01', 'Masa aktif berubah setelah upgrade', { uncovered: true, gone: old }); const moved = [];
  const l = (await q.rows("select k.*, e.kind, e.name, lower(e.during) as start from booking k join event e on e.id = k.event_id where k.member_id = $1 and k.status = 'booked' and lower(k.during) > $2 order by lower(k.during)", [memberId, ctx.now])).filter(k => replaced(k, old));
  for (const k of l) {
    if (room[k.quota_kind] > 0) {
      room[k.quota_kind]--; moved.push({ id: k.id, kind: k.quota_kind }); await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, delta, reason, cause_id, lot, at) values ($1,$2,$3,$4,1,'return',$5,$6,$7)", [ctx.gym.id, memberId, k.invoice_id, k.quota_kind, k.id, k.lot, ctx.now]);
      await q.query('update booking set invoice_id = $2, lot = null where id = $1', [k.id, invoiceId]); continue;
    }
    await close(q, ctx, k, 'cancelled', true); await dropPt(q, { id: k.event_id, kind: k.kind }, 'Kuota paket baru tidak cukup'); await tell(q, ctx, memberId, 'schedule', `${k.name} dibatalkan`, `${when(ctx, k.start)}. Kuota di paket baru tidak cukup untuk jadwal ini.`);
  }
  return moved;
}

/** Jadwal member berikutnya, untuk Beranda dan pengingat di ponsel. */
export const upcoming = (q, ctx) => q.rows("select e.id, e.kind, e.name, b.name as branch, r.name as room, t.name as trainer, lower(e.during) as start, upper(e.during) as ends from booking k join event e on e.id = k.event_id join branch b on b.id = e.branch_id left join room r on r.id = e.room_id left join account t on t.id = e.trainer_id where k.member_id = $1 and k.status = 'booked' and lower(k.during) > $2 order by lower(k.during) limit 20", [ctx.member.id, ctx.now]);

/** Kelas di semua cabang dan jadwal milik member. Nama peserta lain tidak pernah dikirim. */
export async function myCalendar(q, ctx, { from, to }) {
  const ev = await q.rows(`select ${EVENT}, e.moved_at, k.id as booking_id, k.status as booking_status, k.created_at as booked_at, k.quota_kind, (select count(*)::int from waitlist w where w.event_id = e.id) as waiting, (select 1 + (select count(*)::int from waitlist o where o.event_id = w.event_id and (o.created_at, o.member_id) < (w.created_at, w.member_id)) from waitlist w where w.event_id = e.id and w.member_id = $4) as my_place ${JOIN} left join booking k on k.event_id = e.id and k.member_id = $4 and k.${LIVE} where ${INRANGE} and e.status = 'planned' and (k.id is not null or (e.kind = 'class' and b.active)) order by lower(e.during), e.name`, [from, to, TZ(ctx), ctx.member.id]), r = ctx.gym.rules;
  return { rules: { cancelHours: r.cancelHours, swapLeft: Math.max(0, r.swapPerMonth - await movesUsed(q, ctx, ctx.member.id)), swapPerMonth: r.swapPerMonth, aheadDays: r.bookAheadDays, minutes: r.sessionMinutes, classQuota: r.classQuota === 'quota', returnDays: r.quotaReturnDays },
    events: ev.map(({ moved_at, booking_id, booking_status, booked_at, quota_kind, cancel_reason, series_id, status, my_place, ...e }) => ({ ...e, place: my_place, booking: booking_id ? { id: booking_id, status: booking_status, quota: quota_kind, free: +e.start > +ctx.now && !!inTime(ctx, { start: e.start, moved_at }, { created_at: booked_at }) } : null })) };
}
