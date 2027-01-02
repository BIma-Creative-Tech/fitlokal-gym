import { withRules } from './app.js';
import { fillSeats, waitingClasses } from './calendar.js';
import { localDate } from './util.js';

/** Mengisi tempat kosong dari daftar tunggu di satu gym. Kelas yang gagal dicatat dan dicoba lagi di putaran berikutnya, tanpa menahan kelas lain. */
export async function fillWaiting(db, gymId, now, log = () => {}) {
  let n = 0;
  for (const e of await db.gym(gymId, q => waitingClasses(q, now))) try {
    n += await db.gym(gymId, async q => { const gym = withRules(await q.one('select * from gym where id = $1', [gymId])); return fillSeats(q, { gym, actorId: null, now, today: localDate(now, gym.timezone) }, e); });
  } catch (x) { log(x); }
  return n;
}
/** Setiap pekerjaan di setiap gym berdiri sendiri, jadi satu yang gagal tidak menghentikan yang lain. */
export async function eachGym(db, jobs, log = () => {}) {
  for (const gym of await db.gyms()) for (const job of jobs) try { await job(gym); } catch (x) { log(x); }
}
