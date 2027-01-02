import '../nutrition/logic.dart';

import 'dart:convert';

import '../core/alerts.dart';
import '../core/util.dart';

const muscles = [
  'Dada',
  'Bahu',
  'Bisep',
  'Trisep',
  'Perut',
  'Punggung',
  'Punggung bawah',
  'Glute',
  'Paha depan',
  'Paha belakang',
  'Betis',
];
double _d(dynamic x) => (x as num?)?.toDouble() ?? 0;

class Exercise {
  Exercise({
    required this.name,
    required this.equipment,
    required this.muscle,
    this.helpers = const [],
    required this.pattern,
    this.compound = true,
    this.level = 1,
    this.startKg = 0,
    this.stepKg = 2.5,
    this.range = 3,
    this.stability = 3,
    this.unit = 'repetisi',
    this.customId,
  });
  final String name, equipment, muscle, pattern, unit;
  final List<String> helpers;
  final bool compound;
  final int level, range, stability;
  final double startKg, stepKg;
  final String? customId;
  bool get cardio => unit == 'menit';

  /// Gerakan tanpa alat dihitung repetisi atau detiknya saja.
  bool get weighted => unit == 'repetisi' && equipment != 'Tanpa alat';

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
    name: j['name'],
    equipment: j['equipment'],
    muscle: j['muscle'],
    helpers: [...j['helpers']],
    pattern: j['pattern'],
    compound: j['compound'],
    level: j['level'],
    startKg: _d(j['startKg']),
    stepKg: _d(j['stepKg']),
    range: j['range'],
    stability: j['stability'],
    unit: j['unit'],
  );
  factory Exercise.custom(String id, Map<String, dynamic> j) => Exercise(
    customId: id,
    name: j['name'],
    equipment: j['equipment'],
    muscle: j['muscle'],
    pattern: j['pattern'],
    startKg: _d(j['startKg']),
    stepKg: j['equipment'] == 'Dumbbell' ? 2 : 2.5,
  );
  factory Exercise.cardio(String name) =>
      Exercise(name: name, equipment: name, muscle: 'Kardio', pattern: '', unit: 'menit');
}

class HowTo {
  HowTo(this.steps, this.mistake);
  final List<String> steps;
  final String mistake;
}

class Library {
  Library(this.exercises, this.howTo, this.poses);
  final List<Exercise> exercises;
  final Map<String, HowTo> howTo;
  final Map<String, List<List<List<double>>>> poses;
  factory Library.parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    return Library(
      [for (final x in j['exercises']) Exercise.fromJson(x), for (final x in j['cardio']) Exercise.cardio(x)],
      {
        for (final e in (j['howTo'] as Map).entries) e.key: HowTo([...e.value['steps']], e.value['mistake']),
      },
      {
        for (final e in (j['poses'] as Map).entries)
          e.key: [
            for (final p in e.value)
              [
                for (final t in p) [for (final v in t) _d(v)],
              ],
          ],
      },
    );
  }
}

/// Jenis set: N kerja, P pemanasan, D drop set, G sampai gagal.
class SetRow {
  SetRow({this.type = 'N', this.kg = 0, this.reps = 0, this.rir, this.done = false});
  String type;
  double kg;
  int reps;
  int? rir;
  bool done;
  bool get work => type != 'P';
  Map<String, dynamic> toJson({bool active = false}) => {
    'type': type,
    'kg': kg,
    'reps': reps,
    'rir': ?rir,
    if (active) 'done': done,
  };
  factory SetRow.fromJson(Map<String, dynamic> j) =>
      SetRow(type: j['type'] ?? 'N', kg: _d(j['kg']), reps: j['reps'], rir: j['rir'], done: j['done'] ?? true);
}

class WorkItem {
  WorkItem({
    required this.exercise,
    this.unit = 'repetisi',
    this.note,
    this.superset = false,
    required this.sets,
    this.rest = 90,
    this.why,
  });
  String exercise, unit;
  String? note, why;
  bool superset;
  int rest;
  List<SetRow> sets;
  Iterable<SetRow> get work => sets.where((s) => s.work);
  double get volume => unit == 'repetisi' ? work.fold(0, (a, s) => a + s.kg * s.reps) : 0;
  Map<String, dynamic> toJson({bool active = false}) => {
    'exercise': exercise,
    'unit': unit,
    'note': ?note,
    'superset': superset,
    'sets': [for (final s in sets) s.toJson(active: active)],
    if (active) 'rest': rest,
    if (active) 'why': ?why,
  };
  factory WorkItem.fromJson(Map<String, dynamic> j) => WorkItem(
    exercise: j['exercise'],
    unit: j['unit'],
    note: j['note'],
    superset: j['superset'] ?? false,
    rest: j['rest'] ?? 90,
    why: j['why'],
    sets: [for (final s in j['sets']) SetRow.fromJson(s)],
  );
}

