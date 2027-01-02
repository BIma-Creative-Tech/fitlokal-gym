/** Angka untuk pemilik. Uang dihitung dari tanggal diterima, dan pengembalian ditampilkan terpisah. */
export async function report(q, ctx, { days, branchId }) {
  const P = [ctx.today, days, branchId ?? null], pay = "from payment p join invoice i on i.id = p.invoice_id where ($3::uuid is null or i.branch_id = $3)", inRange = 'p.received_on > $1::date - $2::int and p.received_on <= $1::date';
  const daily = await q.rows(`select d::date as "on", coalesce((select sum(p.amount) ${pay} and p.received_on = d::date), 0)::bigint as amount from generate_series($1::date - $2::int + 1, $1::date, interval '1 day') d order by d`, P);
  const by = col => q.rows(`select ${col} as key, sum(p.amount)::bigint as amount ${pay} and ${inRange} group by 1 order by 2 desc`, P);
  const members = await q.one(`with m as (select m.id, (select max(upper(during) - 1) from membership_period p where p.member_id = m.id and p.status = 'active') as until, (select min(lower(during)) from membership_period p where p.member_id = m.id and p.status <> 'refunded') as first,
      exists (select 1 from membership_period p where p.member_id = m.id and p.status = 'active' and p.during @> $1::date) as active from member m where $3::uuid is null or m.branch_id = $3)
    select count(*) filter (where active)::int as active, count(*) filter (where first > $1::date - $2::int and first <= $1::date)::int as joined, count(*) filter (where until between $1::date and $1::date + 7)::int as expiring, count(*) filter (where until < $1::date and until >= $1::date - $2::int)::int as lapsed from m`, P);
  return {
    daily, methods: await by('p.method'), kinds: await by('i.kind'), members,
    previous: (await q.one(`select coalesce(sum(p.amount), 0)::bigint as n ${pay} and p.received_on > $1::date - 2 * $2::int and p.received_on <= $1::date - $2::int`, P)).n,
    refunds: (await q.one("select coalesce(sum(r.amount), 0)::bigint as n from refund r join invoice i on i.id = r.invoice_id where r.status = 'approved' and ($3::uuid is null or i.branch_id = $3) and (r.decided_at at time zone $4)::date > $1::date - $2::int and (r.decided_at at time zone $4)::date <= $1::date", [...P, ctx.gym.timezone])).n,
    late: await q.one("select count(*)::int as n, coalesce(sum(i.amount - (select coalesce(sum(amount), 0) from payment p where p.invoice_id = i.id)), 0)::bigint as amount from invoice i where i.status = 'open' and i.due_on < $1::date and ($2::uuid is null or i.branch_id = $2)", [ctx.today, branchId ?? null]),
    visits: (await q.one('select count(*)::int as n from visit v where v.in_on > $1::date - $2::int and v.in_on <= $1::date and ($3::uuid is null or v.branch_id = $3)', P)).n,
  };
}
/** Yang habis dalam 7 hari ke depan atau baru habis 14 hari terakhir, dan belum memperpanjang. */
export const expiring = (q, ctx) => q.rows("select * from (select m.id, m.code, m.name, m.phone, b.name as branch, (select max(upper(during) - 1) from membership_period p where p.member_id = m.id and p.status = 'active') as until, exists (select 1 from invoice i where i.member_id = m.id and i.status = 'open') as owing from member m join branch b on b.id = m.branch_id where $2::uuid[] is null or m.branch_id = any($2)) x where until between $1::date - 14 and $1::date + 7 order by until, name limit 200", [ctx.today, ctx.me.branches]);
