# Aplikasi gym

Flutter khusus Android, satu aplikasi untuk member, coach, admin, dan pemilik. Menunya mengikuti peran akun.

Layar staf selalu mengambil data dari server. Catatan latihan member disimpan di ponsel dulu, lalu dikirim lewat `POST /v1/my/sync` saat ada koneksi.

## Menjalankan
Tanpa server, memakai data contoh:
```
flutter run --dart-define=DEMO=true
```
Dengan server:
```
flutter run --dart-define=API_URL=https://alamat-server --dart-define=GYM=kode-gym --dart-define=APP_NAME="Nama Gym"
```
Tanpa `GYM`, member mengisi kode gym saat login. `APP_NAME` dan `APP_ID` juga dibaca dari environment saat build untuk nama aplikasi dan id paket Android.

APK untuk server staging dibuat di CI lewat workflow `mobile` (Run workflow) dengan `api_url` dan `gym`. Hasilnya artifact `apk-staging`, tanpa push notification.

## Test
- `flutter test` untuk rumus latihan, sinkronisasi, dan semua layar.
- `SERVER=http://127.0.0.1:3900 flutter test` menambah test dengan backend asli. Jalankan `npm run dev` di folder utama dulu.
- `SHOTS=folder flutter test test/app_test.dart` menyimpan gambar setiap layar.

## Susunan
- `lib/core`: koneksi server, penyimpanan, status aplikasi, tema, dan komponen.
- `lib/training`: model dan rumus latihan. `Coach` tidak menyimpan apa pun, jadi semua rumusnya bisa diuji.
- `lib/screens`: layar member.
- `lib/staff`: menu coach, admin, dan pemilik.
- `assets/gerakan.json`: daftar gerakan, cara melakukan, dan posisi peraganya. Nilai rentang gerak, kestabilan, dan aturan cedera masih contoh dan perlu diperiksa coach.
