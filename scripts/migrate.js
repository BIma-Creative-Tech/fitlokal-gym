import pg from 'pg'; import { readFileSync, readdirSync } from 'node:fs';
const c = new pg.Client({ connectionString: process.env.MIGRATE_DATABASE_URL }); await c.connect();
try {
  await c.query('select pg_advisory_lock(727001)'); await c.query('create table if not exists schema_migration (name text primary key, at timestamptz not null default now())');
  const done = new Set((await c.query('select name from schema_migration')).rows.map(r => r.name)), dir = new URL('../migrations/', import.meta.url);
  for (const f of readdirSync(dir).filter(f => f.endsWith('.sql')).sort()) { if (done.has(f)) continue; await c.query('begin'); try { await c.query(readFileSync(new URL(f, dir), 'utf8')); await c.query('insert into schema_migration (name) values ($1)', [f]); await c.query('commit'); } catch (e) { await c.query('rollback'); throw e; } console.log('migrasi', f); }
} finally { await c.end(); }
