import { makeServer } from './http.js';
import { Session } from './session.js';
import { openStore } from './store.js';
const e = process.env; if (!/^\+?[0-9]{9,15}$/.test(e.WA_NUMBER ?? '')) throw new Error('WA_NUMBER belum diisi, contoh 6281200000000');
const store = openStore((e.WA_DATA || './data') + '/sesi.db', e.WA_KEY), session = new Session({ store, number: e.WA_NUMBER, daily: +(e.WA_DAILY || 500) }), server = makeServer(session, e.WA_TOKEN);
server.listen(+(e.PORT || 3100), '0.0.0.0', () => session.start());
for (const s of ['SIGTERM', 'SIGINT']) process.once(s, () => { session.stop(); server.close(() => { store.close(); process.exit(0); }); server.closeIdleConnections(); });
