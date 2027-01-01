import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/demo.dart';
import 'package:gym_app/core/state.dart';
import 'package:gym_app/core/store.dart';
import 'package:gym_app/main.dart';
import 'package:gym_app/screens/exercise.dart';
import 'package:gym_app/screens/logger.dart';
import 'package:gym_app/training/models.dart';
import 'package:material_ui/material_ui.dart';

/// Isi SHOTS=folder untuk menyimpan gambar setiap layar.
final shots = Platform.environment['SHOTS'];

/// Server contoh yang jawabannya bisa ditahan, untuk meniru jaringan lambat.
class GateApi extends DemoApi {
  Completer<void>? gate;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    final g = gate, r = await super.call(method, path, body);
    await g?.future;
    return r;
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

Future<AppState> start(
  WidgetTester t, {
  double scale = 1,
  ThemeMode mode = ThemeMode.light,
  double width = 390,
  Api? api,
  MemoryDisk? disk,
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
  );
  await t.pumpWidget(RepaintBoundary(child: GymApp(s, demo: true, mode: mode)));
  await s.boot();
  await t.pumpAndSettle();
  await t.tap(find.text('Coba dengan data contoh'));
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

void main() {
  setUpAll(fonts);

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
    expect(disk.files, isEmpty);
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
      final s = await start(t, scale: scale, mode: mode, width: width);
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
      await tab(t, 'Profil');
      await shot(t, '$name-profil');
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
