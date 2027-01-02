-- Cuti trainer dan admin. Diputuskan pemilik. Jadwal yang bentrok diselesaikan lewat `plan`, lalu waktu cutinya menjadi jadwal tertutup.
create table leave_request (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), account_id uuid not null,
  during tstzrange not null check (not isempty(during) and lower_inc(during) and not upper_inc(during)), full_day boolean not null, reason text not null,
  -- [{eventId, action: swap | move | cancel, trainerId?, date?, start?}]
  plan jsonb not null default '[]', status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  requested_at timestamptz not null, decided_by uuid, decided_at timestamptz, note text,
  primary key (gym_id, id), foreign key (gym_id, account_id) references account,
  constraint leave_overlap exclude using gist (gym_id with =, account_id with =, during with &&) where (status in ('pending', 'approved'))
);
create index on leave_request (gym_id, account_id, requested_at);
alter table leave_request enable row level security;
alter table leave_request force row level security;
create policy tenant on leave_request using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update on leave_request to gym_app;
alter table event add column leave_id uuid, add foreign key (gym_id, leave_id) references leave_request, add check (leave_id is null or kind = 'block');
create index on event (gym_id, leave_id) where leave_id is not null;
