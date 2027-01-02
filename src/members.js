import { Reject, ageOn, hashPassword, phone, tempPassword } from './util.js';
import { audit, lockMember, nextNumber } from './billing.js';
import { wipeHealth } from './training.js';
import { lockPhotos, wipePhotos } from './photos.js';
import { tell } from './notices.js';
import { addReferral, findReferrer } from './rewards.js';
export const CONSENTS = ['health', 'trainer', 'photo', 'scan_ai', 'promo'];
export const hasConsent = async (q, id, kind) => !!(await q.one('select granted from consent where member_id = $1 and kind = $2 order by id desc limit 1', [id, kind]))?.granted;
export async function setConsents(q, ctx, id, c) { for (const [k, v] of Object.entries(c)) await q.query('insert into consent (gym_id, member_id, kind, granted, recorded_by, at) values ($1,$2,$3,$4,$5,$6)', [ctx.gym.id, id, k, v, ctx.actorId, ctx.now]); if (c.photo === false) await wipePhotos(q, id); if (c.health === false) { await q.query('delete from member_health where member_id = $1', [id]); await q.query('update visit set condition = null where member_id = $1 and condition is not null', [id]); await wipeHealth(q, id, ctx.now); } }

const goodPhone = v => { const p = phone(v); if (!/^\+[0-9]{9,15}$/.test(p)) throw new Reject(422, 'bad_phone', 'Nomor WhatsApp tidak valid.'); return p; };
/** Umur dicek di semua jalur pendaftaran. Data lama dari impor tidak ikut dicek. */
export function checkAge(ctx, { born, guardianName }) {
  if (!born) return; const age = ageOn(born, ctx.today);
  if (age < 10 || age > 100) throw new Reject(422, 'bad_age', 'Cek lagi tanggal lahirnya. Umur minimal 10 tahun.');
  if (age < 18 && !guardianName) throw new Reject(422, 'guardian', 'Member di bawah 18 tahun perlu persetujuan orang tua atau wali. Isi namanya.');
}

export async function createMember(q, ctx, d) {
  const ph = goodPhone(d.phone);
  if (!await q.one('select 1 from branch where id = $1 and active', [d.branchId])) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.');
  const ref = d.referralCode ? await findReferrer(q, d.referralCode) : null; // dicek sebelum nomor, supaya jawabannya tidak membocorkan nomor yang terdaftar
  if (await q.one('select 1 from member where phone = $1', [ph])) throw new Reject(409, 'phone_used', 'Nomor WhatsApp ini sudah terdaftar.' + (ref ? ' Reward ajakan hanya untuk teman yang belum pernah terdaftar.' : ''));
  const code = ctx.gym.member_prefix + String(await nextNumber(q, ctx.gym.id, 'member')).padStart(5, '0');
  const m = await q.one('insert into member (gym_id, code, name, phone, email, born, sex, address, emergency_name, emergency_phone, branch_id, created_at, guardian_name) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) returning *', [ctx.gym.id, code, d.name, ph, d.email ?? null, d.born ?? null, d.sex ?? null, d.address ?? null, d.emergencyName ?? null, d.emergencyPhone ?? null, d.branchId, ctx.now, d.guardianName ?? null]);
  await setConsents(q, ctx, m.id, { privacy: true, ...d.consents });
  if (d.consents?.health && d.health) await q.query('insert into member_health (gym_id, member_id, height_cm, weight_kg, injury, updated_at) values ($1,$2,$3,$4,$5,$6)', [ctx.gym.id, m.id, d.health.heightCm ?? null, d.health.weightKg ?? null, d.health.injury ?? null, ctx.now]);
  await audit(q, ctx, 'member.create', 'member', m.id, { code }); if (ref) await addReferral(q, ctx, m.id, ref); return m;
}

