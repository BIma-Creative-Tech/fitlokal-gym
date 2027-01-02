const MONTH = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
export const rupiah = n => 'Rp' + String(n).replace(/\B(?=(\d{3})+$)/g, '.');
export const dateText = d => `${+d.slice(8, 10)} ${MONTH[+d.slice(5, 7) - 1]} ${d.slice(0, 4)}`;

/** Hanya kejadian yang dibuat gym. Yang dilakukan member sendiri tidak perlu diberitahukan lagi. */
export const tell = (q, ctx, memberId, kind, title, body) => q.query('insert into notice (gym_id, member_id, kind, title, body, created_at) values ($1,$2,$3,$4,$5,$6)', [ctx.gym.id, memberId, kind, title, body, ctx.now]);
export const notices = (q, memberId) => q.rows('select id, kind, title, body, created_at as at, read_at is not null as read from notice where member_id = $1 order by id desc limit 50', [memberId]);
export const markRead = async (q, ctx, upTo) => { await q.query('update notice set read_at = $3 where member_id = $1 and id <= $2 and read_at is null', [ctx.member.id, upTo, ctx.now]); return { ok: true }; };
