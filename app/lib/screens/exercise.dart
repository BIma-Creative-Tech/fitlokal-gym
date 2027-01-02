import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../training/figures.dart';
import '../training/logic.dart';
import '../training/models.dart';

String setText(SetRow s, String unit) =>
    s.kg > 0 ? '${kgText(s.kg)}×${s.reps}' : '${s.reps}${unit == 'repetisi' ? '' : ' $unit'}';

class ExerciseLine extends StatelessWidget {
  const ExerciseLine(this.e, {super.key, required this.onTap});
  final Exercise e;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = AppState.of(context).coach;
    return Panel(
      onTap: onTap,
      children: [
        Line(
          e.name,
          '${e.muscle} · ${e.equipment}',
          leading: MoveFigure(e.pattern),
          trailing: !c.available(e)
              ? const Pill('Alat tidak ada', Mood.warn)
              : c.risk(e) != null
              ? const Pill('Hati-hati', Mood.warn)
              : null,
        ),
      ],
    );
  }
}

/// Daftar gerakan dengan pencarian. Dipakai sebagai tab dan sebagai pemilih.
class ExerciseBrowser extends StatefulWidget {
  const ExerciseBrowser({super.key, required this.onPick, this.header = const []});
  final ValueChanged<Exercise> onPick;
  final List<Widget> header;
  @override
  State<ExerciseBrowser> createState() => _ExerciseBrowserState();
}

class _ExerciseBrowserState extends State<ExerciseBrowser> {
  String _q = '', _muscle = 'Semua', _tool = 'Semua';
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), q = _q.toLowerCase(), all = s.coach.exercises;
    final l = all
        .where(
          (e) =>
              '${e.name} ${e.muscle} ${e.equipment}'.toLowerCase().contains(q) &&
              (_muscle == 'Semua' ||
                  (_muscle == 'Favorit'
                      ? s.prefs.favorites.contains(e.name)
                      : e.muscle == _muscle || e.helpers.contains(_muscle))) &&
              (_tool == 'Semua' || e.equipment == _tool),
        )
        .toList();
    return PageList(
      children: [
        ...widget.header,
        TextField(
          decoration: const InputDecoration(labelText: 'Cari gerakan', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => _q = v),
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Pick(
                'Otot',
                {
                  for (final x in ['Semua', 'Favorit', ...muscles, 'Kardio']) x: x,
                },
                _muscle,
                (v) => setState(() => _muscle = v),
              ),
            ),
            Expanded(
              child: Pick(
                'Alat',
                {
                  for (final x in [
                    'Semua',
                    ...({for (final e in all) e.equipment}.toList()..sort()),
                  ])
                    x: x,
                },
                _tool,
                (v) => setState(() => _tool = v),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(child: Muted('${l.length} gerakan')),
            if (s.viewing == null)
              TextButton.icon(
                onPressed: () => sheet(context, (_) => const CustomExerciseForm()),
                icon: const Icon(Icons.add),
                label: const Text('Gerakan sendiri'),
              ),
          ],
        ),
        if (l.isEmpty) const Muted('Tidak ditemukan. Ubah filter atau buat gerakan sendiri.'),
        for (final e in l) ExerciseLine(e, onTap: () => widget.onPick(e)),
      ],
    );
  }
}

Future<Exercise?> pickExercise(BuildContext context) => Navigator.push<Exercise>(
  context,
  MaterialPageRoute(
    builder: (c) => Scaffold(
      appBar: AppBar(title: const Text('Pilih gerakan')),
      body: ExerciseBrowser(onPick: (e) => Navigator.pop(c, e)),
    ),
  ),
);

void openExercise(BuildContext context, String name) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExerciseScreen(name)));

class ExerciseScreen extends StatefulWidget {
  const ExerciseScreen(this.name, {super.key});
  final String name;
  @override
  State<ExerciseScreen> createState() => _ExerciseScreenState();
}

