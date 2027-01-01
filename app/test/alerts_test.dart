import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/alerts.dart';
import 'package:gym_app/core/photos.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/device.dart';
import 'package:gym_app/training/models.dart';

void main() {
  // Senin, 4 Januari 2027.
  final mon = DateTime(2027, 1, 4, 10);
  Routine r(String name, List<int> days) =>
      Routine(id: name, name: name, days: days, items: [RoutineItem('Plank', 3, 30)]);
  List<String> plan({
    Map<String, dynamic>? prefs,
    DateTime? at,
    bool done = false,
    String? until = '2027-01-31',
    List<dynamic> invoices = const [],
  }) => [
    for (final x in planReminders(
      at: at ?? mon,
      prefs: RemindPrefs(prefs),
      routines: [
        r('Dorong', [0, 3]),
        r('Tarik', [3]),
      ],
      minutes: (_) => 45,
      doneToday: done,
      until: until,
      invoices: invoices,
    ))
      '${x.at.month}/${x.at.day} ${x.at.hour}.${x.at.minute} ${x.title}',
  ];

  test('pengingat latihan hanya di hari rutinitas, selama membership aktif, dan berhenti setelah latihan', () {
    const on = {'workout': '18:30', 'due': false};
    expect(plan(prefs: on), [
      for (final d in [4, 7, 11, 14]) '1/$d 18.30 Waktunya latihan',
    ]);
    expect(plan(prefs: on, done: true).first, startsWith('1/7'));
    expect(
      plan(prefs: on, at: DateTime(2027, 1, 4, 19)).first,
      startsWith('1/7'),
      reason: 'jam hari ini sudah lewat',
    );
    expect(plan(prefs: on, until: '2027-01-07').length, 2);
    expect(plan(prefs: on, until: null), isEmpty);
    expect(plan(prefs: const {'due': false}), isEmpty);
  });
  test('masa aktif diingatkan 7, 3, 1, dan 0 hari sebelumnya, juga saat tagihannya belum dibayar', () {
    expect(plan(until: '2027-01-06'), ['1/5 9.0 Membership habis 1 hari lagi', '1/6 9.0 Membership habis hari ini']);
    expect(plan().length, 4);
    final i = {
      'status': 'open',
      'kind': 'membership',
      'due_on': '2027-01-07',
      'amount': 350000,
      'paid': 100000,
      'snapshot': {'name': 'Membership Bulanan'},
    };
    expect(plan(until: '2027-01-08', invoices: [i]), [
      '1/5 9.0 Membership habis 3 hari lagi',
      '1/7 9.0 Membership habis 1 hari lagi',
      '1/7 9.0 Tagihan jatuh tempo hari ini',
      '1/8 9.0 Membership habis hari ini',
    ]);
    // Tagihan yang lewat jatuh tempo tidak menghentikan pengingat masa aktif.
    expect(
      plan(
        until: '2027-01-08',
        invoices: [
          {...i, 'due_on': '2027-01-03'},
        ],
      ).length,
      3,
    );
    expect(
      plan(
        invoices: [
          {...i, 'kind': 'pt'},
        ],
      ).length,
      5,
    );
    expect(
      plan(
        invoices: [
          {...i, 'status': 'paid'},
        ],
      ).length,
      4,
    );
  });
  test('salinan sementara pemilih foto dihapus, file lain tidak', () async {
    final d = await Directory.systemTemp.createTemp('cache'), u = '0f8fad5b-d9cb-469f-a165-70867728950e';
    addTearDown(() => d.delete(recursive: true));
    for (final f in [
      '$u/IMG_1.jpg',
      'scaled_IMG_1.jpg',
      '${u}8123456789012345678.jpg',
      'lain/IMG_2.jpg',
      'catatan.json',
    ]) {
      await (await File('${d.path}/$f').create(recursive: true)).writeAsString('x');
    }
    await clearPicked(d);
    final left = [for (final f in d.listSync(recursive: true).whereType<File>()) f.path.substring(d.path.length + 1)];
    expect(left..sort(), ['catatan.json', 'lain/IMG_2.jpg']);
  });
  test('foto disimpan per member dan urut tanggal', () async {
    final dir = await Directory.systemTemp.createTemp('foto');
    addTearDown(() => dir.delete(recursive: true));
    final box = FilePhotoBox(dir.path), b = Uint8List.fromList([1, 2, 3]);
    expect(await box.list('a'), isEmpty);
    await box.add(Shot('a', uuid(), DateTime(2027, 1, 4), 'depan'), b);
    await box.add(Shot('a', uuid(), DateTime(2026, 11, 2), 'samping'), b);
    await File('${dir.path}/foto/a/2027-01-05_depan_x.jpg.tmp').writeAsBytes(b); // sisa penulisan yang terputus
    final l = await box.list('a');
    expect([for (final s in l) s.pose], ['samping', 'depan']);
    expect(await box.list('b'), isEmpty);
    expect(await box.read(l.first), b);
    await box.remove(l.first);
    expect((await box.list('a')).single.on, DateTime(2027, 1, 4));
    expect(await box.read(l.first), isNull);
  });
}
