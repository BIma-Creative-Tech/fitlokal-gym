import { queueInvite } from './wa.js';
import { Reject, daysBetween } from './util.js';
import { cancelReferral, rewardReferral } from './rewards.js';
import { dateText, rupiah, tell } from './notices.js';
import { freezeAhead } from './freeze.js';
import { carryBookings, releaseRange } from './calendar.js';
export const audit = (q, ctx, action, entity, id, detail = {}) => q.query('insert into audit_log (gym_id, actor_id, action, entity, entity_id, detail, at) values ($1,$2,$3,$4,$5,$6,$7)', [ctx.gym.id, ctx.actorId, action, entity, id, detail, ctx.now]);
const emit = (q, ctx, key, topic, payload) => q.query('insert into outbox (gym_id, event_key, topic, payload, created_at) values ($1,$2,$3,$4,$5) on conflict do nothing', [ctx.gym.id, key, topic, payload, ctx.now]);
export const nextNumber = async (q, gymId, key) => (await q.one('insert into counter (gym_id, key, n) values ($1,$2,1) on conflict (gym_id, key) do update set n = counter.n + 1 returning n', [gymId, key])).n;

/** Mengunci baris member. Semua perubahan masa aktif, kuota, dan kunjungan satu member berjalan bergantian. */
export async function lockMember(q, id) { const m = await q.one('select * from member where id = $1 for update', [id]); if (!m) throw new Reject(404, 'not_found', 'Member tidak ditemukan.'); return m; }
const PERIODS = "select id, invoice_id, lower(during) as start, (upper(during) - 1) as ends, value, upper(during) - lower(during) - frozen_days as days from membership_period where member_id = $1 and status = 'active'";
export const activeUntil = async (q, memberId, today) => {
  const r = await q.rows(PERIODS + ' and upper(during) > $2::date order by lower(during)', [memberId, today]), now = r.find(p => p.start <= today), freeze = await freezeAhead(q, memberId, today);
  return { active: !!now && !freeze?.now, frozen: !!freeze?.now, until: r.length ? r.at(-1).ends : null, periods: r, freeze };
};
/** Sisa kuota per kelompok yang habis bersama. Kuota membership mengikuti masa aktifnya, termasuk bila bergeser karena freeze. Sesi gratis tidak ikut diganti saat upgrade, jadi tetap mengikuti masa aktif asalnya. Kuota yang kembali dari pembatalan (`lot`) punya masa berlaku sendiri. */
export const lots = (q, memberId) => q.rows("select kind, invoice_id, lot, sum(delta)::int as n, case when lot is null then coalesce((select upper(during) - 1 from membership_period p where p.invoice_id = e.invoice_id and (p.status = 'active' or p.status = 'replaced' and e.kind = 'free')), max(expires_on)) else max(expires_on) end as exp from quota_entry e where member_id = $1 group by kind, invoice_id, lot", [memberId]);
export const quotas = async (q, memberId, today) => {
  const r = { pt: 0, class: 0, free: 0 }; for (const l of await lots(q, memberId)) if (l.n > 0 && (l.exp === null || l.exp >= today)) r[l.kind] += l.n; return r;
};

/** Sisa nilai dihitung dari semua masa aktif mulai hari ini, termasuk yang dibayar di muka. Dikali dulu baru dibagi supaya tidak meleset karena pecahan. */
export function upgradeCredit(periods, today, rule) {
  if (rule !== 'per_day') return 0;
  const v = periods.reduce((s, p) => s + p.value * (daysBetween(p.start > today ? p.start : today, p.ends) + 1) / p.days, 0);
  return Math.floor(v / 1000 + 1e-6) * 1000;
}

