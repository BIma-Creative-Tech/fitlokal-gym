-- Kode verifikasi lewat WhatsApp. Kodenya hanya disimpan sebagai HMAC, dan nomor tujuan dicatat saat kode dibuat.
create table otp (
  gym_id uuid not null, id uuid not null, member_id uuid not null, purpose text not null check (purpose in ('login', 'photo')),
  phone text not null, origin text not null, code_mac text not null, tries int not null default 0, unsent boolean not null default false, created_at timestamptz not null, expires_at timestamptz not null, used_at timestamptz,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on otp (gym_id, member_id, created_at);
create index on otp (gym_id, created_at);
-- Pesan yang tidak rahasia dan boleh dikirim ulang. Kode verifikasi tidak pernah masuk sini.
create table wa_message (
  gym_id uuid not null, id bigint generated always as identity, member_id uuid not null, kind text not null check (kind in ('invite')), phone text not null,
  status text not null default 'queued' check (status in ('queued', 'sent', 'failed')), attempts int not null default 0, next_at timestamptz not null, error text,
  created_at timestamptz not null, sent_at timestamptz,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on wa_message (gym_id, next_at) where status = 'queued';
create index on wa_message (gym_id, member_id, id desc);
-- Nomor untuk memulihkan PIN foto, dicatat saat member membuat PIN. Nomor yang diganti staf setelahnya tidak ikut berlaku.
alter table photo_pin add column recovery_phone text;
-- Nomor yang sudah dibuktikan dengan kode di sesi ini. Dengan PIN yang benar, nomor ini boleh menjadi nomor pemulihan yang baru.
alter table session add column phone text;
alter table notice drop constraint notice_kind_check, add constraint notice_kind_check check (kind in ('invoice', 'payment', 'refund', 'reward', 'account'));

do $$ declare t text; begin
  foreach t in array array['otp', 'wa_message'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update, delete on %I to gym_app', t);
  end loop;
end $$;
