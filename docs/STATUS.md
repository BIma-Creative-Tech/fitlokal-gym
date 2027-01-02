# Status pengerjaan

## M1 Membership
Sudah ada dan lolos test:
- Pemisahan data antar gym di database, role pemilik, admin, trainer, dan member, serta batas per cabang.
- Login dengan username atau nomor WhatsApp, terkunci setelah 5 kali salah.
- Setelah pembayaran pertama, petunjuk login dikirim lewat WhatsApp. Member membuat password sendiri setelah memasukkan kode, juga saat lupa password. Password sementara dari admin tetap ada sebagai cadangan.
- Pengirim WhatsApp: nomor biasa lewat service `wa/`, atau WhatsApp resmi dari Meta.
- Member: pendaftaran mandiri, input admin, edit data, impor, persetujuan data pribadi. Di bawah 18 tahun wajib ada nama orang tua atau wali.
- Paket, tagihan, pembayaran sebagian, perpanjangan beberapa bulan, upgrade dengan sisa nilai.
- Pembatalan tagihan dan pengembalian karena salah bayar dengan persetujuan pemilik.
- Akun staf, dan gym baru lewat `scripts/create-gym.js`.
- QR yang berganti tiap 30 detik, check-in, check-out, penutupan otomatis, kondisi badan.
- Web admin untuk semua hal di atas, kecuali impor dan akun staf yang baru berupa API.

Belum: kirim ke Odoo (kejadiannya sudah masuk tabel `outbox`), payment gateway, kirim petunjuk login lewat email, freeze membership, tagihan lintas cabang.

