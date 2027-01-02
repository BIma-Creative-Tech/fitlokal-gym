import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../training/logic.dart';
import '../training/models.dart';
import 'compare.dart';
import 'exercise.dart';
import 'health.dart';
import 'logger.dart';
import 'photos.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});
  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  String _tab = 'kekuatan', _field = 'waist';
  String? _ex;
  int _days = 7, _shown = 10;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    return PageList(
      onRefresh: s.refresh,
      children: [
        Segments(
          const {'kekuatan': 'Kekuatan', 'badan': 'Badan', 'laporan': 'Laporan', 'riwayat': 'Riwayat'},
          _tab,
          (v) => setState(() => _tab = v),
        ),
        ...switch (_tab) {
          'badan' => _body(s),
          'laporan' => _report(s),
          'riwayat' => _history(s),
          _ => _strength(s),
        },
      ],
    );
  }

  List<Widget> _strength(AppState s) {
    final c = s.coach, t = dayOf(now());
    final names = {
      for (final w in c.workouts)
        for (final x in w.items)
          if (bestRm(x) > 0) x.exercise,
    }.toList()..sort();
    if (names.isEmpty) return const [Muted('Belum ada latihan beban. Mulai dari menu Latihan.')];
    final n = names.contains(_ex) ? _ex! : names.first, r = c.record(n)!;
    final weeks = [
      for (var i = 7; i >= 0; i--)
        (DateTime(t.year, t.month, t.day - 6 - i * 7), DateTime(t.year, t.month, t.day + 1 - i * 7)),
    ];
    final sets = c.setsPerMuscle(DateTime(t.year, t.month, t.day - 6), DateTime(t.year, t.month, t.day + 1));
    final records = [for (final x in names) (x, c.record(x)!)]..sort((a, b) => b.$2.rm.compareTo(a.$2.rm));
    return [
      Panel(
        title: 'Perkiraan kekuatan',
        children: [
          Pick('Gerakan', {for (final x in names) x: x}, n, (v) => setState(() => _ex = v)),
          Chart(
            [
              for (final (w, x) in c.history(n).reversed)
                if (bestRm(x) > 0) ChartPoint(tgl(w.start), bestRm(x), '${tgl(w.start)}: 1RM ${ang(bestRm(x), 1)} kg'),
            ],
            key: ValueKey(n),
            format: (x) => '${ang(x, 1)} kg',
          ),
          StatRow([('${ang(r.rm, 1)} kg', '1RM'), ('${kgText(r.kg)} kg', 'beban'), (ang(r.volume), 'kg volume')]),
          const Muted(
            '1RM adalah perkiraan beban maksimal untuk satu repetisi, dihitung dari set 12 repetisi atau kurang.',
          ),
        ],
      ),
      Panel(
        title: 'Volume mingguan',
        children: [
          Chart(
            [
              for (final (a, b) in weeks)
                () {
                  final l = c.workouts.where((w) => !w.start.isBefore(a) && w.start.isBefore(b));
                  final v = l.fold(0.0, (x, w) => x + w.volume), end = DateTime(b.year, b.month, b.day - 1);
                  return ChartPoint(tgl(a), v, '${tgl(a)} – ${tgl(end)}: ${ang(v)} kg, ${l.length} latihan');
                }(),
            ],
            bars: true,
            format: (x) => '${ang(x)} kg',
          ),
          const Muted('Total beban dikali repetisi, per 7 hari.'),
        ],
      ),
      Panel(
        title: 'Set per otot, 7 hari terakhir',
        children: [
          HBars([
            for (final e in sets.entries) (e.key, e.value, '${ang(e.value, e.value % 1 == 0 ? 0 : 1)} set'),
          ], maxValue: 12),
          const Muted('Patokan umum 10 set per otot per minggu. Sesuaikan dengan coach.'),
        ],
      ),
      Panel(
        title: 'Rekor pribadi',
        children: [
          Lines([
            for (final (x, y) in records.take(8))
              Line(
                x,
                'Beban ${kgText(y.kg)} kg · volume ${ang(y.volume)} kg',
                trailing: Text('${ang(y.rm, 1)} kg', style: context.text.titleSmall),
                onTap: () => openExercise(context, x),
              ),
          ]),
        ],
      ),
    ];
  }

  List<Widget> _body(AppState s) {
    if (!s.consent('health')) {
      return [
        Panel(
          title: 'Berat dan ukuran badan',
          children: [
            const Muted('Dicatat hanya setelah Anda mengizinkan. Mencabut izin akan menghapus catatannya.'),
            BusyButton('Izinkan pencatatan', () => s.setConsent('health', true)),
          ],
        ),
        const PhotoPanel(),
        const HealthSummary(),
      ];
    }
    final l = s.measures, w = l.where((m) => m.values['weight'] != null).toList(), h = s.prefs.heightCm;
    final latest = <String, double>{for (final m in l) ...m.values},
        b = h == null || w.isEmpty ? null : bmi(w.last.values['weight']!, h);
    final fat = bodyFat(sex: s.member['sex'], height: h, m: latest);
    final f = l.where((m) => m.values[_field] != null).toList();
    final diff = w.length < 2 ? null : w.last.values['weight']! - w.first.values['weight']!;
    return [
      FilledButton.icon(
        onPressed: () => sheet(context, (_) => const MeasureForm()),
        icon: const Icon(Icons.add),
        label: const Text('Catat berat dan ukuran'),
      ),
      const PhotoPanel(),
      const HealthSummary(),
      Panel(
        title: 'Berat badan',
        children: [
          Chart([
            for (final m in w)
              ChartPoint(tgl(m.on), m.values['weight']!, '${tgl(m.on)}: ${ang(m.values['weight']!, 1)} kg'),
          ], format: (x) => '${ang(x, 1)} kg'),
          if (diff != null)
            Muted(
              diff.abs() < .05
                  ? 'Tetap sejak ${tgl(w.first.on)}.'
                  : '${diff > 0 ? 'Naik' : 'Turun'} ${ang(diff.abs(), 1)} kg sejak ${tgl(w.first.on)}.',
            ),
          if (s.prefs.targetKg case final t? when w.isNotEmpty)
            Muted(
              (w.last.values['weight']! - t).abs() < .05
                  ? 'Target ${ang(t, 1)} kg sudah tercapai.'
                  : 'Target ${ang(t, 1)} kg, selisih ${ang((w.last.values['weight']! - t).abs(), 1)} kg.',
            ),
        ],
      ),
      Panel(
        title: 'Komposisi badan',
        children: [
          StatRow([
            (b == null ? '-' : ang(b, 1), b == null ? 'BMI, isi tinggi' : 'BMI, ${bmiLabel(b).toLowerCase()}'),
            (fat == null ? '-' : '${ang(fat, 1)}%', fat == null ? 'lemak, isi ukuran' : 'perkiraan lemak'),
          ]),
          const Muted('BMI memakai batas Kementerian Kesehatan. Angka ini perkiraan, bukan diagnosis.'),
        ],
      ),
      Panel(
        title: 'Ukuran badan',
        children: [
          Pick(
            'Bagian',
            {
              for (final e in Measure.fields.entries)
                if (e.key != 'weight') e.key: e.value,
            },
            _field,
            (v) => setState(() => _field = v),
          ),
          Chart(
            [
              for (final m in f)
                ChartPoint(tgl(m.on), m.values[_field]!, '${tgl(m.on)}: ${ang(m.values[_field]!, 1)} cm'),
            ],
            key: ValueKey(_field),
            format: (x) => '${ang(x, 1)} cm',
          ),
        ],
      ),
      Panel(
        title: 'Catatan',
        children: [
          Lines([
            for (final m in l.reversed.take(10))
              Line(
                tgl(m.on, year: true),
                m.values.entries
                    .map((e) => '${Measure.fields[e.key]} ${ang(e.value, 1)}${e.key == 'weight' ? ' kg' : ' cm'}')
                    .join(', '),
                onTap: () => sheet(context, (_) => MeasureForm(old: m)),
              ),
          ]),
        ],
      ),
    ];
  }

  List<Widget> _report(AppState s) {
    final c = s.coach, t = dayOf(now());
    DateTime back(int d) => DateTime(t.year, t.month, t.day + 1 - d);
    (int, int, double, int) sum(DateTime a, DateTime b) {
      final l = c.workouts.where((w) => !w.start.isBefore(a) && w.start.isBefore(b));
      return (
        l.length,
        l.fold(0, (x, w) => x + w.minutes),
        l.fold(0.0, (x, w) => x + w.volume),
        l.fold(0, (x, w) => x + w.setCount),
      );
    }

    final a = sum(back(_days), back(0)), b = sum(back(_days * 2), back(_days));
    final m = c.setsPerMuscle(back(_days), back(0)), top = m.entries.reduce((x, y) => y.value > x.value ? y : x);
    final none = [
      for (final e in m.entries)
        if (e.value == 0) e.key.toLowerCase(),
    ];
    final rows = <(String, num, num, String Function(num))>[
      ('Latihan', a.$1, b.$1, (x) => '${ang(x)} kali'),
      ('Waktu latihan', a.$2, b.$2, (x) => '${ang(x / 60, 1)} jam'),
      ('Volume beban', a.$3, b.$3, (x) => '${ang(x)} kg'),
      ('Jumlah set', a.$4, b.$4, (x) => '${ang(x)} set'),
    ];
    return [
      Segments(const {7: 'Mingguan', 30: 'Bulanan'}, _days, (v) => setState(() => _days = v)),
      Panel(
        title: '${tgl(back(_days))} – ${tgl(t)}',
        children: [
          Lines([
            for (final (l, x, y, f) in rows)
              Line(
                l,
                'Sebelumnya ${f(y)}',
                trailing: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(f(x), style: context.text.titleSmall),
                    if (y > 0)
                      Muted(
                        (x / y - 1).abs() < .005
                            ? 'Tetap'
                            : '${x > y ? 'Naik' : 'Turun'} ${ang((x / y - 1).abs() * 100)}%',
                      ),
                  ],
                ),
              ),
          ]),
        ],
      ),
      Panel(
        title: 'Otot',
        children: [
          Text(
            top.value == 0
                ? 'Belum ada latihan beban di periode ini.'
                : 'Paling banyak dilatih: ${top.key.toLowerCase()}, ${ang(top.value, top.value % 1 == 0 ? 0 : 1)} set. ${none.isEmpty ? 'Semua kelompok otot sudah dilatih.' : 'Belum dilatih: ${none.join(', ')}.'}',
          ),
        ],
      ),
    ];
  }

  List<Widget> _history(AppState s) {
    final l = s.coach.workouts;
    return [
      if (l.isEmpty) const Muted('Belum ada latihan.'),
      for (final w in l.take(_shown))
        Panel(
          onTap: () => openWorkout(context, w),
          children: [
            Line(
              w.name,
              '${hari[w.start.weekday - 1]}, ${tgl(w.start, year: true)} · ${w.minutes} menit · ${w.setCount} set · ${ang(w.volume)} kg',
              trailing: w.outside ? const Pill('Luar gym') : null,
            ),
          ],
        ),
      if (l.length > _shown)
        OutlinedButton(
          onPressed: () => setState(() => _shown += 20),
          child: Text('Tampilkan lagi, sisa ${l.length - _shown}'),
        ),
      if (l.length > 1)
        OutlinedButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CompareScreen())),
          child: const Text('Bandingkan latihan'),
        ),
      if (l.isNotEmpty)
        OutlinedButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: workoutsCsv(l)));
            if (mounted) toast(context, 'Data CSV disalin. Tempel di Excel atau Google Sheets.');
          },
          child: const Text('Salin data sebagai CSV'),
        ),
    ];
  }
}

