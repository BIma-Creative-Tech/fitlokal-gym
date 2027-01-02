import pg from 'pg';
// Angka rupiah aman sebagai number (di bawah 2^53). Tanggal tetap teks supaya tidak bergeser zona waktu.
export const parsers = { 20: Number, 1082: v => v, 1700: Number };
for (const [oid, f] of Object.entries(parsers)) pg.types.setTypeParser(+oid, f);

export function pgDriver(url, max = 10) {
  const pool = new pg.Pool({ connectionString: url, max, statement_timeout: 15000, idle_in_transaction_session_timeout: 15000 });
  pool.on('error', e => console.error('koneksi database terputus:', e.message));
  return {
    async tx(fn) {
      const c = await pool.connect(); let rusak;
      try { await c.query('begin'); const r = await fn(c); await c.query('commit'); return r; }
      catch (e) { await c.query('rollback').catch(x => { rusak = x; }); throw e; } finally { c.release(rusak); }
    },
    close: () => pool.end(),
  };
}
export const pgliteDriver = lite => ({ tx: fn => lite.transaction(t => fn({ query: (s, p) => t.query(s, p) })), close: () => lite.close() });

/** Semua akses data gym lewat sini: role terbatas dan gym_id dikunci selama satu transaksi. */
export const makeDb = driver => ({
  /** Dua proses yang saling menunggu kunci: yang dibatalkan database diulang dari awal. Isinya sudah di-rollback, jadi aman. */
  async gym(gymId, fn) { for (let n = 1; ; n++) try { return await this.once(gymId, fn); } catch (e) { if (e.code !== '40P01' || n === 3) throw e; } },
  once: (gymId, fn) => driver.tx(async c => {
    await c.query('set local role gym_app'); await c.query("select set_config('app.gym_id', $1, true)", [gymId]);
    const q = { query: (s, p) => c.query(s, p), rows: async (s, p) => (await c.query(s, p)).rows, one: async (s, p) => (await c.query(s, p)).rows[0] };
    return fn(q);
  }),
  findGym: slug => driver.tx(async c => { await c.query('set local role gym_app'); return (await c.query('select * from gym where slug = $1', [slug])).rows[0]; }),
  gyms: () => driver.tx(async c => { await c.query('set local role gym_app'); return (await c.query('select * from gym')).rows; }),
  close: driver.close,
});
