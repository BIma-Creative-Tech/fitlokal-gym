import 'dart:math';

import '../core/util.dart';
import 'models.dart';

/// Perkiraan beban maksimal satu repetisi (rumus Brzycki). Di atas 12 repetisi hasilnya tidak bisa dipercaya.
double oneRm(double kg, int reps) => kg > 0 && reps > 0 && reps <= 12 ? kg * 36 / (37 - reps) : 0;
double bestRm(WorkItem x) => x.unit != 'repetisi' ? 0 : x.work.fold(0, (a, s) => max(a, oneRm(s.kg, s.reps)));

class Suggestion {
  Suggestion(this.kg, this.reps, this.why);
  final double kg;
  final int reps;
  final String why;
}

class Record {
  Record(this.kg, this.rm, this.volume, this.reps);
  final double kg, rm, volume;
  final int reps;
}

class Pr {
  Pr(this.exercise, this.text);
  final String exercise, text;
}

class PlanWeek {
  PlanWeek(this.number, this.sets, this.rir, this.light);
  final int number, sets, rir;
  final bool light;
}

class Plates {
  Plates(this.side, this.left);
  final List<double> side;

  /// Beban yang tidak bisa dipasang dengan piringan yang ada.
  final double left;
}

const focuses = {
  'Seluruh badan': ['Paha depan', 'Dada', 'Punggung', 'Paha belakang', 'Bahu', 'Perut', 'Glute', 'Bisep'],
  'Badan atas': ['Dada', 'Punggung', 'Bahu', 'Bisep', 'Trisep', 'Punggung', 'Dada'],
  'Badan bawah': ['Paha depan', 'Paha belakang', 'Glute', 'Betis', 'Paha depan', 'Perut'],
  'Dorong': ['Dada', 'Bahu', 'Trisep', 'Dada', 'Bahu', 'Trisep'],
  'Tarik': ['Punggung', 'Bisep', 'Punggung', 'Punggung bawah', 'Bahu', 'Bisep'],
};
const splits = {
  'Seluruh badan': ['Seluruh badan'],
  'Atas dan bawah': ['Badan atas', 'Badan bawah'],
  'Dorong, tarik, kaki': ['Dorong', 'Tarik', 'Badan bawah'],
};
const _dayPattern = {
  2: [0, 3],
  3: [0, 2, 4],
  4: [0, 1, 3, 4],
  5: [0, 1, 2, 4, 5],
};
const _injuryPatterns = {
  'lutut': ['squat', 'lunge', 'legpress'],
  'punggung': ['hinge', 'row', 'squat'],
  'bahu': ['press', 'raise', 'bench', 'pushup'],
};

/// Semua hitungan latihan. Tidak menyimpan apa pun, jadi mudah diuji.
class Coach {
  Coach({required this.exercises, required List<Workout> workouts, required this.prefs, this.unavailable = const {}})
    : workouts = [...workouts]..sort((a, b) => b.start.compareTo(a.start)),
      _byName = {for (final x in exercises) x.name: x};
  final List<Exercise> exercises;

  /// Terbaru lebih dulu.
  final List<Workout> workouts;
  final Prefs prefs;

  /// Alat yang rusak atau tidak ada di cabang member.
  final Set<String> unavailable;
  final Map<String, Exercise> _byName;
  Exercise? find(String name) => _byName[name];

  /// Semua catatan satu gerakan, terbaru lebih dulu.
  List<(Workout, WorkItem)> history(String name) => [
    for (final w in workouts)
      for (final x in w.items)
        if (x.exercise == name && x.work.isNotEmpty) (w, x),
  ];

  String? risk(Exercise e) {
    for (final i in prefs.injury) {
      if (_injuryPatterns[i]?.contains(e.pattern) ?? false) return i;
    }
    return null;
  }

  bool available(Exercise e) => e.equipment == 'Tanpa alat' || !unavailable.contains(e.equipment);

