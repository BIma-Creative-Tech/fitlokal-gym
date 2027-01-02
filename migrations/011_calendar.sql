-- Kalender bersama. Bentrok trainer, ruang, dan member dijaga database, jadi dua orang yang memesan bersamaan tidak bisa sama-sama berhasil.
create table room (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), branch_id uuid not null, name text not null, active boolean not null default true,
  primary key (gym_id, id), unique (gym_id, branch_id, name), foreign key (gym_id, branch_id) references branch
);
-- weekday 0 = Senin. Jam setempat gym.
create table work_hour (
  gym_id uuid not null, account_id uuid not null, branch_id uuid not null, weekday int not null check (weekday between 0 and 6), starts time not null, ends time not null, check (ends > starts),
  primary key (gym_id, account_id, weekday, starts), foreign key (gym_id, account_id) references account on delete cascade, foreign key (gym_id, branch_id) references branch
);
create table event (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), kind text not null check (kind in ('class', 'pt', 'block')), name text not null,
  branch_id uuid not null, room_id uuid, trainer_id uuid, during tstzrange not null check (not isempty(during) and lower_inc(during) and not upper_inc(during)), capacity int not null default 1 check (capacity between 1 and 500),
  status text not null default 'planned' check (status in ('planned', 'cancelled')), cancel_reason text, series_id uuid,
  -- Jadwal yang diubah gym boleh dibatalkan member kapan saja tanpa kehilangan kuota.
  moved_at timestamptz, created_by uuid, created_at timestamptz not null, check (kind = 'block' or trainer_id is not null or kind = 'class'), check (kind <> 'pt' or trainer_id is not null),
  primary key (gym_id, id), foreign key (gym_id, branch_id) references branch, foreign key (gym_id, room_id) references room, foreign key (gym_id, trainer_id) references account,
  constraint event_trainer exclude using gist (gym_id with =, trainer_id with =, during with &&) where (status = 'planned'),
  constraint event_room exclude using gist (gym_id with =, room_id with =, during with &&) where (status = 'planned')
);
create index on event (gym_id, lower(during));
create index on event (gym_id, series_id) where series_id is not null;
create table booking (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), event_id uuid not null, member_id uuid not null,
  -- Salinan dari event, supaya database bisa menolak member yang memesan dua jadwal di jam yang sama.
  during tstzrange not null,
  status text not null default 'booked' check (status in ('booked', 'cancelled', 'moved', 'attended', 'no_show')),
  quota_kind text check (quota_kind in ('pt', 'class', 'free')), invoice_id uuid, lot uuid, returned boolean not null default false,
  moved_from uuid, by_member boolean not null, created_by uuid, created_at timestamptz not null, closed_at timestamptz, closed_by uuid, note text,
  primary key (gym_id, id), foreign key (gym_id, event_id) references event, foreign key (gym_id, member_id) references member, foreign key (gym_id, invoice_id) references invoice,
  constraint booking_member exclude using gist (gym_id with =, member_id with =, during with &&) where (status not in ('cancelled', 'moved'))
);
create index on booking (gym_id, event_id);
create index on booking (gym_id, member_id, created_at);
-- Kuota dari satu tagihan habis bersama. Kuota yang kembali dari pembatalan punya masa berlaku sendiri, ditandai lot = pemesanan asalnya.
alter table quota_entry add column lot uuid;
do $$ declare t text; begin
  foreach t in array array['room','work_hour','event','booking'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update on %I to gym_app', t);
  end loop;
end $$;
grant delete on work_hour to gym_app;
alter table notice drop constraint notice_kind_check, add constraint notice_kind_check check (kind in ('invoice', 'payment', 'refund', 'reward', 'account', 'training', 'freeze', 'schedule'));
