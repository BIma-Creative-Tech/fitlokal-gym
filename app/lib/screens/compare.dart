import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../training/logic.dart';
import '../training/models.dart';
import 'exercise.dart' show setText;

/// Dua latihan berdampingan: durasi, volume, set, berat badan, dan perubahan di gerakan yang sama.
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, this.newId, this.oldId});
  final String? newId, oldId;
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  String? _new, _old;

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), all = s.coach.workouts;
    Workout? byId(String? id) => all.where((w) => w.id == id).firstOrNull;
    final n = byId(_new ?? widget.newId) ?? all.firstOrNull;
    final o = n == null ? null : byId(_old ?? widget.oldId) ?? WorkoutDiff.previous(all, n);
    return Scaffold(
      appBar: AppBar(title: const Text('Bandingkan latihan')),
      body: n == null || o == null || all.length < 2
          ? const Center(child: Muted('Perlu minimal dua latihan untuk dibandingkan.'))
          : _body(s, all, o, n),
    );
  }

  Widget _body(AppState s, List<Workout> all, Workout a, Workout b) {
    final names = {for (final w in all) w.id: '${tgl(w.start, year: true)} · ${w.name}'};
    if (a.id == b.id) {
      return PageList(children: [..._picks(names, a, b), const Muted('Pilih dua latihan yang berbeda.')]);
    }
    final d = WorkoutDiff(a, b);
    double? weight(Workout w) {
      final day = dayOf(w.start);
      final m = s.measures.lastWhere(
        (m) => m.values['weight'] != null && !m.on.isAfter(day) && day.difference(m.on).inDays <= 14,
        orElse: () => Measure('', day, const {}),
      );
      return m.values['weight'];
    }

    final wo = weight(d.old), wn = weight(d.neu);
    final rows = <(String, num, num, String Function(num), bool)>[
      ('Durasi', d.old.minutes, d.neu.minutes, (x) => '${ang(x)} menit', false),
      ('Volume beban', d.old.volume, d.neu.volume, (x) => '${ang(x)} kg', true),
      ('Jumlah set', d.old.setCount, d.neu.setCount, (x) => '${ang(x)} set', true),
      if (wo != null && wn != null) ('Berat badan', wo, wn, (x) => '${kgText(x)} kg', false),
    ];
    return PageList(
      children: [
        ..._picks(names, d.old, d.neu),
        Panel(
          title: 'Ringkasan',
          children: [
            Lines([
              for (final (l, x, y, f, up) in rows) Line(l, '${f(x)} menjadi ${f(y)}', trailing: _change(y - x, f, up)),
            ]),
          ],
        ),
        Panel(
          title: 'Gerakan yang sama',
          children: [
            if (d.same.isEmpty) const Muted('Tidak ada gerakan yang sama di kedua latihan.'),
            Lines([
              for (final x in d.same)
                Line(
                  x.exercise,
                  '${_sets(x.old, x.unit)} menjadi ${_sets(x.neu, x.unit)}',
                  trailing: x.kgChange != 0
                      ? _change(x.kgChange, (v) => '${kgText(v)} kg', true)
                      : x.repsChange != 0
                      ? _change(
                          x.repsChange,
                          (v) => x.unit == 'repetisi' ? '${ang(v)} rep' : '${ang(v)} ${x.unit}',
                          true,
                        )
                      : null,
                ),
            ]),
          ],
        ),
        if (d.onlyOld.isNotEmpty) Muted('Hanya di latihan lama: ${d.onlyOld.join(', ')}.'),
        if (d.onlyNew.isNotEmpty) Muted('Hanya di latihan baru: ${d.onlyNew.join(', ')}.'),
      ],
    );
  }

  void _pick(String old, String neu) => setState(() {
    _old = old;
    _new = neu;
  });

  List<Widget> _picks(Map<String, String> names, Workout o, Workout n) => [
    Pick('Latihan lama', names, o.id, (v) => _pick(v, n.id), key: ValueKey('lama ${o.id}')),
    Pick('Latihan baru', names, n.id, (v) => _pick(o.id, v), key: ValueKey('baru ${n.id}')),
  ];

  /// Jumlah set dan set terbaik, misalnya "3 set, terbaik 40×10".
  String _sets(List<SetRow> l, String unit) {
    final b = ExerciseDiff.best(l);
    return b == null ? 'tanpa set kerja' : '${l.length} set, terbaik ${setText(b, unit)}';
  }

  /// Naik atau turun. Hanya volume, set, beban, dan repetisi yang diberi warna, karena durasi dan berat badan tidak selalu lebih baik bila naik.
  Widget? _change(num v, String Function(num) f, bool colored) {
    if (v.abs() < .005) return const Pill('Tetap');
    final t = '${v > 0 ? '+' : '−'}${f(v.abs())}';
    return Pill(t, !colored ? Mood.plain : (v > 0 ? Mood.good : Mood.warn));
  }
}
