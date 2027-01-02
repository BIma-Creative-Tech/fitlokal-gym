-- Rutinitas yang dibagikan lewat kode. Isinya salinan saat dikirim: nama, gerakan, set, repetisi, istirahat, dan gerakan sendiri
-- yang dipakai. Catatan beban dan riwayat latihan tidak ikut. Satu rutinitas punya satu kode; mengirim lagi memperbarui isinya.
create table routine_share (
  gym_id uuid not null, code text not null check (code ~ '^[A-Z2-9]{10}$'), member_id uuid not null, routine_id uuid not null,
  data jsonb not null, created_at timestamptz not null, updated_at timestamptz not null,
  primary key (gym_id, code), unique (gym_id, member_id, routine_id),
  foreign key (gym_id, member_id) references member on delete cascade
);
alter table routine_share enable row level security;
alter table routine_share force row level security;
create policy tenant on routine_share using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update, delete on routine_share to gym_app;
