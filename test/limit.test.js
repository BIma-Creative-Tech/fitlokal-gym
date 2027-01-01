import test from 'node:test';
import assert from 'node:assert/strict';
import { setup } from './helpers.js';

test('ponsel yang sudah login punya batas sendiri, tapi login tetap dibatasi per IP', async t => {
  const w = await setup({ limits: { all: 3, token: 6, login: 2 } }); t.after(() => w.close?.());
  const hit = async (n, ...a) => { const o = []; for (let i = 0; i < n; i++) o.push((await w.call(...a)).s); return o; };
  assert.deepEqual((await hit(4, null, 'GET', '/me')).map(s => s === 429), [false, false, false, true]);
  assert.deepEqual((await hit(7, 'palsu', 'GET', '/me')).map(s => s === 429), [false, false, false, false, false, false, true]);
  const b = { gym: 'contoh', username: 'x', password: 'salah-password' }, l = [await hit(2, null, 'POST', '/login', b), await hit(1, 'palsu', 'POST', '/login', b)].flat();
  assert.deepEqual(l.map(s => s === 429), [false, false, true]);
});