  /// Naik bila semua set mencapai target, turun bila meleset lebih dari 3 repetisi, selain itu tetap.
  /// Latihan ringan tidak dihitung, karena bebannya sengaja diturunkan.
  Suggestion? suggest(String name, [int? target]) {
    final e = find(name), t = target ?? prefs.targetReps;
    if (e == null || e.cardio) return null;
    final h = history(name).where((x) => !x.$1.light).firstOrNull?.$2;
    if (e.unit == 'detik') {
      final r = h?.work.map((s) => s.reps).reduce(min);
      return r == null
          ? Suggestion(0, t, 'Mulai dari durasi yang nyaman')
          : Suggestion(0, r + 5, 'Terakhir $r detik, tambah 5 detik');
    }
    if (h == null) {
      return Suggestion(
        e.startKg,
        t,
        e.weighted ? 'Beban awal. Turunkan bila gerakannya belum rapi' : 'Mulai perlahan',
      );
    }
    final kg = h.work.map((s) => s.kg).reduce(max);
    // Repetisi dilihat dari set dengan beban tertinggi, supaya drop set tidak dianggap gagal.
    final top = h.work.where((s) => s.kg == kg && s.type != 'D'), use = top.isEmpty ? h.work : top;
    final reps = use.map((s) => s.reps).reduce(min), rirs = [for (final s in use) ?s.rir];
    final rir = rirs.isEmpty ? 2 : rirs.reduce((a, b) => a + b) / rirs.length;
    if (!e.weighted || kg == 0) return Suggestion(kg, reps + 1, 'Terakhir $reps repetisi, tambah 1');
    if (reps >= t && rir >= 1) {
      return Suggestion(
        kg + e.stepKg,
        t,
        'Terakhir ${use.length} × $reps di ${kgText(kg)} kg tercapai, naik ${kgText(e.stepKg)} kg',
      );
    }
    if (reps < t - 3) {
      final down = max(min(kg, e.stepKg), kg - e.stepKg);
      return Suggestion(
        down,
        t,
        down == kg ? 'Beban tetap ${kgText(kg)} kg' : 'Terakhir hanya $reps repetisi, turun ${kgText(kg - down)} kg',
      );
    }
    final next = min(t, reps + 1);
    return Suggestion(kg, next, 'Beban tetap ${kgText(kg)} kg, kejar $next repetisi');
  }

  /// Persen pulih per otot dari 4 hari terakhir. Otot pembantu dihitung 40%.
  Map<String, int> recovery() {
    final load = <String, double>{}, t = now();
    void add(String m, double x) => load[m] = (load[m] ?? 0) + x;
    for (final w in workouts) {
      final h = t.difference(w.end).inMinutes / 60;
      if (h >= 96) continue;
      final f = 1 - max(0, h) / 96;
      for (final x in w.items) {
        if (x.unit == 'menit') {
          final m = x.work.fold(0, (a, s) => a + s.reps) / 20 * f;
          add('Paha depan', m);
          add('Betis', m);
          continue;
        }
        final e = find(x.exercise);
        if (e == null) continue;
        add(e.muscle, x.work.length * f);
        for (final o in e.helpers) {
          add(o, x.work.length * f * .4);
        }
      }
    }
    return {for (final m in muscles) m: (100 - min(90, (load[m] ?? 0) * 14)).round()};
  }

  /// Set per otot dalam rentang [from, to). Otot pembantu dihitung setengah.
  Map<String, double> setsPerMuscle(DateTime from, DateTime to) {
    final r = {for (final m in muscles) m: 0.0};
    for (final w in workouts.where((w) => !w.start.isBefore(from) && w.start.isBefore(to))) {
      for (final x in w.items) {
        final e = find(x.exercise), n = x.work.length;
        if (e == null || e.cardio) continue;
        r[e.muscle] = (r[e.muscle] ?? 0) + n;
        for (final o in e.helpers) {
          r[o] = (r[o] ?? 0) + n / 2;
        }
      }
    }
    return r;
  }

  Record? record(String name) {
    final h = history(name);
    if (h.isEmpty) return null;
    final s = [for (final x in h) ...x.$2.work];
    return Record(
      s.map((x) => x.kg).reduce(max),
      h.map((x) => bestRm(x.$2)).reduce(max),
      h.map((x) => x.$2.volume).reduce(max),
      s.map((x) => x.reps).reduce(max),
    );
  }

