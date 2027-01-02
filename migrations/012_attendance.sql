-- Absensi trainer dan admin dengan foto dan lokasi. Foto dan titik lokasi dihapus setelah 90 hari, jam dan hasil pemeriksaannya tetap.
alter table branch add column lat double precision check (lat between -90 and 90), add column lon double precision check (lon between -180 and 180), add constraint branch_point check ((lat is null) = (lon is null));
grant update (lat, lon) on branch to gym_app;
create table attendance (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), account_id uuid not null, work_on date not null,
  in_branch uuid not null, in_at timestamptz not null, in_lat double precision, in_lon double precision, in_accuracy int not null, in_distance int, in_reason text, in_flags text[] not null default '{}',
  out_branch uuid, out_at timestamptz, out_lat double precision, out_lon double precision, out_accuracy int, out_distance int, out_reason text, out_flags text[] not null default '{}',
  -- Lupa absen pulang: ditutup tanpa jam pulang.
  missed boolean not null default false, check (not missed or out_at is null), check (out_at >= in_at),
  status text not null default 'ok' check (status in ('ok', 'review', 'approved', 'rejected')), decided_by uuid, decided_at timestamptz, note text,
  primary key (gym_id, id), foreign key (gym_id, account_id) references account, foreign key (gym_id, in_branch) references branch, foreign key (gym_id, out_branch) references branch
);
create unique index attendance_open on attendance (gym_id, account_id) where out_at is null and not missed;
create index on attendance (gym_id, work_on);
create index on attendance (gym_id, account_id, in_at);
create table attendance_photo (
  gym_id uuid not null, attendance_id uuid not null, phase text not null check (phase in ('in', 'out')), taken_at timestamptz not null, master_id text not null, wrapped bytea not null, data bytea not null,
  primary key (gym_id, attendance_id, phase), foreign key (gym_id, attendance_id) references attendance
);
create index on attendance_photo (gym_id, taken_at);
do $$ declare t text; begin
  foreach t in array array['attendance','attendance_photo'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update on %I to gym_app', t);
  end loop;
end $$;
grant delete on attendance_photo to gym_app;
