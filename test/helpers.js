import { PGlite } from '@electric-sql/pglite'; import { btree_gist } from '@electric-sql/pglite/contrib/btree_gist';
import { readFileSync, readdirSync } from 'node:fs'; import pg from 'pg';
import { makeDb, parsers, pgDriver, pgliteDriver } from '../src/db.js'; import { buildApp } from '../src/app.js'; import { PASSWORD, seed } from '../scripts/seed-dev.js';
const sql = () => { const d = new URL('../migrations/', import.meta.url); return readdirSync(d).sort().map(f => readFileSync(new URL(f, d), 'utf8')).join('\n'); };
export async function openLite() {
  if (process.env.TEST_DATABASE_URL) { // PostgreSQL asli, database khusus test
    const u = process.env.TEST_DATABASE_URL, c = new pg.Client({ connectionString: u }); await c.connect(); if (!/test/.test(new URL(u).pathname)) throw new Error('Nama database test harus memuat "test"');
    await c.query('drop schema public cascade; create schema public'); await c.query(sql()); const exec = (s, p) => c.query(s, p), a = await seed(exec), other = await seed(exec, { slug: 'gymlain', name: 'Gym Lain' }), d = makeDb(pgDriver(u));
    return { db: { ...d, close: async () => { await d.close(); await c.end(); } }, exec, a, other };
  }
  const { dump, a, other } = await (dasar ??= siapkan()), lite = await PGlite.create({ extensions: { btree_gist }, parsers, loadDataDir: dump });
  return { db: makeDb(pgliteDriver(lite)), exec: (s, p) => lite.query(s, p), a, other };
}
// Database awal dibuat sekali per file test, lalu disalin untuk setiap test.
let dasar;
async function siapkan() {
  const lite = await PGlite.create({ extensions: { btree_gist }, parsers }); await lite.exec(sql()); const exec = (s, p) => lite.query(s, p), a = await seed(exec), other = await seed(exec, { slug: 'gymlain', name: 'Gym Lain' });
  const dump = await lite.dumpDataDir('none'); await lite.close(); return { dump, a, other };
}
export async function setup({ limits = {}, vision, photoKeys, senders } = {}) {
  const x = await openLite(), clock = { t: new Date('2027-01-04T03:00:00Z') }; // Senin 10.00 WIB
  const app = await buildApp({ db: x.db, vision, photoKeys, senders, qrSecret: 'rahasia-untuk-test-saja-0123456789abcd', now: () => new Date(clock.t), limits: { login: 1000, register: 1000, all: 1e5, token: 1e5, ...limits } });
  const call = (token, method, url, payload, headers = {}) => app.inject({ method, url: '/v1' + url, payload, headers: { ...(token ? { authorization: 'Bearer ' + token } : {}), ...headers } }).then(r => ({ s: r.statusCode, b: r.body ? r.json() : null, h: r.headers }));
  const login = async (username, gym = 'contoh', password = PASSWORD) => (await call(null, 'POST', '/login', { gym, username, password })).b.token;
  return { ...x, app, call, login, clock, to: iso => { clock.t = new Date(iso); }, plus: ms => { clock.t = new Date(+clock.t + ms); }, close: async () => { await app.close(); await x.db.close(); } };
}
