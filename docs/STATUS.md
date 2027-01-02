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
- Alat per cabang, diatur admin dan pemilik dari aplikasi atau dari menu Alat di web admin.
- Nutrisi: target harian dari rumus Mifflin-St Jeor atau diisi sendiri, catatan per waktu makan, daftar makanan, makanan sendiri, air minum, dan grafik 14 hari. Tetap berjalan tanpa internet.
- Scan makanan: foto diperkecil dan lokasinya dihapus di ponsel, dinilai layanan AI, lalu diperiksa member sebelum disimpan. Foto tidak disimpan di server. Jatah per member dan per gym diatur pemilik di Aturan.
- Streak mingguan, poin dari kunjungan, bonus streak, dan ajakan teman. Reward ajakan keluar setelah pembayaran pertama teman lunas, dan ditarik bila pembayaran itu dikembalikan. Besar poin, syarat streak, dan masa berlaku diatur pemilik.
- Pendaftaran dari aplikasi dengan pemberitahuan privasi. Pendaftar masuk menu Pendaftaran di web admin untuk dihubungi, dilengkapi, atau dihapus bila tidak jadi. Nomor lama yang mendaftar lagi juga tampil di sana.
- 10 pertanyaan setelah login pertama. Hasilnya saran program, rencana latihan, dan target makan. Program yang disarankan mengikuti pilihan "Disarankan untuk" di menu Paket. Ukuran badan dan cedera hanya diminta setelah member mengizinkan. Umur diambil dari data member bila sudah ada.
- Kotak pemberitahuan: tagihan baru, pembayaran, pembatalan, pengembalian uang, dan poin dari ajakan atau streak.
- Pengingat yang dijadwalkan di ponsel dan jalan tanpa internet: jadwal latihan, masa aktif (7, 3, 1, dan 0 hari), tagihan jatuh tempo, dan hitung mundur istirahat di layar kunci.
- Foto perkembangan dengan perbandingan, untuk usia 18 tahun ke atas dan setelah member mengizinkan. Foto dienkripsi di API sebelum masuk database, ikut pindah saat ganti ponsel, dan hanya bisa dibuka pemiliknya. Bila staf membuat ulang password member, foto terkunci sampai PIN foto dimasukkan. PIN yang lupa dipulihkan dengan kode WhatsApp. Mencabut izin menghapus semuanya. Di ponsel, layarnya tidak bisa di-screenshot.
- Freeze: member mengajukan dari aplikasi dan admin cabangnya menyetujui, atau staf langsung mencatatnya. Selama freeze, member tidak bisa masuk. Masa aktif yang berjalan diperpanjang, perpanjangan yang sudah dibayar di muka ikut bergeser, dan kuota kelas ikut berlaku lebih lama. Freeze bisa dihentikan lebih awal dan sisa harinya dikembalikan. Upgrade dan pengembalian uang menunggu freeze selesai. Lama freeze, jatah per tahun, dan batas pengajuan ke depan diatur pemilik di Aturan. Belum ada layarnya di aplikasi dan web admin.
- Kirim rutinitas: member membuat kode 10 karakter untuk satu rutinitas yang sudah tersinkron, lalu membagikannya. Teman di gym yang sama memasukkan kode itu, melihat isinya, dan menambahkannya ke folder Dari kode. Isinya dibaca dari rutinitas yang tersimpan di server, jadi perubahan pengirim ikut terbaca. Gerakan sendiri yang dipakai ikut terkirim tanpa beban awal, catatan beban dan riwayat latihan tidak. Kode berhenti berlaku bila pengirim menghentikannya atau menghapus rutinitasnya. Paling banyak 50 kode per member. Kode juga tampil sebagai QR: teman bisa scan QR itu dari layar ponsel pengirim. QR lain, misalnya QR check-in, ditolak dengan keterangan.
- Bandingkan latihan: dua latihan dipilih dari Riwayat, atau dari rangkuman latihan langsung dengan latihan sebelumnya yang bernama sama. Tampil durasi, volume, jumlah set, berat badan bila ada catatan 14 hari sebelumnya, dan perubahan set terbaik di gerakan yang sama. Berjalan di ponsel tanpa internet.
- Health Connect, hanya baca: langkah, detak jantung, berat badan, dan latihan dari aplikasi lain, 30 hari terakhir, dibaca saat aplikasi dibuka. Disambungkan dan diputuskan dari Profil. Langkah, detak jantung, dan latihan hanya disimpan di ponsel dan tampil di Progres, Badan. Berat badan masuk ke catatan ukuran badan, satu per hari, bila izin kondisi badan sudah diberikan. Izinnya dicabut saat keluar. Belum dicoba di ponsel asli, dan izin data kesehatan perlu dideklarasikan di Play Console sebelum terbit.
- Push notification lewat Firebase: setiap pemberitahuan dari gym dikirim ke ponsel member dengan teks umum per jenis. Mengetuknya membuka kotak pemberitahuan. Token ikut terhapus saat keluar. Backend butuh `FCM_CREDENTIALS_FILE`, aplikasi butuh `google-services.json` saat build. Belum dicoba dengan Firebase asli.

