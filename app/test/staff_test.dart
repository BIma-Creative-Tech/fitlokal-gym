import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/state.dart';
import 'package:gym_app/core/store.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/screens/logger.dart';
import 'package:gym_app/staff/common.dart';
import 'package:gym_app/staff/desk.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show GateApi, RecordApi, fonts, list, open, shot, show, tab;

/// Menghitung permintaan. `lost`: server sudah mengerjakan, tetapi jawabannya tidak sampai.
class CountApi extends GateApi {
  final count = <String, int>{};
  bool lost = false;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    count.update('$method $path', (n) => n + 1, ifAbsent: () => 1);
    final r = await super.call(method, path, body);
    if (lost) throw ApiError('offline', 'Server tidak menjawab.');
    return r;
  }
}

Future<AppState> masuk(
  WidgetTester t,
  String role, {
  double scale = 1,
  ThemeMode mode = ThemeMode.light,
  double width = 390,
  Api? api,
  MemoryDisk? disk,
  Widget Function(ValueChanged<String>)? scanner,
  Future<Fix?> Function()? locate,
}) async {
  final s = await open(
    t,
    scale: scale,
    mode: mode,
    width: width,
    api: api,
    disk: disk,
    scanner: scanner,
    locate: locate,
  );
  await t.ensureVisible(find.widgetWithText(ActionChip, role));
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(ActionChip, role));
  await t.pumpAndSettle();
  return s;
}

Future<void> tekan(WidgetTester t, Finder f) async {
  await t.pumpAndSettle();
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
  await t.tap(f.first);
  await t.pumpAndSettle();
}

Future<void> menu(WidgetTester t, String page) async {
  await tab(t, 'Menu');
  await t.pumpAndSettle();
  final drawer = find.byType(Drawer), f = find.descendant(of: drawer, matching: find.text(page));
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.descendant(of: drawer, matching: find.byType(Scrollable)).first,
    );
  }
  await tekan(t, f);
}

