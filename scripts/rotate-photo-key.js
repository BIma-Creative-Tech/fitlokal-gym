// Membungkus ulang semua kunci foto dengan kunci pertama di PHOTO_KEY. Jalankan dengan DATABASE_URL milik aplikasi.
import { makeDb, pgDriver } from '../src/db.js'; import { readKeys, rewrapAll } from '../src/photos.js'; import { rewrapAttendance } from '../src/attendance.js';
const keys = readKeys(process.env.PHOTO_KEY); if (!keys.length) throw new Error('PHOTO_KEY belum diisi');
const db = makeDb(pgDriver(process.env.DATABASE_URL, 1)), n = { total: 0, changed: 0, failed: 0 };
try { for (const g of await db.gyms()) for (const f of [rewrapAll, rewrapAttendance]) for (const [k, v] of Object.entries(await db.gym(g.id, q => f(q, keys)))) n[k] += v; } finally { await db.close(); }
console.log(`${n.total} kunci foto, ${n.changed} dibungkus ulang, ${n.failed} gagal.`);
if (n.failed) { console.error('JANGAN buang kunci lama. Ada kunci foto yang tidak bisa dibuka dengan PHOTO_KEY sekarang.'); process.exitCode = 1; } else console.log('Kunci lama sudah tidak dipakai dan boleh dihapus dari PHOTO_KEY.');
