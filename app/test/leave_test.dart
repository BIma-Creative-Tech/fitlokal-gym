import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/calendar/common.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/core/widgets.dart';
import 'package:gym_app/staff/leave.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show RecordApi, fonts, list, shot, tab;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

Future<void> isi(WidgetTester t, String key, String v) => t.enterText(find.byKey(ValueKey(key)), v);

void main() {
  setUpAll(fonts);
  setUp(() => now = () => DateTime(2027, 1, 6, 10)); // Rabu
  tearDown(() => now = DateTime.now);

  test('rentang cuti ditulis sebagai hari, atau jam bila hanya sebagian hari', () {
    Map x(DateTime a, DateTime b, bool full) => {
      'start': a.toUtc().toIso8601String(),
      'ends': b.toUtc().toIso8601String(),
      'full_day': full,
    };
    expect(leaveText(x(DateTime(2027, 1, 7), DateTime(2027, 1, 8), true)), 'Kamis, 7 Jan');
    expect(leaveText(x(DateTime(2027, 1, 7), DateTime(2027, 1, 10), true)), 'Kamis, 7 Jan sampai Sabtu, 9 Jan');
    expect(
      leaveText(x(DateTime(2027, 1, 7, 9), DateTime(2027, 1, 7, 12), false)),
      'Kamis, 7 Jan pukul 09.00 sampai 12.00',
    );
  });

  test('cuti panjang tampil di setiap harinya dengan jam hari itu', () {
    final e = {
      'leave': true,
      'start': DateTime(2027, 1, 7, 9).toUtc().toIso8601String(),
      'ends': DateTime(2027, 1, 10).toUtc().toIso8601String(),
    };
    expect(daysOf([e]), {'2027-01-07', '2027-01-08', '2027-01-09'});
    (Object?, Object?)? on(int d) => switch (eventsOn([e], DateTime(2027, 1, d))) {
      [final x] => (x['dayFrom'], x['dayTo']),
      _ => null,
    };
    expect([on(6), on(10)], [null, null]);
    expect(on(7), (DateTime(2027, 1, 7, 9), DateTime(2027, 1, 8)));
    expect(on(9), (DateTime(2027, 1, 9), DateTime(2027, 1, 10)));
  });

  testWidgets('coach mengajukan cuti dan menyelesaikan jadwal yang bentrok', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    await menu(t, 'Cuti');
    await tekan(t, find.widgetWithText(FilledButton, 'Ajukan cuti'));
    await isi(t, 'from', '07-01-2027'); // HIIT Kamis 20.00
    await isi(t, 'to', '08-01-2027');
    await isi(t, 'reason', 'Acara keluarga');
    await tekan(t, find.text('Lanjut'));
    expect(find.text('Jadwal yang bentrok'), findsOneWidget);
    expect(api.sent.containsKey('POST /my/leaves'), false);
    final n = (find.byType(Panel).evaluate().length);
    expect(find.text('Selesaikan $n jadwal dulu'), findsOneWidget);
    await tekan(t, find.text('Pindah waktu...'));
    await isi(t, 'date', '11-01-2027');
    await tekan(t, find.text('Pilih waktu ini'));
    expect(find.textContaining('Pindah ke Senin, 11 Jan pukul'), findsOneWidget);
    for (var i = 1; i < n; i++) {
      await tekan(t, find.text('Batalkan jadwal').at(i));
    }
    await tekan(t, find.widgetWithText(BusyButton, 'Ajukan cuti'));
    final sent = api.sent['POST /my/leaves'] as Map, plan = sent['plan'] as List;
    expect((sent['from'], sent['to'], plan.length), ('2027-01-07', '2027-01-08', n));
    expect(plan.first['date'], '2027-01-11');
    expect(find.text('Menunggu pemilik'), findsOneWidget);
    await tekan(t, find.text('Batalkan cuti'));
    await tekan(t, find.text('Batalkan cuti').last);
    expect(find.text('Dibatalkan'), findsOneWidget);
  });

  testWidgets('cuti beberapa jam tanpa jadwal langsung terkirim', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Cuti');
    await tekan(t, find.widgetWithText(FilledButton, 'Ajukan cuti'));
    await tekan(t, find.text('Hanya beberapa jam'));
    expect(find.byKey(const ValueKey('to')), findsNothing);
    await isi(t, 'from', '12-01-2027');
    await isi(t, 'start', '9');
    await isi(t, 'end', '12.30');
    await isi(t, 'reason', 'Ke dokter');
    await tekan(t, find.text('Lanjut'));
    expect(api.sent['POST /my/leaves'], {
      'from': '2027-01-12',
      'to': '2027-01-12',
      'start': '09:00',
      'end': '12:30',
      'reason': 'Ke dokter',
    });
    expect(find.text('Selasa, 12 Jan pukul 09.00 sampai 12.30'), findsOneWidget);
  });

  testWidgets('pemilik mengganti penyelesaian lalu menyetujui, dan menolak dengan alasan', (t) async {
    final api = RecordApi();
    await masuk(t, 'Pemilik', api: api);
    expect(find.textContaining('2 cuti'), findsOneWidget);
    await tab(t, 'Setujui');
    await t.pumpAndSettle();
    await tekan(t, find.text('Periksa'));
    expect(find.text('Cuti Coach Nia'), findsOneWidget);
    while (find.textContaining('Selesaikan').evaluate().isNotEmpty) {
      final x = find.text('Diganti Coach Arga');
      await tekan(t, x.evaluate().isEmpty ? find.text('Batalkan jadwal') : x);
    }
    await tekan(t, find.text('Setujui cuti'));
    final sent = api.sent.entries.firstWhere((e) => e.key.endsWith('/decide')).value as Map;
    expect((sent['approve'], (sent['plan'] as List).length), (true, 1));
    expect(find.text('Cuti Coach Nia'), findsNothing);
    await tekan(t, find.text('Periksa'));
    await tekan(t, find.widgetWithText(OutlinedButton, 'Tolak'));
    await tekan(t, find.widgetWithText(BusyButton, 'Tolak'));
    expect(find.text('Isi alasan dulu.'), findsOneWidget);
    await isi(t, 'note', 'Terlalu mendadak');
    await tekan(t, find.widgetWithText(BusyButton, 'Tolak'));
    await menu(t, 'Cuti karyawan');
    expect(find.text('Ditolak'), findsOneWidget);
    expect(find.text('Catatan pemilik: Terlalu mendadak'), findsOneWidget);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('cuti tampil tanpa meluber: $name', (t) async {
      final s = await masuk(t, 'Coach', scale: scale, mode: mode, width: width);
      await menu(t, 'Cuti');
      await shot(t, 'cuti-$name-saya');
      await tekan(t, find.widgetWithText(FilledButton, 'Ajukan cuti'));
      await shot(t, 'cuti-$name-form');
      await isi(t, 'from', '07-01-2027');
      await isi(t, 'to', '08-01-2027');
      await isi(t, 'reason', 'Acara keluarga');
      await tekan(t, find.text('Lanjut'));
      await shot(t, 'cuti-$name-bentrok');
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await masuk(t, 'Pemilik', scale: scale, mode: mode, width: width);
      await shot(t, 'cuti-$name-dashboard');
      await tab(t, 'Setujui');
      await t.pumpAndSettle();
      await shot(t, 'cuti-$name-setuju');
      await tekan(t, find.text('Periksa'));
      await shot(t, 'cuti-$name-periksa');
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      await shot(t, 'cuti-$name-periksa-2');
      await mundur(t);
      await menu(t, 'Cuti karyawan');
      await shot(t, 'cuti-$name-tim');
    });
  }
}