/// Teks yang diawali tanda rumus diberi petik supaya tidak dijalankan Excel.
String workoutsCsv(List<Workout> l) {
  String q(Object x) {
    final s = '$x';
    return '"${(RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s).replaceAll('"', '""')}"';
  }

  return [
    'tanggal;latihan;gerakan;satuan;set;jenis;beban_kg;jumlah;rir',
    for (final w in l)
      for (final x in w.items)
        for (final (i, r) in x.sets.indexed)
          [
            isoDay(w.start),
            q(w.name),
            q(x.exercise),
            x.unit,
            i + 1,
            r.type,
            r.kg.toString().replaceAll('.', ','),
            r.reps,
            r.rir ?? '',
          ].join(';'),
  ].join('\n');
}

class MeasureForm extends StatefulWidget {
  const MeasureForm({super.key, this.old});
  final Measure? old;
  @override
  State<MeasureForm> createState() => _MeasureFormState();
}

class _MeasureFormState extends State<MeasureForm> {
  late final Measure? _old =
      widget.old ?? AppState.of(context).measures.where((m) => isoDay(m.on) == isoDay(now())).firstOrNull;
  late final _c = {
    for (final k in Measure.fields.keys)
      k: TextEditingController(text: _old?.values[k] == null ? '' : kgText(_old!.values[k]!)),
  };
  late final _height = TextEditingController(
    text: AppState.of(context).prefs.heightCm == null ? '' : kgText(AppState.of(context).prefs.heightCm!),
  );
  String? _error;
  @override
  void dispose() {
    for (final c in [..._c.values, _height]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final v = <String, double>{};
    for (final e in _c.entries) {
      if (e.value.text.trim().isEmpty) continue;
      final x = parseNum(e.value.text);
      final (lo, hi) = e.key == 'weight' ? (20, 350) : (10, 250);
      if (x == null || x < lo || x > hi) {
        return setState(() => _error = '${Measure.fields[e.key]} harus antara $lo dan $hi.');
      }
      v[e.key] = x;
    }
    final h = _height.text.trim().isEmpty ? null : parseNum(_height.text);
    if (_height.text.trim().isNotEmpty && (h == null || h < 80 || h > 250)) {
      return setState(() => _error = 'Tinggi harus antara 80 dan 250 cm.');
    }
    if (v.isEmpty) return setState(() => _error = 'Isi minimal satu ukuran.');
    final s = AppState.of(context);
    if (h != null && h != s.prefs.heightCm) await s.setPrefs({'heightCm': h});
    final id = _old?.id ?? uuid();
    await s.put('measure', id, Measure(id, _old?.on ?? dayOf(now()), v).toJson());
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SheetBody('Berat dan ukuran badan', [
    Muted('${tgl(_old?.on ?? now(), year: true)}. Ukur di tempat yang sama setiap kali, dalam cm.'),
    for (final e in Measure.fields.entries)
      TextField(
        controller: _c[e.key],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: '${e.value} (${e.key == 'weight' ? 'kg' : 'cm'})'),
      ),
    TextField(
      controller: _height,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(labelText: 'Tinggi badan (cm)'),
    ),
    if (_error != null) Note(_error!, mood: Mood.bad),
    BusyButton('Simpan', _save),
    if (widget.old != null)
      BusyButton('Hapus catatan ini', () async {
        await AppState.of(context).remove('measure', widget.old!.id);
        if (context.mounted) Navigator.pop(context);
      }, outlined: true),
  ]);
}
