-- Kode untuk membagikan satu rutinitas ke member lain di gym yang sama. Tabel ini hanya memetakan kode ke rutinitas.
-- Isinya dibaca langsung dari training_doc saat kode dipakai, jadi teman selalu mendapat versi terbaru dan rutinitas
-- yang sudah dihapus tidak bisa dibaca. Catatan beban dan riwayat latihan tidak ikut.
create table routine_share (
  gym_id uuid not null, code text not null check (code ~ '^[A-Z2-9]{10}$'), member_id uuid not null, routine_id uuid not null, created_at timestamptz not null,
  primary key (gym_id, code), unique (gym_id, member_id, routine_id),
  foreign key (gym_id, member_id) references member on delete cascade
);
alter table routine_share enable row level security;
alter table routine_share force row level security;
create policy tenant on routine_share using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update, delete on routine_share to gym_app;