## M2 Aplikasi member
Sudah ada dan lolos test:
- Login, ganti password sementara, kartu QR, kondisi badan, perpanjangan, tagihan, kunjungan, dan izin data pribadi.
- Pencatatan set dengan jenis set, RIR, superset, pemanasan, piringan, timer istirahat, catatan, dan ganti gerakan. Tetap berjalan tanpa internet.
- Saran beban, latihan cepat, rencana 4 sampai 8 minggu dengan minggu ringan, rutinitas, 35 gerakan, dan gerakan sendiri.
- Pemulihan otot, perkiraan 1RM, volume, set per otot, rekor, laporan, berat dan ukuran badan, dan salin CSV.
- Alat per cabang lewat API, belum ada layarnya di web admin.
- Nutrisi: target harian dari rumus Mifflin-St Jeor atau diisi sendiri, catatan per waktu makan, daftar makanan, makanan sendiri, air minum, dan grafik 14 hari. Tetap berjalan tanpa internet.
- Scan makanan: foto diperkecil dan lokasinya dihapus di ponsel, dinilai layanan AI, lalu diperiksa member sebelum disimpan. Foto tidak disimpan di server. Jatah per member dan per gym diatur pemilik di Aturan.
- Streak mingguan, poin dari kunjungan, bonus streak, dan ajakan teman. Reward ajakan keluar setelah pembayaran pertama teman lunas, dan ditarik bila pembayaran itu dikembalikan. Besar poin, syarat streak, dan masa berlaku diatur pemilik.
- Pendaftaran dari aplikasi dengan pemberitahuan privasi. Pendaftar masuk menu Pendaftaran di web admin untuk dihubungi, dilengkapi, atau dihapus bila tidak jadi. Nomor lama yang mendaftar lagi juga tampil di sana.
- 10 pertanyaan setelah login pertama. Hasilnya saran program, rencana latihan, dan target makan. Program yang disarankan mengikuti pilihan "Disarankan untuk" di menu Paket. Ukuran badan dan cedera hanya diminta setelah member mengizinkan. Umur diambil dari data member bila sudah ada.
- Kotak pemberitahuan: tagihan baru, pembayaran, pembatalan, pengembalian uang, dan poin dari ajakan atau streak.
- Pengingat yang dijadwalkan di ponsel dan jalan tanpa internet: jadwal latihan, masa aktif (7, 3, 1, dan 0 hari), tagihan jatuh tempo, dan hitung mundur istirahat di layar kunci.
- Foto perkembangan dengan perbandingan, untuk usia 18 tahun ke atas dan setelah member mengizinkan. Foto dienkripsi di API sebelum masuk database, ikut pindah saat ganti ponsel, dan hanya bisa dibuka pemiliknya. Bila staf membuat ulang password member, foto terkunci sampai PIN foto dimasukkan. PIN yang lupa dipulihkan dengan kode WhatsApp. Mencabut izin menghapus semuanya. Di ponsel, layarnya tidak bisa di-screenshot.
- Freeze: member mengajukan dari aplikasi dan admin cabangnya menyetujui, atau staf langsung mencatatnya. Selama freeze, member tidak bisa masuk. Masa aktif yang berjalan diperpanjang, perpanjangan yang sudah dibayar di muka ikut bergeser, dan kuota kelas ikut berlaku lebih lama. Freeze bisa dihentikan lebih awal dan sisa harinya dikembalikan. Upgrade dan pengembalian uang menunggu freeze selesai. Lama freeze, jatah per tahun, dan batas pengajuan ke depan diatur pemilik di Aturan. Belum ada layarnya di aplikasi dan web admin.
- Kirim rutinitas: member membuat kode 10 karakter untuk satu rutinitas yang sudah tersinkron, lalu membagikannya. Teman di gym yang sama memasukkan kode itu, melihat isinya, dan menambahkannya ke folder Dari kode. Isinya dibaca dari rutinitas yang tersimpan di server, jadi perubahan pengirim ikut terbaca. Gerakan sendiri yang dipakai ikut terkirim tanpa beban awal, catatan beban dan riwayat latihan tidak. Kode berhenti berlaku bila pengirim menghentikannya atau menghapus rutinitasnya. Paling banyak 50 kode per member. Belum bisa dipindai sebagai QR.
- Bandingkan latihan: dua latihan dipilih dari Riwayat, atau dari rangkuman latihan langsung dengan latihan sebelumnya yang bernama sama. Tampil durasi, volume, jumlah set, berat badan bila ada catatan 14 hari sebelumnya, dan perubahan set terbaik di gerakan yang sama. Berjalan di ponsel tanpa internet.
- Health Connect, hanya baca: langkah, detak jantung, berat badan, dan latihan dari aplikasi lain, 30 hari terakhir, dibaca saat aplikasi dibuka. Disambungkan dan diputuskan dari Profil. Langkah, detak jantung, dan latihan hanya disimpan di ponsel dan tampil di Progres, Badan. Berat badan masuk ke catatan ukuran badan, satu per hari, bila izin kondisi badan sudah diberikan. Izinnya dicabut saat keluar. Belum dicoba di ponsel asli, dan izin data kesehatan perlu dideklarasikan di Play Console sebelum terbit.
- Push notification lewat Firebase: setiap pemberitahuan dari gym dikirim ke ponsel member dengan teks umum per jenis. Mengetuknya membuka kotak pemberitahuan. Token ikut terhapus saat keluar. Backend butuh `FCM_CREDENTIALS_FILE`, aplikasi butuh `google-services.json` saat build. Belum dicoba dengan Firebase asli.

Belum diuji: kirim WhatsApp dengan nomor asli dan dengan akun Meta asli.

Belum diuji: scan dengan layanan AI asli. Test memakai jawaban tiruan, dan hasilnya perlu dibandingkan dengan makanan yang ditimbang.

Belum: QR untuk kode rutinitas, kode rutinitas dari coach, menu coach, admin, dan pemilik di aplikasi.

Teks pemberitahuan privasi di aplikasi masih rancangan dan perlu diperiksa penasihat hukum sebelum dipakai.

## Berikutnya
- M2: sisa di atas.
- M3: kalender bersama, kelas, PT, absensi, gaji.
- M4: dashboard pemilik, toko, voucher, penawaran, tukar poin, badge, challenge antar cabang.