Menu staf di aplikasi yang sama, tampil sesuai peran setelah login:
- Admin: ringkasan hari ini, scan QR dengan kamera atau cari nama, member (input, ubah, tagihan, pembayaran, pembatalan, salah bayar, login, kode ajakan, coach), pendaftaran, membership yang hampir habis dengan pesan WhatsApp, paket, dan alat.
- Pemilik: semua menu admin untuk semua cabang, ditambah dashboard dengan filter waktu dan cabang, persetujuan pengembalian, akun karyawan, dan aturan.
- Coach: member yang didampingi, kondisi hari ini, pemulihan otot, berat badan, riwayat, menyusun program, dan mencatat sesi bersama member. Sesi yang belum selesai tersimpan di ponsel coach.
- Coach ditunjuk admin. Catatan latihan baru terbuka setelah member mengizinkannya, dan tertutup lagi saat izin dicabut atau coach diganti. Ukuran badan, cedera, dan kondisi perlu izin data kesehatan juga. Catatan makan dan foto tidak pernah terlihat coach.
- Coach hanya bisa mengubah rutinitas di folder Coach. Rutinitas buatan member tidak tersentuh.

Belum diuji: kirim WhatsApp dengan nomor asli dan dengan akun Meta asli.

Belum diuji: scan dengan layanan AI asli. Test memakai jawaban tiruan, dan hasilnya perlu dibandingkan dengan makanan yang ditimbang.

Belum diuji: kamera scan dan tombol WhatsApp di ponsel asli.

Belum: kode rutinitas dari coach, push notification untuk karyawan.

Teks pemberitahuan privasi di aplikasi masih rancangan dan perlu diperiksa penasihat hukum sebelum dipakai.

