-- Kotak pemberitahuan member. Isinya tidak pernah memuat data kesehatan.
create table notice (
  gym_id uuid not null, id bigint generated always as identity, member_id uuid not null,
  kind text not null check (kind in ('invoice', 'payment', 'refund', 'reward')), title text not null, body text not null,
  created_at timestamptz not null, read_at timestamptz,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on notice (gym_id, member_id, id desc);
alter table notice enable row level security;
alter table notice force row level security;
create policy tenant on notice using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update on notice to gym_app;