export async function createInvoice(q, ctx, { memberId, packageId, qty = 1, upgrade = false }) {
  const m = await lockMember(q, memberId), p = await q.one('select * from package where id = $1 and active', [packageId]);
  if (!p) throw new Reject(404, 'not_found', 'Paket tidak ditemukan atau sudah tidak dijual.');
  const st = await activeUntil(q, m.id, ctx.today); let credit = 0, kind = p.kind;
  if (kind !== 'membership') { if (!st.active) throw new Reject(409, 'inactive', 'Membership harus aktif sebelum membeli paket ini.'); if (qty !== 1 || upgrade) throw new Reject(400, 'invalid', 'Jumlah hanya untuk membership.'); }
  if (await q.one("select 1 from invoice where member_id = $1 and package_id = $2 and status = 'open'", [m.id, p.id])) throw new Reject(409, 'open_invoice', 'Tagihan untuk paket ini sudah ada dan belum dibayar.');
  const gross = p.price * qty;
  if (kind === 'membership') {
    if (await q.one("select 1 from invoice where member_id = $1 and status = 'open' and kind in ('membership','upgrade')", [m.id])) throw new Reject(409, 'open_invoice', 'Masih ada tagihan membership yang belum dibayar.');
    if (upgrade) { if (st.freeze) throw new Reject(409, 'frozen', 'Member sedang atau akan freeze. Upgrade setelah freeze selesai, atau hentikan freeze dulu.'); if (!st.active) throw new Reject(409, 'inactive', 'Membership sudah habis. Pakai perpanjangan.'); kind = 'upgrade';
      if (await q.one("select 1 from membership_period mp join invoice i on i.id = mp.invoice_id where mp.member_id = $1 and mp.status = 'active' and upper(mp.during) > $2::date and i.package_id = $3", [m.id, ctx.today, p.id])) throw new Reject(409, 'same_package', 'Member sudah memakai paket ini. Pakai perpanjangan.');
      credit = upgradeCredit(st.periods, ctx.today, ctx.gym.rules.upgradeCredit);
      if (credit >= gross) throw new Reject(409, 'credit_exceeds', 'Sisa nilai paket sekarang lebih besar dari harga paket baru. Pilih paket yang lebih mahal, atau ganti setelah masa aktif habis.', { credit });
    }
  }
  const number = `INV-${ctx.today.slice(0, 4)}-${String(await nextNumber(q, ctx.gym.id, 'invoice-' + ctx.today.slice(0, 4))).padStart(6, '0')}`;
  const snap = { name: p.name, price: p.price, months: p.months, validDays: p.valid_days, pt: p.pt_sessions, class: p.class_sessions, free: p.free_sessions };
  let inv = await q.one("insert into invoice (gym_id, number, member_id, branch_id, package_id, kind, snapshot, qty, gross, credit, amount, due_on, created_by, created_at, created_on) values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12::date + $13::int,$14,$15,$12::date) returning *",
    [ctx.gym.id, number, m.id, m.branch_id, p.id, kind, snap, qty, gross, credit, gross - credit, ctx.today, kind === 'upgrade' ? 0 : 3, ctx.actorId, ctx.now]);
  await audit(q, ctx, 'invoice.create', 'invoice', inv.id, { number, kind, amount: inv.amount });
  if (inv.amount === 0) inv = await settle(q, ctx, inv);
  else if (!ctx.member) await tell(q, ctx, m.id, 'invoice', 'Tagihan baru', `${p.name}, ${rupiah(inv.amount)}. Jatuh tempo ${dateText(inv.due_on)}.`);
  return inv;
}

