-- Coach pendamping. Dipilih admin, dan hanya coach ini yang bisa membuka catatan latihan member setelah member mengizinkan.
alter table member add column coach_id uuid, add constraint member_coach foreign key (gym_id, coach_id) references account;
create index on member (gym_id, coach_id) where coach_id is not null;
alter table notice drop constraint notice_kind_check, add constraint notice_kind_check check (kind in ('invoice', 'payment', 'refund', 'reward', 'account', 'training', 'freeze'));
