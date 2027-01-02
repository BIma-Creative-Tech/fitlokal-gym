import makeWASocket, { Browsers, BufferJSON, DisconnectReason, initAuthCreds, makeCacheableSignalKeyStore, normalizeMessageContent, proto } from 'baileys';

export class Unavailable extends Error {}
export class NotOnWhatsApp extends Error {}
export class Stopped extends Error {}
export class Busy extends Error {}
export class Late extends Error {}

const pack = v => JSON.stringify(v, BufferJSON.replacer), unpack = s => s === null ? null : JSON.parse(s, BufferJSON.reviver);
export function authState(store) {
  const creds = unpack(store.get('creds')) ?? initAuthCreds();
  return { creds, save: () => store.set([['creds', pack(creds)]]), keys: {
    get: async (type, ids) => Object.fromEntries(ids.map(id => { let v = unpack(store.get(`${type}|${id}`)); if (v && type === 'app-state-sync-key') v = proto.Message.AppStateSyncKeyData.fromObject(v); return [id, v]; })),
    set: async data => store.set(Object.entries(data).flatMap(([type, m]) => Object.entries(m ?? {}).map(([id, v]) => [`${type}|${id}`, v ? pack(v) : null]))),
  } };
}
/** Hanya judul masalahnya yang dicatat. Objek dari Baileys bisa memuat nomor dan isi pesan. */
const quiet = log => { const no = () => {}, l = { level: 'warn', trace: no, debug: no, info: no, warn: no, error: (a, b) => log('baileys: ' + (typeof b === 'string' ? b : typeof a === 'string' ? a : 'error').slice(0, 80)) }; l.child = () => l; return l; };
const pause = ms => new Promise(r => setTimeout(r, ms));

/** Satu nomor WhatsApp. `number` dipakai untuk meminta kode penautan, yang dicetak di log dan dimasukkan di ponsel. */
export class Session {
  ready = false; stopped = false; retry = 0; #ids = new Map(); #tail = Promise.resolve(); #last = 0;
  constructor({ store, number, log = console.log, daily = 500, gap = { otp: [1000, 2000], info: [4000, 9000] }, now = Date.now, make = makeWASocket }) { Object.assign(this, { store, number: number.replace(/\D/g, ''), log, daily, gap, now, make }); }
  start() {
    const auth = authState(this.store), logger = quiet(this.log), sock = this.sock = this.make({ auth: { creds: auth.creds, keys: makeCacheableSignalKeyStore(auth.keys, logger) }, logger, browser: Browsers.ubuntu('Chrome'), markOnlineOnConnect: false, syncFullHistory: false, defaultQueryTimeoutMs: 10_000 });
    let asked = false; const mine = () => this.sock === sock;
    sock.ev.on('creds.update', u => { Object.assign(auth.creds, u); if (mine()) auth.save(); });
    sock.ev.on('messages.upsert', ({ messages }) => { for (const m of messages) this.#incoming(m); });
    sock.ev.on('connection.update', async u => {
      if (!mine() || this.stopped) return;
      if (u.qr && !asked) { asked = true; try { this.log(`Kode penautan: ${await sock.requestPairingCode(this.number)}. Buka WhatsApp di ponsel, pilih Perangkat tertaut, lalu Tautkan dengan nomor telepon.`); } catch { this.log('Kode penautan gagal diminta.'); } }
      if (u.connection === 'open') { this.ready = true; this.retry = 0; this.log('WhatsApp terhubung.'); }
      if (u.connection === 'close') this.#closed(u.lastDisconnect?.error?.output?.statusCode, auth.creds);
    });
  }
  #closed(code, creds) {
    this.ready = false; const again = (ms, reset) => { this.timer = setTimeout(() => { if (this.stopped) return; if (reset) this.store.reset(); this.start(); }, ms); };
    if (code === DisconnectReason.restartRequired) return again(500);
    if (code === DisconnectReason.connectionReplaced) return this.log('Sesi dipakai proses lain. Hentikan proses itu, lalu restart service ini.');
    if (code === DisconnectReason.forbidden) return this.log('WhatsApp memblokir nomor ini. Service berhenti mencoba.');
    if (code === DisconnectReason.loggedOut) { this.log('Perangkat dilepas dari ponsel. Kode penautan baru diminta dalam 30 detik.'); return again(30_000, true); }
    if (!creds.account) { // registered sudah menyala sebelum penautan benar-benar selesai
       this.log('Penautan belum selesai. Kode baru diminta sebentar lagi.'); return again(5000, true); }
    const ms = Math.min(60_000, 2000 * 2 ** this.retry++); this.log(`Terputus, kode ${code ?? '?'}. Mencoba lagi dalam ${ms / 1000} detik.`); again(ms);
  }
  #incoming(m) {
    if (m.key.fromMe) return; const jid = [m.key.remoteJid, m.key.remoteJidAlt].find(j => j?.endsWith('@s.whatsapp.net')), c = normalizeMessageContent(m.message), text = (c?.conversation ?? c?.extendedTextMessage?.text ?? '').trim().toUpperCase(); if (!jid) return;
    const k = 'stop|' + jid.split('@')[0].split(':')[0]; if (text === 'STOP' || text === 'BERHENTI') this.store.set([[k, '1']]); else if (text === 'MULAI') this.store.set([[k, null]]);
  }
  /** Satu pesan pada satu waktu dengan jeda acak. Kode verifikasi memakai jeda pendek dan tetap dikirim setelah STOP, karena member sendiri yang memintanya. */
  send(to, kind, text, { id, waitMs = 15_000 } = {}) {
    const now = this.now(); for (const [k, x] of this.#ids) if (now - x.at > 864e5) this.#ids.delete(k); const old = id && this.#ids.get(id); if (old && !old.again) return old.r;
    const r = this.#tail.then(() => this.#send(to.replace(/\D/g, ''), kind, text, now + waitMs)); this.#tail = r.catch(() => {});
    if (id) { const x = { at: now, r }; this.#ids.set(id, x); r.catch(e => { if (!e.maybeSent) this.#ids.delete(id); else if (!old) x.again = true; }); } return r; // yang pasti belum terkirim boleh dicoba lagi, yang tidak jelas hanya sekali
  }
  async #send(to, kind, text, until) {
    const check = () => { if (!this.ready) throw new Unavailable(); if (this.now() > until) throw new Late(); }; check(); if (kind === 'info' && this.store.get('stop|' + to)) throw new Stopped();
    const day = new Date(this.now() + 7 * 36e5).toISOString().slice(0, 10), n = JSON.parse(this.store.get('count') ?? '{}'), used = n.day === day ? n.used : 0; if (used >= this.daily) throw new Busy(); // hari menurut WIB
    const [a, b] = this.gap[kind], wait = this.#last + a + Math.random() * (b - a) - this.now(); if (wait > 0) await pause(wait); check();
    let x; try { [x] = await this.sock.onWhatsApp(to) ?? []; } catch { throw new Unavailable(); } if (!x?.exists) throw new NotOnWhatsApp(); check();
    this.#last = this.now(); this.store.set([['count', JSON.stringify({ day, used: used + 1 })]]);
    try { await this.sock.sendMessage(x.jid, { text }); } catch { throw Object.assign(new Error('Pesan gagal dikirim'), { maybeSent: true }); }
  }
  stop() { this.stopped = true; this.ready = false; clearTimeout(this.timer); this.sock?.end(undefined); }
}
