-- Daftar tunggu kelas penuh. Hanya berisi yang masih menunggu; barisnya dihapus saat mendapat tempat, keluar, atau kelasnya mulai.
create table waitlist (
  gym_id uuid not null, event_id uuid not null, member_id uuid not null, created_at timestamptz not null,
  -- Kabar terakhir, supaya tidak dikirim berulang: 'skip' ada tempat tetapi syaratnya belum terpenuhi, 'open' ada tempat tetapi sudah lewat batas pembatalan.
  told text check (told in ('skip', 'open')),
  primary key (gym_id, event_id, member_id), foreign key (gym_id, event_id) references event, foreign key (gym_id, member_id) references member
);
create index on waitlist (gym_id, member_id);
alter table waitlist enable row level security;
alter table waitlist force row level security;
create policy tenant on waitlist using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update, delete on waitlist to gym_app;
