import { buildApp } from './app.js';
import { makeDb, pgDriver } from './db.js';
import { closeStale } from './visits.js';
import { localDate } from './util.js';
import { loadFoods } from './foods.js';
import { makeVision } from './vision.js';
import { readKeys } from './photos.js';
const e = process.env; if (!e.DATABASE_URL) throw new Error('DATABASE_URL belum diisi');
const db = makeDb(pgDriver(e.DATABASE_URL));
const app = await buildApp({ db, photoKeys: readKeys(e.PHOTO_KEY), foods: loadFoods(e.FOODS_FILE), vision: e.AI_URL && e.AI_MODEL ? makeVision({ url: e.AI_URL, key: e.AI_KEY, model: e.AI_MODEL }) : null, qrSecret: e.QR_SECRET, cookieSecure: e.COOKIE_SECURE !== 'false', trustProxy: +(e.TRUST_PROXY || 0) || false, logger: true });
async function tutup() { for (const gym of await db.gyms()) { const now = new Date(); await db.gym(gym.id, q => closeStale(q, { gym, now, today: localDate(now, gym.timezone) })); } }
const t = setInterval(() => tutup().catch(x => app.log.error(x)), 15 * 6e4); t.unref();
await app.listen({ port: +(e.PORT || 3000), host: '0.0.0.0' });
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, async () => { clearInterval(t); await app.close(); await db.close(); process.exit(0); });
