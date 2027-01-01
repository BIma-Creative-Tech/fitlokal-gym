-- Foto perkembangan. Isinya sudah terenkripsi sebelum sampai ke database, lihat src/photos.js.
-- Setiap member punya kunci sendiri, dan kunci itu dibungkus kunci utama dari PHOTO_KEY yang tidak pernah masuk database.
create table photo_key (
  gym_id uuid not null, member_id uuid not null, master_id text not null, wrapped bytea not null, created_at timestamptz not null,
  primary key (gym_id, member_id), foreign key (gym_id, member_id) references member on delete cascade
);
-- PIN foto dari member. locked menyala saat staf membuat ulang password, supaya password baru saja tidak cukup untuk membuka foto.
-- Terpisah dari photo_key, karena selama terkunci PIN harus tetap ada walaupun izin foto dicabut.
create table photo_pin (
  gym_id uuid not null, member_id uuid not null, pin_hash text not null, locked boolean not null default false, tries int not null default 0, tries_on date,
  primary key (gym_id, member_id), foreign key (gym_id, member_id) references member on delete cascade
);
create table photo (
  gym_id uuid not null, id uuid not null, member_id uuid not null, taken_on date not null,
  pose text not null check (pose in ('depan', 'samping', 'belakang')), data bytea not null, created_at timestamptz not null,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on photo (gym_id, member_id);
-- Foto yang sudah dihapus. Tanpa catatan ini, kiriman ulang dari ponsel lain memunculkannya lagi.
create table photo_gone (
  gym_id uuid not null, member_id uuid not null, id uuid not null,
  primary key (gym_id, member_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
alter table session add column photo_ok boolean not null default false;
-- Data terenkripsi tidak bisa dikecilkan lagi, jadi tidak perlu dicoba dikompres.
alter table photo alter column data set storage external;

do $$ declare t text; begin
  foreach t in array array['photo_key', 'photo_pin', 'photo', 'photo_gone'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update, delete on %I to gym_app', t);
  end loop;
end $$;
