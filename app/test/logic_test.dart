import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/screens/training.dart' show codeFromQr;
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/store.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/screens/progress.dart' show workoutsCsv;
import 'package:gym_app/training/logic.dart';
import 'package:gym_app/training/models.dart';

final lib = Library.parse(File('assets/gerakan.json').readAsStringSync());
final t0 = DateTime(2027, 1, 4, 18);

Workout w(int daysAgo, String ex, List<(double, int)> sets, {bool light = false, int? rir, String unit = 'repetisi'}) {
  final d = DateTime(t0.year, t0.month, t0.day - daysAgo, 10);
  return Workout(
    id: uuid(),
    name: 'Uji',
    start: d,
    end: d.add(const Duration(hours: 1)),
    light: light,
    items: [
      WorkItem(
        exercise: ex,
        unit: unit,
        sets: [for (final (k, r) in sets) SetRow(kg: k, reps: r, rir: rir, done: true)],
      ),
    ],
  );
}

Coach coach(
  List<Workout> l, {
  Map<String, dynamic> prefs = const {'goal': 'otot', 'level': 3},
  Set<String> off = const {},
}) => Coach(exercises: lib.exercises, workouts: l, prefs: Prefs(prefs), unavailable: off);

class FakeApi extends Api {
  Future<dynamic> Function(Map body)? onSync;
  final sent = <Map>[];
  @override
  Future<dynamic> call(String method, String path, [Object? body]) {
    final b = jsonDecode(jsonEncode(body)) as Map;
    sent.add(b);
    return onSync!(b);
  }
}

