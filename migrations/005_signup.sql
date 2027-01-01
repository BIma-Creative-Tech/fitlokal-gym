-- Calon member di bawah 18 tahun didaftarkan dengan nama orang tua atau wali yang menyetujui.
alter table member add column guardian_name text;

-- Dipakai untuk menyarankan program dari jawaban pertanyaan awal.
alter table package add column goal text check (goal in ('pemula', 'kurus', 'otot', 'kuat', 'sehat')), add column description text;

-- Pendaftaran yang dihapus ikut menghapus ajakannya.
alter table referral drop constraint referral_gym_id_friend_id_fkey;
alter table referral add constraint referral_friend_fkey foreign key (gym_id, friend_id) references member on delete cascade;