Future<void> mundur(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  setUpAll(fonts);

  test('tanggal diketik dengan beberapa cara, tanggal yang tidak ada ditolak', () {
    expect(parseDate('12-05-1998'), '1998-05-12');
    expect(parseDate('1/2/2000'), '2000-02-01');
    expect([parseDate('31-02-2000'), parseDate('2000-02-01'), parseDate('12-05-98')], [null, null, null]);
  });

  testWidgets('admin: member baru, tagihan, pembayaran sebagian, lalu lunas', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    expect(find.text('58 kunjungan'), findsOneWidget);
    await tekan(t, find.text('Member baru'));
    await t.enterText(find.widgetWithText(TextField, 'Nama lengkap'), 'Sari Uji');
    await t.enterText(find.widgetWithText(TextField, 'Nomor WhatsApp'), '081211119999');
    await tekan(t, find.text('Simpan'));
    expect(find.text('Isi tanggal lahir dulu.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Tanggal lahir'), '12-05-1998');
    await tekan(t, find.textContaining('menyetujui pemberitahuan privasi'));
    await tekan(t, find.text('Simpan'));
    final sent = api.sent['POST /members'] as Map;
    expect(
      [sent['born'], sent['privacyAccepted'], sent['consents']],
      [
        '1998-05-12',
        true,
        {'health': false},
      ],
    );
    expect(sent.containsKey('email'), false);
    await tekan(t, find.text('Buat tagihan'));
    await tekan(t, find.widgetWithText(FilledButton, 'Buat tagihan').last);
    await tekan(t, find.text('Terima bayar'));
    await t.enterText(find.widgetWithText(TextField, 'Nominal'), '100.000');
    await tekan(t, find.text('Catat pembayaran'));
    final pay = api.sent.entries.lastWhere((e) => e.key.endsWith('/payments')).value as Map;
    expect([pay['amount'], pay['method'], pay.containsKey('reference')], [100000, 'cash', false]);
    expect(find.textContaining('sisa Rp250.000'), findsOneWidget);
    await tekan(t, find.text('Terima bayar'));
    await tekan(t, find.text('Catat pembayaran'));
    expect(find.text('Lunas'), findsOneWidget);
    await t.drag(list, const Offset(0, 3000));
    await t.pumpAndSettle();
    expect(find.textContaining('Aktif sampai'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('scan: kode yang sama hanya dikirim sekali, yang ditolak diberi alasannya', (t) async {
    final s = await masuk(t, 'Admin');
    await tab(t, 'Scan');
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Nama atau kode member'), 'rani');
    await tekan(t, find.text('Cari'));
    await tekan(t, find.text('Check-in'));
    expect(find.text('Check-in berhasil'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Nama atau kode member'), 'yusuf');
    await tekan(t, find.text('Cari'));
    await tekan(t, find.text('Check-in'));
    expect(find.text('Ditolak'), findsOneWidget);
    expect(s.phase, Phase.staff);
    expect(find.byType(ScanScreen), findsOneWidget);
  });

  testWidgets('QR yang tetap di depan kamera tidak langsung check-out walaupun kodenya berganti', (t) async {
    final api = CountApi();
    late ValueChanged<String> lihat;
    await masuk(
      t,
      'Admin',
      api: api,
      scanner: (f) {
        lihat = f;
        return const SizedBox();
      },
    );
    await tab(t, 'Scan');
    await t.pumpAndSettle();
    for (final x in ['rani.1.a', 'rani.1.a', 'rani.2.b', 'rani.3.c']) {
      lihat(x);
      await t.pumpAndSettle();
    }
    expect(api.count['POST /visits/scan'], 1);
    expect(find.text('Check-in berhasil'), findsOneWidget);
    lihat('lain.1.a');
    await t.pumpAndSettle();
    expect(api.count['POST /visits/scan'], 2);
  });

  testWidgets('pembayaran yang jawabannya hilang tidak tercatat dua kali', (t) async {
    final api = CountApi();
    await masuk(t, 'Admin', api: api);
    await tab(t, 'Member');
    await t.pumpAndSettle();
    await tekan(t, find.text('Bagas Pratama'));
    Future<void> bayar() async {
      await tekan(t, find.text('Terima bayar'));
      await t.enterText(find.widgetWithText(TextField, 'Nominal'), '100.000');
      await tekan(t, find.text('Catat pembayaran'));
    }

    // Server mencatat, tetapi jawabannya hilang, dan halaman juga gagal dimuat ulang.
    api.lost = true;
    await bayar();
    expect(find.text('Server tidak menjawab.'), findsOneWidget);
    await mundur(t);
    await bayar();
    await mundur(t);
    api.lost = false;
    await bayar();
    expect(find.textContaining('sisa Rp250.000'), findsOneWidget);
    await bayar();
    expect(find.textContaining('sisa Rp150.000'), findsOneWidget, reason: 'pembayaran berikutnya tetap bisa');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('admin tidak melihat menu pemilik', (t) async {
    await masuk(t, 'Admin');
    await tab(t, 'Menu');
    await t.pumpAndSettle();
    for (final x in ['Dashboard', 'Persetujuan', 'Karyawan', 'Aturan']) {
      expect(find.text(x), findsNothing);
    }
    await t.scrollUntilVisible(
      find.text('Penjualan'),
      200,
      scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first,
    );
    await tekan(t, find.text('Penjualan'));
    expect(find.text('Paket dan harga').hitTestable(), findsNothing, reason: 'kelompok bisa dilipat');
  });

  testWidgets('pemilik: setujui pengembalian dan ubah aturan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Pemilik', api: api);
    await tab(t, 'Setujui');
    await t.pumpAndSettle();
    await show(t, find.text('Pengembalian uang'));
    await tekan(t, find.text('Tolak'));
    await tekan(t, find.widgetWithText(FilledButton, 'Tolak').last);
    expect(find.text('Isi alasan dulu.'), findsOneWidget);
    await mundur(t);
    await tekan(t, find.text('Setujui').hitTestable());
    await tekan(t, find.textContaining('Setujui Rp'));
    expect(api.sent['POST /refunds/r1/decide'], {'approve': true});
    expect(find.text('Pengembalian uang'), findsNothing);
    await menu(t, 'Aturan');
    await tekan(t, find.text('Jadwal dan absensi'));
    await t.enterText(find.widgetWithText(TextField, 'Radius absensi (meter)'), '150');
    await tekan(t, find.text('Simpan'));
    expect(api.sent['PATCH /rules'], {'radius': 150}, reason: 'hanya yang diubah');
    expect(find.text('150'), findsNWidgets(2)); // radius, dan poin mengajak teman
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('coach: sesi tersimpan di ponsel, gagal kirim tidak hilang, lalu masuk ke member', (t) async {
    final api = RecordApi(), disk = MemoryDisk();
    var s = await masuk(t, 'Coach', api: api, disk: disk);
    expect(find.text('1 sedang di gym'), findsOneWidget);
    await tekan(t, find.text('Rani Puspita'));
    expect(find.textContaining('Nyeri: Lutut kiri'), findsOneWidget);
    await tekan(t, find.text('Mulai sesi'));
    await tekan(t, find.text('Badan atas ringan').last);
    expect(find.byType(LoggerScreen), findsOneWidget);
    expect(find.textContaining('Saran:'), findsWidgets);
    await t.tap(find.byTooltip('Set 1 selesai').first);
    await t.pump();
    final saved = jsonDecode((await disk.read('sesi.json'))!);
    expect(saved['member'], ['demo', 'Rani Puspita']);
    await t.tap(find.text('Lewati'));
    await t.pumpAndSettle();

    // Aplikasi tertutup di tengah sesi, lalu dibuka lagi.
    await t.pumpWidget(const SizedBox());
    s = await masuk(t, 'Coach', api: api, disk: disk);
    expect(s.trainee, ('demo', 'Rani Puspita'));
    await tekan(t, find.text('Lanjutkan'));
    api.offline = true;
    await show(t, find.text('Selesai latihan'));
    await t.tap(find.text('Selesai latihan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Selesai'));
    await t.pumpAndSettle();
    expect(s.active, isNotNull, reason: 'gagal kirim tidak membuang sesi');
    api.offline = false;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await show(t, find.text('Selesai latihan'));
    await t.tap(find.text('Selesai latihan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Selesai'));
    await t.pumpAndSettle();
    expect(s.active, isNull);
    expect(await disk.read('sesi.json'), isNull);
    expect(find.text('Latihan selesai'), findsOneWidget);
    expect(find.text('Hapus latihan'), findsNothing);
    final path = api.sent.keys.singleWhere((k) => k.contains('/workouts/'));
    expect(path, startsWith('PUT /coach/members/demo/workouts/'));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('coach: jawaban hilang, set ditambah, dan keluar dari layar saat mengirim', (t) async {
    final api = CountApi(), s = await masuk(t, 'Coach', api: api);
    await tekan(t, find.text('Rani Puspita'));
    await tekan(t, find.text('Mulai sesi'));
    await tekan(t, find.text('Badan atas ringan').last);
    s.active!.items.first.sets.first.done = true;
    api.lost = true;
    await t.runAsync(() => expectLater(s.finishWorkout(), throwsA(isA<ApiError>())));
    api.lost = false;
    s.active!.items.first.sets[1].done = true;
    final id = s.active!.id;
    await t.runAsync(s.finishWorkout);
    expect(s.viewing!.workouts.where((w) => w.id == id).single.items.first.sets.length, 2);

    // Layar sudah ditutup saat jawaban datang: beranda tidak boleh ikut terganti.
    await t.pumpAndSettle();
    await mundur(t);
    await tekan(t, find.text('Mulai sesi'));
    await tekan(t, find.text('Badan atas ringan').last);
    await t.tap(find.byTooltip('Set 1 selesai').first);
    await t.pump();
    await t.tap(find.text('Lewati'));
    await t.pumpAndSettle();
    await show(t, find.text('Selesai latihan'));
    await t.tap(find.text('Selesai latihan'));
    await t.pumpAndSettle();
    final gate = api.gate = Completer<void>();
    await t.tap(find.text('Selesai'));
    await t.pump(const Duration(milliseconds: 400));
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 400));
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 400));
    api.gate = null;
    gate.complete();
    await t.pumpAndSettle();
    expect(s.active, isNull);
    expect(find.text('Latihan selesai'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('coach: tanpa izin member tidak ada catatan, program terkirim ke member yang mengizinkan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    await tab(t, 'Member');
    await t.pumpAndSettle();
    await tekan(t, find.text('Bagas Pratama'));
    expect(find.textContaining('belum mengizinkan'), findsOneWidget);
    expect(find.text('Mulai sesi'), findsNothing);
    await mundur(t);
    await tekan(t, find.text('Rani Puspita'));
    await show(t, find.text('Susun otomatis'));
    await tekan(t, find.text('Susun otomatis'));
    await tekan(t, find.text('Kirim ke member'));
    expect(api.sent.keys.where((k) => k.contains('/routines/')).length, 3);
    expect(find.textContaining('Dari coach'), findsNWidgets(3));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('gagal memuat menampilkan alasan dan tombol coba lagi', (t) async {
    final api = GateApi();
    await masuk(t, 'Admin', api: api);
    api.offline = true;
    await tab(t, 'Tagihan');
    await t.pumpAndSettle();
    expect(find.text('Tidak ada koneksi internet.'), findsOneWidget);
    api.offline = false;
    await tekan(t, find.text('Coba lagi'));
    expect(find.text('Belum dibayar'), findsOneWidget);
  });

  for (final (name, scale, mode, width) in [
    ('terang', 1.0, ThemeMode.light, 390.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
    ('kecil-huruf-besar', 1.4, ThemeMode.light, 340.0),
  ]) {
    testWidgets('menu staf tampil tanpa meluber: $name', (t) async {
      Future<void> foto(String x) async {
        await shot(t, 'staf-$name-$x');
        if (find.byType(ListView).evaluate().isEmpty) return;
        await t.drag(list, const Offset(0, -800));
        await t.pumpAndSettle();
        await shot(t, 'staf-$name-$x-2');
        await t.drag(list, const Offset(0, -3000));
        await t.pumpAndSettle();
        await t.drag(list, const Offset(0, 6000));
        await t.pumpAndSettle();
      }

      var s = await masuk(t, 'Admin', scale: scale, mode: mode, width: width);
      await foto('hari');
      await tekan(t, find.text('Member baru'));
      await shot(t, 'staf-$name-baru');
      await mundur(t);
      for (final x in ['Member', 'Scan', 'Tagihan']) {
        await tab(t, x);
        await t.pumpAndSettle();
        await foto(x);
      }
      await tab(t, 'Menu');
      await t.pumpAndSettle();
      await shot(t, 'staf-$name-menu');
      await mundur(t);
      for (final x in ['Pendaftaran', 'Hampir habis', 'Paket dan harga', 'Alat gym', 'Akun']) {
        await menu(t, x);
        await foto(x);
      }
      await tab(t, 'Member');
      await t.pumpAndSettle();
      await tekan(t, find.text('Bagas Pratama'));
      await foto('detail');
      for (final (button, x) in [('Reset login', 'login'), ('Terima bayar', 'bayar'), ('Ganti', 'coach')]) {
        await show(t, find.text(button));
        await tekan(t, find.text(button));
        await shot(t, 'staf-$name-$x');
        await mundur(t);
      }
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());

      s = await masuk(t, 'Pemilik', scale: scale, mode: mode, width: width);
      await foto('dashboard');
      await tekan(t, find.text('90 hari'));
      await foto('dashboard90');
      await tab(t, 'Setujui');
      await t.pumpAndSettle();
      await foto('setuju');
      for (final x in ['Karyawan', 'Aturan']) {
        await menu(t, x);
        await foto(x);
      }
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());

      await masuk(t, 'Coach', scale: scale, mode: mode, width: width);
      await foto('coach');
      await tab(t, 'Member');
      await t.pumpAndSettle();
      await foto('coach-member');
      await tekan(t, find.text('Rani Puspita'));
      await foto('coach-detail');
      await show(t, find.text('Susun otomatis'));
      await tekan(t, find.text('Susun otomatis'));
      await shot(t, 'staf-$name-susun');
      await mundur(t);
      await t.drag(list, const Offset(0, 6000));
      await t.pumpAndSettle();
      await tekan(t, find.text('Mulai sesi'));
      await shot(t, 'staf-$name-mulai');
      await tekan(t, find.text('Badan atas ringan').last);
      await foto('sesi');
      await t.pump(const Duration(seconds: 5));
    });
  }

  test('nominal singkat', () {
    expect([rpShort(350000), rpShort(1250000), rpShort(2e9), rpShort(500)], ['Rp350 rb', 'Rp1,3 jt', 'Rp2 M', rp(500)]);
  });
}
