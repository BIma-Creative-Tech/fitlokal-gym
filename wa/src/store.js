import { createCipheriv, createDecipheriv, createHmac, randomBytes } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';

/** Penyimpanan kunci-nilai di satu file SQLite. Nilainya dienkripsi AES-256-GCM, dan nama kuncinya di-HMAC karena memuat nomor telepon. */
export function openStore(path, keyText) {
  const key = Buffer.from(keyText ?? '', 'base64'); if (key.length !== 32) throw new Error('WA_KEY harus 32 byte dalam base64: openssl rand -base64 32');
  const db = new DatabaseSync(path); db.exec('pragma journal_mode = wal; pragma synchronous = full; create table if not exists kv (k text primary key, v blob not null) without rowid');
  const name = k => (k.startsWith('stop|') ? 's.' : 'x.') + createHmac('sha256', key).update(k).digest('base64url'), sel = db.prepare('select v from kv where k = ?'), put = db.prepare('insert into kv (k, v) values (?, ?) on conflict (k) do update set v = excluded.v'), del = db.prepare('delete from kv where k = ?');
  return {
    get(k) {
      const r = sel.get(name(k)); if (!r) return null; const b = Buffer.from(r.v), d = createDecipheriv('aes-256-gcm', key, b.subarray(0, 12), { authTagLength: 16 }); d.setAAD(Buffer.from(k)); d.setAuthTag(b.subarray(12, 28));
      return Buffer.concat([d.update(b.subarray(28)), d.final()]).toString('utf8');
    },
    /** Semua perubahan tersimpan bersama atau tidak sama sekali. Nilai null menghapus. */
    set(rows) {
      db.exec('begin immediate');
      try {
        for (const [k, v] of rows) { if (v === null) { del.run(name(k)); continue; } const iv = randomBytes(12), c = createCipheriv('aes-256-gcm', key, iv, { authTagLength: 16 }); c.setAAD(Buffer.from(k)); const body = Buffer.concat([c.update(v, 'utf8'), c.final()]); put.run(name(k), Buffer.concat([iv, c.getAuthTag(), body])); }
        db.exec('commit');
      } catch (e) { db.exec('rollback'); throw e; }
    },
    /** Menghapus sesi sebelum penautan ulang. Daftar STOP tetap ada. */
    reset: () => db.exec("delete from kv where k like 'x.%'"), close: () => db.close(),
  };
}
