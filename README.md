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

## WhatsApp
Dipakai untuk petunjuk login setelah pembayaran pertama, kode login pertama atau lupa password, dan kode pemulihan PIN foto. Password tidak pernah dikirim lewat chat. Kode hanya disimpan sebagai HMAC, berlaku 10 menit, dan 5 percobaan. Dalam 24 jam, satu member paling banyak menerima 10 kode login (4 dari jaringan yang sama) dan 5 kode pemulihan PIN. Satu jaringan paling banyak memakai setengah batas harian gym, dan log mencatat bila batas itu tercapai.

`WA_FILE` menunjuk file JSON, satu pengirim per gym. File ini berisi token, jadi simpan sebagai secret:
```
{
  "gym-a": { "kind": "gateway", "url": "http://wa-gym-a:3100", "token": "sama dengan WA_TOKEN" },
  "gym-b": { "kind": "cloud", "phoneNumberId": "123", "token": "...", "templates": { "otp": "kode_login", "invite": "petunjuk_login" } }
}
```
- `cloud` memakai WhatsApp resmi dari Meta. Template `otp` harus kategori authentication dengan tombol salin kode, dan template `invite` punya dua isian: nama member dan nama gym.
- `gateway` memakai nomor WhatsApp biasa lewat service di folder `wa/`, satu container per nomor. Jalur ini tidak resmi, dan nomornya bisa diblokir WhatsApp.
- **Pada jalur `gateway`, kode yang terkirim terlihat di ponsel pemilik nomor.** Orang yang memegang ponsel itu bisa masuk sebagai member. Pakai nomor khusus yang dipegang pemilik, bukan ponsel meja depan.

Menyalakan `wa/`: isi `WA_NUMBER`, `WA_KEY` (`openssl rand -base64 32`), dan `WA_TOKEN` (`openssl rand -hex 32`), pasang volume di `/data`, lalu masukkan kode penautan dari log ke WhatsApp di ponsel. Jangan buka port-nya ke internet.

## Foto perkembangan
- Aktif bila `PHOTO_KEY` diisi. Foto dienkripsi AES-256-GCM di API sebelum masuk database, dengan kunci berbeda untuk setiap member. Kunci member dibungkus `PHOTO_KEY`.
- Foto absensi karyawan memakai `PHOTO_KEY` yang sama, dengan kunci berbeda untuk setiap foto. Tanpa `PHOTO_KEY`, absensi tidak bisa dipakai. Foto dan titik lokasinya dihapus otomatis setelah 90 hari.
- Simpan `PHOTO_KEY` di secret manager, terpisah dari backup database. Backup database tanpa kunci ini tidak bisa membuka foto, dan kunci yang hilang berarti fotonya hilang.
- Enkripsi ini tidak melindungi dari orang yang menguasai server sekaligus kuncinya.
- Ganti kunci: isi `PHOTO_KEY=baru,lama`, restart semua server aplikasi, lalu jalankan `node scripts/rotate-photo-key.js`. Buang kunci lama hanya setelah script itu melaporkan 0 gagal. Backup database lama tetap memerlukan kunci lama.
- Member membuat PIN foto. Bila staf membuat ulang password member, fotonya terkunci sampai PIN dimasukkan, paling banyak 5 percobaan sehari. Mencabut izin tidak membuka kunci itu. PIN yang lupa dipulihkan dengan kode WhatsApp ke nomor yang tercatat saat PIN dibuat, bukan ke nomor yang diganti staf setelahnya. Nomor itu hanya tercatat bila sudah dibuktikan dengan kode. Nomor baru dipakai untuk pemulihan setelah member masuk dengan kode ke nomor itu lalu memasukkan PIN.

## Push notification
- Aktif bila `FCM_CREDENTIALS_FILE` menunjuk file service account Firebase (JSON). Pakai service account khusus dengan role **Firebase Cloud Messaging API Admin** saja, dan simpan file-nya sebagai secret.
- Setiap pemberitahuan baru untuk member masuk antrean `push_out` dan dikirim tiap 10 detik ke ponsel yang terdaftar. Teksnya umum per jenis (misalnya "Tagihan baru"), tanpa nominal atau data kesehatan, karena tampil di layar kunci. Isi lengkapnya tetap di kotak pemberitahuan aplikasi.
- Token ponsel dicatat per sesi login dan ikut terhapus saat member keluar, password dibuat ulang, atau akun dinonaktifkan. Token yang ditolak FCM dihapus. Gangguan sementara dicoba lagi sampai 4 kali, dan kiriman yang lebih tua dari sehari tidak dikirim lagi.
- Aplikasi Android butuh `app/android/app/google-services.json` dari proyek Firebase yang sama. File ini tidak masuk repo. Tanpa file itu, APK tetap bisa dibuat, tetapi tanpa push.

## Aplikasi Android
Ada di folder `app/` (Flutter). Cara menjalankan, test, dan build ada di `app/README.md`.

## Lisensi
Kode ini milik Bima Creative. Repo dibuka supaya bisa dibaca, bukan untuk dipakai ulang tanpa izin.