/** Menyimpan password member dan mengeluarkan semua sesinya. `tempUntil` diisi untuk password sementara dari staf. */
export async function setLogin(q, ctx, m, pw, tempUntil) {
  const h = await hashPassword(pw); let id = m.account_id;
  if (id) { await q.query('update account set password_hash = $2, must_change = $3, temp_expires_at = $4 where id = $1', [id, h, !!tempUntil, tempUntil]); await q.query('delete from login_fail where account_id = $1', [id]); await q.query('delete from session where account_id = $1', [id]); }
  else {
    const base = m.name.toLowerCase().normalize('NFKD').replace(/[^a-z ]/g, '').trim().split(/ +/).slice(0, 2).join('.') || 'member'; let username = base;
    for (let n = 2; await q.one('select 1 from account where username = $1', [username]); n++) username = base + n;
    id = (await q.one("insert into account (gym_id, role, username, name, password_hash, must_change, temp_expires_at) values ($1,'member',$2,$3,$4,$5,$6) returning id", [ctx.gym.id, username, m.name, h, !!tempUntil, tempUntil])).id;
    await q.query('update member set account_id = $2 where id = $1', [m.id, id]);
  }
  return q.one('select * from account where id = $1', [id]);
}
/** Cadangan bila WhatsApp tidak bisa dipakai. Password sementara hanya dikembalikan sekali dan tidak disimpan. */
export async function issueLogin(q, ctx, id) {
  const m = await lockMember(q, id); if (m.status !== 'joined') throw new Reject(409, 'not_joined', 'Login dibuat setelah pembayaran pertama lunas.');
  const pw = tempPassword(), exp = new Date(+ctx.now + 7 * 864e5), { username } = await setLogin(q, ctx, m, pw, exp); await lockPhotos(q, m.id);
  await audit(q, ctx, 'member.login_issued', 'member', m.id, { username }); return { username, temporaryPassword: pw, expiresAt: exp };
}

const EDIT = { name: 'name', email: 'email', born: 'born', sex: 'sex', address: 'address', emergencyName: 'emergency_name', emergencyPhone: 'emergency_phone', guardianName: 'guardian_name', phone: 'phone' };
export async function updateMember(q, ctx, id, { privacyAccepted, ...d }) {
  const m = await lockMember(q, id), k = Object.keys(d); // nama kolom hanya dari daftar EDIT
  if (d.phone) { d.phone = goodPhone(d.phone); if (await q.one('select 1 from member where phone = $1 and id <> $2', [d.phone, id])) throw new Reject(409, 'phone_used', 'Nomor WhatsApp ini sudah dipakai member lain.'); }
  if (d.born === null && m.born) throw new Reject(422, 'born_needed', 'Tanggal lahir tidak bisa dikosongkan. Ganti dengan tanggal yang benar.');
  if (d.born || d.guardianName === null) checkAge(ctx, { born: m.born, guardianName: m.guardian_name, ...d });
  if (k.length) await q.query(`update member set ${k.map((x, i) => `${EDIT[x]} = $${i + 2}`).join(', ')} where id = $1`, [id, ...k.map(x => d[x])]);
  if (d.phone && d.phone !== m.phone) await tell(q, ctx, id, 'account', 'Nomor WhatsApp diganti', `Gym mengganti nomor Anda menjadi ${d.phone}. Hubungi gym bila ini bukan permintaan Anda.`);
  if (privacyAccepted) await setConsents(q, ctx, id, { privacy: true });
  await audit(q, ctx, 'member.update', 'member', id, { fields: [...k, ...(privacyAccepted ? ['privacy'] : [])] }); return q.one('select * from member where id = $1', [id]);
}