  /// Rekor baru dibanding catatan sebelumnya. Latihan pertama belum dihitung rekor.
  List<Pr> newRecords(Workout w) {
    final past = Coach(
      exercises: exercises,
      workouts: workouts.where((x) => x.id != w.id && x.start.isBefore(w.start)).toList(),
      prefs: prefs,
    );
    final out = <Pr>[];
    for (final name in {for (final x in w.items) x.exercise}) {
      final e = find(name), old = past.record(name);
      final sets = [for (final x in w.items.where((x) => x.exercise == name)) ...x.work];
      if (e == null || e.cardio || old == null || sets.isEmpty) continue;
      final kg = sets.map((s) => s.kg).reduce(max), reps = sets.map((s) => s.reps).reduce(max);
      final rm = sets.map((s) => oneRm(s.kg, s.reps)).reduce(max);
      if (e.weighted) {
        if (kg > old.kg) {
          out.add(Pr(name, 'Beban terberat ${kgText(kg)} kg'));
        } else if (old.rm > 0 && rm > old.rm + .05) {
          out.add(Pr(name, 'Perkiraan 1RM ${ang(rm, 1)} kg'));
        }
      } else if (reps > old.reps) {
        out.add(Pr(name, '$reps ${e.unit}'));
      }
    }
    return out;
  }

  /// Menyusun gerakan dari fokus, durasi, dan alat. Gerakan yang membebani cedera atau disembunyikan dilewati.
  List<RoutineItem> compose({
    required String focus,
    required int minutes,
    String equipment = 'Semua',
    int? level,
    int variant = 0,
    String? priority,
  }) {
    final lv = level ?? prefs.level, rec = recovery(), fav = prefs.favorites, hid = prefs.hidden;
    final ok = exercises.where(
      (e) =>
          !e.cardio &&
          available(e) &&
          e.level <= lv &&
          risk(e) == null &&
          !hid.contains(e.name) &&
          (equipment == 'Semua' || e.equipment == 'Tanpa alat' || e.equipment == equipment),
    );
    final base = focuses[focus] ?? ([...muscles]..sort((a, b) => rec[b]!.compareTo(rec[a]!)));
    final order = priority != null && base.contains(priority) ? [priority, ...base] : base;
    final n = (minutes / 9).round().clamp(3, 8), out = <Exercise>[];
    int score(Exercise e) => (fav.contains(e.name) ? 100 : 0) + e.range + e.stability;
    for (var i = 0; out.length < n && i < order.length * 3; i++) {
      final c = ok.where((e) => e.muscle == order[i % order.length] && !out.contains(e)).toList()
        ..sort((a, b) => score(b) - score(a) != 0 ? score(b) - score(a) : a.name.compareTo(b.name));
      if (c.isNotEmpty) out.add(c[(variant + (i >= order.length ? 1 : 0)) % c.length]);
    }
    return [
      for (final e in [...out.where((e) => e.compound), ...out.where((e) => !e.compound)])
        RoutineItem(e.name, 3, e.unit == 'detik' ? 30 : prefs.targetReps),
    ];
  }

  static String autoSplit(int days) => days <= 3
      ? 'Seluruh badan'
      : days == 4
      ? 'Atas dan bawah'
      : 'Dorong, tarik, kaki';

  List<Routine> composePlan({
    required int days,
    required int minutes,
    String split = 'Otomatis',
    String equipment = 'Semua',
    int? level,
    String? priority,
  }) {
    final s = splits[split == 'Otomatis' ? autoSplit(days) : split]!, d = _dayPattern[days]!;
    return [
      for (var i = 0; i < d.length; i++)
        Routine(
          id: uuid(),
          name: s[i % s.length] + (d.length > s.length ? ' ${'ABCDE'[i ~/ s.length]}' : ''),
          folder: planFolder,
          days: [d[i]],
          items: compose(
            focus: s[i % s.length],
            minutes: minutes,
            equipment: equipment,
            level: level,
            variant: i ~/ s.length,
            priority: priority,
          ).map((x) => find(x.exercise)!.muscle == priority ? RoutineItem(x.exercise, x.sets + 1, x.reps) : x).toList(),
        ),
    ];
  }

