-- Catatan latihan milik member. Ponsel menyimpan dulu, lalu mengirim lewat POST /v1/my/sync.
-- Satu tabel untuk semua jenis supaya sinkronisasinya satu jalur. Isi `data` diperiksa di src/training.js.
create sequence training_rev;
create table training_doc (
  gym_id uuid not null, member_id uuid not null,
  kind text not null check (kind in ('workout', 'routine', 'exercise', 'measure', 'prefs')), id uuid not null,
  data jsonb, deleted boolean not null default false, updated_at timestamptz not null,
  rev bigint not null default nextval('training_rev'),
  check (deleted = (data is null)),
  primary key (gym_id, member_id, kind, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on training_doc (gym_id, member_id, rev);

-- Alat per cabang. Yang tidak tercatat dianggap tersedia.
create table branch_equipment (
  gym_id uuid not null, branch_id uuid not null, equipment text not null, status text not null check (status in ('ada', 'perbaikan', 'tidak_ada')),
  primary key (gym_id, branch_id, equipment), foreign key (gym_id, branch_id) references branch
);

do $$ declare t text; begin
  foreach t in array array['training_doc', 'branch_equipment'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update, delete on %I to gym_app', t);
  end loop;
end $$;
grant usage on sequence training_rev to gym_app;
