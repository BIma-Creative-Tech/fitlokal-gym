import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/calendar/common.dart';
import 'package:gym_app/calendar/staff.dart';
import 'package:gym_app/core/alerts.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/state.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/core/widgets.dart';
import 'package:gym_app/staff/common.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show RecordApi, fonts, list, shot, show, start, tab;
import 'staff_test.dart' show masuk, menu, mundur, tekan;

/// Rabu, 6 Januari 2027 pukul 10.00.
final _rabu = DateTime(2027, 1, 6, 10);

Future<void> kalender(WidgetTester t) async {
  await show(t, find.text('Jadwal Anda'));
  await tekan(t, find.text('Jadwal Anda'));
}

Future<void> hariKe(WidgetTester t, String iso) => tekan(t, find.byKey(ValueKey('hari-$iso')));

/// Kalender dengan satu tempat kosong di kelas yang sedang ditunggu member, dan server yang menolak keluar karena sudah dipesankan.
class _WaitApi extends RecordApi {
  _WaitApi({this.booked = false});
  final bool booked;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (booked && method == 'DELETE' && path.startsWith('/my/waitlist/')) {
      sent['$method $path'] = body;
      throw ApiError(
        'booked',
        'Anda sudah mendapat tempat di kelas ini. Bila tidak jadi ikut, batalkan dari Jadwal.',
        409,
      );
    }
    final r = await super.call(method, path, body);
    if (method == 'GET' && path.startsWith('/my/calendar')) {
      for (final e in r['events']) {
        if (e['place'] != null) e['taken'] = e['capacity'] - 1;
      }
    }
    return r;
  }
}

