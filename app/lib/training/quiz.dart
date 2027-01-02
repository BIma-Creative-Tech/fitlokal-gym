import 'dart:math';

import '../nutrition/logic.dart';
import 'logic.dart';
import 'models.dart';

/// Jawaban pertanyaan awal. Ukuran badan dan cedera hanya terisi bila member mengizinkan data kondisi badan.
class QuizAnswers {
  String goal = 'sehat', experience = 'baru', obstacle = 'bingung', cardio = 'sedikit', time = 'bebas';
  String? priority, sex;
  int days = 3, minutes = 60;
  int? age;
  double? kg, cm, targetKg;
  Set<String> injury = {};

  /// Tujuan yang dipakai rumus latihan dan makan. Yang baru pulih memakai tujuan kebugaran umum.
  String get trainGoal => goal == 'pulih' ? 'sehat' : goal;
  int get level => experience == 'rutin' && goal != 'pulih' ? 2 : 1;

  /// Jenis program yang cocok, dari yang paling sesuai.
  List<String> get programs => switch (goal) {
    'kurus' => ['kurus'],
    'sehat' => experience == 'baru' ? ['pemula', 'sehat'] : ['sehat', 'pemula'],
    'pulih' => ['pemula', 'sehat'],
    _ => experience == 'baru' ? ['pemula', goal] : [goal],
  };
  Map<String, dynamic>? programIn(List<dynamic> packages) {
    for (final g in programs) {
      final l = packages.where((p) => p['kind'] == 'program' && p['goal'] == g).toList()
        ..sort((a, b) => (a['price'] as num).compareTo(b['price']));
      if (l.isNotEmpty) return l.first;
    }
    return null;
  }

  bool get hasBody => kg != null && cm != null && age != null && sex != null;
  ({Target target, bool noDeficit, double deficit})? get target =>
      hasBody ? calcTarget(sex: sex!, age: age!, kg: kg!, cm: cm!, goal: trainGoal, days: days) : null;

  /// Perkiraan minggu sampai berat target, dengan patokan 7.700 kkal per kg. Null bila pengurangan kalorinya terlalu kecil untuk diperkirakan.
  int? get weeks => goal != 'kurus' || targetKg == null || !hasBody || targetKg! >= kg! || target!.deficit < 150
      ? null
      : ((kg! - targetKg!) * 7700 / (target!.deficit * 7)).ceil();

  List<Routine> plan(Coach c) {
    final e = cardio == 'tidak' ? null : c.exercises.where((e) => e.cardio && c.available(e)).firstOrNull;
    final extra = e == null
        ? 0
        : cardio == 'ya'
        ? (minutes > 30 ? 15 : 10)
        : 5;
    final l = c.composePlan(days: days, minutes: minutes - extra, priority: priority);
    if (e == null) return l;
    // Pemanasan ditaruh di awal, kardio setelah latihan beban.
    for (final r in l.where((r) => r.items.isNotEmpty)) {
      cardio == 'ya' ? r.items.add(RoutineItem(e.name, 1, extra)) : r.items.insert(0, RoutineItem(e.name, 1, extra));
    }
    return l;
  }
}

/// Berat paling rendah yang masih normal untuk tinggi ini, dibulatkan ke atas.
double lowestHealthy(double cm) => (18.5 * pow(cm / 100, 2) * 2).ceil() / 2;