  /// Perkiraan lama latihan. Kardio dihitung dari menitnya, latihan beban dari jumlah set dan istirahatnya.
  int minutesOf(Routine r) =>
      r.items.fold(0.0, (a, x) => a + x.sets * (find(x.exercise)?.cardio ?? false ? x.reps : 2.6)).round();

  static const planFolder = 'Rencana';
  static List<PlanWeek> planWeeks(Plan p) => [
    for (var i = 0; i < p.weeks; i++)
      if (p.deload && i == p.weeks - 1)
        PlanWeek(i + 1, 2, 4, true)
      else
        PlanWeek(i + 1, p.progressive && i >= p.weeks / 2 ? 4 : 3, p.progressive ? max(1, 3 - i) : 2, false),
  ];

  /// Minggu berjalan. Null bila rencana belum mulai atau sudah selesai.
  static PlanWeek? currentWeek(Plan p) {
    final i = daysBetween(p.start, now()) ~/ 7, w = planWeeks(p);
    return daysBetween(p.start, now()) < 0 || i >= w.length ? null : w[i];
  }

  /// Menyiapkan latihan dari rutinitas, lengkap dengan saran beban dan penyesuaian minggu rencana.
  Workout start(String name, List<RoutineItem> items, {PlanWeek? week, bool outside = false}) => Workout(
    id: uuid(),
    name: name,
    start: now(),
    outside: outside,
    light: week?.light ?? false,
    items: [
      for (final x in items)
        item(
          x.exercise,
          sets: week == null
              ? x.sets
              : week.light
              ? week.sets
              : x.sets + week.sets - 3,
          reps: x.reps,
          rest: x.rest,
          light: week?.light ?? false,
        ),
    ],
  );
  WorkItem item(String name, {int sets = 3, int? reps, int? rest, bool light = false}) {
    final e = find(name);
    if (e == null) {
      // Gerakan sendiri yang sudah dihapus tetapi masih dipakai rutinitas. Targetnya tetap repetisi.
      return WorkItem(
        exercise: name,
        unit: 'repetisi',
        rest: rest ?? prefs.restIsolation,
        sets: [for (var i = 0; i < sets; i++) SetRow(reps: reps ?? 10)],
      );
    }
    if (e.cardio) {
      return WorkItem(
        exercise: name,
        unit: 'menit',
        rest: 0,
        sets: [SetRow(reps: reps ?? 20)],
      );
    }
    final s = suggest(name, reps), kg = light ? lighten(s!.kg, e.stepKg) : s!.kg;
    return WorkItem(
      exercise: name,
      unit: e.unit,
      rest: rest ?? (e.compound ? prefs.restCompound : prefs.restIsolation),
      why: light ? 'Minggu ringan, beban diturunkan' : s.why,
      sets: [for (var i = 0; i < sets; i++) SetRow(kg: kg, reps: s.reps)],
    );
  }

  /// Sekitar 80% dari beban biasa, dibulatkan ke kenaikan alatnya.
  static double lighten(double kg, double step) =>
      kg == 0 || step == 0 ? kg : max(min(step, kg), (kg * .8 / step).round() * step);

  /// Tiga set pemanasan: 40%, 60%, 80% dari beban kerja.
  static List<SetRow> warmup(double kg, double step) {
    final out = <SetRow>[];
    for (final (p, r) in [(.4, 10), (.6, 6), (.8, 3)]) {
      final x = step == 0 ? 0.0 : (kg * p / step).round() * step;
      if (x > 0 && x < kg && (out.isEmpty || x > out.last.kg)) out.add(SetRow(type: 'P', kg: x, reps: r));
    }
    return out;
  }

  static Plates plates(double total, double bar) {
    var s = (total - bar) / 2;
    final o = <double>[];
    for (final p in [25.0, 20.0, 15.0, 10.0, 5.0, 2.5, 1.25]) {
      while (s >= p - 1e-9) {
        o.add(p);
        s -= p;
      }
    }
    return Plates(o, max(0, (s * 200).round() / 100));
  }
}

