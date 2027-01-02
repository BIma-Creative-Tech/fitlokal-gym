import test from 'node:test'; import assert from 'node:assert/strict'; import { generateKeyPairSync, createVerify } from 'node:crypto'; import { writeFileSync, mkdtempSync } from 'node:fs'; import { tmpdir } from 'node:os'; import { join } from 'node:path';
import { setup } from './helpers.js'; import { PushError, PUSH_TEXT, readFcm, sendPush } from '../src/push.js';
const eq = assert.equal, TOKEN = 'fcm-token-ponsel-rani-0123456789:abc';
async function dunia(t) {
  const w = await setup(); t.after(w.close); const adm = await w.login('dewi.admin');
  const member = async phone => {
    const m = (await w.call(adm, 'POST', '/members', { name: 'Rani Puspita', phone, branchId: w.a.branches[0], privacyAccepted: true })).b, i = (await w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan })).b;
    await w.call(adm, 'POST', `/invoices/${i.id}/payments`, { amount: 350000, method: 'cash', key: 'bayar-' + phone }); const l = (await w.call(adm, 'POST', `/members/${m.id}/login`)).b, tok = await w.login(l.username, 'contoh', l.temporaryPassword);
    await w.call(tok, 'POST', '/password', { current: l.temporaryPassword, next: 'password-baru-' + phone }); return { id: m.id, tok: await w.login(l.username, 'contoh', 'password-baru-' + phone) };
  };
  const out = [], fcm = { fail: null, send: async (token, msg) => { if (fcm.fail) throw fcm.fail(token); out.push({ token, ...msg }); } };
  const kirim = () => sendPush(w.db, { id: w.a.gym }, fcm, () => new Date(+w.clock.t));
  const tagih = m => w.call(adm, 'POST', `/members/${m.id}/invoices`, { packageId: w.a.packages.bulanan });
  let n = 0; const bayar = inv => w.call(adm, 'POST', `/invoices/${inv.id}/payments`, { amount: 1000, method: 'cash', key: 'cicilan-' + ++n });
  const antre = () => w.db.gym(w.a.gym, q => q.rows('select status, attempts, error from push_out order by id'));
  return { ...w, adm, member, out, fcm, kirim, tagih, bayar, antre };
}
test('pemberitahuan dari gym dikirim ke ponsel yang terdaftar, dengan teks umum tanpa nominal', async t => {
  const w = await dunia(t), m = await w.member('081211112222');
  eq((await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN })).s, 200); eq((await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN })).s, 200);
  const inv = await w.tagih(m); eq(inv.s, 200); eq(await w.kirim(), 1); eq(await w.kirim(), 0, 'tidak dikirim dua kali');
  const [x] = w.out; eq(x.token, TOKEN); assert.deepEqual([x.title, x.body], PUSH_TEXT.invoice); eq(x.data.kind, 'invoice'); assert.match(x.data.notice, /^\d+$/);
  assert.doesNotMatch(JSON.stringify(x), /Rp|350|Bulanan/); eq((await w.antre())[0].status, 'sent');
  // Token lama ponsel yang sama diganti, bukan ditambah.
  await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN + 'baru' }); eq((await w.bayar(inv.b)).s, 200); await w.kirim();
  eq(w.out.length, 2); eq(w.out[1].token, TOKEN + 'baru'); eq(w.out[1].data.kind, 'payment');
});
test('tanpa ponsel terdaftar tidak ada antrean, dan keluar menghapus token', async t => {
  const w = await dunia(t), m = await w.member('081211112222');
  await w.tagih(m); eq((await w.antre()).length, 0);
  await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN }); eq((await w.call(m.tok, 'POST', '/logout')).s, 200);
  await w.tagih(m); eq((await w.antre()).length, 0); eq(await w.kirim(), 0);
  const lagi = await w.login((await w.db.gym(w.a.gym, q => q.one('select a.username from account a join member m on m.account_id = a.id where m.id = $1', [m.id]))).username, 'contoh', 'password-baru-081211112222');
  await w.call(lagi, 'PUT', '/my/push-token', { token: TOKEN }); eq((await w.call(lagi, 'DELETE', '/my/push-token')).s, 200); await w.tagih(m); eq((await w.antre()).length, 0);
});
test('token yang tidak berlaku dihapus, gangguan sementara dicoba lagi, yang basi tidak dikirim', async t => {
  const w = await dunia(t), m = await w.member('081211112222'); await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN });
  w.fcm.fail = () => new PushError('server sibuk', { retry: true }); const inv = (await w.tagih(m)).b; eq(await w.kirim(), 0);
  let [x] = await w.antre(); eq(x.status, 'queued'); eq(x.attempts, 1); eq(await w.kirim(), 0, 'belum waktunya dicoba lagi');
  w.plus(61e3); w.fcm.fail = null; eq(await w.kirim(), 1); eq((await w.antre())[0].status, 'sent');
  w.fcm.fail = () => new PushError('hilang', { gone: true }); await w.bayar(inv); await w.kirim(); [, x] = await w.antre(); eq(x.status, 'failed');
  eq((await w.db.gym(w.a.gym, q => q.rows('select 1 from push_token'))).length, 0);
  await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN }); w.fcm.fail = () => new PushError('sibuk', { retry: true }); await w.bayar(inv); await w.kirim();
  w.plus(864e5 + 6e4); w.fcm.fail = null; eq(await w.kirim(), 0); eq((await w.antre()).at(-1).status, 'failed');
});
test('isian token diperiksa dan hanya untuk member', async t => {
  const w = await dunia(t), m = await w.member('081211112222');
  for (const token of ['pendek', 'a'.repeat(30) + ' spasi', 'a'.repeat(5000)]) eq((await w.call(m.tok, 'PUT', '/my/push-token', { token })).s, 400);
  eq((await w.call(m.tok, 'PUT', '/my/push-token', { token: TOKEN, lain: 1 })).s, 400); eq((await w.call(w.adm, 'PUT', '/my/push-token', { token: TOKEN })).s, 403);
});
test('pengirim FCM: JWT bertanda tangan, akses disimpan, dan kode galat dipetakan', async () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 }), dir = mkdtempSync(join(tmpdir(), 'fcm-')), file = join(dir, 'sa.json');
  writeFileSync(file, JSON.stringify({ type: 'service_account', project_id: 'proyek-uji', client_email: 'fcm-sender@proyek-uji.iam.gserviceaccount.com', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }), token_uri: 'https://oauth2.googleapis.com/token' }));
  const calls = [], answers = [];
  const fetch = async (url, o) => { calls.push({ url, o }); if (url.includes('oauth2')) return { ok: true, status: 200, json: async () => ({ access_token: 'akses-1', expires_in: 3600 }) }; const a = answers.shift() ?? [200, {}]; return { ok: a[0] === 200, status: a[0], json: async () => a[1] }; };
  const f = readFcm(file, { fetch, clock: () => 1_800_000_000_000 }); eq(f.project, 'proyek-uji');
  await f.send('tok-1', { title: 'T', body: 'B', data: { kind: 'invoice', notice: '1' } }); await f.send('tok-2', { title: 'T', body: 'B', data: {} });
  eq(calls.filter(c => c.url.includes('oauth2')).length, 1, 'token akses dipakai ulang');
  const jwt = new URLSearchParams(calls[0].o.body).get('assertion').split('.'), claims = JSON.parse(Buffer.from(jwt[1], 'base64url'));
  eq(createVerify('RSA-SHA256').update(`${jwt[0]}.${jwt[1]}`).verify(publicKey, Buffer.from(jwt[2], 'base64url')), true); eq(claims.scope, 'https://www.googleapis.com/auth/firebase.messaging'); eq(claims.iss, 'fcm-sender@proyek-uji.iam.gserviceaccount.com');
  const sent = JSON.parse(calls[1].o.body).message; eq(calls[1].url, 'https://fcm.googleapis.com/v1/projects/proyek-uji/messages:send'); eq(calls[1].o.headers.authorization, 'Bearer akses-1'); eq(sent.android.notification.channel_id, 'pemberitahuan');
  answers.push([404, { error: { status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } }]); await assert.rejects(f.send('x', { title: '', body: '', data: {} }), e => e.gone && !e.retry);
  answers.push([503, { error: { status: 'UNAVAILABLE' } }]); await assert.rejects(f.send('x', { title: '', body: '', data: {} }), e => e.retry && !e.gone);
  answers.push([400, { error: { status: 'INVALID_ARGUMENT', message: 'The registration token is not a valid FCM registration token' } }]); await assert.rejects(f.send('x', { title: '', body: '', data: {} }), e => e.gone);
  answers.push([403, { error: { status: 'PERMISSION_DENIED' } }]); await assert.rejects(f.send('x', { title: '', body: '', data: {} }), e => !e.retry && !e.gone);
  writeFileSync(file, JSON.stringify({ type: 'authorized_user' })); assert.throws(() => readFcm(file), /service account/); eq(readFcm(''), null);
});