## M3 Kalender, absensi, dan gaji
Sudah ada dan lolos test:
- Satu kalender untuk semua peran. Member melihat kelas di semua cabang dan jadwalnya sendiri, coach melihat jadwalnya, admin mengelola cabangnya, dan pemilik melihat semuanya.
- Kelas dengan ruang, instruktur, jumlah tempat, dan pengulangan mingguan. Minggu yang bentrok disebutkan tanggalnya dan bisa dilewati. Coach atau ruang juga bisa ditutup untuk waktu tertentu.
- Freeze di aplikasi: member mengajukan dan membatalkan pengajuan di Profil, admin dan pemilik memutuskan, mencatat langsung, atau menghentikannya dari halaman member. Batas harinya bisa diubah di menu Aturan.
- Kelas penuh punya daftar tunggu. Saat ada tempat, yang menunggu paling lama otomatis dipesankan dan diberi tahu. Yang kuotanya habis atau jadwalnya bentrok dilewati, tetapi tetap menunggu. Mulai 2 jam sebelum batas pembatalan, tempat kosong hanya diumumkan dan member memesan sendiri, supaya tidak ada yang kehilangan kuota karena pesanan otomatis. Paling banyak 5 kelas ditunggu sekaligus.
- Jam kerja coach per cabang. Member memesan sesi PT hanya di jam kosong. Staf boleh menjadwalkan di luar jam kerja dengan peringatan. Jam kerja tidak bisa diubah selama masih ada sesi di jam itu.
- Coach, ruang, dan member tidak bisa punya dua jadwal di waktu yang sama. Ini dijaga database, jadi pemesanan yang bersamaan juga aman.
- Memesan memotong kuota yang paling cepat habis. Membership dan kuota harus berlaku di tanggal jadwalnya.
- Batal sebelum batas waktu mengembalikan kuota, setelahnya kuota hangus. Kuota yang kembali berlaku minimal selama hari yang diatur pemilik. Tukar hari dibatasi per bulan.
- Bila gym memindahkan atau membatalkan jadwal, peserta diberi tahu. Kuota selalu kembali saat gym membatalkan, dan peserta boleh membatalkan jadwal yang dipindah kapan saja sebelum mulai. Freeze dan pengembalian uang membatalkan jadwal di rentangnya.
- Coach atau admin mencatat hadir dan tidak datang, bisa dibetulkan sampai 7 hari.
- Pengingat di ponsel member 2 jam sebelum jadwal.
- Absensi coach dan admin dengan foto kamera depan dan lokasi ponsel, masuk dan pulang, lengkap dengan riwayat. Di luar radius, saat GPS lemah, atau tanpa GPS, alasan wajib diisi. Absen seperti itu, lokasi palsu, lupa absen pulang, dan cabang yang titiknya belum diatur diperiksa pemilik.
- Foto absensi dienkripsi dan hanya bisa dibuka pemilik dan orangnya sendiri. Foto dan titik lokasi dihapus setelah 90 hari, jam dan jaraknya tetap. Absensi butuh `PHOTO_KEY`.
- Titik lokasi cabang disimpan pemilik dari ponselnya saat berada di cabang, dengan ketelitian paling jauh 50 meter.
- Bila Android menutup aplikasi saat kamera terbuka, karyawan diberi tahu dan fotonya dipakai untuk meneruskan absen.
- Cuti coach dan admin, sehari penuh atau beberapa jam, diputuskan pemilik. Setiap jadwal yang bentrok harus punya penyelesaian: diganti coach lain, dipindah, atau dibatalkan. Pemilik bisa mengganti pilihan itu saat menyetujui.
- Selama cuti menunggu keputusan, member tidak bisa memesan jam coach itu. Setelah disetujui, waktunya tertutup di kalender semua cabang. Member yang jadwalnya terdampak diberi tahu saat cuti diajukan dan saat diputuskan, dan boleh membatalkan jadwal yang berubah tanpa kehilangan kuota.
- Cuti bisa dibatalkan, atau diakhiri lebih awal bila sedang berjalan. Jadwal yang sudah dipindah tidak kembali.
- Sesi PT yang dicatat hadir dikonfirmasi member, dengan nilai 1 sampai 5 dan catatan bila mau. Yang dibantah, atau tidak dijawab dalam 24 jam, diputuskan admin. Bila sesinya tidak terjadi, kuotanya kembali.
- Coach hanya melihat rata-rata nilainya sendiri, dan angkanya berubah per lima penilaian supaya nilai tiap member tidak bisa ditebak. Nama dan catatan member hanya terlihat oleh admin dan pemilik.
- Setelah sesi dijawab, coach tidak bisa mengubah kehadirannya. Bila admin yang mengubahnya, jawaban lama dihapus dan member ditanya lagi. Sesi yang dibantah hanya bisa diselesaikan lewat keputusan admin.
- Gaji per bulan: gaji pokok, uang hadir per hari dari absensi, komisi per sesi PT yang sudah dikonfirmasi, komisi sesi gratis (50% dan bisa diubah), serta bonus dan potongan dengan alasan. Skemanya diatur pemilik per karyawan.
- Pemilik menyetujui gaji per karyawan. Setelah itu angkanya terkunci, dan sesi atau absensi yang baru disahkan masuk ke bulan berikutnya. Bulan sebelum gaji mulai dipakai tidak ikut terbawa. Perubahan skema berlaku mulai bulan yang dipilih. Karyawan nonaktif hanya mendapat susulannya, tanpa gaji pokok.
- Karyawan membuka slip dan riwayat gajinya dengan password. Slip terkunci lagi saat pindah menu atau aplikasi ditinggalkan. Admin tidak bisa melihat gaji karyawan lain.
- Lama sesi, batas batal, jumlah tukar hari, masa pemesanan, dan kuota kelas diatur pemilik.

Coach belum punya kotak pemberitahuan. Jadwal yang baru dipesan atau dibatalkan member terlihat saat coach membuka kalender.

Belum diuji: GPS dan kamera depan di ponsel asli.

Belum: komisi kelas dan komisi penjualan paket, pengiriman gaji ke payroll, dan kalender di web admin.

## Berikutnya
- M2: sisa di atas.
- M4: dashboard pemilik yang lebih lengkap, toko, voucher, penawaran, tukar poin, badge, challenge antar cabang.
