import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/util.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show RecordApi, fonts, shot, show, start, tab;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

Future<void> _buka(WidgetTester t) async {
  await tekan(t, find.text('R'));
  await show(t, find.text('Freeze membership'));
  await tekan(t, find.text('Freeze membership'));
}

void main() {
  setUpAll(fonts);
  setUp(() => now = () => DateTime(2027, 1, 6, 10));
  tearDown(() => now = DateTime.now);

  testWidgets('member mengajukan lalu membatalkan freeze', (t) async {
    final api = RecordApi();
    await start(t, api: api);
    await _buka(t);
    expect(find.text('Anda belum pernah freeze.'), findsOneWidget);
    await tekan(t, find.text('Ajukan freeze'));
    await t.enterText(find.byKey(const ValueKey('start')), '10-01-2027');
    await t.enterText(find.byKey(const ValueKey('days')), '14');
    await tekan(t, find.text('Kirim pengajuan'));
    expect(api.sent.keys, isNot(contains('POST /my/freezes')));
    await t.enterText(find.byKey(const ValueKey('reason')), 'Tugas luar kota');
    await tekan(t, find.text('Kirim pengajuan'));
    expect(api.sent['POST /my/freezes'], {'start': '2027-01-10', 'days': 14, 'reason': 'Tugas luar kota'});
    expect(find.text('Menunggu persetujuan'), findsOneWidget);
    expect(find.text('10 Jan 2027 – 23 Jan 2027, 14 hari'), findsOneWidget);
    expect(find.text('Ajukan freeze'), findsNothing);
    await show(t, find.text('Batalkan pengajuan'));
    await tekan(t, find.text('Batalkan pengajuan'));
    expect(find.text('Dibatalkan'), findsOneWidget);
  });

  testWidgets('admin menolak pengajuan dengan alasan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Freeze member');
    await tekan(t, find.text('Tolak'));
    await tekan(t, find.text('Tolak pengajuan'));
    expect(api.sent.keys, isNot(contains('POST /freezes/f1/decide')));
    await t.enterText(find.byKey(const ValueKey('note')), 'Kirim surat dokter dulu');
    await tekan(t, find.text('Tolak pengajuan'));
    expect(api.sent['POST /freezes/f1/decide'], {'approve': false, 'note': 'Kirim surat dokter dulu'});
    expect(find.text('Tidak ada pengajuan freeze.'), findsOneWidget);
  });

  testWidgets('admin mencatat freeze dari halaman member lalu membatalkannya', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await tab(t, 'Member');
    await t.pumpAndSettle();
    await show(t, find.text('Bagas Pratama'));
    await tekan(t, find.text('Bagas Pratama'));
    await show(t, find.text('Freeze'));
    await tekan(t, find.text('Freeze'));
    await tekan(t, find.text('Freeze membership'));
    await t.enterText(find.byKey(const ValueKey('start')), '08-01-2027');
    await t.enterText(find.byKey(const ValueKey('reason')), 'Sakit');
    await tekan(t, find.text('Freeze sekarang'));
    expect(api.sent['POST /members/m1/freezes'], {'start': '2027-01-08', 'days': 7, 'reason': 'Sakit'});
    expect(find.text('Dijadwalkan'), findsOneWidget);
    await tekan(t, find.text('Batalkan'));
    await tekan(t, find.text('Batalkan freeze'));
    expect(find.text('Dibatalkan'), findsOneWidget);
  });

  testWidgets('admin menyetujui pengajuan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Freeze member');
    await tekan(t, find.text('Setujui'));
    await tekan(t, find.text('Ya, setujui'));
    expect(api.sent['POST /freezes/f1/decide'], {'approve': true});
    expect(find.text('Tidak ada pengajuan freeze.'), findsOneWidget);
  });

  testWidgets('admin menghentikan freeze yang sedang berjalan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await tab(t, 'Member');
    await t.pumpAndSettle();
    await show(t, find.text('Bagas Pratama'));
    await tekan(t, find.text('Bagas Pratama'));
    await show(t, find.text('Freeze'));
    await tekan(t, find.text('Freeze'));
    await tekan(t, find.text('Freeze membership'));
    await t.enterText(find.byKey(const ValueKey('reason')), 'Sakit');
    await tekan(t, find.text('Freeze sekarang')); // tanggal bawaannya hari ini
    expect(find.text('Sedang freeze'), findsOneWidget);
    await tekan(t, find.text('Hentikan sekarang'));
    expect(find.textContaining('aktif lagi hari ini'), findsOneWidget);
    await tekan(t, find.text('Hentikan'));
    expect(api.sent.keys.where((k) => k.startsWith('POST /freezes/') && k.endsWith('/end')), hasLength(1));
    expect(find.text('Sedang freeze'), findsNothing);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('freeze tampil tanpa meluber: $name', (t) async {
      final s = await start(t, scale: scale, mode: mode, width: width);
      await _buka(t);
      await shot(t, 'freeze-$name-member');
      await tekan(t, find.text('Ajukan freeze'));
      await shot(t, 'freeze-$name-form');
      await mundur(t);
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await masuk(t, 'Admin', scale: scale, mode: mode, width: width);
      await menu(t, 'Freeze member');
      await shot(t, 'freeze-$name-admin');
    });
  }
}
