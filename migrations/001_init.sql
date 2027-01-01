create extension if not exists btree_gist;
do $$ begin if not exists (select from pg_roles where rolname = 'gym_app') then create role gym_app nologin; end if; end $$;

create table gym (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null, member_prefix text not null default 'GM' check (member_prefix ~ '^[A-Z]{1,4}$'),
  timezone text not null default 'Asia/Jakarta',
  -- komisi sesi gratis (%), radius absensi (m), cara hitung sisa nilai upgrade
  rules jsonb not null default '{"cancelHours":12,"swapPerMonth":2,"quotaReturnDays":30,"freeCommission":50,"radius":100,"upgradeCredit":"per_day"}',
  created_at timestamptz not null default now()
);

create table branch (
  gym_id uuid not null references gym, id uuid not null default gen_random_uuid(),
  name text not null, closes_at time not null default '22:00', active boolean not null default true,
  primary key (gym_id, id), unique (gym_id, name)
);

create table account (
  gym_id uuid not null references gym, id uuid not null default gen_random_uuid(),
  role text not null check (role in ('owner', 'admin', 'trainer', 'member')),
  username text not null check (username = lower(username)), name text not null,
  password_hash text not null, must_change boolean not null default true, temp_expires_at timestamptz,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (gym_id, id), unique (gym_id, username)
);
create table account_branch (
  gym_id uuid not null, account_id uuid not null, branch_id uuid not null,
  primary key (gym_id, account_id, branch_id),
  foreign key (gym_id, account_id) references account on delete cascade, foreign key (gym_id, branch_id) references branch
);
-- Percobaan login dihitung per akun dan asal, supaya orang luar tidak bisa mengunci akun pemilik.
create table login_fail (
  gym_id uuid not null, account_id uuid not null, origin text not null, failed int not null, locked_until timestamptz,
  primary key (gym_id, account_id, origin), foreign key (gym_id, account_id) references account on delete cascade
);
create table session (
  gym_id uuid not null, token_hash text not null, account_id uuid not null, expires_at timestamptz not null, created_at timestamptz not null default now(),
  primary key (gym_id, token_hash), foreign key (gym_id, account_id) references account on delete cascade
);

create table member (
  gym_id uuid not null references gym, id uuid not null default gen_random_uuid(),
  code text not null, name text not null, phone text not null check (phone ~ '^\+[0-9]{9,15}$'), email text, born date, sex text check (sex in ('P', 'L')),
  address text, emergency_name text, emergency_phone text,
  branch_id uuid not null, account_id uuid, status text not null default 'registered' check (status in ('registered', 'joined')),
  created_at timestamptz not null default now(),
  primary key (gym_id, id), unique (gym_id, code), unique (gym_id, phone), unique (gym_id, account_id),
  foreign key (gym_id, branch_id) references branch, foreign key (gym_id, account_id) references account
);
-- Riwayat persetujuan tidak ditimpa. Yang berlaku adalah baris terbaru per jenis.
create table consent (
  gym_id uuid not null, id bigint generated always as identity, member_id uuid not null,
  kind text not null check (kind in ('privacy', 'health', 'trainer', 'photo', 'scan_ai', 'promo')),
  granted boolean not null, recorded_by uuid, at timestamptz not null default now(),
  primary key (gym_id, id), foreign key (gym_id, member_id) references member on delete cascade
);
create index on consent (gym_id, member_id, kind, id desc);
create table member_health (
  gym_id uuid not null, member_id uuid not null, height_cm numeric(5,1), weight_kg numeric(5,1), injury text, updated_at timestamptz not null default now(),
  primary key (gym_id, member_id), foreign key (gym_id, member_id) references member on delete cascade
);

create table package (
  gym_id uuid not null references gym, id uuid not null default gen_random_uuid(),
  kind text not null check (kind in ('membership', 'pt', 'program')), name text not null, price bigint not null check (price >= 0),
  months int check (months between 1 and 36), valid_days int check (valid_days between 1 and 1095),
  pt_sessions int not null default 0 check (pt_sessions >= 0), class_sessions int not null default 0 check (class_sessions >= 0), free_sessions int not null default 0 check (free_sessions >= 0),
  active boolean not null default true, created_at timestamptz not null default now(),
  primary key (gym_id, id), unique (gym_id, name),
  check ((kind = 'membership' and months is not null) or (kind <> 'membership' and months is null and valid_days is not null and pt_sessions + class_sessions > 0))
);

create table counter (gym_id uuid not null references gym, key text not null, n bigint not null, primary key (gym_id, key));

