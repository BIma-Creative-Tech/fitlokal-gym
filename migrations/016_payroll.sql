-- Gaji per bulan. Dihitung dari absensi dan sesi PT, lalu disetujui pemilik. Setelah disetujui, angkanya disimpan di slip dan tidak dihitung lagi.
-- Skema berlaku mulai bulan `starts` sampai ada yang lebih baru, jadi kenaikan gaji tidak mengubah bulan lama yang belum disetujui.
create table pay_scheme (
  gym_id uuid not null, account_id uuid not null, starts date not null check (extract(day from starts) = 1), base bigint not null default 0 check (base >= 0), daily bigint not null default 0 check (daily >= 0), per_session bigint not null default 0 check (per_session >= 0), updated_at timestamptz not null,
  primary key (gym_id, account_id, starts), foreign key (gym_id, account_id) references account
);
create table pay_adjust (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), account_id uuid not null, month date not null check (extract(day from month) = 1), amount bigint not null check (amount <> 0), reason text not null, key text not null, created_by uuid not null, created_at timestamptz not null,
  primary key (gym_id, id), unique (gym_id, account_id, key), foreign key (gym_id, account_id) references account
);
create index on pay_adjust (gym_id, account_id, month);
create table payslip (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), account_id uuid not null, month date not null check (extract(day from month) = 1),
  base bigint not null, days int not null, daily bigint not null, sessions int not null, per_session bigint not null, free_sessions int not null, per_free bigint not null,
  -- [{amount, reason}]
  adjust jsonb not null, total bigint not null check (total >= 0), approved_by uuid not null, approved_at timestamptz not null,
  primary key (gym_id, id), unique (gym_id, account_id, month), foreign key (gym_id, account_id) references account
);
-- Yang sudah dibayar ditandai, supaya tidak dibayar dua kali dan yang baru disahkan belakangan masuk ke bulan berikutnya.
alter table booking add column payslip_id uuid, add foreign key (gym_id, payslip_id) references payslip;
alter table attendance add column payslip_id uuid, add foreign key (gym_id, payslip_id) references payslip;
do $$ declare t text; begin
  foreach t in array array['pay_scheme','pay_adjust','payslip'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert on %I to gym_app', t);
  end loop;
end $$;
grant update on pay_scheme to gym_app;
grant delete on pay_adjust to gym_app;