async function settle(q, ctx, inv) {
  const s = inv.snapshot, st = await activeUntil(q, inv.member_id, ctx.today); let exp = null, first = false, old = [], carried = [];
  if (inv.kind === 'membership' || inv.kind === 'upgrade') {
    first = !await q.one("select 1 from membership_period where member_id = $1 and status <> 'refunded'", [inv.member_id]);
    if (inv.kind === 'upgrade') old = (await q.rows("update membership_period set status = 'replaced', replaced_by = $2 where member_id = $1 and status = 'active' and upper(during) > $3::date returning invoice_id", [inv.member_id, inv.id, ctx.today])).map(x => x.invoice_id);
    const p = await q.one("insert into membership_period (gym_id, member_id, invoice_id, during, value) select $1,$2,$3, daterange(s, (s + make_interval(months => $5::int))::date), $6 from (select case when $4::date is null then $7::date else $4::date + 1 end as s) x returning (upper(during) - 1) as ends",
      [ctx.gym.id, inv.member_id, inv.id, inv.kind === 'upgrade' ? null : st.until, s.months * inv.qty, inv.gross, ctx.today]);
    if (inv.kind === 'upgrade') { // sisa kuota paket lama ikut diganti, kecuali sesi gratis
      carried = await carryBookings(q, ctx, inv.member_id, old, { pt: s.pt * inv.qty, class: s.class * inv.qty }, inv.id);
      await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, lot, delta, reason, cause_id, expires_on, at) select gym_id, member_id, invoice_id, kind, lot, -sum(delta), 'upgrade', $2, max(expires_on), $3 from quota_entry where invoice_id = any($1) and kind <> 'free' group by gym_id, member_id, invoice_id, kind, lot having sum(delta) > 0", [old, inv.id, ctx.now]);
    }
    exp = p.ends; const m = await q.one('select * from member where id = $1', [inv.member_id]);
    if (m.status === 'registered') { await q.query("update member set status = 'joined' where id = $1", [m.id]); if (ctx.wa && !m.account_id) await queueInvite(q, ctx, m); }
  } else exp = (await q.one('select $1::date + $2::int - 1 as d', [ctx.today, s.validDays])).d;
  for (const [k, n] of [['pt', s.pt * inv.qty], ['class', s.class * inv.qty], ['free', first ? s.free : 0]]) if (n) await q.query('insert into quota_entry (gym_id, member_id, invoice_id, kind, delta, reason, expires_on, at) values ($1,$2,$3,$4,$5,$6,$7,$8)', [ctx.gym.id, inv.member_id, inv.id, k, n, 'purchase', exp, ctx.now]);
  for (const k of carried) await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, delta, reason, cause_id, at) values ($1,$2,$3,$4,-1,'booking',$5,$6)", [ctx.gym.id, inv.member_id, inv.id, k.kind, k.id, ctx.now]);
  const r = await q.one("update invoice set status = 'paid', paid_at = $2 where id = $1 returning *", [inv.id, ctx.now]);
  await rewardReferral(q, ctx, r);
  await tell(q, ctx, inv.member_id, 'payment', inv.amount ? 'Pembayaran lunas' : 'Paket aktif', `${s.name} berlaku sampai ${dateText(exp)}.`);
  await emit(q, ctx, `invoice.paid:${inv.id}`, 'invoice.paid', { invoiceId: inv.id, number: inv.number, branchId: inv.branch_id, memberId: inv.member_id, kind: inv.kind, gross: inv.gross, credit: inv.credit, amount: inv.amount, on: ctx.today });
  return r;
}

async function lockInvoice(q, id) { // urutan kunci selalu member dulu, lalu invoice
  const x = await q.one('select member_id from invoice where id = $1', [id]); if (!x) throw new Reject(404, 'not_found', 'Tagihan tidak ditemukan.');
  await lockMember(q, x.member_id); return q.one('select * from invoice where id = $1 for update', [id]);
}
export const paidSum = async (q, id) => (await q.one('select coalesce(sum(amount),0)::bigint as n from payment where invoice_id = $1 and not excess', [id])).n;
const excessLeft = async (q, id) => (await q.one("select (select coalesce(sum(amount),0) from payment where invoice_id = $1 and excess)::bigint - (select coalesce(sum(amount),0) from refund where invoice_id = $1 and scope = 'excess' and status = 'approved')::bigint as n", [id])).n;

export async function pay(q, ctx, invoiceId, { amount, method, reference, key }) {
  const inv = await lockInvoice(q, invoiceId), dup = await q.one('select * from payment where idempotency_key = $1', [key]);
  if (dup) { if (dup.invoice_id !== inv.id || dup.amount !== amount || dup.method !== method) throw new Reject(409, 'key_reused', 'Kode pembayaran ini sudah dipakai untuk pembayaran lain.'); return { invoice: inv, payment: dup, duplicate: true }; }
  if (inv.status !== 'open') throw new Reject(409, 'not_open', inv.status === 'paid' ? 'Tagihan ini sudah lunas.' : 'Tagihan ini sudah dibatalkan.');
  const left = inv.amount - await paidSum(q, inv.id);
  if (amount > left) throw new Reject(422, 'too_much', 'Nominal melebihi sisa tagihan.', { left });
  if (inv.kind === 'upgrade') { if (await freezeAhead(q, inv.member_id, ctx.today)) throw new Reject(409, 'frozen', 'Member sedang atau akan freeze. Batalkan tagihan upgrade ini, atau hentikan freeze dulu.'); if (inv.created_on !== ctx.today || upgradeCredit((await activeUntil(q, inv.member_id, ctx.today)).periods, ctx.today, ctx.gym.rules.upgradeCredit) !== inv.credit) throw new Reject(409, 'stale', 'Sisa nilai sudah berubah. Batalkan dan buat tagihan upgrade baru.'); if (amount !== left) throw new Reject(422, 'full_only', 'Upgrade harus dibayar penuh.', { left }); }
  const p = await q.one('insert into payment (gym_id, invoice_id, amount, method, reference, idempotency_key, received_by, at, received_on) values ($1,$2,$3,$4,$5,$6,$7,$8,$9) returning *', [ctx.gym.id, inv.id, amount, method, reference ?? null, key, ctx.actorId, ctx.now, ctx.today]);
  await audit(q, ctx, 'payment.record', 'invoice', inv.id, { paymentId: p.id, amount, method });
  await emit(q, ctx, `payment:${p.id}`, 'payment.received', { paymentId: p.id, invoiceId: inv.id, branchId: inv.branch_id, amount, method, on: ctx.today });
  if (amount < left) await tell(q, ctx, inv.member_id, 'payment', 'Pembayaran diterima', `${rupiah(amount)} untuk ${inv.snapshot.name}. Sisa ${rupiah(left - amount)}.`);
  return { invoice: amount === left ? await settle(q, ctx, inv) : inv, payment: p, duplicate: false };
}