// ---- badan
double bmi(double kg, double cm) => kg / pow(cm / 100, 2);

/// Batas Kementerian Kesehatan.
String bmiLabel(double x) => x < 18.5
    ? 'Kurus'
    : x <= 25
    ? 'Normal'
    : x <= 27
    ? 'Gemuk ringan'
    : 'Gemuk';

/// Perkiraan lemak badan dari lingkar badan (rumus US Navy, metrik). Null bila ukurannya belum lengkap.
double? bodyFat({required String? sex, required double? height, required Map<String, double> m}) {
  final w = m['waist'], n = m['neck'], h = m['hip'];
  double lg(double x) => log(x) / ln10;
  if (sex == null || height == null || w == null || n == null || w <= n || sex == 'P' && h == null) return null;
  final x = sex == 'P'
      ? 495 / (1.29579 - .35004 * lg(w + h! - n) + .22100 * lg(height)) - 450
      : 495 / (1.0324 - .19077 * lg(w - n) + .15456 * lg(height)) - 450;
  return x > 2 && x < 65 ? x : null;
}

/// Satu gerakan di dua latihan. Bila gerakan yang sama dicatat dua kali dalam satu latihan, set-nya digabung.
class ExerciseDiff {
  ExerciseDiff(this.exercise, this.unit, this.old, this.neu);
  final String exercise, unit;
  final List<SetRow> old, neu;

  /// Set terbaik: beban terberat, lalu jumlah terbanyak. Untuk detik dan menit, jumlah terbanyak saja.
  static SetRow? best(List<SetRow> l) =>
      l.fold<SetRow?>(null, (a, s) => a == null || s.kg > a.kg || (s.kg == a.kg && s.reps > a.reps) ? s : a);
  SetRow? get oldBest => best(old);
  SetRow? get newBest => best(neu);
  double get kgChange => (newBest?.kg ?? 0) - (oldBest?.kg ?? 0);
  int get repsChange => (newBest?.reps ?? 0) - (oldBest?.reps ?? 0);
  double volumeOf(List<SetRow> l) => unit == 'repetisi' ? l.fold(0.0, (a, s) => a + s.kg * s.reps) : 0;
}

/// Dua latihan dibandingkan. Yang lebih dulu selalu menjadi latihan lama, apa pun urutan pilihannya.
class WorkoutDiff {
  factory WorkoutDiff(Workout a, Workout b) {
    final (old, neu) = a.start.isAfter(b.start) ? (b, a) : (a, b);
    Map<String, (String, List<SetRow>)> group(Workout w) {
      final m = <String, (String, List<SetRow>)>{};
      for (final x in w.items) {
        (m[x.exercise] ??= (x.unit, <SetRow>[])).$2.addAll(x.work);
      }
      return m;
    }

    final o = group(old), n = group(neu);
    return WorkoutDiff._(
      old,
      neu,
      [
        for (final e in n.entries)
          if (o[e.key] case final p? when p.$1 == e.value.$1) ExerciseDiff(e.key, e.value.$1, p.$2, e.value.$2),
      ],
      [
        for (final k in o.keys)
          if (!n.containsKey(k)) k,
      ],
      [
        for (final k in n.keys)
          if (!o.containsKey(k)) k,
      ],
    );
  }
  WorkoutDiff._(this.old, this.neu, this.same, this.onlyOld, this.onlyNew);
  final Workout old, neu;
  final List<ExerciseDiff> same;
  final List<String> onlyOld, onlyNew;

  /// Pasangan bawaan untuk latihan ini: latihan sebelumnya dengan nama yang sama, atau latihan tepat sebelumnya.
  static Workout? previous(List<Workout> all, Workout w) {
    final before = all.where((x) => x.start.isBefore(w.start)).toList()..sort((a, b) => b.start.compareTo(a.start));
    return before.where((x) => x.name == w.name).firstOrNull ?? before.firstOrNull;
  }
}
