import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/util.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show RecordApi, fonts, list, shot, show;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

void main() {
  setUpAll(fonts);
  setUp(() => now = () => DateTime(2027, 1, 6, 10));
  tearDown(() => now = DateTime.now);

  testWidgets('pemilik menambah potongan lalu menyetujui, angkanya terkunci', (t) async {
    final api = RecordApi();
    await masuk(t, 'Pemilik', api: api);
    await menu(t, 'Gaji karyawan');
    expect(find.text('Januari 2027'), findsOneWidget);
    await tekan(t, find.text('Coach Arga'));
    expect(find.text('Rp2.950.000'), findsOneWidget);
    await show(t, find.text('Tambah bonus atau potongan'));
    await tekan(t, find.text('Tambah bonus atau potongan'));
    await tekan(t, find.text('Bonus'));
    await tekan(t, find.text('Potongan').last);
    await t.enterText(find.byKey(const ValueKey('amount')), '50.000');
    await t.enterText(find.byKey(const ValueKey('reason')), 'Terlambat');
    await tekan(t, find.text('Simpan'));
    expect({...api.sent['POST /payroll/adjust'] as Map}..remove('key'), {
      'accountId': 'c1',
      'month': '2027-01',
      'amount': -50000,
      'reason': 'Terlambat',
    });
    await t.drag(list, const Offset(0, 900));
    await t.pumpAndSettle();
    expect(find.text('-Rp50.000'), findsOneWidget);
    await show(t, find.text('Setujui gaji'));
    await tekan(t, find.text('Setujui gaji'));
    expect(find.textContaining('Bulan ini belum selesai'), findsOneWidget);
    await tekan(t, find.text('Setujui'));
    expect(api.sent['POST /payroll/approve'], {'accountId': 'c1', 'month': '2027-01', 'total': 2900000});
    expect(find.text('Setujui gaji'), findsNothing);
    await mundur(t);
    expect(find.text('1 dari 3 karyawan sudah disetujui'), findsOneWidget);
  });

  testWidgets('slip gaji diminta password lagi setelah pindah menu', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    await menu(t, 'Gaji saya');
    await tekan(t, find.text('Buka slip gaji'));
    expect(api.sent.keys.where((k) => k.contains('payslips')), isEmpty);
    await t.enterText(find.byKey(const ValueKey('pass')), 'rahasia');
    await tekan(t, find.text('Buka slip gaji'));
    expect(api.sent['POST /my/payslips'], {'password': 'rahasia'});
    expect(find.text('Desember 2026'), findsOneWidget);
    await menu(t, 'Cuti');
    await menu(t, 'Gaji saya');
    expect(find.text('Desember 2026'), findsNothing);
    expect(find.text('Slip gaji terkunci'), findsOneWidget);

    // Aplikasi ditinggalkan: slip tertutup walaupun halamannya sama.
    await t.enterText(find.byKey(const ValueKey('pass')), 'rahasia');
    await tekan(t, find.text('Buka slip gaji'));
    expect(find.text('Desember 2026'), findsOneWidget);
    for (final s in const [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    for (final s in const [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pumpAndSettle();
    expect(find.text('Slip gaji terkunci'), findsOneWidget);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('gaji tampil tanpa meluber: $name', (t) async {
      final s = await masuk(t, 'Pemilik', scale: scale, mode: mode, width: width);
      await menu(t, 'Gaji karyawan');
      await shot(t, 'gaji-$name-rekap');
      await show(t, find.text('Coach Arga'));
      await tekan(t, find.text('Coach Arga'));
      await shot(t, 'gaji-$name-rinci');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, 'gaji-$name-rinci-2');
      await show(t, find.text('Atur skema gaji'));
      await tekan(t, find.text('Atur skema gaji'));
      await shot(t, 'gaji-$name-skema');
      await mundur(t);
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await masuk(t, 'Admin', scale: scale, mode: mode, width: width);
      await menu(t, 'Gaji saya');
      await t.enterText(find.byKey(const ValueKey('pass')), 'rahasia');
      await tekan(t, find.text('Buka slip gaji'));
      await shot(t, 'gaji-$name-slip');
    });
  }
}
