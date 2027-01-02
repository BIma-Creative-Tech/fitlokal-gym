-- Kode ajakan dibuat saat member pertama kali membuka aplikasi.
alter table member add column referral_code text;
alter table member add constraint member_referral_code_key unique (gym_id, referral_code);

-- Buku besar poin. Saldo adalah jumlah baris yang belum kedaluwarsa.
-- Pengurangan memakai expires_on yang sama dengan poin yang dikurangi, supaya saldonya tetap benar setelah kedaluwarsa.
create table point_entry (
  gym_id uuid not null, id bigint generated always as identity, member_id uuid not null,
  delta int not null check (delta <> 0), reason text not null check (reason in ('visit', 'streak', 'referral', 'referral_cancel')),
  cause_key text not null, expires_on date not null, at timestamptz not null default now(),
  primary key (gym_id, id), unique (gym_id, member_id, cause_key), foreign key (gym_id, member_id) references member
);

create table referral (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), referrer_id uuid not null, friend_id uuid not null check (friend_id <> referrer_id),
  status text not null default 'pending' check (status in ('pending', 'rewarded', 'cancelled')),
  -- diisi atau diperiksa staf. Ajakan dari pendaftaran mandiri belum tampil ke pengajak sampai temannya membayar.
  verified boolean not null default false,
  points int not null default 0, invoice_id uuid, created_at timestamptz not null default now(), decided_at timestamptz,
  primary key (gym_id, id), unique (gym_id, friend_id),
  foreign key (gym_id, referrer_id) references member, foreign key (gym_id, friend_id) references member, foreign key (gym_id, invoice_id) references invoice
);
create index on referral (gym_id, referrer_id);

-- Minggu yang memenuhi syarat saat itu. Perubahan aturan tidak menilai ulang minggu yang sudah lewat.
create table streak_week (
  gym_id uuid not null, member_id uuid not null, week date not null check (extract(isodow from week) = 1), bonus boolean not null default false,
  primary key (gym_id, member_id, week), foreign key (gym_id, member_id) references member
);
create index on visit (gym_id, member_id, in_on);

do $$ declare t text; begin
  foreach t in array array['point_entry', 'referral', 'streak_week'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
  end loop;
end $$;
grant select, insert on point_entry, streak_week to gym_app;
grant select, insert, update on referral to gym_app;
