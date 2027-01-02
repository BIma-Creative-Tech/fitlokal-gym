# FitLokal Gym

Inti platform gym dengan banyak gym dalam satu sistem: member, paket, tagihan, pembayaran, check-in, dan web admin. Progres pengerjaan di `docs/STATUS.md`.

## Menjalankan di komputer sendiri
```
npm ci
npm run dev
```
Buka http://127.0.0.1:3900, kode gym `contoh`, login `dewi.admin` atau `pemilik`, password `contoh-password`. Data ada di memori dan hilang saat dihentikan.

## Test
`npm test` memakai PGlite. Untuk PostgreSQL asli, isi `TEST_DATABASE_URL` (nama database harus memuat `test`, isinya dihapus) lalu jalankan `node --test --test-concurrency=1 test/*.test.js`.

## Aturan kode
- Data gym hanya diakses lewat `db.gym(gymId, fn)`. Tabel baru wajib punya `gym_id`, RLS, dan policy `tenant`.
- Endpoint baru dibuat lewat `on(method, url, roles, fn)`, lalu cek cabang dengan `ctx.mine(branchId)`.
- Kunci baris member dulu (`lockMember`), baru tagihan. Urutan ini mencegah deadlock.
- Uang disimpan sebagai rupiah bulat. Pembayaran, kuota, dan log hanya bertambah, tidak diubah atau dihapus.
- Waktu selalu dari `ctx.now` dan `ctx.today` (zona waktu gym), bukan `new Date()`.

## Menyiapkan server
1. Jalankan `node scripts/migrate.js` dengan `MIGRATE_DATABASE_URL` milik pemilik tabel.
2. Buat user aplikasi yang hanya anggota `gym_app`: `create role gym_login login password '...'; grant gym_app to gym_login;`
3. Isi `.env` dari `.env.example`, lalu jalankan `node src/server.js`.

## Nutrisi
- `data/makanan.csv` hanya daftar contoh. Daftar lengkap dibaca dari file di `FOODS_FILE` dengan kolom yang sama.
- Scan makanan aktif bila `AI_URL` dan `AI_MODEL` diisi. Layanannya harus memakai format chat completions dan bisa membaca gambar.

## Foto perkembangan
- Aktif bila `PHOTO_KEY` diisi. Foto dienkripsi AES-256-GCM di API sebelum masuk database, dengan kunci berbeda untuk setiap member. Kunci member dibungkus `PHOTO_KEY`.
- Simpan `PHOTO_KEY` di secret manager, terpisah dari backup database. Backup database tanpa kunci ini tidak bisa membuka foto, dan kunci yang hilang berarti fotonya hilang.
- Enkripsi ini tidak melindungi dari orang yang menguasai server sekaligus kuncinya.
- Ganti kunci: isi `PHOTO_KEY=baru,lama`, restart semua server aplikasi, lalu jalankan `node scripts/rotate-photo-key.js`. Buang kunci lama hanya setelah script itu melaporkan 0 gagal. Backup database lama tetap memerlukan kunci lama.
- Member membuat PIN foto. Bila staf membuat ulang password member, fotonya terkunci sampai PIN dimasukkan, paling banyak 5 percobaan sehari. Mencabut izin tidak membuka kunci itu. Member yang lupa password dan PIN sekaligus bisa menghapus fotonya, tetapi belum bisa memakai fitur foto lagi sampai ada verifikasi lewat kode ke ponselnya.

## Aplikasi Android
Ada di folder `app/` (Flutter). Cara menjalankan, test, dan build ada di `app/README.md`.

## Lisensi
Kode ini milik Bima Creative. Repo dibuka supaya bisa dibaca, bukan untuk dipakai ulang tanpa izin.
