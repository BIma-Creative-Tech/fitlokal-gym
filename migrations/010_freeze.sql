-- Freeze membership. Hari yang dibekukan tidak dihitung: masa aktif yang sedang berjalan diperpanjang, dan masa aktif sesudahnya digeser.
-- frozen_days mencatat berapa hari dari masa aktif itu yang berasal dari freeze, supaya sisa nilai upgrade tetap dihitung dari hari yang dibayar.
alter table membership_period add column frozen_days int not null default 0 check (frozen_days >= 0);

create table member_freeze (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), member_id uuid not null,
  -- during adalah hari yang benar-benar dibekukan. Bila dihentikan lebih awal, batas akhirnya dimajukan dan rencana awal tetap di planned_end.
  during daterange not null check (not isempty(during)), planned_end date not null,
  period_id uuid, reason text not null, note text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  requested_by uuid not null, requested_at timestamptz not null, decided_by uuid, decided_at timestamptz, decision_note text,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member, foreign key (gym_id, period_id) references membership_period,
  constraint freeze_no_overlap exclude using gist (gym_id with =, member_id with =, during with &&) where (status = 'approved')
);
create unique index freeze_one_pending on member_freeze (gym_id, member_id) where status = 'pending';
create index on member_freeze (gym_id, status);
alter table member_freeze enable row level security;
alter table member_freeze force row level security;
create policy tenant on member_freeze using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update on member_freeze to gym_app;

-- 'training' berasal dari 009 dan tetap dipertahankan.
alter table notice drop constraint notice_kind_check, add constraint notice_kind_check check (kind in ('invoice', 'payment', 'refund', 'reward', 'account', 'training', 'freeze'));
