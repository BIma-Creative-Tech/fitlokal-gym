// Menjalankan aplikasi tanpa server PostgreSQL: database PGlite di memori, hilang saat dihentikan.
import { randomBytes } from 'node:crypto'; import { buildApp } from '../src/app.js'; import { openLite } from '../test/helpers.js'; import { PASSWORD } from './seed-dev.js';
const { db } = await openLite(), app = await buildApp({ db, qrSecret: randomBytes(32).toString('hex'), cookieSecure: false });
console.log(await app.listen({ port: +(process.env.PORT || 3900), host: '127.0.0.1' }), 'gym: contoh, login: dewi.admin / pemilik, password:', PASSWORD);
