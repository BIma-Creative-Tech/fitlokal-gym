import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/alerts.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/demo.dart';
import 'package:gym_app/core/health.dart';
import 'package:gym_app/core/photos.dart';
import 'package:gym_app/core/push.dart';
import 'package:gym_app/core/state.dart';
import 'package:gym_app/core/store.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/main.dart';
import 'package:gym_app/screens/exercise.dart';
import 'package:gym_app/screens/logger.dart';
import 'package:gym_app/screens/nutrition.dart';
import 'package:gym_app/screens/rewards.dart';
import 'package:gym_app/training/models.dart';
import 'package:material_ui/material_ui.dart';

/// Isi SHOTS=folder untuk menyimpan gambar setiap layar.
final shots = Platform.environment['SHOTS'];

/// Server contoh yang jawabannya bisa ditahan, untuk meniru jaringan lambat.
class GateApi extends DemoApi {
  Completer<void>? gate;
  bool offline = false;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (offline) throw ApiError('offline', 'Tidak ada koneksi internet.');
    final g = gate, r = await super.call(method, path, body);
    await g?.future;
    return r;
  }
}

/// Server contoh yang mencatat setiap panggilan.
class LogApi extends DemoApi {
  final calls = <String>[];
  @override
  Future<dynamic> call(String method, String path, [Object? body]) {
    calls.add('$method $path${body is Map && body['token'] != null ? ' ${body['token']}' : ''}');
    return super.call(method, path, body);
  }
}

