import { buildApp, withRules } from './app.js';
import { fillSeats, waitingClasses } from './calendar.js';
import { makeDb, pgDriver } from './db.js';
import { closeStale } from './visits.js';
import { localDate } from './util.js';
import { loadFoods } from './foods.js';
import { makeVision } from './vision.js';
import { readKeys } from './photos.js';
import { readSenders, sendQueue } from './wa.js';
import { cleanOtp } from './otp.js';
import { tidy } from './attendance.js';
const e = process.env; if (!e.DATABASE_URL) throw new Error('DATABASE_URL belum diisi');
const db = makeDb(pgDriver(e.DATABASE_URL));
const senders = readSenders(e.WA_FILE), app = await buildApp({ db, senders, photoKeys: readKeys(e.PHOTO_KEY), foods: loadFoods(e.FOODS_FILE), vision: e.AI_URL && e.AI_MODEL ? makeVision({ url: e.AI_URL, key: e.AI_KEY, model: e.AI_MODEL }) : null, qrSecret: e.QR_SECRET, cookieSecure: e.COOKIE_SECURE !== 'false', trustProxy: +(e.TRUST_PROXY || 0) || false, logger: true });
async function tutup() { for (const gym of await db.gyms()) { const now = new Date(); await db.gym(gym.id, async q => { await cleanOtp(q, now); await tidy(q, now); await closeStale(q, { gym, now, today: localDate(now, gym.timezone) }); }); await isi(gym.id); } }
async function isi(id) {
  const now = new Date(); for (const e of await db.gym(id, q => waitingClasses(q, now))) await db.gym(id, async q => { const gym = withRules(await q.one('select * from gym where id = $1', [id])); await fillSeats(q, { gym, actorId: null, now, today: localDate(now, gym.timezone) }, e); });
}
const t = setInterval(() => tutup().catch(x => app.log.error(x)), 15 * 6e4); t.unref();
// Antrean WhatsApp. Putaran berikutnya baru dijadwalkan setelah yang ini selesai.
let stop = false, w, jalan = Promise.resolve(); const kirim = async () => { try { for (const g of await db.gyms()) if (!stop && senders.has(g.slug)) await sendQueue(db, g, senders.get(g.slug), () => new Date(), () => stop); } catch (x) { app.log.error(x); } if (!stop) { w = setTimeout(() => { jalan = kirim(); }, 20_000); w.unref(); } }; if (senders.size) jalan = kirim();
await app.listen({ port: +(e.PORT || 3000), host: '0.0.0.0' });
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, async () => { stop = true; clearTimeout(w); clearInterval(t); await app.close(); await jalan; await db.close(); process.exit(0); });