class _ExerciseScreenState extends State<ExerciseScreen> {
  String _tab = 'cara';
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = s.coach, e = c.find(widget.name);
    if (e == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Gerakan sudah dihapus.')),
      );
    }
    final how = s.library.howTo[e.pattern], h = c.history(e.name), rec = c.record(e.name), sug = c.suggest(e.name);
    final fav = s.prefs.favorites.contains(e.name), hid = s.prefs.hidden.contains(e.name), risk = c.risk(e);
    return Scaffold(
      appBar: AppBar(
        title: Text(e.name),
        actions: [
          if (s.viewing == null)
            IconButton(
              tooltip: fav ? 'Hapus dari favorit' : 'Jadikan favorit',
              icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? context.tone.orange : null),
              onPressed: () => s.toggle('favorites', e.name),
            ),
        ],
      ),
      body: PageList(
        children: [
          Muted(
            '${e.muscle}${e.helpers.isEmpty ? '' : ', dibantu ${e.helpers.join(', ').toLowerCase()}'} · ${e.equipment}',
          ),
          if (risk != null) Note('Hati-hati untuk $risk. Tanyakan dulu ke coach.'),
          if (!c.available(e))
            Note(
              '${e.equipment} tidak tersedia di ${s.viewing == null ? s.branchName : 'cabang member'}. Lihat gerakan pengganti.',
            ),
          Segments(
            const {'cara': 'Cara', 'riwayat': 'Riwayat', 'ganti': 'Pengganti'},
            _tab,
            (v) => setState(() => _tab = v),
          ),
          ...switch (_tab) {
            'cara' => [
              if (how != null) ...[
                Center(child: MoveFigure(e.pattern, size: 210, animate: true)),
                Panel(
                  title: 'Cara melakukan',
                  children: [
                    for (final (i, t) in how.steps.indexed) Text('${i + 1}. $t'),
                    Text('Sering salah: ${how.mistake.toLowerCase()}'),
                  ],
                ),
              ] else
                const Muted('Kardio dicatat dengan durasi dalam menit.'),
            ],
            'riwayat' => [
              if (h.isEmpty) const Muted('Belum pernah dicatat.'),
              if (h.isNotEmpty && e.weighted)
                Panel(
                  title: 'Perkiraan 1RM',
                  children: [
                    Chart([
                      for (final (w, x) in h.reversed)
                        if (bestRm(x) > 0)
                          ChartPoint(tgl(w.start), bestRm(x), '${tgl(w.start)}: ${ang(bestRm(x), 1)} kg'),
                    ], format: (x) => '${ang(x, 1)} kg'),
                  ],
                ),
              if (rec != null && !e.cardio)
                Panel(
                  title: 'Rekor',
                  children: [
                    StatRow([
                      if (e.weighted) (rec.rm > 0 ? '${ang(rec.rm, 1)} kg' : '-', '1RM'),
                      if (e.weighted) ('${kgText(rec.kg)} kg', 'beban'),
                      ('${rec.reps}', e.unit),
                    ]),
                    if (sug != null)
                      Text(
                        'Saran berikutnya: ${sug.kg > 0 ? '${kgText(sug.kg)} kg × ' : ''}${sug.reps} ${e.unit}. ${sug.why}.',
                      ),
                  ],
                ),
              if (h.isNotEmpty)
                Panel(
                  title: 'Terakhir',
                  children: [
                    Lines([
                      for (final (w, x) in h.take(10))
                        Line(tgl(w.start, year: true), x.work.map((q) => setText(q, x.unit)).join(', ')),
                    ]),
                  ],
                ),
            ],
            _ => [
              for (final x in replacements(c, e).take(8)) ExerciseLine(x, onTap: () => openExercise(context, x.name)),
              if (replacements(c, e).isEmpty) const Muted('Belum ada pengganti.'),
            ],
          },
          if (s.viewing == null)
            TextButton(
              onPressed: () => s.toggle('hidden', e.name),
              child: Text(hid ? 'Boleh disarankan lagi' : 'Jangan sarankan gerakan ini'),
            ),
          if (e.customId != null && s.viewing == null)
            TextButton(
              onPressed: () async {
                if (!await confirm(
                  context,
                  'Hapus gerakan ini?',
                  'Catatan latihan yang memakai gerakan ini tetap ada.',
                  yes: 'Hapus',
                  danger: true,
                )) {
                  return;
                }
                if (context.mounted) Navigator.pop(context);
                await s.remove('exercise', e.customId!);
              },
              child: const Text('Hapus gerakan'),
            ),
        ],
      ),
    );
  }
}

/// Gerakan lain untuk otot yang sama. Yang alatnya tersedia dan polanya sama didahulukan.
List<Exercise> replacements(Coach c, Exercise e) =>
    c.exercises.where((x) => x.muscle == e.muscle && x.name != e.name && c.risk(x) == null).toList()..sort((a, b) {
      int v(Exercise x) => (c.available(x) ? 2 : 0) + (x.pattern == e.pattern ? 1 : 0);
      return v(b) != v(a) ? v(b) - v(a) : a.name.compareTo(b.name);
    });

class CustomExerciseForm extends StatefulWidget {
  const CustomExerciseForm({super.key});
  @override
  State<CustomExerciseForm> createState() => _CustomExerciseFormState();
}

class _CustomExerciseFormState extends State<CustomExerciseForm> {
  static const _tools = [
    'Tanpa alat',
    'Barbell',
    'Dumbbell',
    'Kettlebell',
    'Cable machine',
    'Smith machine',
    'Leg press',
    'Lat pulldown',
    'Chest press',
  ];
  static const _patterns = {
    'squat': 'Squat',
    'lunge': 'Lunge',
    'hinge': 'Deadlift',
    'bench': 'Chest press',
    'press': 'Shoulder press',
    'row': 'Row',
    'pulldown': 'Pulldown',
    'curl': 'Curl',
    'crunch': 'Crunch',
  };
  final _name = TextEditingController(), _kg = TextEditingController();
  String _tool = 'Dumbbell', _muscle = 'Dada', _pattern = 'squat';
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _kg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetBody('Gerakan sendiri', [
    TextField(
      controller: _name,
      maxLength: 40,
      decoration: const InputDecoration(labelText: 'Nama gerakan', counterText: ''),
    ),
    Pick('Alat', {for (final x in _tools) x: x}, _tool, (v) => setState(() => _tool = v)),
    Pick('Otot utama', {for (final x in muscles) x: x}, _muscle, (v) => setState(() => _muscle = v)),
    Pick('Mirip dengan', _patterns, _pattern, (v) => setState(() => _pattern = v)),
    if (_tool != 'Tanpa alat')
      TextField(
        controller: _kg,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Beban awal (kg)'),
      ),
    if (_error != null) Note(_error!, mood: Mood.bad),
    BusyButton('Simpan', () async {
      final s = AppState.of(context), n = _name.text.trim(), kg = parseNum(_kg.text) ?? 0;
      final e = n.isEmpty
          ? 'Isi nama gerakan.'
          : s.coach.exercises.any((x) => x.name.toLowerCase() == n.toLowerCase())
          ? 'Nama ini sudah ada.'
          : kg < 0 || kg > 300
          ? 'Beban awal antara 0 dan 300 kg.'
          : null;
      if (e != null) return setState(() => _error = e);
      await s.put('exercise', uuid(), {
        'name': n,
        'equipment': _tool,
        'muscle': _muscle,
        'pattern': _pattern,
        'startKg': _tool == 'Tanpa alat' ? 0 : kg,
      });
      if (context.mounted) Navigator.pop(context);
    }),
  ]);
}
