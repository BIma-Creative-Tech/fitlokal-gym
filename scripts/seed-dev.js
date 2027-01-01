// Data contoh untuk pengembangan. Jangan dijalankan di staging atau production.
import { hashPassword } from '../src/util.js';
export const PASSWORD = 'contoh-password';
export async function seed(exec, { slug = 'contoh', name = 'Gym Contoh' } = {}) {
  const one = async (s, p) => (await exec(s, p)).rows[0], h = await hashPassword(PASSWORD), g = (await one('insert into gym (slug, name) values ($1,$2) returning id', [slug, name])).id, b = [], a = {}, p = {};
  for (const x of 'ABCD') b.push((await one('insert into branch (gym_id, name) values ($1,$2) returning id', [g, 'Cabang ' + x])).id);
  for (const [u, role, n, br] of [['pemilik', 'owner', 'Pemilik', []], ['dewi.admin', 'admin', 'Dewi', [b[0]]], ['budi.admin', 'admin', 'Budi', [b[1]]], ['coach.arga', 'trainer', 'Coach Arga', [b[0]]]]) { a[u] = (await one('insert into account (gym_id, role, username, name, password_hash, must_change) values ($1,$2,$3,$4,$5,false) returning id', [g, role, u, n, h])).id; for (const x of br) await exec('insert into account_branch values ($1,$2,$3)', [g, a[u], x]); }
  for (const [k, kind, n, price, m, d, pt, cl, fr] of [['bulanan', 'membership', 'Membership Bulanan', 350000, 1, null, 0, 4, 1], ['tahunan', 'membership', 'Membership Tahunan', 3600000, 12, null, 0, 48, 3], ['pt8', 'pt', 'PT 8 Sesi', 2000000, null, 60, 8, 0, 0]]) p[k] = (await one('insert into package (gym_id, kind, name, price, months, valid_days, pt_sessions, class_sessions, free_sessions) values ($1,$2,$3,$4,$5,$6,$7,$8,$9) returning id', [g, kind, n, price, m, d, pt, cl, fr])).id;
  p.pemula = (await one("insert into package (gym_id, kind, name, price, valid_days, pt_sessions, class_sessions, goal, description) values ($1,'program','Pemula 4 Minggu',650000,28,2,8,'pemula','Pengenalan alat bersama trainer dan kelas grup.') returning id", [g])).id;
  return { gym: g, branches: b, accounts: a, packages: p };
}
if (import.meta.url === `file://${process.argv[1]}`) { if (process.env.NODE_ENV === 'production') throw new Error('Data contoh tidak boleh masuk production'); const pg = (await import('pg')).default, c = new pg.Client({ connectionString: process.env.MIGRATE_DATABASE_URL }); await c.connect(); await seed((s, p) => c.query(s, p)); await c.end(); console.log('Data contoh dibuat. Password:', PASSWORD); }
