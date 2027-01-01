-- Catatan makan dan air minum memakai jalur sinkronisasi yang sama dengan latihan.
alter table training_doc drop constraint training_doc_kind_check;
alter table training_doc add constraint training_doc_kind_check check (kind in ('workout', 'routine', 'exercise', 'measure', 'prefs', 'food', 'water'));

-- Jatah scan makanan. Fotonya sendiri tidak pernah disimpan.
create table scan_usage (
  gym_id uuid not null, member_id uuid not null, day date not null, used int not null check (used >= 0),
  primary key (gym_id, member_id, day), foreign key (gym_id, member_id) references member on delete cascade
);
create index on scan_usage (gym_id, day);
alter table scan_usage enable row level security;
alter table scan_usage force row level security;
create policy tenant on scan_usage using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid);
grant select, insert, update, delete on scan_usage to gym_app;
