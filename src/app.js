import Fastify from 'fastify';
import rateLimit from '@fastify/rate-limit';
import { readFileSync } from 'node:fs';
import { z } from 'zod';
import { Reject, localDate, phone, qrToken, readQr, sha, storable, offsetOf } from './util.js';
import * as auth from './auth.js';
import * as bill from './billing.js';
import * as mem from './members.js';
import { scan } from './visits.js';
import * as train from './training.js';
import * as coach from './coach.js';
import { expiring, report } from './report.js';
import * as cal from './calendar.js';
import * as att from './attendance.js';
import * as ses from './sessions.js';
import * as pay from './payroll.js';
import * as leave from './leave.js';
import { markRead, notices } from './notices.js';
import * as photo from './photos.js';
import * as otp from './otp.js';
import { inviteAgain, lastMessage } from './wa.js';
import * as reward from './rewards.js';
import { calibrate, loadFoods } from './foods.js';
import { giveBackScan, mimeOf, takeScan } from './vision.js';
import * as frz from './freeze.js';
import * as share from './shares.js';
import * as push from './push.js';

const id = z.uuid(), text = (n, min = 1) => z.string().trim().min(min).max(n).refine(storable, 'Ada karakter yang tidak didukung.'), day = z.iso.date(), money = z.number().int().min(0).max(1e10), pts = z.number().int().min(0).max(1e5), GOAL = z.enum(['pemula', 'kurus', 'otot', 'kuat', 'sehat']);
const consents = z.strictObject(Object.fromEntries(mem.CONSENTS.map(k => [k, z.boolean().optional()])));
const person = { name: text(80, 2), phone: text(20, 8), email: z.email().max(120).optional(), branchId: id, consents: consents.default({}), referralCode: text(20).optional() };
const S = {
  login: z.strictObject({ gym: text(40), username: text(60), password: z.string().min(1).max(200) }),
  password: z.strictObject({ current: z.string().min(1).max(200), next: z.string().min(10, 'Password minimal 10 karakter.').max(200) }),
  register: z.strictObject({ gym: text(40), ...person, born: day, sex: z.enum(['P', 'L']).optional(), guardianName: text(80, 2).optional(), privacyAccepted: z.literal(true, 'Setujui pemberitahuan privasi dulu.') }),
  member: z.strictObject({ ...person, born: day.optional(), sex: z.enum(['P', 'L']).optional(), guardianName: text(80, 2).optional(), address: text(200).optional(), emergencyName: text(80).optional(), emergencyPhone: text(20).optional(), privacyAccepted: z.literal(true, 'Member harus menyetujui pemberitahuan privasi.'), health: z.strictObject({ heightCm: z.number().min(80).max(250).optional(), weightKg: z.number().min(20).max(350).optional(), injury: text(200).optional() }).optional() }),
  import: z.strictObject({ dryRun: z.boolean(), rows: z.array(z.unknown()).min(1).max(500) }),
  pkg: z.strictObject({ kind: z.enum(['membership', 'pt', 'program']), name: text(60, 2), price: money, months: z.number().int().min(1).max(36).optional(), validDays: z.number().int().min(1).max(1095).optional(), ptSessions: z.number().int().min(0).max(500).default(0), classSessions: z.number().int().min(0).max(500).default(0), freeSessions: z.number().int().min(0).max(50).default(0), goal: GOAL.optional(), description: text(200).optional() })
    .refine(p => p.kind === 'membership' ? p.months : !p.months && p.validDays && p.ptSessions + p.classSessions > 0, 'Membership butuh lama bulan. Paket PT dan program butuh masa berlaku dan minimal satu sesi.'),
  invoice: z.strictObject({ packageId: id, qty: z.number().int().min(1).max(12).default(1), upgrade: z.boolean().default(false) }),
  pay: z.strictObject({ amount: z.number().int().min(1).max(1e10), method: z.enum(['cash', 'transfer', 'edc', 'qris']), reference: text(80).optional(), key: text(80, 8) }).refine(p => p.method === 'cash' || p.reference, 'Isi nomor referensi pembayaran.'),
  reason: z.strictObject({ reason: text(200, 5) }),
  memberEdit: z.strictObject({ name: text(80, 2), email: z.email().max(120).nullable(), born: day.nullable(), sex: z.enum(['P', 'L']).nullable(), address: text(200).nullable(), emergencyName: text(80).nullable(), emergencyPhone: text(20).nullable(), guardianName: text(80, 2).nullable(), phone: text(20, 8), privacyAccepted: z.literal(true) }).partial().refine(x => Object.keys(x).length, 'Tidak ada yang diubah.'),
  staff: z.strictObject({ name: text(80, 2), username: z.string().trim().toLowerCase().regex(/^[a-z0-9._-]{3,40}$/, 'Username memakai huruf kecil, angka, titik, atau strip, minimal 3 karakter.'), role: z.enum(['admin', 'trainer']), branchIds: z.array(id).min(1).max(50) }),
  staffEdit: z.strictObject({ active: z.boolean().optional(), resetPassword: z.literal(true).optional() }).refine(x => Object.keys(x).length, 'Tidak ada yang diubah.'),
  refund: z.strictObject({ reason: z.enum(['wrong_amount', 'wrong_package', 'paid_twice']), note: text(300, 5), excess: z.strictObject({ amount: z.number().int().min(1).max(1e10), method: z.enum(['cash', 'transfer', 'edc', 'qris']), reference: text(80).optional(), key: text(80, 8) }).refine(p => p.method === 'cash' || p.reference, 'Isi nomor referensi pembayaran.').optional() }),
  decide: z.strictObject({ approve: z.boolean(), note: text(300).optional() }).refine(d => d.approve || d.note, 'Isi alasan penolakan.'),
  scan: z.strictObject({ branchId: id, token: text(120).optional(), memberId: id.optional() }).refine(s => !s.token !== !s.memberId, 'Kirim kode QR atau member.'),
  cond: z.strictObject({ phase: z.enum(['in', 'out']), energy: z.number().int().min(1).max(5).optional(), sleepHours: z.number().min(0).max(24).optional(), pain: text(100).optional(), weightKg: z.number().min(20).max(350).optional() }),
  rules: z.strictObject({ ...cal.calendarRules, cancelHours: z.number().int().min(0).max(72), swapPerMonth: z.number().int().min(0).max(31), quotaReturnDays: z.number().int().min(1).max(365), freeCommission: z.number().int().min(0).max(100), radius: z.number().int().min(25).max(1000), upgradeCredit: z.enum(['per_day', 'none']), scanPerDay: z.number().int().min(0).max(50), scanPerMonth: z.number().int().min(0).max(1e6), photoMax: z.number().int().min(0).max(500), otpPerDay: z.number().int().min(0).max(1e5), pointVisit: pts, streakDays: z.number().int().min(1).max(7), streakWeeks: z.number().int().min(1).max(52), pointStreak: pts, pointReferral: pts, pointDays: z.number().int().min(30).max(1095), ...frz.freezeRules }).partial(),
  photo: z.strictObject({ image: z.base64().min(100).max(950_000, 'Foto terlalu besar.') }),
  consents,
};
const parse = (s, v) => { const r = s.safeParse(v ?? {}); if (!r.success) { const i = r.error.issues[0]; throw new Reject(400, 'invalid', /^(Invalid|Too|Unrecognized)/.test(i.message) ? `Isian ${i.path.join('.') || 'data'} tidak valid.` : i.message, { field: i.path.join('.') }); } return r.data; };
/** Aturan yang ditambahkan setelah gym dibuat. Nilai di database menang. */
const RULES = { ...cal.CALENDAR_RULES, scanPerDay: 10, scanPerMonth: 3000, photoMax: 60, otpPerDay: 300, pointVisit: 20, streakDays: 1, streakWeeks: 4, pointStreak: 50, pointReferral: 150, pointDays: 365, ...frz.FREEZE_RULES };
export const withRules = gym => ({ ...gym, rules: { ...RULES, ...gym.rules } });
const WEB = { '/': ['index.html', 'text/html; charset=utf-8'], '/app.js': ['app.js', 'text/javascript; charset=utf-8'], '/style.css': ['style.css', 'text/css; charset=utf-8'] };

