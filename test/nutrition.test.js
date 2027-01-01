import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { setup } from './helpers.js';
import { calibrate, loadFoods, parseFoods } from '../src/foods.js';
import { makeVision, readAnswer, unprocessed } from '../src/vision.js';
const eq = assert.equal, JPG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200, 7)]).toString('base64'), at = '2027-01-04T02:00:00Z';
const U = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;

async function dunia(t, { aktif = true, ...o } = {}) {
  const w = await setup(o); t.after(w.close); const adm = await w.login('dewi.admin'), own = await w.login('pemilik');
  const member = async (phone, consents = {}) => {
    const m = (await w.call(adm, 'POST', '/members', { name: 'Rani Puspita', phone, branchId: w.a.branches[0], privacyAccepted: true, consents })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b;
    await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-' + phone }); const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword);
    await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-rani' }); return tok;
  };
  return { ...w, adm, own, member, scan: tok => w.call(tok, 'POST', '/my/food-scan', { image: JPG }) };
}
const HASIL = { isFood: true, items: [{ name: 'nasi', grams: 300, kcal: 999, protein: 1, carbs: 1, fat: 1, confidence: .9 }, { name: 'Sambal matah', grams: 20, kcal: 35, protein: 0, carbs: 2, fat: 3, confidence: .5 }] };

test('daftar makanan bisa dibaca dan tidak dikirim ulang bila belum berubah', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), a = (await w.call(tok, 'GET', '/foods')).b; assert.ok(a.foods.length > 50);
  for (const f of a.foods) assert.ok(Math.abs(f.protein * 4 + f.carbs * 4 + f.fat * 9 - f.kcal) <= Math.max(20, f.kcal * .15), `kalori ${f.name} tidak cocok dengan gizinya`);
  eq(new Set(a.foods.map(f => f.name)).size, a.foods.length); assert.deepEqual((await w.call(tok, 'GET', '/foods?v=' + a.version)).b, { version: a.version });
  assert.throws(() => parseFoods('name,serving,serving_g,kcal,protein,carbs,fat\nNasi,1 piring,0,1,1,1,1'), /baris 2/); eq(parseFoods('name,serving,serving_g,kcal,protein,carbs,fat,aliases\n"Nasi, putih",1 piring,100,1,1,1,1,a|b')[0].name, 'Nasi, putih');
});
test('scan butuh izin dan membership aktif, memakai angka dari daftar bila namanya sama', async t => {
  const w = await dunia(t, { vision: async () => HASIL }), tok = await w.member('081211112222'); eq((await w.scan(tok)).b.error, 'no_consent'); await w.call(tok, 'PATCH', '/my/consents', { scan_ai: true });
  const r = await w.scan(tok); eq(r.s, 200); assert.deepEqual(r.b.scan, { used: 1, limit: 10 }); eq(r.b.items[0].name, 'Nasi putih'); eq(r.b.items[0].kcal, 400); eq(r.b.items[1].listed, false); eq(r.b.items[1].kcal, 35);
  eq((await w.call(tok, 'POST', '/my/food-scan', { image: Buffer.alloc(200, 65).toString('base64') })).b.error, 'bad_image'); eq((await w.scan(w.adm)).s, 403); w.to('2027-03-04T03:00:00Z'); eq((await w.scan(await w.login('rani.puspita', 'contoh', 'password-baru-rani'))).b.error, 'inactive');
});
test('jatah scan per hari dan per gym, dan kembali bila AI gagal', async t => {
  let gagal = null, n = 0; const w = await dunia(t, { vision: async () => { n++; if (gagal) throw gagal; return HASIL; } }), a = await w.member('081211112222', { scan_ai: true }), b = await w.member('081233334444', { scan_ai: true });
  eq((await w.call(w.own, 'PATCH', '/rules', { scanPerDay: 2, scanPerMonth: 3 })).s, 200); gagal = unprocessed('mati'); eq((await w.scan(a)).b.error, 'scan_failed'); gagal = null;
  const r = await Promise.all([w.scan(a), w.scan(a), w.scan(a)]); eq(r.filter(x => x.s === 200).length, 2); eq(r.find(x => x.s !== 200).b.error, 'scan_limit');
  eq((await w.scan(b)).s, 200); eq((await w.scan(b)).b.error, 'gym_scan_limit'); w.plus(864e5); eq((await w.scan(b)).b.error, 'gym_scan_limit');
  // Jawaban yang tidak terbaca tetap berbiaya, jadi tetap memotong jatah.
  eq((await w.call(await w.login('pemilik'), 'PATCH', '/rules', { scanPerMonth: 100 })).s, 200); gagal = new Error('tidak terbaca'); n = 0; w.plus(864e5); const l = []; for (let i = 0; i < 4; i++) l.push((await w.scan(a)).b.error); assert.deepEqual(l, ['scan_failed', 'scan_failed', 'scan_limit', 'scan_limit']); eq(n, 2);
});
test('scan ditolak bila layanan AI belum diatur', async t => { const w = await dunia(t); eq((await w.scan(await w.member('081211112222', { scan_ai: true }))).b.error, 'scan_off'); });
test('karakter yang ditolak database hanya menolak satu catatan', async t => {
  const w = await dunia(t), tok = await w.member('081211112222', { health: true }), f = (n, name) => ({ kind: 'food', id: U(n), updatedAt: at, data: { on: '2027-01-04', meal: 'Siang', name, qty: 1, kcal: 1, protein: 0, carbs: 0, fat: 0, source: 'scan' } });
  const r = await w.call(tok, 'POST', '/my/sync', { since: 0, changes: [f(1, 'a\0b'), f(2, 'x\ud83c'), f(3, 'Nasi 🍚')] }); eq(r.s, 200); eq(r.b.rejected.length, 2); eq(r.b.docs.length, 1);
  const n = readAnswer(JSON.stringify({ items: [{ name: 'Na\0si ' + '🍚'.repeat(90) }] })).items[0].name; assert.ok(n.isWellFormed() && n.startsWith('Nasi 🍚') && n.length <= 80);
});
test('catatan makan butuh izin, tersinkron, dan terhapus saat izin dicabut', async t => {
  const w = await dunia(t), tok = await w.member('081211112222'), food = { kind: 'food', id: U(1), updatedAt: at, data: { on: '2027-01-04', meal: 'Siang', name: 'Nasi putih', qty: 1.5, kcal: 200, protein: 4, carbs: 44, fat: .5, source: 'daftar' } }, water = { kind: 'water', id: U(2), updatedAt: at, data: { on: '2027-01-04', glasses: 3 } }, prefs = { kind: 'prefs', id: U(0), updatedAt: at, data: { nutrition: { kcal: 1800, protein: 110, carbs: 200, fat: 55 }, rir: true } };
  const sync = async (since, ...changes) => (await w.call(tok, 'POST', '/my/sync', { since, changes })).b, a = await sync(0, food, water, prefs); assert.deepEqual(a.rejected.map(x => x.error), ['no_consent', 'no_consent']); assert.deepEqual(a.docs.map(d => d.data), [{ rir: true }]);
  await w.call(tok, 'PATCH', '/my/consents', { health: true }); const b = await sync(0, food, water, prefs, { ...food, id: U(3), data: { ...food.data, meal: 'Brunch' } }); eq(b.rejected.length, 1); eq(b.docs.length, 3);
  w.plus(6e4); await w.call(tok, 'PATCH', '/my/consents', { health: false }); const c = await sync(b.cursor); eq(c.docs.filter(d => d.deleted).length, 2); assert.deepEqual(c.docs.find(d => d.kind === 'prefs').data, { rir: true });
});
test('jawaban AI dibersihkan dan permintaannya sesuai format', async t => {
  const r = readAnswer('```json\n{"is_food":true,"items":[{"name":"Nasi","grams":"150","kcal":1e9,"protein":-4,"confidence":7},{"grams":1},{"name":"Teh"}]}\n```'); eq(r.items.length, 2); assert.deepEqual(r.items[0], { name: 'Nasi', grams: 150, kcal: 5000, protein: 0, carbs: 0, fat: 0, confidence: 0 }); eq(readAnswer('maaf'), null); eq(readAnswer('{"is_food":false,"items":[]}').isFood, false);
  let got; const s = createServer((req, res) => { let d = ''; req.on('data', x => d += x).on('end', () => { got = { url: req.url, auth: req.headers.authorization, body: JSON.parse(d) }; res.end(JSON.stringify({ choices: [{ message: { content: '{"is_food":true,"items":[{"name":"Apel","grams":150,"kcal":80}]}' } }] })); }); }); await new Promise(ok => s.listen(0, '127.0.0.1', ok)); 
  const base = `http://127.0.0.1:${s.address().port}`, out = await makeVision({ url: base, key: 'k', model: 'm' })(Buffer.from([1, 2]), 'image/jpeg'); eq(out.items[0].name, 'Apel'); eq(got.url, '/v1/chat/completions'); eq(got.auth, 'Bearer k'); eq(got.body.messages[1].content[1].image_url.url, 'data:image/jpeg;base64,AQI=');
  s.closeAllConnections(); await new Promise(ok => s.close(ok)); await assert.rejects(makeVision({ url: base, model: 'm' })(Buffer.from([1]), 'image/jpeg'), e => e.unprocessed === true);
  const f = loadFoods().foods; eq(calibrate(f, { name: 'Nasi goreng spesial', grams: 100, kcal: 1 }).listed, false);
});
