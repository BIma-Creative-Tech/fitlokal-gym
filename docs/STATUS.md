# Status pengerjaan

## M1 Membership
Sudah ada dan lolos test:
- Pemisahan data antar gym di database, role pemilik, admin, trainer, dan member, serta batas per cabang.
- Login, password sementara 7 hari, terkunci setelah 5 kali salah.
- Member: pendaftaran mandiri, input admin, impor, persetujuan data pribadi.
- Paket, tagihan, pembayaran sebagian, perpanjangan beberapa bulan, upgrade dengan sisa nilai.
- Pembatalan tagihan dan pengembalian karena salah bayar dengan persetujuan pemilik.
- Akun staf, dan gym baru lewat `scripts/create-gym.js`.
- QR yang berganti tiap 30 detik, check-in, check-out, penutupan otomatis, kondisi badan.
- Web admin untuk semua hal di atas, kecuali impor, edit member, dan akun staf yang baru berupa API.

Belum: kirim ke Odoo (kejadiannya sudah masuk tabel `outbox`), payment gateway, kirim login lewat email dan WhatsApp, freeze membership, tagihan lintas cabang.

## Berikutnya
- M2: aplikasi Android (Flutter), pencatatan latihan dan rencana, nutrisi, streak, poin, referral.
- M3: kalender bersama, kelas, PT, absensi, gaji.
- M4: dashboard pemilik, toko, voucher, penawaran.
