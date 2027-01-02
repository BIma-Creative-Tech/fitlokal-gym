import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/training/logic.dart';
import 'package:gym_app/training/models.dart';
import 'package:gym_app/training/quiz.dart';

void main() {
  const packages = [
    {'kind': 'program', 'goal': 'kurus', 'price': 2, 'name': 'Turun mahal'},
    {'kind': 'program', 'goal': 'kurus', 'price': 1, 'name': 'Turun'},
    {'kind': 'program', 'goal': 'pemula', 'price': 1, 'name': 'Pemula'},
    {'kind': 'program', 'goal': 'otot', 'price': 1, 'name': 'Otot'},
    {'kind': 'program', 'goal': null, 'price': 1, 'name': 'Tanpa tujuan'},
  ];
  test('program yang disarankan mengikuti tujuan dan pengalaman', () {
    String? pick(String goal, String experience) =>
        (QuizAnswers()
              ..goal = goal
              ..experience = experience)
            .programIn(packages)?['name'];
    expect(pick('kurus', 'baru'), 'Turun');
    expect(pick('otot', 'baru'), 'Pemula');
    expect(pick('otot', 'rutin'), 'Otot');
    expect(pick('sehat', 'rutin'), 'Pemula', reason: 'tidak ada program lebih bugar, pakai yang terdekat');
    expect(pick('pulih', 'rutin'), 'Pemula');
    expect((QuizAnswers()..goal = 'otot').programIn(const []), isNull);
  });
  test('lama menuju target hanya dihitung bila kalorinya memang dikurangi', () {
    QuizAnswers of(double kg, double target, {int age = 28, String goal = 'kurus'}) => QuizAnswers()
      ..goal = goal
      ..sex = 'P'
      ..age = age
      ..cm = 162
      ..kg = kg
      ..targetKg = target;
    expect(of(68, 62).weeks, inInclusiveRange(15, 18));
    expect(of(50, 49, age: 95).weeks, isNull, reason: 'kalori sudah di batas terendah');
    expect(of(68, 62, age: 16).weeks, isNull);
    expect(of(68, 62, goal: 'otot').weeks, isNull);
    expect(of(60, 62).weeks, isNull);
    expect(QuizAnswers().target, isNull);
    expect(lowestHealthy(162), 49);
    expect(lowestHealthy(162) / (1.62 * 1.62), greaterThanOrEqualTo(18.5));
  });
  test('rencana mengikuti jumlah hari, kardio, prioritas, cedera, dan alat yang ada', () {
    final lib = Library.parse(File('assets/gerakan.json').readAsStringSync());
    Coach coach([Map<String, dynamic> p = const {}, Set<String> none = const {}]) =>
        Coach(exercises: lib.exercises, workouts: const [], prefs: Prefs(p), unavailable: none);
    final a = QuizAnswers()
      ..days = 4
      ..minutes = 45
      ..cardio = 'ya';
    final l = a.plan(coach());
    expect(l.length, 4);
    expect(l.every((r) => r.items.last.exercise == 'Treadmill' && r.items.last.reps == 15), isTrue);
    // Total dengan kardio tetap mendekati waktu yang dipilih, termasuk pilihan paling pendek.
    for (final m in [30, 45, 60, 75]) {
      final c = coach();
      for (final r in (a..minutes = m).plan(c)) {
        expect(r.items.length, greaterThan(1));
        expect(c.minutesOf(r), inInclusiveRange(m - 15, m + 6), reason: '$m menit, ${r.name}');
      }
    }
    a.cardio = 'sedikit';
    expect(a.plan(coach(const {}, {'Treadmill'})).first.items.first.exercise, 'Sepeda statis');
    a
      ..cardio = 'tidak'
      ..priority = 'Glute';
    final c = coach({
      'injury': ['lutut'],
    });
    final items = a.plan(c).expand((r) => r.items).map((x) => c.find(x.exercise)!).toList();
    expect(items.any((e) => e.cardio), isFalse);
    expect(items.any((e) => ['squat', 'lunge', 'legpress'].contains(e.pattern)), isFalse);
    expect(items.any((e) => e.muscle == 'Glute'), isTrue);
  });
}