void main() {
  test('kode rutinitas dari QR', () {
    expect(codeFromQr('RUTINITAS:BAGAS23456'), 'BAGAS23456');
    expect(codeFromQr(' rutinitas:bagas-23456 '), 'BAGAS23456');
    expect(codeFromQr('BAGAS23456'), 'BAGAS23456');
    for (final x in ['gym.1.abc', 'RUTINITAS:BAGAS2345', 'RUTINITAS:BAGAS23451', 'https://contoh.id']) {
      expect(codeFromQr(x), isNull, reason: x);
    }
  });

  setUp(() => now = () => t0);

  test('setiap gerakan punya cara dan peraga', () {
    for (final e in lib.exercises.where((e) => !e.cardio)) {
      expect(lib.howTo[e.pattern], isNotNull, reason: e.name);
      expect(lib.poses[e.pattern]!.length, 2, reason: e.name);
      expect(muscles, contains(e.muscle));
      expect(muscles, containsAll(e.helpers));
    }
  });

  group('saran beban', () {
    test('naik bila semua set mencapai target', () {
      final s = coach([
        w(2, 'Bench press', [(40, 10), (40, 10), (40, 11)]),
      ]).suggest('Bench press')!;
      expect((s.kg, s.reps), (42.5, 10));
    });
    test('tetap bila kurang sedikit, turun bila meleset lebih dari 3', () {
      expect(
        coach([
          w(2, 'Bench press', [(40, 10), (40, 8)]),
        ]).suggest('Bench press')!.kg,
        40,
      );
      expect(
        coach([
          w(2, 'Bench press', [(40, 10), (40, 8)]),
        ]).suggest('Bench press')!.reps,
        9,
      );
      expect(
        coach([
          w(2, 'Bench press', [(40, 7)]),
        ]).suggest('Bench press')!.kg,
        40,
      );
      expect(
        coach([
          w(2, 'Bench press', [(40, 6)]),
        ]).suggest('Bench press')!.kg,
        37.5,
      );
    });
    test('tidak naik bila set terakhir sudah habis tenaga', () {
      expect(
        coach([
          w(2, 'Bench press', [(40, 10)], rir: 0),
        ]).suggest('Bench press')!.kg,
        40,
      );
    });
    test('latihan ringan tidak menurunkan saran', () {
      final c = coach([
        w(1, 'Bench press', [(32.5, 10)], light: true),
        w(4, 'Bench press', [(40, 10)]),
      ]);
      expect(c.suggest('Bench press')!.kg, 42.5);
    });
    test('set ringan setelah set berat tidak dianggap gagal', () {
      expect(
        coach([
          w(2, 'Bench press', [(40, 10), (30, 5)]),
        ]).suggest('Bench press')!.kg,
        42.5,
      );
    });
    test('beban tidak turun sampai nol atau naik saat harus turun', () {
      expect(
        coach([
          w(2, 'Dumbbell curl', [(1, 2)]),
        ]).suggest('Dumbbell curl')!.kg,
        1,
      );
      expect(
        coach([
          w(2, 'Hip thrust', [(3, 2)]),
        ]).suggest('Hip thrust')!.kg,
        3,
      );
    });
    test('durasi dan gerakan tanpa beban', () {
      expect(
        coach([
          w(2, 'Plank', [(0, 40), (0, 35)], unit: 'detik'),
        ]).suggest('Plank')!.reps,
        40,
      );
      expect(
        coach([
          w(2, 'Push up', [(0, 15)]),
        ]).suggest('Push up')!.reps,
        16,
      );
      expect(coach([]).suggest('Bench press')!.kg, 25);
    });
  });

  test('bandingkan dua latihan: urutan, gerakan yang sama, dan set terbaik', () {
    final a = w(9, 'Leg press', [(60, 10), (70, 8), (70, 6)]), b = w(2, 'Leg press', [(70, 10), (75, 6)]);
    b.items.addAll([
      WorkItem(
        exercise: 'Leg press',
        sets: [
          SetRow(kg: 75, reps: 8, done: true),
          SetRow(type: 'P', kg: 100, reps: 1),
        ],
      ),
      WorkItem(exercise: 'Plank', unit: 'detik', sets: [SetRow(reps: 45)]),
    ]);
    a.items.add(WorkItem(exercise: 'Calf raise', sets: [SetRow(kg: 20, reps: 12)]));
    final d = WorkoutDiff(b, a);
    expect([d.old.id, d.neu.id], [a.id, b.id], reason: 'yang lebih dulu selalu latihan lama');
    final x = d.same.single;
    expect([x.old.length, x.neu.length], [3, 3], reason: 'dua baris digabung, pemanasan tidak dihitung');
    expect([x.oldBest!.kg, x.oldBest!.reps, x.newBest!.kg, x.newBest!.reps], [70, 8, 75, 8]);
    expect([x.kgChange, x.repsChange], [5, 0]);
    expect(
      [d.onlyOld, d.onlyNew],
      [
        ['Calf raise'],
        ['Plank'],
      ],
    );
    final c = w(5, 'Leg press', [(65, 10)])..name = 'Lain';
    expect(WorkoutDiff.previous([b, c, a], b)!.id, a.id, reason: 'nama yang sama didahulukan');
    expect(WorkoutDiff.previous([b, c], b)!.id, c.id);
    expect(WorkoutDiff.previous([b, c, a], a), isNull);
  });

  test('perkiraan 1RM dan rekor', () {
    expect(oneRm(100, 1), 100);
    expect(oneRm(100, 10), closeTo(133.3, .1));
    expect(oneRm(100, 13), 0);
    final old = w(5, 'Bench press', [(40, 10)]), now_ = w(0, 'Bench press', [(42.5, 8)]);
    expect(coach([old, now_]).newRecords(now_).single.text, 'Beban terberat 42,5 kg');
    expect(coach([now_]).newRecords(now_), isEmpty);
    expect(coach([old, now_]).newRecords(old), isEmpty);
  });

  test('pemulihan turun setelah latihan dan penuh lagi setelah 4 hari', () {
    final c = coach([w(0, 'Bench press', List.filled(5, (40, 8)))]).recovery();
    expect(c['Dada'], lessThan(50));
    expect(c['Trisep'], greaterThan(c['Dada']!));
    expect(c['Betis'], 100);
    expect(coach([w(5, 'Bench press', List.filled(5, (40, 8)))]).recovery()['Dada'], 100);
  });

  group('menyusun latihan', () {
    test('melewati cedera, alat yang tidak ada, yang disembunyikan, dan level di atas member', () {
      final c = coach(
        [],
        prefs: {
          'level': 1,
          'injury': ['lutut'],
          'hidden': ['Chest press'],
        },
        off: {'Lat pulldown'},
      );
      for (final f in focuses.keys) {
        for (var v = 0; v < 4; v++) {
          for (final x in c.compose(focus: f, minutes: 75, variant: v)) {
            final e = c.find(x.exercise)!;
            expect(['squat', 'lunge', 'legpress'], isNot(contains(e.pattern)));
            expect(e.equipment, isNot('Lat pulldown'));
            expect(e.name, isNot('Chest press'));
            expect(e.level, 1);
          }
        }
      }
    });
    test('rencana punya gerakan di setiap hari dan tidak ada yang kembar', () {
      for (final days in [2, 3, 4, 5]) {
        final l = coach([]).composePlan(days: days, minutes: 60, priority: 'Glute');
        expect(l.length, days);
        for (final r in l) {
          expect(r.items.length, greaterThanOrEqualTo(3));
          expect(r.items.map((x) => x.exercise).toSet().length, r.items.length);
        }
      }
    });
    test('minggu rencana berjalan, minggu terakhir ringan', () {
      final p = Plan(start: DateTime(2026, 12, 28), weeks: 4);
      expect(Coach.planWeeks(p).map((x) => x.sets), [3, 3, 4, 2]);
      expect(Coach.currentWeek(p)!.number, 2);
      now = () => DateTime(2027, 1, 20);
      expect(Coach.currentWeek(p)!.light, true);
      now = () => DateTime(2027, 1, 25);
      expect(Coach.currentWeek(p), isNull);
    });
  });

  test('gerakan sendiri yang sudah dihapus tetap dihitung repetisi', () {
    final x = coach([]).item('Gerakan lama', sets: 3, reps: 12);
    expect([x.unit, x.sets.length, x.sets.first.reps], ['repetisi', 3, 12]);
  });

  test('piringan dan pemanasan', () {
    expect(Coach.plates(62.5, 20).side, [20, 1.25]);
    expect(Coach.plates(61, 20).left, 1);
    expect(Coach.warmup(40, 2.5).map((s) => s.kg), [15, 25, 32.5]);
    expect(Coach.warmup(4, 2).map((s) => s.kg), [2]);
  });

  test('angka dan lemak badan', () {
    expect(ang(1234567), '1.234.567');
    expect(ang(62.5, 1), '62,5');
    expect(ang(-.01, 1), '0,0');
    expect(kgText(1.25), '1,25');
    expect(parseNum(' 62,5 '), 62.5);
    expect(bodyFat(sex: 'L', height: 175, m: {'waist': 85, 'neck': 38}), closeTo(17.5, 1.5));
    expect(bodyFat(sex: 'P', height: 165, m: {'waist': 75, 'neck': 32}), isNull);
  });

  test('CSV aman dibuka di Excel', () {
    final x = w(0, '=HYPERLINK("a")', [(7.5, 10)]);
    expect(workoutsCsv([x]).split('\n').last, '2027-01-04;"Uji";"\'=HYPERLINK(""a"")";repetisi;1;N;7,5;10;');
  });

  group('penyimpanan dan sinkronisasi', () {
    late FakeApi api;
    late MemoryDisk disk;
    late Store s;
    const r0 = {'docs': [], 'cursor': 0, 'more': false, 'rejected': []};
    setUp(() {
      api = FakeApi();
      disk = MemoryDisk();
      s = Store(api, disk, 'm1');
    });
    test('catatan offline tetap ada setelah aplikasi dibuka lagi, lalu terkirim sekali', () async {
      api.onSync = (_) async => throw ApiError('offline', 'x');
      await s.put('routine', 'a', {'name': 'A'});
      await expectLater(s.sync(), throwsA(isA<ApiError>()));
      final s2 = Store(api, disk, 'm1');
      await s2.load();
      expect(s2.pending, 1);
      api.onSync = (_) async => r0;
      await s2.sync();
      expect(s2.pending, 0);
      await s2.sync();
      expect(api.sent.last['changes'], isEmpty);
    });
    test('perubahan saat pengiriman berjalan tidak tertimpa', () async {
      api.onSync = (b) async {
        if (api.sent.length == 1) {
          await s.put('routine', 'a', {'name': 'baru'});
        }
        return {
          ...r0,
          'docs': [
            for (final c in b['changes']) {...c, 'deleted': false},
          ],
        };
      };
      await s.put('routine', 'a', {'name': 'lama'});
      await s.sync();
      expect(s.get('routine', 'a')!.data!['name'], 'baru');
      expect(s.pending, 1);
      await s.sync();
      expect(s.pending, 0);
      expect(api.sent.last['changes'][0]['data']['name'], 'baru');
    });
    test('hapus dari server menghapus di ponsel, yang ditolak ditandai dan tidak dikirim terus', () async {
      await s.put('routine', 'a', {'name': 'A'});
      await s.put('exercise', 'b', {'name': 'B'});
      api.onSync = (_) async => {
        ...r0,
        'docs': [
          {'kind': 'routine', 'id': 'a', 'deleted': true, 'data': null, 'updatedAt': '2027-01-04T00:00:00Z'},
        ],
        'rejected': [
          {'kind': 'exercise', 'id': 'b', 'error': 'invalid', 'message': 'Tidak valid'},
        ],
      };
      await s.sync();
      expect(s.of('routine'), isEmpty);
      expect(s.failed.single.error, 'Tidak valid');
      expect(s.pending, 0);
      expect(s.unsaved, 1, reason: 'member harus diperingatkan sebelum keluar');
      final s2 = Store(api, disk, 'm1');
      await s2.load();
      s2.retryFailed();
      api.onSync = (_) async => r0;
      await s2.sync();
      expect(api.sent.last['changes'].single['id'], 'b');
      expect(s2.unsaved, 0);
    });
    test('izin dicabut di ponsel lain menghapus ukuran yang belum terkirim', () async {
      await s.put('measure', 'b', {'on': '2027-01-04', 'weight': 68});
      api.onSync = (_) async => {
        ...r0,
        'rejected': [
          {'kind': 'measure', 'id': 'b', 'error': 'no_consent', 'message': 'x'},
        ],
      };
      await s.sync();
      expect(s.of('measure'), isEmpty);
      expect(s.consentLost, true);
      expect(disk.files['latihan-m1.json'], isNot(contains('68')));
    });
    test('pengaturan dikirim per field, termasuk yang dihapus', () async {
      api.onSync = (_) async => r0;
      await s.patch('prefs', 'p', {'goal': 'otot', 'heightCm': 165});
      await s.sync();
      await s.patch('prefs', 'p', {'rir': true});
      await s.patch('prefs', 'p', {'goal': null});
      await s.sync();
      expect(api.sent.last['changes'].single['data'], {'rir': true, 'goal': null});
      expect(s.get('prefs', 'p')!.data, {'heightCm': 165, 'rir': true});
      await s.patch('prefs', 'p', {
        'injury': ['lutut'],
        'level': 2,
      });
      await s.dropHealth();
      await s.sync();
      expect(api.sent.last['changes'].single['data'], {'level': 2});
      expect(s.get('prefs', 'p')!.data, {'rir': true, 'level': 2});
    });
    test('lebih dari 50 catatan dikirim bertahap', () async {
      for (var i = 0; i < 120; i++) {
        await s.put('routine', 'r$i', {'name': '$i'});
      }
      api.onSync = (_) async => r0;
      await s.sync();
      expect(api.sent.map((b) => (b['changes'] as List).length), [50, 50, 20]);
    });
    test('file rusak tidak membuat aplikasi macet', () async {
      disk.files['latihan-m1.json'] = '{rusak';
      await s.load();
      expect(s.pending, 0);
      expect(disk.files['rusak-latihan-m1.json'], '{rusak');
    });
  });
}