Future<void> fonts() async {
  for (final (f, l) in [
    ('Barlow', ['Barlow-Regular', 'Barlow-SemiBold', 'Barlow-Bold']),
    ('BarlowCondensed', ['BarlowCondensed-Bold']),
  ]) {
    final loader = FontLoader(f);
    for (final x in l) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$x.ttf').readAsBytesSync())));
    }
    await loader.load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (root != null && icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

/// Mencatat isi permintaan terakhir per alamat.
class RecordApi extends GateApi {
  final sent = <String, Object?>{};
  @override
  Future<dynamic> call(String method, String path, [Object? body]) {
    sent['$method $path'] = body;
    return super.call(method, path, body);
  }
}

class FakeAlerts extends Alerts {
  bool on = false;
  int asked = 0;
  List<Reminder> planned = [];
  DateTime? until;
  @override
  Future<bool> allowed() async => on;
  @override
  Future<bool> ask() async {
    asked++;
    return on = true;
  }

  @override
  Future<void> plan(List<Reminder> l) async => planned = l;
  @override
  Future<void> clear() async {
    planned = [];
    until = null;
  }

  @override
  Future<void> rest(DateTime? t) async => until = t;
}

/// Gambar polos, cukup untuk mengisi layar foto.
Future<Uint8List> photo(Color a, Color b) async {
  final r = ui.PictureRecorder(), c = Canvas(r);
  c.drawRect(
    const Rect.fromLTWH(0, 0, 60, 80),
    Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(60, 80), [a, b]),
  );
  final i = await r.endRecording().toImage(60, 80);
  return (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

Future<AppState> start(
  WidgetTester t, {
  double scale = 1,
  ThemeMode mode = ThemeMode.light,
  double width = 390,
  Api? api,
  MemoryDisk? disk,
  List<String>? shared,
  FakeAlerts? alerts,
  Future<Uint8List?> Function(bool)? pick,
  HealthLink? health,
  PushLink? push,
  Widget Function(ValueChanged<String>)? scanner,
}) async {
  final s = await open(
    t,
    scale: scale,
    mode: mode,
    width: width,
    api: api,
    disk: disk,
    shared: shared,
    alerts: alerts,
    pick: pick,
    health: health,
    push: push,
    scanner: scanner,
  );
  await t.tap(find.text('Coba dengan data contoh'));
  await t.pumpAndSettle();
  return s;
}

/// Aplikasi di layar login.
Future<AppState> open(
  WidgetTester t, {
  double scale = 1,
  ThemeMode mode = ThemeMode.light,
  double width = 390,
  Api? api,
  MemoryDisk? disk,
  List<String>? shared,
  FakeAlerts? alerts,
  Future<Uint8List?> Function(bool)? pick,
  HealthLink? health,
  PushLink? push,
  Widget Function(ValueChanged<String>)? scanner,
  Future<Fix?> Function()? locate,
}) async {
  t.view.physicalSize = Size(width * 2, 844 * 2);
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final s = AppState(
    api: api ?? DemoApi(),
    disk: disk ?? MemoryDisk(),
    vault: MemoryVault(),
    library: Library.parse(File('assets/gerakan.json').readAsStringSync()),
    gym: 'contoh',
    alerts: alerts,
    pickPhoto: pick ?? (_) async => Uint8List.fromList([0xff, 0xd8, 0xff, 0xda, 0, 2, 5, 0xff, 0xd9]),
    shareText: (x) async => shared?.add(x),
    health: health,
    push: push,
    scanner: scanner,
    selfie: () async => Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
    locate: locate ?? () async => (lat: -6.2, lon: 106.8, accuracy: 12.0, mocked: false),
  );
  await t.pumpWidget(RepaintBoundary(child: GymApp(s, demo: true, mode: mode)));
  await s.boot();
  await t.pumpAndSettle();
  addTearDown(s.dispose);
  return s;
}

Future<void> shot(WidgetTester t, String name) async {
  if (shots == null) return;
  final b = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  await t.runAsync(() async {
    final i = await b.toImage(pixelRatio: 1.5), d = await i.toByteData(format: ui.ImageByteFormat.png);
    await File('$shots/$name.png').create(recursive: true).then((f) => f.writeAsBytes(d!.buffer.asUint8List()));
  });
}

Future<void> tab(WidgetTester t, String label) async {
  await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

/// Daftar utama di layar paling atas, bukan kolom isian yang juga bisa digulir.
Finder get list => find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;

Future<void> show(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 200, scrollable: list);
  await Scrollable.ensureVisible(t.element(f.first), alignment: .5);
  await t.pumpAndSettle();
}

Future<void> scan(WidgetTester t) async {
  await t.tap(find.text('Scan'));
  await t.pumpAndSettle();
  if (find.text('Izinkan').evaluate().isNotEmpty) {
    await t.tap(find.text('Izinkan'));
    await t.pumpAndSettle();
  }
  await t.tap(find.text('Ambil foto'));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(fonts);

  testWidgets('mencatat makan dari daftar, dari scan, dan mengubah porsinya', (t) async {
    final s = await start(t), d = now(), before = s.entriesOn(d).length;
    await tab(t, 'Nutrisi');
    await t.tap(find.text('Cari'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'soto');
    await t.pumpAndSettle();
    await t.tap(find.text('Soto ayam'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Tambah porsi'));
    await t.pump();
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    final soto = s.entriesOn(d).firstWhere((e) => e.name == 'Soto ayam');
    expect([soto.qty, soto.total.kcal], [1.5, 360]);
    expect(find.byType(FoodSheet), findsNothing, reason: 'kembali ke Nutrisi setelah menyimpan');

    await scan(t);
    expect(find.text('Kurang yakin'), findsOneWidget);
    await t.ensureVisible(find.byTooltip('Hapus Tumis kangkung'));
    await t.tap(find.byTooltip('Hapus Tumis kangkung'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Simpan 2 makanan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan 2 makanan'));
    await t.pumpAndSettle();
    expect(s.entriesOn(d).length, before + 3);
    expect(s.entriesOn(d).where((e) => e.source == 'scan').length, 2);

    await s.setWater(d, 3);
    await t.pump(const Duration(seconds: 4));
    expect([s.store!.pending, s.waterOn(d)], [0, 3]);
    await s.setConsent('health', false);
    await t.pumpAndSettle();
    expect(find.text('Izinkan pencatatan'), findsOneWidget);
    expect([s.entriesOn(d).length, s.waterOn(d), s.prefs.target], [0, 0, null]);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('target dihitung dari data diri dan makanan sendiri bisa dipakai lagi', (t) async {
    final s = await start(t), weight = s.measures.last.values['weight'];
    await tab(t, 'Nutrisi');
    await t.tap(find.text('Ubah target'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Berat badan (kg)'), '66,5');
    await t.pumpAndSettle();
    if (s.member['sex'] == null) await t.tap(find.text('Perempuan'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Pakai target ini'), 200, scrollable: find.byType(Scrollable).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Pakai target ini'));
    await t.pumpAndSettle();
    expect(s.prefs.target!.manual, false);
    expect(s.prefs.target!.macro.kcal, isNot(1750));
    expect([weight, s.measures.last.values['weight']], [68.3, 66.5]);

    await t.tap(find.byTooltip('Tambah Siang'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Isi sendiri'), 300, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text('Isi sendiri'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Nama makanan'), 'Katering diet');
    await t.ensureVisible(find.text('Simpan'));
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.textContaining('Kalori harus'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Kalori (kkal)'), '1.450');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Simpan'));
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    final own = s.entriesOn(now()).where((e) => e.name == 'Katering diet').single;
    expect([own.meal, own.total.kcal], ['Siang', 1450]);
    await t.scrollUntilVisible(find.text('Cari'), -200, scrollable: list);
    await t.tap(find.text('Cari'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'katering');
    await t.pumpAndSettle();
    expect(find.text('1 makanan'), findsOneWidget, reason: 'makanan sendiri ikut tercari');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('mencatat latihan dari rutinitas sampai rangkuman', (t) async {
    final s = await start(t);
    expect(find.text('12 hari lagi'), findsOneWidget);
    await shot(t, '01-beranda');
    await tab(t, 'Latihan');
    await shot(t, '02-latihan');
    final before = s.workouts.length;
    await t.tap(find.text('Mulai').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Saran:'), findsWidgets);
    await t.tap(find.byTooltip('Set 1 selesai').first);
    await t.pump();
    expect(s.active!.items.first.sets.first.done, true);
    expect(find.textContaining('Istirahat'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 400));
    await shot(t, '03-catat-set');
    await t.tap(find.text('Lewati'));
    await t.pumpAndSettle();
    await show(t, find.text('Selesai latihan'));
    await t.tap(find.text('Selesai latihan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Selesai'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('Latihan selesai'), findsOneWidget);
    await shot(t, '04-rangkuman');
    expect(s.workouts.length, before + 1);
    expect(s.workouts.first.items.single.sets.length, 1);
    expect(s.active, isNull);
    await t.pump(const Duration(seconds: 4));
    expect(s.store!.pending, 0);
  });

  testWidgets('menyusun rencana membuat rutinitas', (t) async {
    final s = await start(t);
    await tab(t, 'Latihan');
    await show(t, find.text('Susun rencana'));
    await t.tap(find.text('Susun rencana'));
    await t.pumpAndSettle();
    await shot(t, '05-susun-rencana');
    await t.ensureVisible(find.text('Pakai rencana ini'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pakai rencana ini'));
    await t.pumpAndSettle();
    expect(s.routines.where((r) => r.folder == 'Rencana').length, 3);
    expect(s.prefs.plan!.weeks, 4);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('rutinitas: pakai kode teman, lalu kirim rutinitas sendiri', (t) async {
    final shared = <String>[];
    final s = await start(t, shared: shared);
    await tab(t, 'Latihan');
    await t.tap(find.text('Rutinitas'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pakai kode'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'salah');
    await t.tap(find.text('Lihat isi'));
    await t.pumpAndSettle();
    expect(find.text('Kode terdiri dari 10 huruf dan angka.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'bagas-23456');
    await t.tap(find.text('Lihat isi'));
    await t.pumpAndSettle();
    expect(find.text('Dari Bagas.'), findsOneWidget);
    expect(find.text('3 set × 12, istirahat 90 detik'), findsOneWidget);
    await shot(t, '06-pakai-kode');
    await t.tap(find.text('Tambahkan'));
    await t.pumpAndSettle();
    final r = s.routines.singleWhere((r) => r.name == 'Kaki Coach Bagas');
    expect(r.folder, 'Dari kode');
    expect(r.items.first.rest, 90);
    expect(s.coach.find('Lompat kotak')?.customId, isNotNull);
    // Kode yang sama dipakai dua kali tidak menggandakan gerakan sendiri.
    await s.addShared(await s.readShare('BAGAS23456'));
    expect(s.store!.of('exercise').where((d) => d.data!['name'] == 'Lompat kotak').length, 1);
    await t.pumpAndSettle();

    await show(t, find.byTooltip('Pilihan ${r.name}').first);
    await t.tap(find.byTooltip('Pilihan ${r.name}').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Kirim ke teman'));
    await t.pumpAndSettle();
    expect(find.text('RANYK-DEZ22'), findsOneWidget);
    await t.tap(find.text('Bagikan'));
    await t.pumpAndSettle();
    expect(shared.single, contains('RANYK-DEZ22'));
    final sent = await s.readShare('RANYKDEZ22');
    expect([for (final e in sent['exercises']) e['name']], ['Lompat kotak']);
    await t.tap(find.text('Hentikan berbagi'));
    await t.pumpAndSettle();
    await expectLater(s.readShare('RANYKDEZ22'), throwsA(isA<ApiError>()));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('rutinitas: QR ditampilkan saat mengirim dan bisa di-scan teman', (t) async {
    late ValueChanged<String> lihat;
    final s = await start(
      t,
      scanner: (f) {
        lihat = f;
        return const SizedBox();
      },
    );
    await tab(t, 'Latihan');
    await t.tap(find.text('Rutinitas'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pakai kode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Scan QR'));
    await t.pumpAndSettle();
    lihat('gym.1.abc'); // QR check-in
    await t.pumpAndSettle();
    expect(find.textContaining('Ini bukan QR rutinitas'), findsOneWidget);
    lihat('RUTINITAS:BAGAS23456');
    lihat('RUTINITAS:BAGAS23456'); // kamera melapor beberapa kali, layar hanya ditutup sekali
    await t.pumpAndSettle();
    expect(find.text('Dari Bagas.'), findsOneWidget);
    await t.tap(find.text('Tambahkan'));
    await t.pumpAndSettle();
    final r = s.routines.singleWhere((r) => r.name == 'Kaki Coach Bagas');
    await show(t, find.byTooltip('Pilihan ${r.name}').first);
    await t.tap(find.byTooltip('Pilihan ${r.name}').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Kirim ke teman'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('QR rutinitas ${r.name}'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('bandingkan latihan dari rangkuman dan dari riwayat', (t) async {
    final s = await start(t);
    final last = s.workouts.first;
    await tab(t, 'Progres');
    await t.tap(find.text('Riwayat'));
    await t.pumpAndSettle();
    await show(t, find.text('Bandingkan latihan'));
    await t.tap(find.text('Bandingkan latihan'));
    await t.pumpAndSettle();
    expect(last.name, 'Badan atas');
    expect(find.text('Lat pulldown'), findsOneWidget);
    expect(find.text('+2,5 kg'), findsWidgets);
    expect(find.text('+5 detik'), findsOneWidget);
    await shot(t, '07-bandingkan');
    // Memilih latihan lain sebagai latihan lama: tidak ada gerakan yang sama.
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    final other = s.workouts.firstWhere((w) => w.name == 'Badan bawah');
    await t.tap(find.text('${tgl(other.start, year: true)} · Badan bawah').last);
    await t.pumpAndSettle();
    expect(find.text('Tidak ada gerakan yang sama di kedua latihan.'), findsOneWidget);
    expect(find.textContaining('Hanya di latihan baru: Lat pulldown'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    // Dari rangkuman latihan: langsung dibandingkan dengan latihan sebelumnya yang bernama sama.
    await t.tap(find.textContaining('Badan bawah').first);
    await t.pumpAndSettle();
    await show(t, find.text('Bandingkan dengan latihan sebelumnya'));
    await t.tap(find.text('Bandingkan dengan latihan sebelumnya'));
    await t.pumpAndSettle();
    expect(find.text('Romanian deadlift'), findsOneWidget);
    expect(find.text('+2,5 kg'), findsWidgets);
    expect(find.text('+5 kg'), findsWidgets, reason: 'hip thrust naik 5 kg');
  });

  testWidgets('Health Connect: sambungkan, berat masuk sekali, putuskan, dan izin dicabut saat keluar', (t) async {
    final hc = FakeHealthLink();
    final s = await start(t, health: hc);
    final y = DateTime(now().year, now().month, now().day - 1);
    final before = s.measures.length;
    await tab(t, 'Progres');
    await t.tap(find.text('Badan'));
    await t.pumpAndSettle();
    await show(t, find.text('Sambungkan Health Connect'));
    await t.tap(find.text('Sambungkan Health Connect'));
    await t.pumpAndSettle();
    await show(t, find.text('Dari Health Connect'));
    expect(find.text('4.200 langkah'), findsOneWidget);
    expect(find.textContaining('Saat istirahat 62 bpm'), findsOneWidget);
    await show(t, find.text('Lari'));
    expect(find.textContaining('34 menit'), findsOneWidget);
    await shot(t, '08-health-connect');
    // Dua timbangan di hari yang sama menjadi satu catatan, yang terakhir.
    final imported = s.measures.where((m) => isoDay(m.on) == isoDay(y)).toList();
    expect([imported.length, imported.single.values['weight']], [1, 62.4]);
    expect(s.measures.length, before + 1);
    await t.runAsync(s.pullHealth);
    expect(s.measures.length, before + 1, reason: 'dibaca ulang tidak menggandakan');
    // Catatan yang dihapus member tidak muncul lagi, juga setelah penghapusannya tersinkron.
    await t.runAsync(() => s.remove('measure', imported.single.id));
    await t.runAsync(s.syncNow);
    expect(s.store!.get('measure', imported.single.id), isNull);
    await t.runAsync(s.pullHealth);
    expect(s.measures.length, before);
    expect(s.prefs.j['healthUpTo'], isNotNull);
    expect(hc.reads, 3);

    await t.tap(find.byTooltip('Profil'));
    await t.pumpAndSettle();
    await show(t, find.text('Putuskan'));
    expect(find.textContaining('Dibaca: langkah, detak jantung, berat badan, latihan'), findsOneWidget);
    await t.tap(find.text('Putuskan'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Putuskan').last);
    await t.pumpAndSettle();
    expect([s.healthGranted, s.healthData], [<String>{}, null]);
    expect(await hc.granted(), isEmpty);
    expect(find.text('Sambungkan'), findsOneWidget);

    await t.tap(find.text('Sambungkan'));
    await t.pumpAndSettle();
    expect(s.healthData, isNotNull);
    await t.runAsync(s.logout);
    await t.pumpAndSettle();
    expect(await hc.granted(), isEmpty, reason: 'pemakai ponsel berikutnya tidak bisa membaca data ini');
    expect(s.healthData, isNull);
  });

  testWidgets('Health Connect: dibuka ulang dari sesi tersimpan tetap membaca, dan keluar tetap mencabut izin', (
    t,
  ) async {
    final hc = FakeHealthLink(), disk = MemoryDisk(), api = DemoApi();
    final s = await start(t, health: hc, disk: disk, api: api);
    await t.runAsync(s.connectHealth);
    await t.runAsync(s.syncNow);
    final n = hc.reads;
    AppState reopen() => AppState(
      api: api,
      disk: disk,
      vault: MemoryVault()..value = 'demo',
      library: Library.parse(File('assets/gerakan.json').readAsStringSync()),
      gym: 'contoh',
      health: hc,
    );
    final again = reopen();
    await t.runAsync(() async {
      await again.boot();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await again.pullHealth();
    });
    expect([again.phase, again.healthStatus, again.healthGranted.length], [Phase.ready, 'ada', 4]);
    expect(again.healthData!.steps, isNotEmpty);
    expect(hc.reads, greaterThan(n));
    expect(again.measures.where((m) => m.values['weight'] == 62.4).length, 1, reason: 'tidak diimpor dua kali');
    await t.runAsync(again.logout);
    expect(await hc.granted(), isEmpty);
    again.dispose();
  });

  testWidgets('Health Connect tanpa izin kondisi badan: berat tidak disimpan, dan dibuka dari Health Connect', (
    t,
  ) async {
    final hc = FakeHealthLink(allow: {'berat', 'langkah'})..privacy = true;
    final s = await start(t, health: hc);
    expect(find.text('Pemberitahuan privasi'), findsOneWidget);
    expect(find.text('Health Connect'), findsWidgets);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await t.runAsync(() => s.setConsent('health', false));
    await t.runAsync(s.connectHealth);
    await t.pumpAndSettle();
    expect(s.measures, isEmpty);
    expect(s.healthData!.weights.length, 2);
    expect(s.healthData!.resting, isEmpty);
    await t.tap(find.byTooltip('Profil'));
    await t.pumpAndSettle();
    await show(t, find.textContaining('Berat badan baru masuk'));
    expect(find.textContaining('Dibaca: langkah, berat badan'), findsOneWidget);
  });

  testWidgets('push: token didaftarkan sekali, diganti, membuka kotak pemberitahuan, dan dibuang saat keluar', (
    t,
  ) async {
    final api = LogApi(), push = FakePushLink();
    final s = await start(t, api: api, push: push);
    await t.pump(const Duration(seconds: 1));
    List<String> puts() => api.calls.where((c) => c.startsWith('PUT /my/push-token')).toList();
    expect(puts(), ['PUT /my/push-token token-contoh-ponsel-0123456789']);
    await t.runAsync(s.refresh);
    expect(puts().length, 1, reason: 'token yang sama tidak dikirim ulang');
    push.refresh.add('token-baru-setelah-pasang-ulang-0123');
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(puts().last, 'PUT /my/push-token token-baru-setelah-pasang-ulang-0123');
    final my = api.calls.where((c) => c == 'GET /my').length;
    push.arrive.add(null);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(
      api.calls.where((c) => c == 'GET /my').length,
      my + 1,
      reason: 'push saat aplikasi terbuka memuat ulang kotak pemberitahuan',
    );
    push.open.add(null);
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Pemberitahuan'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.runAsync(s.logout);
    expect(push.forgotten, 1);
  });

  testWidgets('mencabut izin kesehatan menghapus ukuran badan', (t) async {
    final s = await start(t);
    expect(s.measures, isNotEmpty);
    await s.setConsent('health', false);
    await t.pumpAndSettle();
    expect(s.measures, isEmpty);
    await tab(t, 'Progres');
    await t.tap(find.text('Badan'));
    await t.pumpAndSettle();
    expect(find.text('Izinkan pencatatan'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('latihan cepat di luar gym tetap bisa dimulai', (t) async {
    final s = await start(t);
    s.my = {...s.my, 'visits': []};
    s.startWorkout(s.coach.start('x', []));
    s.discardWorkout();
    await tab(t, 'Latihan');
    await t.tap(find.text('Latihan cepat'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Mulai').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Mulai').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Di luar gym'));
    await t.pumpAndSettle();
    expect(s.active!.outside, true);
    expect(find.byType(LoggerScreen), findsOneWidget);
  });

  testWidgets('ganti gerakan tidak menghapus set yang sudah selesai', (t) async {
    final s = await start(t);
    await tab(t, 'Latihan');
    await t.tap(find.text('Mulai').first);
    await t.pumpAndSettle();
    final x = s.active!.items.first, n = s.active!.items.length;
    x.sets.first.done = true;
    await t.tap(find.byIcon(Icons.more_vert).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Ganti gerakan'));
    await t.pumpAndSettle();
    await t.tap(find.byType(ExerciseLine).last);
    await t.pumpAndSettle();
    expect(s.active!.items.length, n + 1);
    expect(s.active!.items[0].sets.single.done, true);
    expect(s.active!.items[1].exercise, isNot(x.exercise));
    expect(s.active!.items[1].sets.length, 2);
  });

  testWidgets('sesi habis menutup semua layar dan membuang jawaban lama', (t) async {
    final api = GateApi(), disk = MemoryDisk();
    final s = await start(t, api: api, disk: disk);
    await tab(t, 'Latihan');
    await t.tap(find.text('Mulai').first);
    await t.pumpAndSettle();
    final gate = api.gate = Completer<void>();
    final late = s.refresh();
    api.gate = null;
    await s.logout();
    gate.complete();
    await late;
    await t.pumpAndSettle();
    expect(find.byType(LoggerScreen), findsNothing);
    expect(find.text('Coba dengan data contoh'), findsOneWidget);
    expect(s.my, isEmpty);
    expect(disk.files.keys, ['makanan.json'], reason: 'hanya daftar makanan, bukan data member');
  });

  testWidgets('dibuka lagi tanpa internet, daftar makanan tetap ada', (t) async {
    final api = GateApi(), disk = MemoryDisk();
    await start(t, api: api, disk: disk);
    await t.pump(const Duration(seconds: 1));
    api.offline = true;
    final again = AppState(
      api: api,
      disk: disk,
      vault: MemoryVault()..value = 'demo',
      library: Library.parse(File('assets/gerakan.json').readAsStringSync()),
      gym: 'contoh',
    );
    await again.boot();
    await t.pumpAndSettle();
    expect([again.phase, again.offline], [Phase.ready, true]);
    expect(again.foods, isNotEmpty);
    expect(again.entriesOn(now()), isNotEmpty);
    again.dispose();
  });

  test('ajakan streak mengikuti keadaan minggu ini', () {
    String hint(int weeks, int days, {int need = 1, bool safe = false}) =>
        streakHint({'weeks': weeks, 'thisWeek': days, 'safe': safe, 'bonusIn': 2}, {'streakDays': need, 'streak': 50});
    expect(hint(0, 0), contains('memulai streak'));
    expect(hint(3, 1, need: 2), startsWith('Datang 1 hari lagi'));
    expect(hint(3, 1, need: 2, safe: true), contains('50 poin 2 minggu lagi'), reason: 'aturan naik di tengah minggu');
  });

  testWidgets('mendaftar dari aplikasi', (t) async {
    final api = RecordApi();
    await open(t, api: api);
    await t.tap(find.text('Daftar member baru'));
    await t.pumpAndSettle();
    void top() => t.state<ScrollableState>(list).position.jumpTo(0);
    Future<void> type(String label, String v) async {
      top();
      await t.pumpAndSettle();
      await show(t, find.widgetWithText(TextField, label));
      await t.enterText(find.widgetWithText(TextField, label), v);
    }

    Future<void> choose(String label, String v) async {
      final f = find.widgetWithText(InputDecorator, label);
      top();
      await t.pumpAndSettle();
      await show(t, f);
      await t.tap(f.first);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text(v).last, 200, scrollable: find.byType(Scrollable).last);
      await t.tap(find.text(v).last);
      await t.pumpAndSettle();
    }

    Future<void> send() async {
      await show(t, find.text('Kirim pendaftaran'));
      await t.tap(find.text('Kirim pendaftaran'));
      await t.pumpAndSettle();
    }

    await type('Nama lengkap', 'Budi Santoso');
    await type('Nomor WhatsApp', '081233334444');
    await type('Email', 'budi@contoh.id');
    await send();
    expect(find.text('Tanggal lahir belum benar.'), findsOneWidget);
    await choose('Tgl', '5');
    await choose('Bulan', 'Mei');
    await choose('Tahun', '${now().year - 15}');
    await choose('Cabang terdekat', 'Cabang B');
    await send();
    expect(find.text('Isi nama orang tua atau wali yang menyetujui.'), findsOneWidget);
    await type('Nama orang tua atau wali', 'Ibu Sari');
    await type('Kode ajakan teman', 'SALAH');
    await show(t, find.textContaining('Saya sudah membaca'));
    await t.tap(find.textContaining('Saya sudah membaca'));
    await send();
    expect(find.text('Kode ajakan tidak ditemukan.'), findsOneWidget);
    await type('Kode ajakan teman', 'RANI7K2M');
    await send();
    expect(find.text('Pendaftaran terkirim'), findsOneWidget);
    final b = api.sent['POST /register'] as Map;
    expect(
      [b['born'], b['guardianName'], b['branchId'], b['consents']['promo']],
      ['${now().year - 15}-05-05', 'Ibu Sari', 'cabang-b', false],
    );
    await t.tap(find.text('Kembali ke login'));
    await t.pumpAndSettle();
    expect(find.text('Daftar member baru'), findsOneWidget);
  });

  testWidgets('login pertama atau lupa password: kode WhatsApp, lalu password sendiri', (t) async {
    final api = RecordApi(), s = await open(t, api: api);
    await t.tap(find.text('Login pertama atau lupa password'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kirim kode'));
    await t.pumpAndSettle();
    expect(find.textContaining('Isi nomor WhatsApp'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Nomor WhatsApp'), '081211110001');
    await t.tap(find.text('Kirim kode'));
    await t.pump(const Duration(seconds: 1));
    expect((api.sent['POST /login/code'] as Map)['phone'], '081211110001');
    expect(find.textContaining('Kirim ulang dalam'), findsOneWidget);
    Future<void> save(String code, String pass) async {
      await t.enterText(find.widgetWithText(TextField, 'Kode dari WhatsApp'), code);
      await t.enterText(find.widgetWithText(TextField, 'Password baru'), pass);
      await show(t, find.text('Simpan dan masuk'));
      await t.tap(find.text('Simpan dan masuk'));
      await t.pumpAndSettle(const Duration(seconds: 1));
    }

    await save('123456', 'pendek');
    expect(api.sent.containsKey('POST /login/code/confirm'), isFalse);
    await save('000000', 'password-baru-uji');
    expect(find.textContaining('Kode salah'), findsOneWidget);
    expect(s.phase, Phase.login);
    await t.pump(const Duration(seconds: 60));
    await show(t, find.text('Kirim ulang kode'));
    await save('123456', 'password-baru-uji');
    expect((api.sent['POST /login/code/confirm'] as Map)['tickets'], [(api.sent['POST /login/code'] as Map)['ticket']]);
    expect(s.phase, Phase.ready);
    expect(find.textContaining('rani.puspita'), findsOneWidget);
    expect(find.text('Buat password'), findsNothing);
  });

  testWidgets('login pertama: izin, 10 pertanyaan, lalu rencana dan target terpakai', (t) async {
    final api = RecordApi();
    await api.call('PATCH', '/my/consents', {'health': false});
    await api.call('POST', '/my/sync', {
      'since': 0,
      'changes': [
        {
          'kind': 'prefs',
          'id': Prefs.id,
          'updatedAt': '2027-01-01T00:00:00Z',
          'data': {'welcomed': null, 'nutrition': null, 'heightCm': null, 'injury': null},
        },
      ],
    });
    final s = await start(t, api: api);
    expect(find.text('Selamat datang, Rani'), findsOneWidget);
    await show(t, find.text('Mulai'));
    await t.tap(find.text('Mulai'));
    await t.pumpAndSettle();
    for (final x in ['Menurunkan berat', 'Baru mulai', 'Makan', 'Glute', 'Ya', '4 hari', '45 menit', 'Pagi']) {
      await show(t, find.text(x));
      await t.tap(find.text(x));
      await t.pumpAndSettle();
    }
    expect(find.text('Pertanyaan 9 dari 10'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Pertanyaan 8 dari 10'), findsOneWidget, reason: 'tombol kembali ke pertanyaan sebelumnya');
    await t.tap(find.text('Pagi'));
    await t.pumpAndSettle();
    await t.tap(find.text('Izinkan dan isi'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Berat sekarang (kg)'), '42');
    await t.enterText(find.widgetWithText(TextField, 'Tinggi (cm)'), '162');
    await t.enterText(find.widgetWithText(TextField, 'Berat target (kg)'), '42');
    await show(t, find.text('Lanjut'));
    await t.tap(find.text('Lanjut'));
    await t.pumpAndSettle();
    expect(find.textContaining('minimal 49,0 kg'), findsOneWidget);
    await t.state<ScrollableState>(list).position.moveTo(0);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Berat sekarang (kg)'), '68');
    await show(t, find.widgetWithText(TextField, 'Berat target (kg)'));
    await t.enterText(find.widgetWithText(TextField, 'Berat target (kg)'), '62');
    await show(t, find.text('Lanjut'));
    await t.tap(find.text('Lanjut'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lutut'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lihat hasil'));
    await t.pumpAndSettle();
    expect(find.text('Turun Berat 8 Minggu'), findsOneWidget);
    await show(t, find.text('Pesan program'));
    await t.tap(find.text('Pesan program'));
    await t.pumpAndSettle();
    expect(s.invoices.first['snapshot']['name'], 'Turun Berat 8 Minggu');
    await show(t, find.text('Pakai rencana ini'));
    await t.tap(find.text('Pakai rencana ini'));
    await t.pumpAndSettle();
    await show(t, find.textContaining('diperkirakan tercapai dalam'));
    await show(t, find.text('Selesai'));
    await t.tap(find.text('Selesai'));
    await t.pumpAndSettle();
    expect(s.routines.where((r) => r.folder == 'Rencana').length, 4);
    expect([s.prefs.goal, s.prefs.level, s.prefs.targetKg, s.prefs.injury.single], ['kurus', 1, 62.0, 'lutut']);
    expect(s.prefs.target, isNotNull);
    expect(s.measures.last.values['weight'], 68);
    expect(find.text('Temukan program yang cocok'), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('pertanyaan diulang: target lama tetap ada, umur mengikuti data member', (t) async {
    final s = await start(t);
    await t.runAsync(() => s.setPrefs({'targetKg': 60.0, 'welcomed': null}));
    await t.pumpAndSettle();
    await show(t, find.text('Mulai'));
    await t.tap(find.text('Mulai'));
    await t.pumpAndSettle();
    for (final x in ['Menurunkan berat', 'Rutin', 'Waktu', 'Seimbang', 'Tidak', '3 hari', '60 menit', 'Pagi']) {
      await show(t, find.text(x));
      await t.tap(find.text(x));
      await t.pumpAndSettle();
    }
    expect(find.widgetWithText(TextField, 'Umur (tahun)'), findsNothing);
    expect(find.textContaining('dari data member'), findsOneWidget);
    await show(t, find.text('Lanjut'));
    await t.tap(find.text('Lanjut'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lihat hasil'));
    await t.pumpAndSettle();
    expect(s.prefs.targetKg, 60);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('pengingat: izin, jam, jadwal di ponsel, dan dihapus saat keluar', (t) async {
    final f = FakeAlerts(), s = await start(t, alerts: f);
    expect(f.planned.where((r) => r.title.startsWith('Membership habis')).length, 4);
    expect(f.planned.any((r) => r.title == 'Waktunya latihan'), isFalse);
    await t.tap(find.byTooltip('Profil'));
    await t.pumpAndSettle();
    await show(t, find.text('Pengingat'));
    await t.tap(find.text('Pengingat'));
    await t.pumpAndSettle();
    expect(find.text('Izinkan notifikasi'), findsOneWidget);
    await t.tap(find.text('Jadwal latihan'));
    await t.pumpAndSettle();
    expect([f.asked, s.prefs.remind.workout], [1, '18:00']);
    expect(find.text('Izinkan notifikasi'), findsNothing);
    final w = f.planned.where((r) => r.title == 'Waktunya latihan').toList();
    expect(w, isNotEmpty);
    expect(w.every((r) => r.at.hour == 18), isTrue);
    await t.tap(find.text('Masa aktif dan tagihan'));
    await t.pumpAndSettle();
    expect(f.planned.any((r) => r.title.startsWith('Membership')), isFalse);

    s.rest(90);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(f.until, s.restUntil);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(f.until, isNull);
    s.rest(0);
    await t.runAsync(s.logout);
    await t.pumpAndSettle();
    expect(f.planned, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('kotak pemberitahuan: tanda baru hilang setelah dibuka', (t) async {
    final api = RecordApi(), s = await start(t, api: api);
    expect(s.unread, 1);
    await t.tap(find.byTooltip('Pemberitahuan, 1 baru'));
    await t.pumpAndSettle();
    expect(find.text('Anda mendapat 150 poin'), findsOneWidget);
    expect(find.text('Baru'), findsOneWidget);
    expect([s.unread, (api.sent['POST /my/notices/read'] as Map)['upTo']], [0, 3]);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byTooltip('Pemberitahuan'), findsOneWidget);
  });

  testWidgets('foto perkembangan: simpan, bandingkan, hapus, dan hanya untuk 18 tahun ke atas', (t) async {
    final s = await start(t),
        b = (await t.runAsync(() => photo(Colors.blueGrey, Colors.white)))!,
        m = s.member['id'] as String;
    await s.photos.add(Shot(m, uuid(), now().subtract(const Duration(days: 60)), 'depan'), b);
    await s.photos.add(Shot('member-lain', uuid(), now(), 'depan'), b);
    await tab(t, 'Progres');
    await t.tap(find.text('Badan'));
    await t.pumpAndSettle();
    await t.tap(find.text('Foto perkembangan'));
    await t.pumpAndSettle();
    expect(find.text('Ambil foto'), findsNothing, reason: 'izinnya diminta dulu');
    await t.tap(find.text('Izinkan dan mulai'));
    await t.pumpAndSettle();
    expect(find.text('Ambil foto'), findsNothing, reason: 'PIN dibuat dulu');
    await t.enterText(find.byType(TextField).first, '482915');
    await t.enterText(find.byType(TextField).last, '482916');
    await t.tap(find.text('Simpan PIN'));
    await t.pumpAndSettle();
    expect(find.text('Kedua PIN tidak sama.'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '482915');
    await t.tap(find.text('Simpan PIN'));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Bandingkan'), findsNothing);
    await show(t, find.text('Ambil foto'));
    await t.tap(find.text('Ambil foto'));
    await t.pumpAndSettle();
    expect((await s.photos.list(m)).length, 2);
    t.state<ScrollableState>(list).position.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.textContaining('Selisih 60 hari'), findsOneWidget);
    await show(t, find.byType(InkWell).last);
    await t.tap(find.byType(GridView));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Hapus foto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hapus'));
    await t.pumpAndSettle();
    expect([(await s.photos.list(m)).length, (await s.photos.list('member-lain')).length], [1, 1]);
    await t.pageBack();
    await t.pumpAndSettle();
    s.member['born'] = '${now().year - 15}-01-01';
    await t.tap(find.text('Foto perkembangan'));
    await t.pumpAndSettle();
    expect(find.text('Ambil foto'), findsNothing);
    expect(find.textContaining('18 tahun ke atas'), findsOneWidget);
  });

  testWidgets('pertanyaan awal tanpa izin kesehatan tetap menghasilkan rencana', (t) async {
    final api = RecordApi();
    await api.call('PATCH', '/my/consents', {'health': false});
    final s = await start(t, api: api);
    await show(t, find.text('Temukan program yang cocok'));
    await t.tap(find.widgetWithText(FilledButton, 'Mulai').last);
    await t.pumpAndSettle();
    for (final x in ['Kembali aktif', 'Rutin', 'Waktu', 'Seimbang', 'Tidak', '2 hari', '30 menit', 'Tidak tentu']) {
      await show(t, find.text(x));
      await t.tap(find.text(x));
      await t.pumpAndSettle();
    }
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Lewati'));
      await t.pumpAndSettle();
    }
    expect(find.text('Hasil untuk Anda'), findsOneWidget);
    expect(find.text('Target makan harian'), findsNothing);
    expect([s.prefs.goal, s.prefs.targetKg], ['sehat', null]);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('reward: streak, riwayat poin, dan membagikan kode', (t) async {
    final shared = <String>[];
    await start(t, shared: shared);
    await show(t, find.text('Streak 5 minggu'));
    await t.tap(find.text('Streak 5 minggu'));
    await t.pumpAndSettle();
    expect(find.text('340 poin'), findsOneWidget);
    await show(t, find.text('Bagikan'));
    await t.tap(find.text('Bagikan'));
    await t.pumpAndSettle();
    expect(shared.single, 'Ayo latihan bareng di Gym Contoh. Sebut kode RANI7K2M saat mendaftar.');
    await show(t, find.text('Budi'));
    expect(find.text('+150 poin untuk Anda'), findsOneWidget);
    await show(t, find.text('Bonus streak'));
  });

  testWidgets('ubah kondisi badan mempertahankan isian lama', (t) async {
    final s = await start(t);
    final id = s.openVisit!['id'];
    await s.api.call('PUT', '/my/visits/$id/condition', {'phase': 'in', 'energy': 4, 'sleepHours': 7});
    await s.refresh();
    await tab(t, 'QR');
    await t.pump(const Duration(seconds: 1));
    await t.scrollUntilVisible(find.text('Ubah'), 200, scrollable: list);
    await t.tap(find.text('Ubah'));
    await t.pump();
    await t.scrollUntilVisible(find.text('Simpan'), 200, scrollable: list);
    await t.enterText(find.widgetWithText(TextField, 'Nyeri atau cedera'), 'bahu');
    await t.tap(find.text('Simpan'));
    await t.pump(const Duration(seconds: 1));
    final c = s.openVisit!['condition']['in'];
    expect([c['energy'], c['sleepHours'], c['pain']], [4, 7, 'bahu']);
    await tab(t, 'Beranda');
    await t.pump(const Duration(seconds: 4));
  });

  for (final (name, scale, mode, width) in [
    ('terang', 1.0, ThemeMode.light, 390.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
    ('kecil-huruf-besar', 1.4, ThemeMode.light, 340.0),
  ]) {
    testWidgets('semua layar tampil tanpa meluber: $name', (t) async {
      final s = await open(t, scale: scale, mode: mode, width: width);
      await shot(t, '$name-login');
      await t.tap(find.text('Login pertama atau lupa password'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Nomor WhatsApp'), '081211110001');
      await t.tap(find.text('Kirim kode'));
      await t.pump(const Duration(seconds: 1));
      await shot(t, '$name-kode');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Daftar member baru'));
      await t.pumpAndSettle();
      await t.tap(find.text('Daftar member baru'));
      await t.pumpAndSettle();
      await shot(t, '$name-daftar');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, '$name-daftar2');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Coba dengan data contoh'));
      await t.pumpAndSettle();
      await t.runAsync(() => s.setPrefs({'welcomed': null}));
      await t.pumpAndSettle();
      await shot(t, '$name-welcome');
      await show(t, find.text('Mulai'));
      await t.tap(find.text('Mulai'));
      await t.pumpAndSettle();
      await shot(t, '$name-kuis');
      for (final x in ['Menambah otot', 'Rutin', 'Makan', 'Dada', 'Ya', '5 hari', '75 menit', 'Pagi']) {
        await show(t, find.text(x));
        await t.tap(find.text(x));
        await t.pumpAndSettle();
      }
      await shot(t, '$name-kuis-badan');
      await show(t, find.text('Lanjut'));
      await t.tap(find.text('Lanjut'));
      await t.pumpAndSettle();
      await shot(t, '$name-kuis-cedera');
      await show(t, find.text('Lihat hasil'));
      await t.tap(find.text('Lihat hasil'));
      await t.pumpAndSettle();
      await shot(t, '$name-hasil');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, '$name-hasil2');
      await show(t, find.text('Selesai'));
      await t.tap(find.text('Selesai'));
      await t.pumpAndSettle();
      await shot(t, '$name-beranda');
      await tab(t, 'Latihan');
      await shot(t, '$name-latihan');
      for (final x in ['Rutinitas', 'Gerakan']) {
        await t.tap(find.text(x).first);
        await t.pumpAndSettle();
        await shot(t, '$name-$x');
      }
      await show(t, find.text('Goblet squat'));
      await t.tap(find.text('Goblet squat'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await shot(t, '$name-cara');
      for (final x in ['Riwayat', 'Pengganti']) {
        await t.tap(find.text(x));
        await t.pump(const Duration(milliseconds: 500));
      }
      await t.pageBack();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await tab(t, 'QR');
      await shot(t, '$name-checkin');
      await tab(t, 'Progres');
      for (final x in ['Kekuatan', 'Badan', 'Laporan', 'Riwayat']) {
        await t.tap(find.text(x).first);
        await t.pumpAndSettle();
        await shot(t, '$name-progres-$x');
        await t.drag(list, const Offset(0, -700));
        await t.pumpAndSettle();
        await t.drag(list, const Offset(0, 2000));
        await t.pumpAndSettle();
      }
      await show(t, find.text('Bandingkan latihan'));
      await t.tap(find.text('Bandingkan latihan'));
      await t.pumpAndSettle();
      await shot(t, '$name-bandingkan');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tab(t, 'Nutrisi');
      await shot(t, '$name-nutrisi');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, '$name-nutrisi2');
      await t.drag(list, const Offset(0, 2000));
      await t.pumpAndSettle();
      for (final (button, x) in [('Ubah target', 'target'), ('Cari', 'cari')]) {
        await t.tap(find.text(button));
        await t.pumpAndSettle();
        await shot(t, '$name-nutrisi-$x');
        if (x == 'cari') {
          final rice = find.descendant(of: find.byType(FoodSheet), matching: find.text('Nasi putih')).first;
          await t.ensureVisible(rice);
          await t.pumpAndSettle();
          await t.tap(rice);
          await t.pumpAndSettle();
          await shot(t, '$name-nutrisi-porsi');
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        }
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await scan(t);
      await shot(t, '$name-nutrisi-scan');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tab(t, 'Progres');
      await t.tap(find.text('Badan'));
      await t.pumpAndSettle();
      await t.runAsync(() => s.setConsent('photo', true));
      await t.pumpAndSettle();
      await t.tap(find.text('Foto perkembangan'));
      await t.pumpAndSettle();
      await shot(t, '$name-foto-pin');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      unawaited(s.photoStore!.setPin('482915'));
      await t.pumpAndSettle();
      for (final (d, c) in [(90, Colors.blueGrey), (45, Colors.teal), (0, Colors.indigo)]) {
        final b = (await t.runAsync(() => photo(c, Colors.white)))!;
        await s.photos.add(Shot(s.member['id'], uuid(), now().subtract(Duration(days: d)), 'depan'), b);
      }
      await t.tap(find.text('Foto perkembangan'));
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await t.pumpAndSettle();
      await shot(t, '$name-foto');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Pemberitahuan, 1 baru'));
      await t.pumpAndSettle();
      await shot(t, '$name-pemberitahuan');
      await t.tap(find.byTooltip('Atur pengingat'));
      await t.pumpAndSettle();
      await shot(t, '$name-pengingat');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Profil'));
      await t.pumpAndSettle();
      await shot(t, '$name-profil');
      await t.tap(find.text('Reward dan ajak teman'));
      await t.pumpAndSettle();
      await shot(t, '$name-reward');
      await t.drag(list, const Offset(0, -2000));
      await t.pumpAndSettle();
      await shot(t, '$name-reward2');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Perpanjang atau bayar sekaligus'));
      await t.pumpAndSettle();
      await shot(t, '$name-perpanjang');
      await t.ensureVisible(find.text('Buat tagihan'));
      await t.tap(find.text('Buat tagihan'));
      await t.pumpAndSettle();
      expect(s.invoices.first['status'], 'open');
      await t.pump(const Duration(seconds: 5));
    });
  }
}