void main() {
  setUpAll(fonts);
  setUp(() => now = () => _rabu);
  tearDown(() {
    now = DateTime.now;
    gymOffset = null;
  });

  test('jam diketik dengan beberapa cara', () {
    expect(
      [
        for (final x in ['18.30', '18:30', '7', ' 07.05 ']) parseTime(x),
      ],
      ['18:30', '18:30', '07:00', '07:05'],
    );
    expect(
      [
        for (final x in ['24.00', '18.60', 'sore', '1830']) parseTime(x),
      ],
      [null, null, null, null],
    );
  });

  test('pengingat 2 jam sebelum jadwal, mati bila dimatikan, dan tidak untuk yang sudah dekat', () {
    Map e(DateTime d) => {
      'name': 'Yoga',
      'branch': 'Cabang A',
      'room': 'Studio 1',
      'start': d.toUtc().toIso8601String(),
    };
    List<String> plan(Map<String, dynamic>? p) => [
      for (final r in planReminders(
        at: _rabu,
        prefs: RemindPrefs(p),
        routines: const [],
        minutes: (_) => 0,
        doneToday: false,
        until: null,
        invoices: const [],
        schedule: [e(_rabu.add(const Duration(hours: 1))), e(DateTime(2027, 1, 7, 18))],
      ))
        '$r',
    ];
    expect(plan(null), ['2027-01-07T16:00:00.000 Yoga pukul 18.00: Cabang A, Studio 1']);
    expect(plan({'booking': false}), isEmpty);
  });

  test('jadwal tampil dalam jam gym walaupun zona ponselnya berbeda', () {
    const e = {'start': '2027-01-06T17:30:00.000Z', 'ends': '2027-01-06T18:30:00.000Z'};
    gymOffset = 420;
    expect(waktu(e), 'Kamis, 7 Jan pukul 00.30 sampai 01.30');
    gymOffset = 540;
    expect(waktu(e), 'Kamis, 7 Jan pukul 02.30 sampai 03.30');
    now = () => DateTime.parse('2027-01-06T17:00:00.000Z');
    expect(startOf(e).difference(gymNow()).inMinutes, 30);
  });

  testWidgets('coach memilih jam di luar jam kerja, member tidak', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    await tab(t, 'Kalender');
    await tekan(t, find.text('Tambah'));
    await tekan(t, find.text('Rani Puspita'));
    await tekan(t, find.text('Pilih jam lain'));
    await t.enterText(find.byKey(const ValueKey('start')), '19.30');
    await tekan(t, find.widgetWithText(BusyButton, 'Pesan'));
    final v = api.sent.entries.firstWhere((x) => x.key.endsWith('/pt')).value as Map;
    expect((v['start'], v['date']), ('19:30', '2027-01-06'));
  });

  testWidgets('member: pesan kelas, tukar hari, lalu batal dan kuota kembali', (t) async {
    final api = RecordApi(), s = await start(t, api: api);
    int kuota() => s.my['quota']['class'];
    expect(kuota(), 2);
    await kalender(t);
    await hariKe(t, '2027-01-07');
    expect(find.text('HIIT'), findsOneWidget);
    await tekan(t, find.text('HIIT'));
    await tekan(t, find.text('Pesan tempat'));
    expect(find.text('Sudah dipesan'), findsOneWidget);
    expect(kuota(), 1);
    await tekan(t, find.text('HIIT'));
    await tekan(t, find.text('Tukar hari'));
    await tekan(t, find.descendant(of: find.byType(SheetBody).last, matching: find.text('Kamis, 14 Jan')));
    await tekan(t, find.text('Pindah'));
    expect(kuota(), 1);
    expect(api.sent.keys.any((k) => k.endsWith('/move')), isTrue);
    expect(find.text('Sudah dipesan'), findsNothing);
    await tekan(t, find.byTooltip('Minggu berikutnya'));
    await tekan(t, find.text('HIIT'));
    await tekan(t, find.text('Batalkan'));
    expect(find.text('Kuota kelas Anda kembali.'), findsOneWidget);
    await tekan(t, find.widgetWithText(FilledButton, 'Batalkan'));
    expect(kuota(), 2);
  });

  testWidgets('member: kelas penuh masuk daftar tunggu, sesi PT memakai sesi gratis dulu', (t) async {
    final api = RecordApi(), s = await start(t, api: api);
    await kalender(t);
    await hariKe(t, '2027-01-09');
    await tekan(t, find.text('Body Combat'));
    expect(find.text('Pesan tempat'), findsNothing);
    await tekan(t, find.text('Masuk daftar tunggu'));
    expect(api.sent.keys, contains('POST /my/waitlist'));
    await show(t, find.text('Menunggu, urutan 2'));
    await tekan(t, find.text('Menunggu, urutan 2'));
    expect(find.text('Anda di daftar tunggu, urutan 2 dari 2.'), findsOneWidget);
    await shot(t, 'tunggu-member');
    await tekan(t, find.text('Keluar dari daftar tunggu'));
    expect(find.text('Menunggu, urutan 2'), findsNothing);
    await show(t, find.textContaining('Body Combat'));
    await tekan(t, find.textContaining('Body Combat'));
    expect(find.text('Masuk daftar tunggu'), findsOneWidget);
    await mundur(t);
    await show(t, find.text('Pesan sesi PT'));
    await tekan(t, find.text('Pesan sesi PT'));
    expect(find.text('Pilih jam dulu'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '10.00'), findsNothing); // jam yang sudah lewat
    await tekan(t, find.widgetWithText(ChoiceChip, '16.00'));
    await show(t, find.text('Pesan Rabu, 6 Jan pukul 16.00'));
    await tekan(t, find.text('Pesan Rabu, 6 Jan pukul 16.00'));
    expect(s.my['quota'], containsPair('free', 0));
    expect(s.schedule.first['name'], 'PT bersama Coach Arga');
  });

  for (final booked in [false, true]) {
    testWidgets('member: bisa keluar dari daftar tunggu walau ada tempat kosong, sudah dipesankan: $booked', (t) async {
      final api = _WaitApi(booked: booked);
      await start(t, api: api);
      await kalender(t);
      await hariKe(t, '2027-01-09');
      await tekan(t, find.text('Body Combat'));
      await tekan(t, find.text('Masuk daftar tunggu'));
      await show(t, find.text('Menunggu, urutan 2'));
      await tekan(t, find.text('Menunggu, urutan 2'));
      expect(find.text('Pesan tempat'), findsOneWidget);
      api.sent.clear();
      await tekan(t, find.text('Keluar dari daftar tunggu'));
      expect(api.sent.keys.where((k) => k.startsWith('DELETE /my/waitlist/')), hasLength(1));
      expect(api.sent.keys.where((k) => k.startsWith('GET /my/calendar')), isNotEmpty); // kalender dimuat ulang
      expect(
        find.textContaining(booked ? 'Anda sudah mendapat tempat' : 'Anda keluar dari daftar tunggu'),
        findsOneWidget,
      );
    });
  }

  testWidgets('member: batal setelah batas waktu diberi tahu kuotanya hangus', (t) async {
    final s = await start(t);
    now = () => DateTime(2027, 1, 8, 12); // PT contoh pukul 15.00, batasnya 5 jam
    await s.refreshMy();
    await t.pumpAndSettle();
    await kalender(t);
    await tekan(t, find.text('PT bersama Coach Arga'));
    expect(find.text('Tukar hari'), findsNothing);
    await tekan(t, find.text('Batalkan'));
    expect(find.textContaining('hangus'), findsWidgets);
    await tekan(t, find.widgetWithText(FilledButton, 'Batalkan'));
    expect(s.my['quota'], containsPair('pt', 3));
    expect(find.text('Jadwal dibatalkan'), findsOneWidget);
  });

  testWidgets('admin: kelas mingguan yang bentrok disebut tanggalnya, lalu dilewati', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Kalender');
    await hariKe(t, '2027-01-07');
    await tekan(t, find.text('Tambah'));
    await tekan(t, find.text('Kelas'));
    await t.enterText(find.byKey(const ValueKey('name')), 'Zumba');
    await t.enterText(find.byKey(const ValueKey('start')), '20.30');
    await t.enterText(find.byKey(const ValueKey('weeks')), '2');
    await tekan(t, find.text('Pilih instruktur'));
    await tekan(t, find.text('Coach Arga').last);
    await tekan(t, find.text('Simpan'));
    expect(find.textContaining('sudah terisi di 7 Jan 2027, 14 Jan 2027'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('start')), '9');
    await tekan(t, find.text('Simpan'));
    expect(api.sent['POST /events'], containsPair('start', '09:00'));
    expect(find.text('Zumba'), findsOneWidget);
    expect(find.text('2 jadwal dibuat'), findsOneWidget);
  });

  testWidgets('admin: tambah peserta, ubah jam, lalu batalkan kelas', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Kalender');
    await hariKe(t, '2027-01-07');
    await tekan(t, find.text('HIIT'));
    expect(find.text('Hadir'), findsNothing); // belum mulai
    await tekan(t, find.text('Tambah peserta'));
    await t.enterText(find.byType(TextField).last, 'Maya');
    await tekan(t, find.text('Cari'));
    await tekan(t, find.text('Maya Anggraini'));
    await show(t, find.text('Ubah jadwal'));
    await tekan(t, find.text('Ubah jadwal'));
    await t.enterText(find.byKey(const ValueKey('start')), '19.00');
    await tekan(t, find.text('Simpan'));
    expect(api.sent.entries.firstWhere((e) => e.key.startsWith('PATCH /events/')).value, {'start': '19:00'});
    await show(t, find.text('Batalkan jadwal'));
    await tekan(t, find.text('Batalkan jadwal'));
    await t.enterText(find.byKey(const ValueKey('reason')), 'Instruktur sakit');
    await tekan(t, find.widgetWithText(BusyButton, 'Batalkan jadwal').last);
    expect(find.text('Belum ada jadwal di hari ini.'), findsOneWidget);
  });

  testWidgets('coach: catat kehadiran dan jadwalkan PT untuk member yang didampingi', (t) async {
    final api = RecordApi();
    await masuk(t, 'Coach', api: api);
    expect(find.text('Jadwal hari ini'), findsOneWidget);
    await tekan(t, find.text('07.00 PT bersama Coach Arga'));
    await tekan(t, find.text('Hadir'));
    expect(api.sent.entries.lastWhere((e) => e.key.endsWith('/mark')).value, {'status': 'attended'});
    expect(find.text('Ubah jadwal'), findsNothing);
    await mundur(t);
    await tab(t, 'Kalender');
    await t.pumpAndSettle();
    await tekan(t, find.text('Tambah'));
    await tekan(t, find.text('Bagas Pratama'));
    await tekan(t, find.widgetWithText(ChoiceChip, '17.00'));
    await show(t, find.text('Pesan Rabu, 6 Jan pukul 17.00'));
    await tekan(t, find.text('Pesan Rabu, 6 Jan pukul 17.00'));
    expect(api.sent['POST /members/m1/pt'], {
      'trainerId': 'c1',
      'branchId': 'cabang-a',
      'date': '2027-01-06',
      'start': '17:00',
    });
    expect(find.text('17.00'), findsOneWidget);
  });

  testWidgets('jam kerja: tambah beberapa hari sekaligus, perubahan tidak hilang diam-diam', (t) async {
    final api = RecordApi();
    await masuk(t, 'Admin', api: api);
    await menu(t, 'Ruang dan jam kerja');
    await tekan(t, find.text('Coach Arga'));
    await show(t, find.text('Tambah jam kerja'));
    await tekan(t, find.text('Tambah jam kerja'));
    await t.enterText(find.byKey(const ValueKey('start')), '13');
    await t.enterText(find.byKey(const ValueKey('end')), '12');
    await tekan(t, find.text('Tambahkan'));
    expect(find.text('Pilih minimal satu hari.'), findsOneWidget);
    await tekan(t, find.widgetWithText(FilterChip, 'Sen'));
    await tekan(t, find.widgetWithText(FilterChip, 'Sel'));
    await tekan(t, find.text('Tambahkan'));
    expect(find.text('Jam selesai harus setelah jam mulai.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('end')), '15');
    await tekan(t, find.text('Tambahkan'));
    await mundur(t);
    expect(find.text('Keluar tanpa menyimpan?'), findsOneWidget);
    await tekan(t, find.text('Batal'));
    await show(t, find.text('Simpan'));
    await tekan(t, find.text('Simpan'));
    final h = (api.sent['PUT /trainers/c1/hours'] as Map)['hours'] as List;
    expect(h.where((x) => x['start'] == '13:00').map((x) => x['weekday']), [0, 1]);
    expect(h.length, 13);
    expect(find.byType(HoursPage), findsNothing);
  });

  for (final (name, scale, mode, width) in const [
    ('kecil', 1.6, ThemeMode.light, 320.0),
    ('gelap', 1.0, ThemeMode.dark, 390.0),
  ]) {
    testWidgets('kalender tampil tanpa meluber: $name', (t) async {
      Future<void> foto(String x) async {
        await shot(t, 'kal-$name-$x');
        await t.drag(list, const Offset(0, -900));
        await t.pumpAndSettle();
        await shot(t, 'kal-$name-$x-2');
        await t.drag(list, const Offset(0, 6000));
        await t.pumpAndSettle();
      }

      AppState s = await start(t, scale: scale, mode: mode, width: width);
      await kalender(t);
      await hariKe(t, '2027-01-07');
      await foto('member');
      await tekan(t, find.text('HIIT'));
      await shot(t, 'kal-$name-pesan');
      await mundur(t);
      await show(t, find.text('Pesan sesi PT'));
      await tekan(t, find.text('Pesan sesi PT'));
      await foto('pt');
      await mundur(t);
      await mundur(t);
      await s.logout();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      s = await masuk(t, 'Admin', scale: scale, mode: mode, width: width);
      await menu(t, 'Kalender');
      await hariKe(t, '2027-01-07');
      await foto('staf');
      await tekan(t, find.text('Tambah'));
      await shot(t, 'kal-$name-tambah');
      await tekan(t, find.text('Kelas'));
      await shot(t, 'kal-$name-kelas');
      await mundur(t);
      await hariKe(t, '2027-01-05');
      await tekan(t, find.text('Yoga'));
      await foto('peserta');
      await mundur(t);
      await menu(t, 'Ruang dan jam kerja');
      await foto('ruang');
      await tekan(t, find.text('Coach Nia'));
      await foto('jam');
    });
  }
}
