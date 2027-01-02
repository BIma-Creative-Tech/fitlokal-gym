import { buildApp } from './app.js';
import { eachGym, fillWaiting } from './jobs.js';
import { makeDb, pgDriver } from './db.js';
import { closeStale } from './visits.js';
import { localDate, proxies } from './util.js';
import { loadFoods } from './foods.js';
import { makeVision } from './vision.js';
import { readKeys } from './photos.js';
import { readSenders, sendQueue } from './wa.js';
import { cleanOtp } from './otp.js';
import { readFcm, sendPush } from './push.js';
import { tidy } from './attendance.js';
const e = process.env; if (!e.DATABASE_URL) throw new Error('DATABASE_URL belum diisi');
const db = makeDb(pgDriver(e.DATABASE_URL));
const senders = readSenders(e.WA_FILE), app = await buildApp({ db, senders, photoKeys: readKeys(e.PHOTO_KEY), foods: loadFoods(e.FOODS_FILE), vision: e.AI_URL && e.AI_MODEL ? makeVision({ url: e.AI_URL, key: e.AI_KEY, model: e.AI_MODEL }) : null, qrSecret: e.QR_SECRET, cookieSecure: e.COOKIE_SECURE !== 'false', trustProxy: proxies(e.TRUST_PROXY), logger: true });
const gagal = x => app.log.error(x), tutup = () => eachGym(db, [
  gym => { const now = new Date(); return db.gym(gym.id, async q => { await cleanOtp(q, now); await tidy(q, now); await closeStale(q, { gym, now, today: localDate(now, gym.timezone) }); }); },
  gym => fillWaiting(db, gym.id, new Date(), gagal),
], gagal);
const t = setInterval(() => tutup().catch(x => app.log.error(x)), 15 * 6e4); t.unref();
// Antrean WhatsApp. Putaran berikutnya baru dijadwalkan setelah yang ini selesai.
let stop = false, w, jalan = Promise.resolve(); const kirim = async () => { try { for (const g of await db.gyms()) if (!stop && senders.has(g.slug)) await sendQueue(db, g, senders.get(g.slug), () => new Date(), () => stop); } catch (x) { app.log.error(x); } if (!stop) { w = setTimeout(() => { jalan = kirim(); }, 20_000); w.unref(); } }; if (senders.size) jalan = kirim();
// Push notification lewat FCM, hanya bila file service account diisi. Antrean diperiksa tiap 10 detik.
const fcm = readFcm(e.FCM_CREDENTIALS_FILE); let p, jalanPush = Promise.resolve();
const dorong = async () => { try { for (const g of await db.gyms()) if (!stop) await sendPush(db, g, fcm, () => new Date(), () => stop); } catch (x) { app.log.error(x); } if (!stop) { p = setTimeout(() => { jalanPush = dorong(); }, 10_000); p.unref(); } };
if (fcm) { app.log.info({ project: fcm.project }, 'push FCM aktif'); jalanPush = dorong(); }
await app.listen({ port: +(e.PORT || 3000), host: '0.0.0.0' });
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, async () => { stop = true; clearTimeout(w); clearTimeout(p); clearInterval(t); await app.close(); await jalan; await jalanPush; await db.close(); process.exit(0); });
