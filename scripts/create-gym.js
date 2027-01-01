// Membuat gym, cabang, dan akun pemilik pertama. Contoh: node scripts/create-gym.js contoh "Gym Contoh" pemilik "Nama Pemilik" "Cabang A,Cabang B"
import pg from 'pg'; import { hashPassword, tempPassword } from '../src/util.js';
const [slug, name, username, owner, branches] = process.argv.slice(2); if (!branches) throw new Error('Isi: slug, nama gym, username pemilik, nama pemilik, daftar cabang dipisah koma');
const c = new pg.Client({ connectionString: process.env.MIGRATE_DATABASE_URL }); await c.connect();
try {
  await c.query('begin'); const pw = tempPassword(), g = (await c.query('insert into gym (slug, name) values ($1,$2) returning id', [slug, name])).rows[0].id; await c.query("select set_config('app.gym_id', $1, true)", [g]);
  for (const b of branches.split(',').map(x => x.trim()).filter(Boolean)) await c.query('insert into branch (gym_id, name) values ($1,$2)', [g, b]);
  await c.query("insert into account (gym_id, role, username, name, password_hash, temp_expires_at) values ($1,'owner',$2,$3,$4, now() + interval '7 days')", [g, username.toLowerCase(), owner, await hashPassword(pw)]); await c.query('commit');
  console.log(`Gym ${name} dibuat. Login ${username.toLowerCase()}, password sementara ${pw}, berlaku 7 hari.`);
} catch (e) { await c.query('rollback'); throw e; } finally { await c.end(); }