export async function buildApp({ db, qrSecret, now = () => new Date(), vision = null, photoKeys = [], senders = new Map(), foods = loadFoods(), cookieSecure = true, trustProxy = false, logger = false, limits = { login: 10, register: 5, all: 300, token: 1500 } }) {
  if (!qrSecret || qrSecret.length < 32) throw new Error('QR_SECRET minimal 32 karakter');
  const app = Fastify({ logger: logger && { ...(logger === true ? {} : logger), serializers: { req: r => ({ method: r.method, path: r.url.split('?')[0], ip: r.ip }) } }, trustProxy, bodyLimit: 1e6 });
  // Banyak ponsel memakai satu IP di WiFi gym. Permintaan dengan token punya batas sendiri per IP yang lebih longgar.
  const byIp = req => req.ip, hasToken = req => /^Bearer ./.test(req.headers.authorization ?? '') || (req.headers.cookie ?? '').includes(auth.COOKIE + '=');
  await app.register(rateLimit, { keyGenerator: req => (hasToken(req) ? 't:' : '') + req.ip, max: (req, key) => key.startsWith('t:') ? limits.token : limits.all, timeWindow: '1 minute', errorResponseBuilder: () => new Reject(429, 'rate', 'Terlalu banyak permintaan. Coba lagi sebentar.') });
  app.addHook('onSend', async (req, rep) => { rep.headers({ 'x-content-type-options': 'nosniff', 'x-frame-options': 'DENY', 'referrer-policy': 'no-referrer', 'content-security-policy': "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'" }); if (req.url.startsWith('/v1/')) rep.header('cache-control', 'no-store'); });
  app.setErrorHandler((e, req, rep) => {
    if (e instanceof Reject) return rep.code(e.status).send({ error: e.code, message: e.message, ...e.extra });
    if (e.code === '23P01' && cal.CLASH[e.constraint]) return rep.code(409).send({ error: 'clash', message: cal.CLASH[e.constraint] });
    if (['23505', '23P01', '40001', '40P01'].includes(e.code)) return rep.code(409).send({ error: 'conflict', message: 'Data baru saja berubah. Muat ulang lalu coba lagi.' });
    if (e.statusCode >= 400 && e.statusCode < 500) return rep.code(e.statusCode).send({ error: 'invalid', message: 'Permintaan tidak valid.' });
    req.log.error(e); return rep.code(500).send({ error: 'server', message: 'Terjadi kesalahan di server.' });
  });
  app.setNotFoundHandler((req, rep) => rep.code(404).send({ error: 'not_found', message: 'Halaman tidak ditemukan.' }));
  for (const [u, [f, t]] of Object.entries(WEB)) { const body = readFileSync(new URL('../public/' + f, import.meta.url)); app.get(u, (req, rep) => rep.type(t).header('cache-control', 'no-cache').send(body)); }
  app.get('/health', async () => { await db.gyms(); return { ok: true }; });

  const ctxOf = async (q, gymId, actorId) => { const gym = await q.one('select * from gym where id = $1', [gymId]), t = now(); gym.rules = { ...RULES, ...gym.rules }; return { gym, actorId, wa: senders.has(gym.slug), now: t, today: localDate(t, gym.timezone) }; };
  /** Endpoint dengan login. `roles` wajib diisi supaya tidak ada endpoint yang terbuka tanpa sengaja. */
  const on = (method, url, roles, fn, { allowTemp = false } = {}) => app.route({ method, url: '/v1' + url, handler: async (req, rep) => {
    const token = auth.readToken(req), gymId = token?.split('.')[0]; if (!id.safeParse(gymId).success) throw new Reject(401, 'no_session', 'Silakan login lagi.');
    if (req.params.id && !id.safeParse(req.params.id).success) throw new Reject(404, 'not_found', 'Data tidak ditemukan.');
    const r = await db.gym(gymId, async q => {
      const me = await auth.loadSession(q, token, now()); if (!roles.includes(me.role)) throw new Reject(403, 'forbidden', 'Anda tidak punya akses ke bagian ini.');
      if (me.must_change && !allowTemp) throw new Reject(403, 'must_change', 'Ganti password sementara dulu.');
      const ctx = { ...await ctxOf(q, gymId, me.id), me, token };
      ctx.mine = b => { if (me.branches && !me.branches.includes(b)) throw new Reject(403, 'other_branch', 'Data ini milik cabang lain.'); };
      if (me.role === 'member') { ctx.member = await q.one('select * from member where account_id = $1', [me.id]); if (!ctx.member) throw new Reject(403, 'forbidden', 'Akun ini belum terhubung ke data member.'); }
      return fn({ q, ctx, req, rep });
    });
    return typeof r === 'function' ? r() : r; // pekerjaan lambat dijalankan setelah transaksi selesai
  } });
  const STAFF = ['owner', 'admin'], ANY = ['owner', 'admin', 'trainer', 'member'], ME = ['member'];
  const memberFor = async (q, ctx, i) => { const m = await q.one('select * from member where id = $1', [i]); if (!m) throw new Reject(404, 'not_found', 'Member tidak ditemukan.'); ctx.mine(m.branch_id); return m; };
  const invoiceFor = async (q, ctx, i) => { const v = await q.one('select * from invoice where id = $1', [i]); if (!v) throw new Reject(404, 'not_found', 'Tagihan tidak ditemukan.'); ctx.mine(v.branch_id); return v; };
  const invoices = (q, memberId) => q.rows('select i.*, (select coalesce(sum(amount),0)::bigint from payment p where p.invoice_id = i.id and not p.excess) as paid from invoice i where member_id = $1 order by created_at desc', [memberId]);

  // --- akun
  app.post('/v1/login', { config: { rateLimit: { keyGenerator: byIp, max: limits.login, timeWindow: '1 minute' } } }, async (req, rep) => {
    const b = parse(S.login, req.body), { maxAge, ...r } = await auth.login(db, await db.findGym(b.gym), b.username, b.password, now(), req.ip);
    if (req.headers['x-requested-with'] !== 'gym') return r;
    rep.header('set-cookie', `${auth.COOKIE}=${r.token}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${maxAge}${cookieSecure ? '; Secure' : ''}`); const { token, ...web } = r; return web;
  });
  /** Dikirim setelah transaksi selesai. Kode tidak pernah masuk log atau antrean. `waitMs` adalah waktu tunggu paling lama di antrean pengirim. */
  const sendCode = async (gym, { id, phone, code }, waitMs) => {
    try { await senders.get(gym.slug).otp(phone, { id, code, gym: gym.name, minutes: otp.otpMinutes, waitMs }); }
    catch (e) { app.log.error('kode gagal dikirim: ' + e.message); if (e.unsent) await db.gym(gym.id, q => otp.dropCode(q, id, now())); throw new Reject(502, 'wa_failed', 'Kode gagal dikirim. Coba lagi sebentar.'); }
  };
  const ipLimit = { config: { rateLimit: { keyGenerator: byIp, max: limits.login, timeWindow: '1 minute' } } }, code6 = z.string().regex(/^[0-9]{6}$/, 'Kode harus 6 angka.');
  const waGym = async slug => { const gym = await db.findGym(slug); if (!gym) throw new Reject(404, 'not_found', 'Gym tidak ditemukan.'); if (!senders.has(gym.slug)) throw new Reject(503, 'wa_off', 'Kode lewat WhatsApp belum aktif di gym ini. Minta login ke admin.'); return gym; };
  app.post('/v1/login/code', ipLimit, async req => {
    const { gym: slug, ...b } = parse(z.strictObject({ gym: text(40), phone: text(20, 8), ticket: id }), req.body), gym = await waGym(slug);
    const send = await db.gym(gym.id, async q => otp.requestLogin(q, await ctxOf(q, gym.id, null), qrSecret, { ...b, ip: req.ip }));
    if (send?.limit === 'gym') req.log.error('batas kode harian tercapai di gym ' + gym.slug);
    if (send?.code) sendCode(gym, send, 120_000).catch(e => { if (!(e instanceof Reject)) req.log.error(e); }); // tidak ditunggu, supaya lamanya jawaban tidak membocorkan nomor yang terdaftar
    return { minutes: otp.otpMinutes };
  });
  app.post('/v1/login/code/confirm', ipLimit, async req => {
    const { gym: slug, ...b } = parse(z.strictObject({ gym: text(40), tickets: z.array(id).min(1).max(5), code: code6, next: S.password.shape.next }), req.body), gym = await waGym(slug);
    const r = await db.gym(gym.id, async q => otp.confirmLogin(q, await ctxOf(q, gym.id, null), qrSecret, b)); if (!r) throw otp.badCode(); const { maxAge, ...out } = r; return out;
  });
  on('POST', '/my/photo-code', ME, async ({ q, ctx, req }) => {
    if (!ctx.wa) throw new Reject(503, 'wa_off', 'Kode lewat WhatsApp belum aktif di gym ini.'); const { send, ...r } = await otp.requestPhoto(q, ctx, photoKeys, qrSecret, { ...parse(z.strictObject({ ticket: id }), req.body), ip: req.ip });
    return async () => { await sendCode(ctx.gym, send, 15_000); return r; };
  });
  on('POST', '/my/photo-code/confirm', ME, ({ q, ctx, req }) => otp.confirmPhoto(q, ctx, photoKeys, qrSecret, parse(z.strictObject({ tickets: z.array(id).min(1).max(5), code: code6, pin: photo.pinBody.shape.pin }), req.body)));
  on('POST', '/members/:id/invite', STAFF, async ({ q, ctx, req }) => {
    if (!ctx.wa) throw new Reject(503, 'wa_off', 'WhatsApp belum aktif di gym ini.'); await memberFor(q, ctx, req.params.id); return inviteAgain(q, ctx, await bill.lockMember(q, req.params.id));
  });
  on('POST', '/logout', ANY, async ({ q, ctx, rep }) => { await q.query('delete from session where token_hash = $1', [sha(ctx.token)]); rep.header('set-cookie', `${auth.COOKIE}=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0`); return { ok: true }; }, { allowTemp: true });
  on('POST', '/password', ANY, async ({ q, ctx, req }) => { const no = await auth.changePassword(q, ctx, ctx.token, parse(S.password, req.body)); if (no) return no; if (ctx.member) await photo.passwordChanged(q, ctx); return { ok: true }; }, { allowTemp: true });
  on('GET', '/me', ANY, async ({ q, ctx }) => ({ id: ctx.me.id, name: ctx.me.name, role: ctx.me.role, mustChange: ctx.me.must_change, gym: { name: ctx.gym.name, utcOffset: offsetOf(ctx.now, ctx.gym.timezone), rules: ctx.me.role === 'member' ? undefined : ctx.gym.rules }, today: ctx.today, branches: (await q.rows('select id, name from branch where active order by name')).filter(b => !ctx.me.branches || ctx.me.role === 'member' || ctx.me.branches.includes(b.id)) }), { allowTemp: true });
  app.post('/v1/register', { config: { rateLimit: { keyGenerator: byIp, max: limits.register, timeWindow: '1 minute' } } }, async req => {
    const b = parse(S.register, req.body), gym = await db.findGym(b.gym); if (!gym) throw new Reject(404, 'not_found', 'Gym tidak ditemukan.');
    // Jawaban sama walaupun nomor sudah terdaftar, supaya keanggotaan seseorang tidak bisa ditebak dari luar.
    await db.gym(gym.id, async q => { const ctx = await ctxOf(q, gym.id, null); mem.checkAge(ctx, b); return mem.createMember(q, ctx, b); }).catch(async e => { if (!['phone_used', '23505'].includes(e.code)) throw e; await db.gym(gym.id, async q => mem.reapply(q, await ctxOf(q, gym.id, null), b)); });
    return { ok: true, message: 'Pendaftaran diterima. Admin akan menghubungi Anda.' };
  });
  app.get('/v1/gyms/:slug/branches', async req => { const gym = await db.findGym(String(req.params.slug)); if (!gym) throw new Reject(404, 'not_found', 'Gym tidak ditemukan.'); return { name: gym.name, branches: await db.gym(gym.id, q => q.rows('select id, name from branch where active order by name')) }; });

  // --- member, dikelola staf
  on('GET', '/members', STAFF, async ({ q, ctx, req }) => {
    const s = `%${String(req.query.q ?? '').slice(0, 60).replace(/[\\%_]/g, '\\$&')}%`, ph = phone(req.query.q || 'x').replace(/^\+62$/, '-');
    const st = { active: 'where active', inactive: 'where not active', owing: 'where owing' }[parse(z.enum(['all', 'active', 'inactive', 'owing']), req.query.status ?? 'all')] ?? '';
    return q.rows(`select * from (select m.id, m.code, m.name, m.phone, m.status, m.created_at, b.name as branch, (select max(upper(during) - 1) from membership_period p where p.member_id = m.id and p.status = 'active') as until, exists (select 1 from membership_period p where p.member_id = m.id and p.status = 'active' and p.during @> $3::date) as active, exists (select 1 from invoice i where i.member_id = m.id and i.status = 'open') as owing
      from member m join branch b on b.id = m.branch_id where ($2::uuid[] is null or m.branch_id = any($2)) and (m.name ilike $1 or m.code ilike $1 or m.phone like $4)) x ${st} order by created_at desc limit 50`, [s, ctx.me.branches, ctx.today, `%${ph}%`]);
  });
  on('POST', '/members', STAFF, async ({ q, ctx, req }) => { const b = parse(S.member, req.body); ctx.mine(b.branchId); mem.checkAge(ctx, b); return mem.createMember(q, ctx, b); });
  on('DELETE', '/members/:id', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return mem.deleteRegistration(q, ctx, req.params.id); });
  on('POST', '/members/import', ['owner'], async ({ q, ctx, req }) => {
    const b = parse(S.import, req.body), seen = new Set(), errors = [], ok = [], br = Object.fromEntries((await q.rows('select id, name from branch')).map(x => [x.name.toLowerCase(), x.id]));
    const have = new Set((await q.rows('select phone from member')).map(x => x.phone)), R = z.object({ name: text(80, 2), phone: text(20, 8), email: z.email().or(z.literal('')).optional(), born: day.or(z.literal('')).optional(), branch: text(60) });
    b.rows.forEach((r, i) => { const p = R.safeParse(r); if (!p.success) return errors.push({ row: i + 1, message: `Kolom ${p.error.issues[0].path[0] ?? 'data'} tidak valid.` }); const d = p.data, h = phone(d.phone), v = br[d.branch.toLowerCase()]; const e = !/^\+[0-9]{9,15}$/.test(h) ? 'Nomor WhatsApp tidak valid.' : !v ? `Cabang ${d.branch} tidak ada.` : have.has(h) ? 'Nomor sudah terdaftar.' : seen.has(h) ? 'Nomor muncul dua kali di file.' : null; if (e) return errors.push({ row: i + 1, message: e }); seen.add(h); ok.push({ name: d.name, phone: h, email: d.email || undefined, born: d.born || undefined, branchId: v }); });
    if (b.dryRun || errors.length) return { imported: 0, valid: ok.length, errors };
    // Data lama belum punya bukti persetujuan privasi, jadi dicatat belum disetujui.
    for (const d of ok) await mem.createMember(q, ctx, { ...d, consents: { privacy: false } }); return { imported: ok.length, valid: ok.length, errors };
  });
  const view = async (q, ctx, m) => ({ member: m, coach: m.coach_id ? await q.one('select id, name from account where id = $1', [m.coach_id]) : null, membership: await bill.activeUntil(q, m.id, ctx.today), quota: await bill.quotas(q, m.id, ctx.today), invoices: await invoices(q, m.id), visits: await q.rows(`select v.id, v.in_at, v.out_at, v.estimated, v.manual, b.name as branch${ctx.member ? ', v.condition' : ''} from visit v join branch b on b.id = v.branch_id where member_id = $1 order by in_at desc limit 30`, [m.id]) });
  on('GET', '/members/:id', STAFF, async ({ q, ctx, req }) => { const m = await memberFor(q, ctx, req.params.id); return { ...await view(q, ctx, m), rewards: await reward.forStaff(q, ctx, m), wa: { on: ctx.wa, last: await lastMessage(q, m.id) } }; });
  on('POST', '/members/:id/referral', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return reward.setReferral(q, ctx, req.params.id, parse(z.strictObject({ code: text(20) }), req.body).code); });
  on('PATCH', '/members/:id', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return mem.updateMember(q, ctx, req.params.id, parse(S.memberEdit, req.body)); });
  on('GET', '/expiring', STAFF, ({ q, ctx }) => expiring(q, ctx));
  on('GET', '/report', ['owner'], ({ q, ctx, req }) => report(q, ctx, parse(z.strictObject({ days: z.coerce.number().int().min(1).max(366).default(30), branchId: id.optional() }), { ...req.query })));

  // --- coach. Hanya member yang didampingi, dan catatan latihannya hanya setelah member mengizinkan.
  on('GET', '/coaches', STAFF, ({ q, ctx }) => coach.coaches(q, ctx.me.branches));
  on('PUT', '/members/:id/coach', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return coach.setCoach(q, ctx, req.params.id, parse(z.strictObject({ coachId: id.nullable() }), req.body).coachId); });
  const COACH = ['trainer'], doc = req => parse(id, req.params.doc).toLowerCase();
  on('GET', '/coach/members', COACH, ({ q, ctx }) => coach.myMembers(q, ctx));
  on('GET', '/coach/members/:id', COACH, ({ q, ctx, req }) => coach.memberDetail(q, ctx, req.params.id));
  on('PUT', '/coach/members/:id/routines/:doc', COACH, ({ q, ctx, req }) => coach.saveRoutine(q, ctx, req.params.id, doc(req), parse(coach.routineBody, req.body)));
  on('DELETE', '/coach/members/:id/routines/:doc', COACH, ({ q, ctx, req }) => coach.removeRoutine(q, ctx, req.params.id, doc(req)));
  on('PUT', '/coach/members/:id/workouts/:doc', COACH, ({ q, ctx, req }) => coach.saveWorkout(q, ctx, req.params.id, doc(req), parse(coach.workoutBody, req.body)));

  on('GET', '/staff', ['owner'], ({ q }) => q.rows("select a.id, a.username, a.name, a.role, a.active, array(select b.name from account_branch x join branch b on b.id = x.branch_id where x.account_id = a.id order by b.name) as branches from account a where a.role in ('admin','trainer') order by a.name"));
  on('POST', '/staff', ['owner'], ({ q, ctx, req }) => mem.createStaff(q, ctx, parse(S.staff, req.body)));
  on('PATCH', '/staff/:id', ['owner'], ({ q, ctx, req }) => mem.updateStaff(q, ctx, req.params.id, parse(S.staffEdit, req.body)));
  on('POST', '/members/:id/login', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return mem.issueLogin(q, ctx, req.params.id); });
  on('POST', '/members/:id/invoices', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return bill.createInvoice(q, ctx, { memberId: req.params.id, ...parse(S.invoice, req.body) }); });

  // --- paket dan uang
  on('GET', '/packages', ANY, ({ q, ctx }) => q.rows(`select * from package ${ctx.me.role === 'member' ? 'where active' : ''} order by kind, price`));
  on('POST', '/packages', STAFF, async ({ q, ctx, req }) => { const p = parse(S.pkg, req.body), r = await q.one('insert into package (gym_id, kind, name, price, months, valid_days, pt_sessions, class_sessions, free_sessions, goal, description) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) returning *', [ctx.gym.id, p.kind, p.name, p.price, p.months ?? null, p.kind === 'membership' ? null : p.validDays, p.ptSessions, p.classSessions, p.freeSessions, p.goal ?? null, p.description ?? null]); await bill.audit(q, ctx, 'package.create', 'package', r.id, p); return r; });
  on('PATCH', '/packages/:id', STAFF, async ({ q, ctx, req }) => { const b = parse(z.strictObject({ price: money.optional(), active: z.boolean().optional(), goal: GOAL.nullable().optional(), description: text(200).nullable().optional() }).refine(x => Object.keys(x).length, 'Tidak ada yang diubah.'), req.body), o = await q.one('select * from package where id = $1 for update', [req.params.id]); if (!o) throw new Reject(404, 'not_found', 'Paket tidak ditemukan.'); await bill.audit(q, ctx, 'package.update', 'package', o.id, { from: { price: o.price, active: o.active }, to: b }); return q.one('update package set price = $2, active = $3, goal = $4, description = $5 where id = $1 returning *', [o.id, b.price ?? o.price, b.active ?? o.active, b.goal === undefined ? o.goal : b.goal, b.description === undefined ? o.description : b.description]); });
  on('GET', '/invoices', STAFF, ({ q, ctx, req }) => q.rows(`select i.id, i.number, i.kind, i.snapshot->>'name' as package, i.amount, i.status, i.due_on, i.due_on < $3::date and i.status = 'open' as late, m.id as member_id, m.name, b.name as branch, (select coalesce(sum(amount),0)::bigint from payment p where p.invoice_id = i.id) as paid from invoice i join member m on m.id = i.member_id join branch b on b.id = i.branch_id where ($1::uuid[] is null or i.branch_id = any($1)) and i.status = $2 order by i.due_on, i.number limit 200`, [ctx.me.branches, parse(z.enum(['open', 'paid', 'void', 'refunded']).default('open'), req.query.status ?? 'open'), ctx.today]));
  on('POST', '/invoices/:id/payments', STAFF, async ({ q, ctx, req }) => { await invoiceFor(q, ctx, req.params.id); return bill.pay(q, ctx, req.params.id, parse(S.pay, req.body)); });
  on('POST', '/invoices/:id/void', STAFF, async ({ q, ctx, req }) => { await invoiceFor(q, ctx, req.params.id); return bill.voidInvoice(q, ctx, req.params.id, parse(S.reason, req.body).reason); });
  on('POST', '/invoices/:id/refund', STAFF, async ({ q, ctx, req }) => { await invoiceFor(q, ctx, req.params.id); return bill.requestRefund(q, ctx, req.params.id, parse(S.refund, req.body)); });
  on('GET', '/refunds', ['owner'], ({ q }) => q.rows("select r.*, i.number, m.name, a.name as requester from refund r join invoice i on i.id = r.invoice_id join member m on m.id = i.member_id join account a on a.id = r.requested_by where r.status = 'pending' order by r.requested_at"));
  on('POST', '/refunds/:id/decide', ['owner'], ({ q, ctx, req }) => bill.decideRefund(q, ctx, req.params.id, parse(S.decide, req.body)));
  on('GET', '/members/:id/freezes', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return frz.freezes(q, req.params.id); });
  on('GET', '/freezes', STAFF, ({ q, ctx }) => frz.pending(q, ctx.me.branches));
  on('POST', '/members/:id/freezes', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return frz.requestFreeze(q, ctx, req.params.id, parse(frz.freezeBody, req.body)); });
  const freezeFor = async (q, ctx, i) => { const m = await frz.memberOf(q, i); if (!m) throw new Reject(404, 'not_found', 'Freeze tidak ditemukan.'); await memberFor(q, ctx, m); };
  on('POST', '/freezes/:id/decide', STAFF, async ({ q, ctx, req }) => { await freezeFor(q, ctx, req.params.id); return frz.decideFreeze(q, ctx, req.params.id, parse(S.decide, req.body)); });
  on('POST', '/freezes/:id/end', STAFF, async ({ q, ctx, req }) => { await freezeFor(q, ctx, req.params.id); return frz.endFreeze(q, ctx, req.params.id); });
  on('PATCH', '/rules', ['owner'], async ({ q, ctx, req }) => { const b = parse(S.rules, req.body), r = { ...ctx.gym.rules, ...b }; await q.query('update gym set rules = $2 where id = $1', [ctx.gym.id, r]); await bill.audit(q, ctx, 'rules.update', 'gym', ctx.gym.id, { from: ctx.gym.rules, to: r }); return r; });
  on('GET', '/registrations', STAFF, ({ q, ctx, req }) => mem.registrations(q, ctx.me.branches, Math.min(1e5, Math.max(0, parseInt(req.query.offset, 10) || 0))));
  on('POST', '/registrations/:id/done', STAFF, async ({ q, ctx, req }) => { await memberFor(q, ctx, req.params.id); return mem.reapplyDone(q, ctx, req.params.id); });
  on('GET', '/summary', STAFF, async ({ q, ctx }) => q.rows(`select b.id, b.name, (select count(*)::int from visit v where v.branch_id = b.id and v.in_on = $2::date) as visits, (select count(*)::int from visit v where v.branch_id = b.id and v.out_at is null and v.in_on = $2::date) as inside,
      (select count(distinct p.member_id)::int from membership_period p join member m on m.id = p.member_id where m.branch_id = b.id and p.status = 'active' and p.during @> $2::date) as active,
      (select coalesce(sum(i.amount - (select coalesce(sum(amount),0) from payment p where p.invoice_id = i.id)),0)::bigint from invoice i where i.branch_id = b.id and i.status = 'open') as outstanding,
      (select coalesce(sum(p.amount),0)::bigint from payment p join invoice i on i.id = p.invoice_id where i.branch_id = b.id and p.received_on = $2::date) - (select coalesce(sum(r.amount),0)::bigint from refund r join invoice i on i.id = r.invoice_id where i.branch_id = b.id and r.status = 'approved' and (r.decided_at at time zone $3)::date = $2::date) as received
      from branch b where b.active and ($1::uuid[] is null or b.id = any($1)) order by b.name`, [ctx.me.branches, ctx.today, ctx.gym.timezone]));

  // --- kunjungan. Member boleh masuk di semua cabang, jadi pencarian meja depan lintas cabang dengan data seperlunya.
  on('GET', '/frontdesk/search', STAFF, ({ q, ctx, req }) => { const s = String(req.query.q ?? '').trim().slice(0, 60); if (s.length < 3) throw new Reject(400, 'invalid', 'Ketik minimal 3 huruf.'); return q.rows("select m.id, m.code, m.name, exists (select 1 from membership_period p where p.member_id = m.id and p.status = 'active' and p.during @> $2::date) as active, exists (select 1 from visit v where v.member_id = m.id and v.out_at is null and v.in_on = $2::date) as inside from member m where m.status = 'joined' and (m.name ilike $1 or m.code ilike $1) order by m.name limit 10", [`%${s.replace(/[\\%_]/g, '\\$&')}%`, ctx.today]); });
  on('POST', '/visits/scan', STAFF, async ({ q, ctx, req }) => { const b = parse(S.scan, req.body); ctx.mine(b.branchId); if (!await q.one('select 1 from branch where id = $1 and active', [b.branchId])) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.'); const memberId = b.memberId ?? readQr(qrSecret, ctx.gym.id, b.token, +ctx.now); if (!memberId) throw new Reject(422, 'bad_qr', 'Kode QR sudah berganti atau tidak valid. Minta member membuka kartunya lagi.'); return scan(q, ctx, { memberId, branchId: b.branchId, manual: !!b.memberId }); });

  // --- latihan
  on('GET', '/equipment', ANY, ({ q, ctx }) => train.equipment(q, ctx.me.role === 'member' ? null : ctx.me.branches));
  on('PUT', '/branches/:id/equipment', STAFF, async ({ q, ctx, req }) => {
    const b = parse(train.equipmentBody, req.body); ctx.mine(req.params.id); if (!await q.one('select 1 from branch where id = $1', [req.params.id])) throw new Reject(404, 'not_found', 'Cabang tidak ditemukan.');
    await q.query('insert into branch_equipment (gym_id, branch_id, equipment, status) values ($1,$2,$3,$4) on conflict (gym_id, branch_id, equipment) do update set status = excluded.status', [ctx.gym.id, req.params.id, b.equipment, b.status]); await bill.audit(q, ctx, 'equipment.update', 'branch', req.params.id, b); return { ok: true };
  });
  on('POST', '/my/sync', ME, ({ q, ctx, req }) => train.sync(q, ctx, parse(train.syncBody, req.body)));

  // --- kalender
  const CREW = ['owner', 'admin', 'trainer'], q1 = (req, s) => parse(s, { ...req.query });
  on('GET', '/calendar', CREW, ({ q, ctx, req }) => cal.calendar(q, ctx, q1(req, cal.body.range)));
  on('GET', '/rooms', STAFF, ({ q, ctx }) => cal.rooms(q, ctx));
  on('POST', '/rooms', STAFF, ({ q, ctx, req }) => cal.addRoom(q, ctx, parse(cal.body.room, req.body)));
  on('PATCH', '/rooms/:id', STAFF, ({ q, ctx, req }) => cal.editRoom(q, ctx, req.params.id, parse(cal.body.roomEdit, req.body)));
  on('GET', '/trainers', ANY, ({ q, ctx }) => cal.trainers(q, ctx));
  on('PUT', '/trainers/:id/hours', STAFF, ({ q, ctx, req }) => cal.setHours(q, ctx, req.params.id, parse(cal.body.hours, req.body)));
  on('GET', '/trainers/:id/slots', ANY, ({ q, ctx, req }) => cal.slots(q, ctx, req.params.id, parse(day, req.query.date)));
  on('POST', '/events', STAFF, ({ q, ctx, req }) => cal.addEvents(q, ctx, parse(cal.body.event, req.body)));
  on('GET', '/events/:id', CREW, ({ q, ctx, req }) => cal.eventDetail(q, ctx, req.params.id));
  on('PATCH', '/events/:id', CREW, ({ q, ctx, req }) => cal.editEvent(q, ctx, req.params.id, parse(cal.body.eventEdit, req.body)));
  on('POST', '/events/:id/cancel', CREW, ({ q, ctx, req }) => cal.cancelEvent(q, ctx, req.params.id, parse(cal.body.cancel, req.body)));
  on('POST', '/events/:id/bookings', STAFF, async ({ q, ctx, req }) => cal.bookClass(q, ctx, req.params.id, parse(z.strictObject({ memberId: id }), req.body).memberId));
  on('POST', '/bookings/:id/cancel', STAFF, ({ q, ctx, req }) => cal.cancelByStaff(q, ctx, req.params.id, parse(cal.body.release, req.body)));
  on('POST', '/bookings/:id/mark', CREW, ({ q, ctx, req }) => cal.mark(q, ctx, req.params.id, parse(cal.body.mark, req.body)));
  on('GET', '/sessions/review', STAFF, ({ q, ctx }) => ses.toReview(q, ctx));
  on('POST', '/sessions/:id/decide', STAFF, ({ q, ctx, req }) => ses.decide(q, ctx, req.params.id, parse(S.decide, req.body)));
  on('GET', '/ratings', CREW, ({ q, ctx }) => ses.ratings(q, ctx));
  on('POST', '/my/sessions/:id', ME, ({ q, ctx, req }) => ses.answer(q, ctx, req.params.id, parse(ses.answerBody, req.body)));
  on('POST', '/members/:id/pt', CREW, async ({ q, ctx, req }) => {
    const b = parse(cal.body.pt, req.body); if (ctx.me.role === 'trainer') { if (b.trainerId !== ctx.me.id || !await q.one('select 1 from member where id = $1 and coach_id = $2', [req.params.id, ctx.me.id])) throw new Reject(403, 'forbidden', 'Coach hanya bisa memesankan sesi dengan dirinya untuk member yang didampingi.'); } else { ctx.mine(b.branchId); }
    return cal.bookPt(q, ctx, b, req.params.id);
  });
  on('GET', '/my/calendar', ME, ({ q, ctx, req }) => cal.myCalendar(q, ctx, q1(req, cal.body.range)));
  on('POST', '/my/bookings', ME, ({ q, ctx, req }) => cal.bookClass(q, ctx, parse(z.strictObject({ eventId: id }), req.body).eventId, ctx.member.id));
  on('POST', '/my/waitlist', ME, ({ q, ctx, req }) => cal.joinWait(q, ctx, parse(z.strictObject({ eventId: id }), req.body).eventId));
  on('DELETE', '/my/waitlist/:id', ME, ({ q, ctx, req }) => cal.leaveWait(q, ctx, req.params.id));
  on('POST', '/my/pt', ME, ({ q, ctx, req }) => cal.bookPt(q, ctx, parse(cal.body.pt, req.body), ctx.member.id));
  on('POST', '/my/bookings/:id/cancel', ME, ({ q, ctx, req }) => cal.cancelMine(q, ctx, req.params.id));
  on('POST', '/my/bookings/:id/move', ME, ({ q, ctx, req }) => cal.moveMine(q, ctx, req.params.id, parse(cal.body.move, req.body)));

  // --- absensi karyawan
  const CREW_IN = ['admin', 'trainer'], owner = ['owner'];
  on('GET', '/payroll', owner, ({ q, ctx, req }) => pay.recap(q, ctx, parse(pay.month, req.query.month)));
  on('PUT', '/payroll/:id/scheme', owner, ({ q, ctx, req }) => pay.setScheme(q, ctx, req.params.id, parse(pay.schemeBody, req.body)));
  on('POST', '/payroll/adjust', owner, ({ q, ctx, req }) => pay.addAdjust(q, ctx, parse(pay.adjustBody, req.body)));
  on('DELETE', '/payroll/adjust/:id', owner, ({ q, ctx, req }) => pay.dropAdjust(q, ctx, req.params.id));
  on('POST', '/payroll/approve', owner, ({ q, ctx, req }) => pay.approve(q, ctx, parse(pay.approveBody, req.body)));
  // Diminta password setiap kali dibuka. Passwordnya di isi permintaan, jadi tidak ikut tercatat di alamat.
  on('POST', '/my/payslips', CREW_IN, async ({ q, ctx, req }) => await auth.confirmPassword(q, ctx, parse(z.strictObject({ password: S.login.shape.password }), req.body).password) ?? pay.mySlips(q, ctx));
  on('GET', '/my/attendance', CREW_IN, ({ q, ctx }) => att.mine(q, ctx));
  on('POST', '/my/attendance/in', CREW_IN, ({ q, ctx, req }) => att.checkIn(q, ctx, photoKeys, parse(att.punchBody, req.body)));
  on('POST', '/my/attendance/out', CREW_IN, ({ q, ctx, req }) => att.checkOut(q, ctx, photoKeys, parse(att.punchBody, req.body)));
  on('GET', '/attendance', owner, ({ q, req }) => att.list(q, q1(req, att.listQuery)));
  on('GET', '/attendance/pending', owner, ({ q }) => att.pending(q));
  on('POST', '/attendance/:id/decide', owner, ({ q, ctx, req }) => att.decide(q, ctx, req.params.id, parse(S.decide, req.body)));
  on('GET', '/attendance/:id/photo/:phase', CREW, ({ q, ctx, req }) => att.photo(q, ctx, photoKeys, req.params.id, parse(z.enum(['in', 'out']), req.params.phase)));
  on('GET', '/branches/points', owner, ({ q }) => att.points(q));
  on('PUT', '/branches/:id/point', owner, ({ q, ctx, req }) => att.setPoint(q, ctx, req.params.id, parse(att.pointBody, req.body)));

  // --- cuti karyawan, diputuskan pemilik
  on('GET', '/my/leaves', CREW_IN, ({ q, ctx }) => leave.mine(q, ctx));
  on('POST', '/my/leaves/check', CREW_IN, ({ q, ctx, req }) => leave.preview(q, ctx, parse(leave.rangeBody, req.body)));
  on('POST', '/my/leaves', CREW_IN, ({ q, ctx, req }) => leave.request(q, ctx, parse(leave.leaveBody, req.body)));
  on('GET', '/leaves', owner, ({ q }) => leave.list(q));
  on('GET', '/leaves/pending', owner, ({ q, ctx }) => leave.pending(q, ctx));
  on('POST', '/leaves/:id/decide', owner, ({ q, ctx, req }) => leave.decide(q, ctx, req.params.id, parse(z.strictObject({ approve: z.boolean(), note: text(300).optional(), plan: leave.planBody.optional() }).refine(d => d.approve || d.note, 'Isi alasan penolakan.'), req.body)));
  on('POST', '/leaves/:id/cancel', CREW, ({ q, ctx, req }) => leave.cancel(q, ctx, req.params.id));

  // --- makanan
  on('GET', '/foods', ANY, ({ req }) => req.query.v === foods.version ? { version: foods.version } : foods);
  on('POST', '/my/food-scan', ME, async ({ q, ctx, req }) => {
    const buf = Buffer.from(parse(S.photo, req.body).image, 'base64'), mime = mimeOf(buf); if (!mime) throw new Reject(400, 'bad_image', 'Foto harus JPEG atau PNG.');
    if (!await mem.hasConsent(q, ctx.member.id, 'scan_ai')) throw new Reject(403, 'no_consent', 'Izinkan scan makanan dulu di menu Privasi.');
    if (!(await bill.activeUntil(q, ctx.member.id, ctx.today)).active) throw new Reject(403, 'inactive', 'Scan makanan hanya untuk membership yang aktif.');
    if (!vision) throw new Reject(503, 'scan_off', 'Scan makanan belum diaktifkan di gym ini.');
    const scan = await takeScan(q, ctx);
    return async () => {
      try { const r = await vision(buf, mime); return { isFood: r.isFood, items: r.items.map(x => calibrate(foods.foods, x)), scan }; }
      catch (e) { req.log.error({ reason: e.message }, 'scan makanan gagal'); if (e.unprocessed) await db.gym(ctx.gym.id, q2 => giveBackScan(q2, ctx.member.id, ctx.today)); throw new Reject(502, 'scan_failed', 'Foto belum bisa dinilai. ' + (e.unprocessed ? 'Coba lagi sebentar. Jatah scan Anda tidak berkurang.' : 'Coba foto lain yang lebih jelas, atau cari makanannya dari daftar.')); }
    };
  });

  // --- aplikasi member
  on('GET', '/my', ME, async ({ q, ctx }) => ({ ...await view(q, ctx, ctx.member), rewards: await reward.rewards(q, ctx, ctx.member), notices: await notices(q, ctx.member.id), photoEpoch: await photo.photoEpoch(q, ctx.member.id), schedule: await cal.upcoming(q, ctx), toConfirm: await ses.toConfirm(q, ctx.member.id), freezeRules: Object.fromEntries(Object.keys(frz.FREEZE_RULES).map(k => [k, ctx.gym.rules[k]])) }));
  on('POST', '/my/notices/read', ME, ({ q, ctx, req }) => markRead(q, ctx, parse(z.strictObject({ upTo: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER) }), req.body).upTo));
  on('GET', '/my/freezes', ME, ({ q, ctx }) => frz.freezes(q, ctx.member.id, true));
  on('POST', '/my/freezes', ME, ({ q, ctx, req }) => frz.requestFreeze(q, ctx, ctx.member.id, parse(frz.freezeBody, req.body)));
  on('POST', '/my/freezes/:id/cancel', ME, ({ q, ctx, req }) => frz.endFreeze(q, ctx, req.params.id));
  on('PUT', '/my/push-token', ME, ({ q, ctx, req }) => push.saveToken(q, ctx, parse(push.tokenBody, req.body)));
  on('DELETE', '/my/push-token', ME, ({ q, ctx }) => push.dropToken(q, ctx));
  on('POST', '/my/routine-shares', ME, ({ q, ctx, req }) => share.shareRoutine(q, ctx, parse(share.shareBody, req.body)));
  on('GET', '/my/routine-shares/:code', ME, ({ q, ctx, req }) => share.readShare(q, ctx, req.params.code));
  on('DELETE', '/my/routine-shares/:code', ME, ({ q, ctx, req }) => share.stopShare(q, ctx, req.params.code));
  on('GET', '/my/qr', ME, ({ ctx }) => qrToken(qrSecret, ctx.gym.id, ctx.member.id, +ctx.now));
  on('POST', '/my/invoices', ME, ({ q, ctx, req }) => bill.createInvoice(q, ctx, { memberId: ctx.member.id, ...parse(S.invoice, req.body) }));
  // Foto perkembangan: hanya pemiliknya, selalu terenkripsi di database, dan tidak boleh disimpan di cache perantara.
  on('GET', '/my/photos', ME, ({ q, ctx }) => photo.listPhotos(q, ctx, photoKeys));
  const photoId = req => parse(z.uuid(), req.params.id).toLowerCase(); // huruf besar atau kecil menunjuk foto yang sama
  on('GET', '/my/photos/:id', ME, ({ q, ctx, req, rep }) => { rep.header('cache-control', 'no-store'); return photo.readPhoto(q, ctx, photoKeys, photoId(req)); });
  on('PUT', '/my/photos/:id', ME, ({ q, ctx, req }) => photo.savePhoto(q, ctx, photoKeys, photoId(req), parse(photo.photoBody, req.body)));
  on('DELETE', '/my/photos/:id', ME, ({ q, ctx, req }) => photo.deletePhoto(q, ctx, photoId(req)));
  on('POST', '/my/photo-pin', ME, ({ q, ctx, req }) => photo.setPin(q, ctx, photoKeys, parse(photo.pinBody, req.body)));
  on('POST', '/my/photo-unlock', ME, ({ q, ctx, req }) => photo.unlock(q, ctx, photoKeys, parse(photo.pinBody, req.body)));
  on('GET', '/my/consents', ME, async ({ q, ctx }) => Object.fromEntries((await q.rows('select distinct on (kind) kind, granted from consent where member_id = $1 order by kind, id desc', [ctx.member.id])).map(x => [x.kind, x.granted])));
  on('PATCH', '/my/consents', ME, async ({ q, ctx, req }) => { await bill.lockMember(q, ctx.member.id); await mem.setConsents(q, ctx, ctx.member.id, parse(S.consents, req.body)); return { ok: true, healthEpoch: await train.healthEpoch(q, ctx.member.id) }; });
  on('PUT', '/my/visits/:id/condition', ME, async ({ q, ctx, req }) => { const { phase, ...c } = parse(S.cond, req.body); if (!await mem.hasConsent(q, ctx.member.id, 'health')) throw new Reject(403, 'no_consent', 'Izinkan pencatatan data kesehatan dulu di menu Privasi.'); const v = await q.one("update visit set condition = coalesce(condition, '{}') || jsonb_build_object($3::text, $4::jsonb) where id = $1 and member_id = $2 and in_on = $5::date returning id, condition", [req.params.id, ctx.member.id, phase, c, ctx.today]); if (!v) throw new Reject(404, 'not_found', 'Kunjungan hari ini tidak ditemukan.'); return v; });
  return app;
}
