import { createHash, timingSafeEqual } from 'node:crypto';
import { createServer } from 'node:http';
import { Busy, Late, NotOnWhatsApp, Stopped, Unavailable } from './session.js';

const sha = s => createHash('sha256').update(s).digest(), MAX = 4096;
const read = async req => { let n = 0; const a = []; for await (const c of req) { n += c.length; if (n > MAX) return null; a.push(c); } try { return JSON.parse(Buffer.concat(a).toString('utf8')); } catch { return null; } };
const ok = b => b && typeof b.to === 'string' && /^\+[0-9]{9,15}$/.test(b.to) && ['otp', 'info'].includes(b.kind) && typeof b.text === 'string' && b.text.length > 0 && b.text.length <= 1500
  && (b.id === undefined || typeof b.id === 'string' && b.id.length <= 100) && (b.waitMs === undefined || Number.isInteger(b.waitMs) && b.waitMs > 0 && b.waitMs <= 300_000);
/** Hanya untuk jaringan dalam. 204 terkirim, 408 terlalu lama di antrean, 410 member meminta berhenti, 422 bukan nomor WhatsApp, 429 batas harian, 502 mungkin terkirim, 503 belum terhubung. */
export function makeServer(session, token, log = console.log) {
  if (!token || token.length < 32) throw new Error('WA_TOKEN minimal 32 karakter'); const want = sha('Bearer ' + token);
  return createServer(async (req, res) => {
    const end = (s, b) => res.writeHead(s, { 'content-type': 'application/json' }).end(b && JSON.stringify(b));
    try {
      if (req.method === 'GET' && req.url === '/live') return end(200, { ok: true });
      if (req.method === 'GET' && req.url === '/health') return end(session.ready ? 200 : 503, { ready: session.ready });
      if (req.method !== 'POST' || req.url !== '/send') return end(404); if (!timingSafeEqual(sha(req.headers.authorization ?? ''), want)) return end(401);
      const b = await read(req); if (!ok(b)) return end(400); await session.send(b.to, b.kind, b.text, b); res.writeHead(204).end();
    } catch (e) { const s = e instanceof Unavailable ? 503 : e instanceof NotOnWhatsApp ? 422 : e instanceof Stopped ? 410 : e instanceof Late ? 408 : e instanceof Busy ? 429 : 502; if (s === 502) log('Pesan gagal dikirim.'); if (!res.headersSent) end(s); }
  });
}