export async function voidInvoice(q, ctx, id, reason) {
  const inv = await lockInvoice(q, id); if (inv.status !== 'open') throw new Reject(409, 'not_open', 'Hanya tagihan yang belum lunas yang bisa dibatalkan.');
  if (await paidSum(q, id)) throw new Reject(409, 'has_payment', 'Tagihan sudah menerima pembayaran. Ajukan pengembalian karena salah bayar.');
  await tell(q, ctx, inv.member_id, 'invoice', 'Tagihan dibatalkan', `${inv.snapshot.name}, ${inv.number}. Anda tidak perlu membayarnya.`);
  await audit(q, ctx, 'invoice.void', 'invoice', id, { reason }); return q.one("update invoice set status = 'void', void_reason = $2 where id = $1 returning *", [id, reason]);
}

/**
 * Salah nominal dan terbayar dua kali hanya mengembalikan kelebihannya, membership tetap berjalan.
 * Salah paket membatalkan seluruh tagihan. Tagihan yang belum lunas selalu dikembalikan seluruhnya.
 */
export async function requestRefund(q, ctx, id, { reason, note, excess }) {
  const inv = await lockInvoice(q, id); if (!['open', 'paid'].includes(inv.status)) throw new Reject(409, 'nothing_paid', 'Belum ada pembayaran yang bisa dikembalikan.');
  if (await q.one("select 1 from refund where invoice_id = $1 and status = 'pending'", [id])) throw new Reject(409, 'pending', 'Pengembalian untuk tagihan ini sudah diajukan.');
  const scope = inv.status === 'paid' && reason !== 'wrong_package' ? 'excess' : 'full';
  if (excess) {
    if (scope !== 'excess') throw new Reject(422, 'no_excess', 'Kelebihan bayar hanya untuk tagihan lunas dengan alasan salah nominal atau terbayar dua kali.');
    if (await q.one('select 1 from payment where idempotency_key = $1', [excess.key])) throw new Reject(409, 'key_reused', 'Kelebihan bayar ini sudah dicatat.');
    const p = await q.one('insert into payment (gym_id, invoice_id, amount, method, reference, excess, idempotency_key, received_by, at, received_on) values ($1,$2,$3,$4,$5,true,$6,$7,$8,$9) returning id', [ctx.gym.id, id, excess.amount, excess.method, excess.reference ?? null, excess.key, ctx.actorId, ctx.now, ctx.today]);
    await audit(q, ctx, 'payment.excess', 'invoice', id, { paymentId: p.id, amount: excess.amount });
    await emit(q, ctx, `payment:${p.id}`, 'payment.received', { paymentId: p.id, invoiceId: id, branchId: inv.branch_id, amount: excess.amount, method: excess.method, excess: true, on: ctx.today });
  }
  const amount = await refundable(q, id, scope); if (!amount) throw new Reject(409, 'nothing_paid', scope === 'excess' ? 'Isi kelebihan uang yang diterima.' : 'Belum ada pembayaran yang bisa dikembalikan.');
  const r = await q.one('insert into refund (gym_id, invoice_id, amount, scope, reason, note, requested_by, requested_at) values ($1,$2,$3,$4,$5,$6,$7,$8) returning *', [ctx.gym.id, id, amount, scope, reason, note, ctx.actorId, ctx.now]);
  await audit(q, ctx, 'refund.request', 'refund', r.id, { amount, reason, scope }); return r;
}
const refundable = async (q, id, scope) => await excessLeft(q, id) + (scope === 'full' ? await paidSum(q, id) : 0);