const QUEUE = "(m.status = 'registered' or m.reapplied_at is not null) and ($1::uuid[] is null or m.branch_id = any($1))";
/** Yang paling lama menunggu tampil lebih dulu. Mendaftar lagi tidak memindahkan antreannya ke belakang. */
export const registrations = async (q, branches, offset) => ({
  total: (await q.one(`select count(*)::int as n from member m where ${QUEUE}`, [branches])).n,
  rows: await q.rows(`select m.id, m.name, m.phone, m.status, b.name as branch, m.reapplied_at is not null as again, r.name as again_branch, coalesce(m.reapplied_at, m.created_at) as at, case when m.status = 'registered' then m.created_at else m.reapplied_at end as since from member m join branch b on b.id = m.branch_id left join branch r on r.id = m.reapplied_branch_id where ${QUEUE} order by since, m.id limit 50 offset $2`, [branches, offset]),
});
export async function reapply(q, ctx, d) {
  const m = await q.one('update member set reapplied_at = $2, reapplied_branch_id = $3 where phone = $1 returning id', [phone(d.phone), ctx.now, d.branchId]);
  if (m) await audit(q, ctx, 'member.reapply', 'member', m.id);
}
export async function reapplyDone(q, ctx, id) { await q.query('update member set reapplied_at = null, reapplied_branch_id = null where id = $1', [id]); await audit(q, ctx, 'member.reapply_done', 'member', id); return { ok: true }; }

/** Hanya untuk pendaftaran yang tidak jadi. Begitu ada tagihan atau kunjungan, datanya tetap disimpan. */
export async function deleteRegistration(q, ctx, id) {
  const m = await lockMember(q, id);
  if (m.status !== 'registered' || await q.one('select 1 from invoice where member_id = $1', [id])) throw new Reject(409, 'has_history', 'Hanya pendaftaran tanpa tagihan yang bisa dihapus.');
  await q.query('delete from member where id = $1', [id]); await audit(q, ctx, 'member.delete', 'member', id, { code: m.code }); return { ok: true };
}

export async function createStaff(q, ctx, d) {
  const pw = tempPassword(), exp = new Date(+ctx.now + 7 * 864e5); if (await q.one('select 1 from account where username = $1', [d.username])) throw new Reject(409, 'username_used', 'Username sudah dipakai.');
  if ((await q.rows('select id from branch where id = any($1)', [d.branchIds])).length !== new Set(d.branchIds).size) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.');
  const a = await q.one('insert into account (gym_id, role, username, name, password_hash, temp_expires_at) values ($1,$2,$3,$4,$5,$6) returning id', [ctx.gym.id, d.role, d.username, d.name, await hashPassword(pw), exp]);
  for (const b of new Set(d.branchIds)) await q.query('insert into account_branch (gym_id, account_id, branch_id) values ($1,$2,$3)', [ctx.gym.id, a.id, b]);
  await audit(q, ctx, 'staff.create', 'account', a.id, { role: d.role, username: d.username }); return { id: a.id, username: d.username, temporaryPassword: pw, expiresAt: exp };
}
/** Menonaktifkan atau mengganti password staf. Semua sesi staf itu langsung berakhir. */
export async function updateStaff(q, ctx, id, { active, resetPassword }) {
  const a = await q.one("select * from account where id = $1 and role in ('admin','trainer') for update", [id]); if (!a) throw new Reject(404, 'not_found', 'Staf tidak ditemukan.'); const out = { username: a.username };
  if (active !== undefined) await q.query('update account set active = $2 where id = $1', [id, active]);
  // Akses staf harus bisa dicabut saat itu juga, jadi jadwalnya tidak menghalangi. Jumlahnya dikirim supaya admin memindahkannya.
  if (active === false) out.schedule = (await q.one("select count(*)::int as n from event where trainer_id = $1 and status = 'planned' and kind <> 'block' and lower(during) > $2", [id, ctx.now])).n;
  if (resetPassword) { out.temporaryPassword = tempPassword(); out.expiresAt = new Date(+ctx.now + 7 * 864e5); await q.query('update account set password_hash = $2, must_change = true, temp_expires_at = $3 where id = $1', [id, await hashPassword(out.temporaryPassword), out.expiresAt]); await q.query('delete from login_fail where account_id = $1', [id]); }
  await q.query('delete from session where account_id = $1', [id]); await audit(q, ctx, 'staff.update', 'account', id, { active, resetPassword: !!resetPassword }); return out;
}