create table invoice (
  gym_id uuid not null references gym, id uuid not null default gen_random_uuid(), number text not null,
  member_id uuid not null, branch_id uuid not null, package_id uuid not null,
  kind text not null check (kind in ('membership', 'upgrade', 'pt', 'program')),
  snapshot jsonb not null, qty int not null default 1 check (qty between 1 and 12),
  gross bigint not null, credit bigint not null default 0 check (credit >= 0), amount bigint not null check (amount >= 0), check (amount = gross - credit),
  status text not null default 'open' check (status in ('open', 'paid', 'void', 'refunded')),
  due_on date not null, void_reason text, created_by uuid, created_at timestamptz not null default now(), created_on date not null, paid_at timestamptz,
  primary key (gym_id, id), unique (gym_id, number),
  foreign key (gym_id, member_id) references member, foreign key (gym_id, branch_id) references branch, foreign key (gym_id, package_id) references package
);
create unique index invoice_one_open_membership on invoice (gym_id, member_id) where status = 'open' and kind in ('membership', 'upgrade');
create unique index invoice_one_open_package on invoice (gym_id, member_id, package_id) where status = 'open';
create index on invoice (gym_id, status, due_on);

create table payment (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), invoice_id uuid not null, amount bigint not null check (amount > 0),
  method text not null check (method in ('cash', 'transfer', 'edc', 'qris', 'gateway')), reference text,
  -- uang yang diterima di luar nilai tagihan, misalnya transfer dua kali
  excess boolean not null default false,
  idempotency_key text not null, received_by uuid, at timestamptz not null default now(), received_on date not null,
  primary key (gym_id, id), unique (gym_id, idempotency_key), foreign key (gym_id, invoice_id) references invoice
);
create index on payment (gym_id, invoice_id);

create table refund (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), invoice_id uuid not null, amount bigint not null check (amount > 0),
  -- excess: hanya kelebihan bayar, membership tetap. full: seluruh tagihan dibatalkan.
  scope text not null check (scope in ('excess', 'full')),
  reason text not null check (reason in ('wrong_amount', 'wrong_package', 'paid_twice')), note text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null, requested_at timestamptz not null default now(), decided_by uuid, decided_at timestamptz, decision_note text,
  primary key (gym_id, id), foreign key (gym_id, invoice_id) references invoice
);
create unique index refund_one_pending on refund (gym_id, invoice_id) where status = 'pending';

create table membership_period (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), member_id uuid not null, invoice_id uuid not null,
  during daterange not null check (not isempty(during)), value bigint not null,
  status text not null default 'active' check (status in ('active', 'replaced', 'refunded')), replaced_by uuid,
  primary key (gym_id, id), foreign key (gym_id, member_id) references member, foreign key (gym_id, invoice_id) references invoice, foreign key (gym_id, replaced_by) references invoice,
  constraint membership_no_overlap exclude using gist (gym_id with =, member_id with =, during with &&) where (status = 'active')
);

create table quota_entry (
  gym_id uuid not null, id bigint generated always as identity, member_id uuid not null, invoice_id uuid, kind text not null check (kind in ('pt', 'class', 'free')),
  delta int not null check (delta <> 0), reason text not null, cause_id uuid, expires_on date, at timestamptz not null default now(),
  primary key (gym_id, id), foreign key (gym_id, member_id) references member, foreign key (gym_id, invoice_id) references invoice
);
create index on quota_entry (gym_id, member_id, kind);

create table visit (
  gym_id uuid not null, id uuid not null default gen_random_uuid(), member_id uuid not null, branch_id uuid not null,
  in_at timestamptz not null, out_at timestamptz, in_on date not null, estimated boolean not null default false, manual boolean not null default false,
  condition jsonb, in_by uuid, out_by uuid, check (out_at is null or out_at >= in_at),
  primary key (gym_id, id), foreign key (gym_id, member_id) references member, foreign key (gym_id, branch_id) references branch
);
create unique index visit_one_open on visit (gym_id, member_id) where out_at is null;
create index on visit (gym_id, branch_id, in_on);

create table audit_log (
  gym_id uuid not null references gym, id bigint generated always as identity, actor_id uuid, action text not null, entity text not null, entity_id text, detail jsonb not null default '{}', at timestamptz not null default now(),
  primary key (gym_id, id)
);
-- Antrean kirim ke Odoo. event_key mencegah jurnal ganda.
create table outbox (
  gym_id uuid not null references gym, id bigint generated always as identity, event_key text not null, topic text not null, payload jsonb not null,
  created_at timestamptz not null default now(), sent_at timestamptz, attempts int not null default 0, last_error text,
  primary key (gym_id, id), unique (gym_id, event_key)
);

-- Pemisahan data antar gym: tanpa app.gym_id, tidak ada baris yang terlihat.
do $$ declare t text; begin
  foreach t in array array['branch','account','account_branch','login_fail','session','member','consent','member_health','package','counter','invoice','payment','refund','membership_period','quota_entry','visit','audit_log','outbox'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format($p$create policy tenant on %I using (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid) with check (gym_id = nullif(current_setting('app.gym_id', true), '')::uuid)$p$, t);
    execute format('grant select, insert, update, delete on %I to gym_app', t);
  end loop;
end $$;
grant usage on schema public to gym_app;
grant select on gym to gym_app;
grant update (rules) on gym to gym_app;
-- Uang dan log hanya bertambah
revoke update, delete on audit_log, payment, quota_entry, consent from gym_app;
revoke delete on invoice, refund, membership_period, visit, outbox from gym_app;
