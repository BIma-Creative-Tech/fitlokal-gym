// Menjalankan aplikasi tanpa server PostgreSQL: database PGlite di memori, hilang saat dihentikan.
import { randomBytes } from 'node:crypto'; import { buildApp } from '../src/app.js'; import { openLite } from '../test/helpers.js'; import { PASSWORD } from './seed-dev.js'; import { readKeys } from '../src/photos.js';
// Hasil scan tetap, supaya alurnya bisa dicoba tanpa layanan AI.
const SCAN = { isFood: true, items: [{ name: 'Nasi putih', grams: 150, kcal: 190, protein: 3, carbs: 42, fat: 0, confidence: .94 }, { name: 'Sambal matah', grams: 20, kcal: 35, protein: .3, carbs: 2, fat: 3, confidence: .6 }] };
const { db } = await openLite(), app = await buildApp({ db, qrSecret: randomBytes(32).toString('hex'), cookieSecure: false, vision: async () => SCAN, photoKeys: readKeys(randomBytes(32).toString('base64')), senders: new Map([['contoh', { otp: async (to, x) => console.log('KODE', to, x.code), invite: async () => {} }]]) });
console.log(await app.listen({ port: +(process.env.PORT || 3900), host: '127.0.0.1' }), 'gym: contoh, login: dewi.admin / pemilik, password:', PASSWORD);