export async function decideRefund(q, ctx, id, { approve, note }) {
  const x = await q.one('select invoice_id from refund where id = $1', [id]); if (!x) throw new Reject(404, 'not_found', 'Pengajuan tidak ditemukan.');
  const inv = await lockInvoice(q, x.invoice_id), r = await q.one('select * from refund where id = $1 for update', [id]); if (r.status !== 'pending') throw new Reject(409, 'decided', 'Pengajuan ini sudah diputuskan.');
  if (approve) {
    if (await refundable(q, inv.id, r.scope) !== r.amount || (r.scope === 'full' && inv.status === 'paid' && r.reason !== 'wrong_package')) throw new Reject(409, 'changed', 'Ada pembayaran baru setelah pengajuan. Tolak, lalu ajukan ulang.');
    if (r.scope === 'full') await cancelPaid(q, ctx, inv);
    await tell(q, ctx, inv.member_id, 'refund', 'Pengembalian uang disetujui', `${rupiah(r.amount)} dari ${inv.snapshot.name}.${r.scope === 'full' ? ' Paketnya tidak berlaku lagi.' : ''}`);
    await emit(q, ctx, `refund:${r.id}`, 'invoice.refunded', { refundId: r.id, invoiceId: inv.id, branchId: inv.branch_id, amount: r.amount, scope: r.scope, wasPaid: inv.status === 'paid', on: ctx.today });
  }
  await audit(q, ctx, approve ? 'refund.approve' : 'refund.reject', 'refund', id, { amount: r.amount, note });
  return q.one('update refund set status = $2, decided_by = $3, decided_at = $4, decision_note = $5 where id = $1 returning *', [id, approve ? 'approved' : 'rejected', ctx.actorId, ctx.now, note ?? null]);
}

/** Membatalkan hasil tagihan: masa aktif dicabut, kuota dibalik, dan paket sebelum upgrade dihidupkan lagi. */
async function cancelPaid(q, ctx, inv) {
  const per = await q.one('select *, upper(during) as u from membership_period where invoice_id = $1', [inv.id]);
  if (per && await freezeAhead(q, inv.member_id, ctx.today)) throw new Reject(409, 'frozen', 'Member sedang atau akan freeze. Hentikan freeze dulu.');
  if (per && per.status !== 'active') throw new Reject(409, 'replaced', 'Masa aktif dari tagihan ini sudah diganti lewat upgrade.');
  if (per && await q.one("select 1 from membership_period where member_id = $1 and status = 'active' and lower(during) >= $2::date", [inv.member_id, per.u])) throw new Reject(409, 'has_later', 'Ada perpanjangan setelah tagihan ini. Kembalikan yang terakhir dulu.');
  if ((await q.one("select coalesce(sum(delta), 0)::int as n from quota_entry where invoice_id = $1 and reason in ('booking', 'return')", [inv.id])).n < 0) throw new Reject(409, 'quota_used', 'Sebagian sesi dari tagihan ini sudah dipakai atau dipesan. Batalkan dulu jadwalnya.');
  if (per) {
    await q.query("update membership_period set status = 'refunded' where id = $1", [per.id]); await q.query("update membership_period set status = 'active', replaced_by = null where replaced_by = $1", [inv.id]);
    await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, lot, delta, reason, cause_id, expires_on, at) select gym_id, member_id, invoice_id, kind, lot, -delta, 'upgrade_refund', cause_id, expires_on, $2 from quota_entry where cause_id = $1 and reason = 'upgrade'", [inv.id, ctx.now]);
  }
  await q.query("insert into quota_entry (gym_id, member_id, invoice_id, kind, lot, delta, reason, expires_on, at) select gym_id, member_id, invoice_id, kind, lot, -sum(delta), 'refund', max(expires_on), $2 from quota_entry where invoice_id = $1 group by gym_id, member_id, invoice_id, kind, lot having sum(delta) <> 0", [inv.id, ctx.now]);
  if (per) await releaseRange(q, ctx, inv.member_id, ctx.today, new Date(Date.parse(per.u) - 864e5).toISOString().slice(0, 10), 'Membership dibatalkan', { uncovered: true });
  await cancelReferral(q, ctx, inv.id);
  await q.query("update invoice set status = 'refunded' where id = $1", [inv.id]);
}
