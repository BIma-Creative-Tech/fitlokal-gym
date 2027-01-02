-- Member mengonfirmasi sesi PT yang dicatat hadir, sebagai dasar komisi coach. Yang dibantah atau tidak dijawab diputuskan admin.
alter table booking add column review text check (review in ('confirmed', 'disputed', 'approved', 'rejected')), add column reviewed_at timestamptz, add column reviewed_by uuid, add column review_note text,
  add column rating int check (rating between 1 and 5), add column rating_note text, add check (review is null or reviewed_at is not null), add check (rating is null or review is not null);
create index on booking (gym_id, closed_at) where status = 'attended' and (review is null or review = 'disputed');