class Workout {
  Workout({
    required this.id,
    required this.name,
    required this.start,
    DateTime? end,
    this.outside = false,
    this.light = false,
    this.coach,
    required this.items,
  }) : end = end ?? start;
  final String id;
  String name;
  final DateTime start;
  DateTime end;
  bool outside, light;

  /// Diisi server bila latihan dicatat coach.
  final String? coach;
  List<WorkItem> items;
  int get minutes => (end.difference(start).inSeconds / 60).round();
  double get volume => items.fold(0, (a, x) => a + x.volume);
  int get setCount => items.where((x) => x.unit != 'menit').fold(0, (a, x) => a + x.work.length);
  Map<String, dynamic> toJson({bool active = false}) => {
    if (active) 'id': id,
    'name': name,
    'startedAt': start.toUtc().toIso8601String(),
    'endedAt': end.toUtc().toIso8601String(),
    'outside': outside,
    'light': light,
    'items': [for (final x in items) x.toJson(active: active)],
  };
  factory Workout.fromJson(String id, Map<String, dynamic> j) => Workout(
    id: id,
    name: j['name'],
    start: DateTime.parse(j['startedAt']).toLocal(),
    end: DateTime.parse(j['endedAt']).toLocal(),
    outside: j['outside'] ?? false,
    light: j['light'] ?? false,
    coach: j['coach'],
    items: [for (final x in j['items']) WorkItem.fromJson(x)],
  );
}

class RoutineItem {
  RoutineItem(this.exercise, this.sets, this.reps, [this.rest]);
  final String exercise;
  int sets, reps;
  int? rest;
  Map<String, dynamic> toJson() => {'exercise': exercise, 'sets': sets, 'reps': reps, 'rest': ?rest};
}

class Routine {
  Routine({required this.id, required this.name, this.folder = 'Mandiri', List<int>? days, required this.items})
    : days = days ?? [];
  final String id;
  String name, folder;
  List<int> days;
  List<RoutineItem> items;
  int get totalSets => items.fold(0, (a, x) => a + x.sets);
  Map<String, dynamic> toJson() => {'name': name, 'folder': folder, 'days': days, 'items': items};
  factory Routine.fromJson(String id, Map<String, dynamic> j) => Routine(
    id: id,
    name: j['name'],
    folder: j['folder'],
    days: [...j['days']],
    items: [for (final x in j['items']) RoutineItem(x['exercise'], x['sets'], x['reps'], x['rest'])],
  );
}

class Measure {
  Measure(this.id, this.on, this.values);
  static const fields = {
    'weight': 'Berat',
    'waist': 'Pinggang',
    'hip': 'Pinggul',
    'chest': 'Dada',
    'arm': 'Lengan',
    'thigh': 'Paha',
    'neck': 'Leher',
  };
  final String id;
  final DateTime on;
  final Map<String, double> values;
  Map<String, dynamic> toJson() => {'on': isoDay(on), ...values};
  factory Measure.fromJson(String id, Map<String, dynamic> j) => Measure(id, DateTime.parse(j['on']), {
    for (final k in fields.keys)
      if (j[k] != null) k: _d(j[k]),
  });
}

class Plan {
  Plan({required this.start, required this.weeks, this.progressive = true, this.deload = true});
  final DateTime start;
  final int weeks;
  final bool progressive, deload;
  Map<String, dynamic> toJson() => {
    'startedOn': isoDay(start),
    'weeks': weeks,
    'progressive': progressive,
    'deload': deload,
  };
}

class Prefs {
  Prefs(this.j);
  static const id = '00000000-0000-4000-8000-000000000000';
  final Map<String, dynamic> j;
  String get goal => j['goal'] ?? 'sehat';
  int get level => j['level'] ?? 1;
  RemindPrefs get remind => RemindPrefs((j['remind'] as Map?)?.cast());
  bool get welcomed => j['welcomed'] == true;
  String? get quizOn => j['quiz']?['on'];
  double? get targetKg => (j['targetKg'] as num?)?.toDouble();
  double? get heightCm => (j['heightCm'] as num?)?.toDouble();
  List<String> get injury => [...?j['injury']];
  bool get rir => j['rir'] ?? false;
  bool get autoRest => j['autoRest'] ?? true;
  int get restCompound => j['restCompound'] ?? 120;
  int get restIsolation => j['restIsolation'] ?? 60;
  List<String> get favorites => [...?j['favorites']];
  List<String> get hidden => [...?j['hidden']];
  int get targetReps => switch (goal) {
    'kuat' => 6,
    'otot' => 10,
    _ => 12,
  };
  Target? get target => j['nutrition'] == null ? null : Target.fromJson(j['nutrition']);
  Plan? get plan {
    final p = j['plan'];
    return p == null
        ? null
        : Plan(
            start: DateTime.parse(p['startedOn']),
            weeks: p['weeks'],
            progressive: p['progressive'],
            deload: p['deload'],
          );
  }
}
