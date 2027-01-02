-- Push notification lewat Firebase Cloud Messaging. Token dicatat per sesi login dan ikut terhapus bersama sesinya
-- (keluar, password dibuat ulang, akun dinonaktifkan), jadi ponsel yang sudah keluar tidak menerima apa pun lagi.
create table push_token (
  gym_id uuid not null, token text not null check (length(token) between 20 and 4096), session_hash text not null, account_id uuid not null,
  updated_at timestamptz not null,
  primary key (gym_id, token),
  foreign key (gym_id, session_hash) references session (gym_id, token_hash) on delete cascade
);
create index on push_token (gym_id, account_id);

-- Antrean kiriman. Isi push dibuat dari jenis pemberitahuan saja (tanpa nominal atau data kesehatan), karena tampil di layar kunci.
create table push_out (
  gym_id uuid not null, id bigint generated always as identity, notice_id bigint not null, member_id uuid not null, kind text not null,
  status text not null default 'queued' check (status in ('queued', 'sent', 'failed')), attempts int not null default 0, next_at timestamptz not null, error text,
  created_at timestamptz not null, sent_at timestamptz,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on push_out (gym_id, next_at) where status = 'queued';

-- Setiap pemberitahuan baru masuk antrean, hanya bila member punya ponsel yang terdaftar.
create function queue_push() returns trigger language plpgsql as $$ begin
  insert into push_out (gym_id, notice_id, member_id, kind, next_at, created_at)
  select new.gym_id, new.id, new.member_id, new.kind, new.created_at, new.created_at from member m
  where m.gym_id = new.gym_id and m.id = new.member_id and exists (select 1 from push_token t where t.gym_id = m.gym_id and t.account_id = m.account_id);
  return null;
end $$;
create trigger notice_push after insert on notice for each row execute function queue_push();

do $$ declare t text; begin
  foreach t in array array['push_token', 'push_out'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update, delete on %I to gym_app', t);
  end loop;
end $$;
