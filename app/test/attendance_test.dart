import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/core/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show GateApi, RecordApi, fonts, list, shot, show, tab;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

/// Server yang meminta alasan bila belum diisi, atau jawabannya hilang setelah absen tercatat.
class AbsenApi extends RecordApi {
  bool far = false, lost = false;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (path.startsWith('/my/attendance/') && far && (body as Map)['reason'] == null) {
      sent['$method $path'] = body;
      throw ApiError('need_reason', 'Anda 1.840 meter dari Cabang A. Batasnya 100 meter.', 422);
    }
    final r = await super.call(method, path, body);
    if (path.startsWith('/my/attendance/') && lost) throw ApiError('offline', 'Server tidak menjawab.');
    return r;
  }
}

void main() {
  setUpAll(fonts);
  setUp(() => now = () => DateTime(2027, 1, 6, 10));
  tearDown(() => now = DateTime.now);

  testWidgets('coach absen masuk lalu pulang dengan foto dan lokasi', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    await tab(t, 'Absen');
    await t.pumpAndSettle();
    expect(find.text('Belum absen masuk'), findsOneWidget);
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect(api.sent['POST /my/attendance/in'], {
      'branchId': 'cabang-a',
      'fix': {'lat': -6.2, 'lon': 106.8, 'accuracy': 12.0, 'mocked': false},
      'image': '/9j/2Q==',
    });
    expect(find.text('Masuk pukul 10.00'), findsOneWidget);
    now = () => DateTime(2027, 1, 6, 16, 30);
    await tekan(t, find.widgetWithText(FilledButton, 'Absen pulang'));
    expect(find.text('Belum absen masuk'), findsOneWidget);
    expect(find.textContaining('10.00 sampai 16.30 · 6 jam 30 menit'), findsOneWidget);
  });

  testWidgets('di luar radius: alasan diminta, foto dan lokasi tidak diambil ulang', (t) async {
    final api = AbsenApi()..far = true;
    var n = 0;
    await masuk(
      t,
      'Coach',
      api: api,
      locate: () async {
        n++;
        return (lat: -6.3, lon: 106.8, accuracy: 9.0, mocked: false);
      },
    );
    await tab(t, 'Absen');
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect(find.textContaining('1.840 meter'), findsOneWidget);
    await tekan(t, find.text('Kirim absen'));
    expect(find.text('Isi alasan dulu.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('reason')), 'Antar member ke klinik');
    await tekan(t, find.text('Kirim absen'));
    expect((api.sent['POST /my/attendance/in'] as Map)['reason'], 'Antar member ke klinik');
    expect((find.text('Masuk pukul 10.00').evaluate().length, n), (1, 1));
  });

  testWidgets('izin lokasi ditolak dan jawaban yang hilang dijelaskan', (t) async {
    final api = AbsenApi()..lost = true;
    var tolak = true;
    await masuk(
      t,
      'Coach',
      api: api,
      locate: () async => tolak
          ? throw ApiError('gps', 'Izin lokasi dibutuhkan untuk absen.')
          : (lat: -6.2, lon: 106.8, accuracy: 9.0, mocked: false),
    );
    await tab(t, 'Absen');
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect(find.text('Izin lokasi dibutuhkan untuk absen.'), findsOneWidget);
    expect(api.sent.containsKey('POST /my/attendance/in'), false);
    tolak = false;
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect(find.text('Masuk pukul 10.00'), findsOneWidget); // jawabannya hilang, tetapi sudah tercatat
  });

  testWidgets('tanpa GPS absen tetap terkirim', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api, locate: () async => null);
    await tab(t, 'Absen');
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect((api.sent['POST /my/attendance/in'] as Map)['fix'], null);
  });

  testWidgets('aplikasi ditutup Android saat kamera terbuka: foto yang selamat dipakai sekali', (t) async {
    final api = RecordApi();
    final s = await masuk(t, 'Coach', api: api);
    await s.logout();
    await t.pumpAndSettle();
    s
      ..photoLost = true
      ..lostPhoto = Uint8List.fromList([1, 2, 3]);
    await tekan(t, find.widgetWithText(ActionChip, 'Coach'));
    expect(find.textContaining('Fotonya masih ada'), findsOneWidget);
    await tekan(t, find.widgetWithText(FilledButton, 'Absen masuk'));
    expect((api.sent['POST /my/attendance/in'] as Map)['image'], 'AQID');
    expect(s.lostPhoto, null);
  });

  testWidgets('pemilik memeriksa dari Persetujuan dan mengatur titik cabang', (t) async {
    final api = RecordApi();
    final s = await masuk(t, 'Pemilik', api: api);
    for (final x in await s.ask('GET', '/leaves/pending') as List) {
      await s.ask('POST', '/leaves/${x['id']}/decide', {'approve': false, 'note': 'Uji'}); // supaya absensi di atas
    }
    await tab(t, 'Setujui');
    await t.pumpAndSettle();
    expect(find.text('Absensi perlu dicek'), findsNWidgets(2));
    await tekan(t, find.text('Periksa'));
    expect(find.text('Foto tidak disediakan di versi contoh.'), findsNWidgets(2));
    await tekan(t, find.widgetWithText(OutlinedButton, 'Tolak').last);
    await tekan(t, find.widgetWithText(BusyButton, 'Tolak'));
    expect(find.text('Isi alasan dulu.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('note')), 'Tidak ada izin');
    await tekan(t, find.widgetWithText(BusyButton, 'Tolak'));
    expect(find.text('Absensi perlu dicek'), findsOneWidget);
    await menu(t, 'Absensi karyawan');
    expect(find.text('Ditolak'), findsOneWidget);
    await show(t, find.text('Simpan lokasi saya sekarang'));
    await t.tap(find.text('Simpan lokasi saya sekarang'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Simpan titik'));
    await t.pumpAndSettle();
    expect(api.sent['PUT /branches/cabang-b/point'], {'lat': -6.2, 'lon': 106.8, 'accuracy': 12.0, 'mocked': false});
    expect(find.text('Simpan lokasi saya sekarang'), findsNothing);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('absensi tampil tanpa meluber: $name', (t) async {
      Future<void> foto(String x) async {
        await shot(t, 'abs-$name-$x');
        await t.drag(list, const Offset(0, -900));
        await t.pumpAndSettle();
        await shot(t, 'abs-$name-$x-2');
        await t.drag(list, const Offset(0, 6000));
        await t.pumpAndSettle();
      }

      final s = await masuk(t, 'Admin', scale: scale, mode: mode, width: width, api: GateApi());
      await menu(t, 'Absensi');
      await foto('saya');
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await masuk(t, 'Pemilik', scale: scale, mode: mode, width: width);
      await tab(t, 'Setujui');
      await t.pumpAndSettle();
      await foto('setuju');
      await tekan(t, find.text('Periksa'));
      await shot(t, 'abs-$name-periksa');
      await mundur(t);
      await menu(t, 'Absensi karyawan');
      await foto('pemilik');
    });
  }
}
