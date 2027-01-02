import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/core/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show RecordApi, fonts, list, shot, show, start;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

void main() {
  setUpAll(fonts);
  setUp(() => now = () => DateTime(2027, 1, 6, 10)); // Rabu
  tearDown(() => now = DateTime.now);

  testWidgets('member mengonfirmasi sesi dengan nilai dan catatan', (t) async {
    final api = RecordApi();
    await start(t, api: api);
    await show(t, find.text('Benar, saya latihan'));
    await tekan(t, find.text('Benar, saya latihan'));
    expect(find.text('Konfirmasi tanpa nilai'), findsOneWidget);
    await tekan(t, find.byTooltip('4 bintang'));
    await t.enterText(find.byKey(const ValueKey('note')), 'Jelas');
    await tekan(t, find.widgetWithText(BusyButton, 'Kirim'));
    final e = api.sent.entries.firstWhere((e) => e.key.startsWith('POST /my/sessions/'));
    expect(e.value, {'ok': true, 'rating': 4, 'note': 'Jelas'});
    expect(find.text('Benar, saya latihan'), findsNothing);
  });

  testWidgets('member membantah sesi, alasannya wajib', (t) async {
    final api = RecordApi();
    await start(t, api: api);
    await show(t, find.text('Sesi ini tidak terjadi'));
    await tekan(t, find.text('Sesi ini tidak terjadi'));
    await tekan(t, find.text('Kirim ke admin'));
    expect(api.sent.keys.where((k) => k.startsWith('POST /my/sessions/')), isEmpty);
    await t.enterText(find.byKey(const ValueKey('note')), 'Saya sakit hari itu');
    await tekan(t, find.text('Kirim ke admin'));
    final e = api.sent.entries.firstWhere((e) => e.key.startsWith('POST /my/sessions/'));
    expect(e.value, {'ok': false, 'note': 'Saya sakit hari itu'});
  });

  testWidgets('admin memutuskan sesi yang dibantah', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await show(t, find.text('Sesi PT perlu dicek'));
    await tekan(t, find.text('Sesi PT perlu dicek'));
    expect(find.text('Dibantah member'), findsOneWidget);
    await tekan(t, find.text('Tidak terjadi'));
    await tekan(t, find.text('Batalkan sesi'));
    expect(api.sent.keys.where((k) => k.endsWith('/decide')), isEmpty);
    await t.enterText(find.byKey(const ValueKey('note')), 'Coach salah catat');
    await tekan(t, find.text('Batalkan sesi'));
    expect(find.text('Tidak ada sesi yang perlu dicek.'), findsOneWidget);
    expect(find.text('Penjelasannya mudah diikuti.'), findsOneWidget);
  });

  testWidgets('coach melihat rata-rata nilainya', (t) async {
    await masuk(t, 'Coach');
    expect(find.textContaining('Nilai dari member 4,7'), findsOneWidget);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('konfirmasi sesi tampil tanpa meluber: $name', (t) async {
      final s = await start(t, scale: scale, mode: mode, width: width);
      await show(t, find.text('Benar, saya latihan'));
      await shot(t, 'ses-$name-beranda');
      await tekan(t, find.text('Benar, saya latihan'));
      await tekan(t, find.byTooltip('4 bintang'));
      await shot(t, 'ses-$name-nilai');
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await masuk(t, 'Pemilik', scale: scale, mode: mode, width: width);
      await menu(t, 'Sesi PT dan nilai');
      await shot(t, 'ses-$name-admin');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, 'ses-$name-admin-2');
    });
  }
}
