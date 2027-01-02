import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../training/figures.dart';
import '../training/logic.dart';
import '../training/models.dart';
import 'checkin.dart' show QrPainter;
import 'exercise.dart';
import 'logger.dart';

class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});
  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends State<TrainingScreen> {
  String _tab = 'latihan';
  @override
  Widget build(BuildContext context) {
    final seg = Segments(
      const {'latihan': 'Latihan', 'rutinitas': 'Rutinitas', 'gerakan': 'Gerakan'},
      _tab,
      (v) => setState(() => _tab = v),
    );
    return switch (_tab) {
      'rutinitas' => _Routines(seg),
      'gerakan' => ExerciseBrowser(header: [seg], onPick: (e) => openExercise(context, e.name)),
      _ => _Today(seg),
    };
  }
}

class _Today extends StatelessWidget {
  const _Today(this.header);
  final Widget header;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = s.coach, rec = c.recovery(), plan = s.prefs.plan;
    final week = plan == null ? null : Coach.currentWeek(plan);
    final today = s.routines.where((r) => r.days.contains(now().weekday - 1)).toList();
    return PageList(
      children: [
        header,
        if (s.active != null)
          Panel(
            title: 'Latihan berjalan',
            children: [
              Muted(s.active!.name),
              FilledButton(onPressed: () => openLogger(context), child: const Text('Lanjutkan')),
            ],
          )
        else ...[
          for (final r in today)
            Panel(
              title: 'Jadwal hari ini: ${r.name}',
              children: [
                Muted('${r.items.length} gerakan, sekitar ${s.coach.minutesOf(r)} menit'),
                FilledButton(onPressed: () => startRoutine(context, r), child: const Text('Mulai')),
              ],
            ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final w = await sheet<Workout>(context, (_) => const QuickSheet());
                    if (w != null && context.mounted) await beginWorkout(context, w);
                  },
                  child: const Text('Latihan cepat'),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => beginWorkout(context, c.start('Latihan bebas', [])),
                  child: const Text('Catat bebas'),
                ),
              ),
            ],
          ),
        ],
        Panel(
          title: 'Pemulihan otot',
          children: [
            BodyMap(rec, onTap: (m) => sheet(context, (_) => MuscleSheet(m))),
            Muted(
              '${rec.values.where((x) => x >= 80).length} dari ${rec.length} otot siap dilatih. Ketuk otot untuk melihat detailnya.',
            ),
          ],
        ),
        Panel(
          title: 'Rencana latihan',
          action: plan == null
              ? null
              : TextButton(onPressed: () => sheet(context, (_) => const PlanSheet()), child: const Text('Ubah')),
          children: [
            if (plan == null) ...[
              const Text('Aplikasi menyusun gerakan, set, dan minggu ringan sesuai tujuan Anda dan alat di cabang.'),
              FilledButton(
                onPressed: () => sheet(context, (_) => const PlanSheet()),
                child: const Text('Susun rencana'),
              ),
            ] else ...[
              WeekStrip(plan),
              Muted(
                week == null
                    ? 'Rencana ini sudah selesai. Susun rencana baru.'
                    : 'RIR adalah sisa repetisi yang masih sanggup dilakukan.',
              ),
            ],
          ],
        ),
        TextButton.icon(
          onPressed: () => sheet(context, (_) => const TrainingSettings()),
          icon: const Icon(Icons.tune),
          label: const Text('Pengaturan latihan'),
        ),
      ],
    );
  }
}

class WeekStrip extends StatelessWidget {
  const WeekStrip(this.plan, {super.key});
  final Plan plan;
  @override
  Widget build(BuildContext context) {
    final cur = Coach.currentWeek(plan)?.number;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final w in Coach.planWeeks(plan))
          Pill(
            'Mg ${w.number}: ${w.sets} set, ${w.light ? 'ringan' : 'RIR ${w.rir}'}',
            w.number == cur ? Mood.good : Mood.plain,
          ),
      ],
    );
  }
}

class MuscleSheet extends StatelessWidget {
  const MuscleSheet(this.muscle, {super.key});
  final String muscle;
  @override
  Widget build(BuildContext context) {
    final c = AppState.of(context).coach, p = c.recovery()[muscle]!;
    final last = c.workouts.where((w) => w.items.any((x) => c.find(x.exercise)?.muscle == muscle)).firstOrNull;
    return SheetBody(muscle, [
      Row(
        spacing: 12,
        children: [
          Text('$p%', style: Theme.of(context).textTheme.displaySmall),
          Pill(recoveryText(p), recoveryMood(p)),
        ],
      ),
      Muted(
        '${last == null ? 'Belum pernah dilatih.' : 'Terakhir dilatih ${tgl(last.start)}.'} Dihitung dari jumlah set dalam 4 hari terakhir.',
      ),
      for (final e in c.exercises.where((e) => e.muscle == muscle && c.available(e) && c.risk(e) == null).take(4))
        ExerciseLine(e, onTap: () => openExercise(context, e.name)),
    ]);
  }
}

class QuickSheet extends StatefulWidget {
  const QuickSheet({super.key});
  @override
  State<QuickSheet> createState() => _QuickSheetState();
}

class _QuickSheetState extends State<QuickSheet> {
  String _focus = 'Otot yang siap', _tool = 'Semua';
  int _min = 45, _variant = 0;
  @override
  Widget build(BuildContext context) {
    final c = AppState.of(context).coach;
    final l = c.compose(focus: _focus, minutes: _min, equipment: _tool, variant: _variant);
    return SheetBody('Latihan cepat', [
      Pick(
        'Fokus',
        {
          for (final x in ['Otot yang siap', ...focuses.keys]) x: x,
        },
        _focus,
        (v) => setState(() => _focus = v),
      ),
      Choice(
        const {20: '20 menit', 30: '30 menit', 45: '45 menit', 60: '60 menit'},
        _min,
        (v) => setState(() => _min = v),
      ),
      Pick(
        'Alat',
        {
          for (final x in ['Semua', 'Tanpa alat', 'Dumbbell', 'Barbell', 'Cable machine']) x: x,
        },
        _tool,
        (v) => setState(() => _tool = v),
      ),
      Panel(
        title: '${l.length} gerakan',
        action: TextButton(onPressed: () => setState(() => _variant++), child: const Text('Acak lagi')),
        children: [
          Lines([for (final x in l) _SuggestLine(x)], empty: 'Tidak ada gerakan yang cocok. Ubah pilihan alat.'),
        ],
      ),
      FilledButton(
        onPressed: l.isEmpty
            ? null
            : () {
                Navigator.pop(context, c.start(_focus == 'Otot yang siap' ? 'Latihan cepat' : _focus, l));
              },
        child: const Text('Mulai'),
      ),
    ]);
  }
}

class _SuggestLine extends StatelessWidget {
  const _SuggestLine(this.x);
  final RoutineItem x;
  @override
  Widget build(BuildContext context) {
    final c = AppState.of(context).coach, e = c.find(x.exercise), s = c.suggest(x.exercise, x.reps);
    return Line(
      x.exercise,
      '${e?.muscle ?? ''} · ${x.sets} × ${x.reps} ${e?.unit ?? ''}${(s?.kg ?? 0) > 0 ? ' · saran ${kgText(s!.kg)} kg' : ''}',
    );
  }
}

const goals = {
  'otot': 'Menambah otot',
  'kuat': 'Menambah kekuatan',
  'kurus': 'Menurunkan berat',
  'sehat': 'Lebih bugar',
};
const levels = {1: 'Pemula', 2: 'Menengah', 3: 'Lanjut'};

class PlanSheet extends StatefulWidget {
  const PlanSheet({super.key});
  @override
  State<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<PlanSheet> {
  int _days = 3, _min = 60, _weeks = 4;
  String _split = 'Otomatis', _priority = 'Tidak ada';
  String? _goal;
  int? _level;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), goal = _goal ?? s.prefs.goal, level = _level ?? s.prefs.level;
    final c = Coach(
      exercises: s.coach.exercises,
      workouts: s.coach.workouts,
      prefs: Prefs({...s.prefs.j, 'goal': goal, 'level': level}),
      unavailable: s.unavailable,
    );
    final l = c.composePlan(
      days: _days,
      minutes: _min,
      split: _split,
      priority: _priority == 'Tidak ada' ? null : _priority,
    );
    final old = s.routines.where((r) => r.folder == Coach.planFolder).toList();
    final plan = Plan(start: dayOf(now()), weeks: _weeks);
    return SheetBody('Susun rencana', [
      Pick('Tujuan', goals, goal, (v) => setState(() => _goal = v)),
      Pick('Pengalaman', levels, level, (v) => setState(() => _level = v)),
      const Muted('Hari latihan per minggu'),
      Choice(const {2: '2', 3: '3', 4: '4', 5: '5'}, _days, (v) => setState(() => _days = v)),
      const Muted('Durasi setiap latihan'),
      Choice(
        const {30: '30 menit', 45: '45 menit', 60: '60 menit', 75: '75 menit'},
        _min,
        (v) => setState(() => _min = v),
      ),
      Pick(
        'Pembagian',
        {
          for (final x in ['Otomatis', ...splits.keys]) x: x,
        },
        _split,
        (v) => setState(() => _split = v),
      ),
      Pick(
        'Otot prioritas',
        {
          for (final x in ['Tidak ada', ...muscles]) x: x,
        },
        _priority,
        (v) => setState(() => _priority = v),
      ),
      const Muted('Lama rencana. Minggu terakhir dibuat ringan supaya badan pulih.'),
      Choice(const {4: '4 minggu', 6: '6 minggu', 8: '8 minggu'}, _weeks, (v) => setState(() => _weeks = v)),
      WeekStrip(plan),
      for (final r in l)
        Panel(
          title: '${hari[r.days.first]}, ${r.name}',
          action: Muted('${s.coach.minutesOf(r)} menit'),
          children: [
            Muted(
              r.items.isEmpty
                  ? 'Tidak ada gerakan yang cocok.'
                  : r.items.map((x) => '${x.exercise} ${x.sets}×${x.reps}').join('\n'),
            ),
          ],
        ),
      if (old.isNotEmpty)
        const Note('Rencana lama diganti dengan yang baru. Rutinitas buatan Anda sendiri tidak berubah.'),
      BusyButton(
        'Pakai rencana ini',
        l.any((r) => r.items.isEmpty)
            ? null
            : () async {
                await s.usePlan(l, plan, {'goal': goal, 'level': level});
                if (context.mounted) Navigator.pop(context);
              },
      ),
    ]);
  }
}

class TrainingSettings extends StatelessWidget {
  const TrainingSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), p = s.prefs;
    const rest = {30: '30 detik', 60: '1 menit', 90: '1,5 menit', 120: '2 menit', 180: '3 menit'};
    return SheetBody('Pengaturan latihan', [
      Pick('Tujuan', goals, p.goal, (v) => s.setPrefs({'goal': v})),
      Pick('Pengalaman', levels, p.level, (v) => s.setPrefs({'level': v})),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Timer istirahat otomatis'),
        subtitle: const Text('Berjalan setelah set dicentang'),
        value: p.autoRest,
        onChanged: (v) => s.setPrefs({'autoRest': v}),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Catat RIR'),
        subtitle: const Text('Sisa repetisi yang masih sanggup dilakukan'),
        value: p.rir,
        onChanged: (v) => s.setPrefs({'rir': v}),
      ),
      Pick('Istirahat gerakan gabungan', rest, p.restCompound, (v) => s.setPrefs({'restCompound': v})),
      Pick('Istirahat gerakan isolasi', rest, p.restIsolation, (v) => s.setPrefs({'restIsolation': v})),
      const Muted('Bagian yang pernah cedera. Gerakan yang membebaninya tidak disarankan.'),
      if (s.consent('health'))
        Wrap(
          spacing: 8,
          children: [
            for (final x in ['lutut', 'punggung', 'bahu'])
              FilterChip(label: Text(x), selected: p.injury.contains(x), onSelected: (_) => s.toggle('injury', x)),
          ],
        )
      else
        BusyButton('Izinkan data kondisi badan', () => s.setConsent('health', true), outlined: true),
    ]);
  }
}

class _Routines extends StatelessWidget {
  const _Routines(this.header);
  final Widget header;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), l = s.routines, folders = {for (final r in l) r.folder}.toList()..sort();
    void edit([Routine? r]) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RoutineEditor(r), fullscreenDialog: true));
    return PageList(
      children: [
        header,
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.add),
                label: const Text('Buat rutinitas'),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: () => sheet<void>(context, (_) => const UseCode()),
                child: const Text('Pakai kode'),
              ),
            ),
          ],
        ),
        if (l.isEmpty) const Muted('Belum ada rutinitas. Buat sendiri atau susun rencana di tab Latihan.'),
        for (final f in folders) ...[
          Text(f, style: Theme.of(context).textTheme.titleLarge),
          for (final r in l.where((r) => r.folder == f))
            Panel(
              title: r.name,
              action: PopupMenuButton<String>(
                tooltip: 'Pilihan ${r.name}',
                onSelected: (v) async {
                  if (v == 'ubah') return edit(r);
                  if (v == 'kirim') return sendRoutine(context, r);
                  if (v == 'salin') {
                    final name = '${r.name} salinan';
                    final copy = Routine.fromJson(uuid(), {
                      ...r.toJson(),
                      'name': name.length > 40 ? r.name : name,
                      'items': [for (final x in r.items) x.toJson()],
                      'folder': 'Mandiri',
                      'days': <int>[],
                    });
                    return s.put('routine', copy.id, copy.toJson());
                  }
                  if (await confirm(
                    context,
                    'Hapus ${r.name}?',
                    'Riwayat latihan tidak ikut terhapus.',
                    yes: 'Hapus',
                    danger: true,
                  )) {
                    await s.remove('routine', r.id);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'ubah', child: Text('Ubah')),
                  PopupMenuItem(value: 'salin', child: Text('Salin')),
                  PopupMenuItem(value: 'kirim', child: Text('Kirim ke teman')),
                  PopupMenuItem(value: 'hapus', child: Text('Hapus')),
                ],
              ),
              children: [
                Muted(
                  '${r.items.length} gerakan, sekitar ${s.coach.minutesOf(r)} menit${r.days.isEmpty ? '' : ' · ${r.days.map((d) => hari[d]).join(', ')}'}',
                ),
                Muted(r.items.map((x) => '${x.exercise} ${x.sets}×${x.reps}').join('\n')),
                FilledButton(
                  onPressed: s.active != null ? null : () => startRoutine(context, r),
                  child: Text(s.active != null ? 'Selesaikan latihan berjalan dulu' : 'Mulai'),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

/// Kode ditampilkan dengan strip di tengah supaya mudah dibaca dan diketik.
String showCode(String c) => c.length == 10 ? '${c.substring(0, 5)}-${c.substring(5)}' : c;

/// Isi QR rutinitas. Awalannya membedakan QR ini dari QR check-in, supaya yang salah scan langsung diberi tahu.
const routineQrPrefix = 'RUTINITAS:';

/// Kode rutinitas dari hasil scan, atau null bila QR itu bukan QR rutinitas.
String? codeFromQr(String raw) {
  final t = raw.trim().toUpperCase();
  final c = (t.startsWith(routineQrPrefix) ? t.substring(routineQrPrefix.length) : t).replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^[A-Z2-9]{10}$').hasMatch(c) ? c : null;
}

Future<void> sendRoutine(BuildContext context, Routine r) async {
  final s = AppState.of(context);
  final String code;
  try {
    code = await s.shareRoutine(r);
  } on ApiError catch (e) {
    if (context.mounted) toast(context, e.message);
    return;
  }
  if (!context.mounted) return;
  final shown = showCode(code);
  await sheet<void>(
    context,
    (c) => SheetBody('Kirim ${r.name}', [
      const Muted(
        'Teman di gym yang sama scan QR ini atau memasukkan kodenya di Latihan, Rutinitas, Pakai kode. Catatan beban dan riwayat latihan Anda tidak ikut terkirim.',
      ),
      Center(
        child: Container(
          width: 200,
          height: 200,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Semantics(
            label: 'QR rutinitas ${r.name}',
            child: CustomPaint(painter: QrPainter('$routineQrPrefix$code')),
          ),
        ),
      ),
      Center(
        child: FittedBox(child: SelectableText(shown, style: c.text.displaySmall?.copyWith(letterSpacing: 2))),
      ),
      Row(
        spacing: 10,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: shown));
                if (c.mounted) toast(c, 'Kode disalin.');
              },
              child: const Text('Salin'),
            ),
          ),
          Expanded(
            child: BusyButton(
              'Bagikan',
              () => s.shareText(
                'Coba rutinitas "${r.name}" dari saya. Buka Latihan, Rutinitas, Pakai kode, lalu masukkan $shown.',
              ),
            ),
          ),
        ],
      ),
      const Muted(
        'Teman yang memakai kode ini setelah Anda mengubah rutinitasnya mendapat isi terbaru. Kode berhenti berlaku bila rutinitas ini dihapus.',
      ),
      BusyButton('Hentikan berbagi', () async {
        await s.stopShare(code);
        if (c.mounted) Navigator.pop(c);
        if (context.mounted) {
          toast(context, 'Kode $shown tidak berlaku lagi. Salinan yang sudah ditambahkan teman tetap ada.');
        }
      }, outlined: true),
    ]),
  );
}

/// Memasukkan kode rutinitas, melihat isinya, lalu menambahkannya ke folder Dari kode.
class UseCode extends StatefulWidget {
  const UseCode({super.key});
  @override
  State<UseCode> createState() => _UseCodeState();
}

class _UseCodeState extends State<UseCode> {
  final _code = TextEditingController();
  Map<String, dynamic>? _share;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Membuka kamera. Hasil scan yang berupa kode rutinitas langsung dicari isinya.
  Future<void> _scan() async {
    final make = AppState.of(context).scanner!;
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => _ScanCode(make)));
    if (code == null || !mounted) return;
    _code.text = showCode(code);
    await _look();
  }

  Future<void> _look() async {
    final k = _code.text.replaceAll(RegExp(r'[\s-]'), '');
    if (k.length != 10) {
      return setState(() => _error = 'Kode terdiri dari 10 huruf dan angka.');
    }
    try {
      final r = await AppState.of(context).readShare(k);
      if (!mounted) return;
      setState(() {
        _share = r;
        _error = null;
      });
    } on ApiError catch (e) {
      if (e.offline || !mounted) rethrow;
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), r = _share;
    if (r == null) {
      return SheetBody('Pakai kode rutinitas', [
        TextField(
          controller: _code,
          autofocus: true,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          maxLength: 11,
          decoration: const InputDecoration(labelText: 'Kode', helperText: 'Minta kode ke teman atau coach Anda.'),
          onSubmitted: (_) => _look(),
        ),
        if (_error != null) Note(_error!, mood: Mood.bad),
        BusyButton('Lihat isi', _look),
        if (s.scanner != null)
          OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan QR')),
      ]);
    }
    final items = r['items'] as List;
    return SheetBody(r['name'], [
      Muted(r['mine'] == true ? 'Rutinitas Anda sendiri.' : 'Dari ${r['by']}.'),
      Lines([
        for (final x in items)
          Line(
            x['exercise'],
            '${x['sets']} set × ${x['reps']}${x['rest'] == null ? '' : ', istirahat ${x['rest']} detik'}',
          ),
      ]),
      if ((r['exercises'] as List).isNotEmpty)
        Muted(
          'Gerakan buatan pengirim ikut ditambahkan: ${(r['exercises'] as List).map((e) => e['name']).join(', ')}.',
        ),
      BusyButton('Tambahkan', () async {
        final added = await s.addShared(r);
        if (!context.mounted) return;
        Navigator.pop(context);
        toast(context, '${added.name} ditambahkan ke folder ${AppState.sharedFolder}.');
      }),
      TextButton(onPressed: () => setState(() => _share = null), child: const Text('Kode lain')),
    ]);
  }
}

/// Layar kamera untuk QR rutinitas. QR lain, misalnya QR check-in, ditolak dengan keterangan.
class _ScanCode extends StatefulWidget {
  const _ScanCode(this.camera);
  final Widget Function(ValueChanged<String> onCode) camera;
  @override
  State<_ScanCode> createState() => _ScanCodeState();
}

class _ScanCodeState extends State<_ScanCode> {
  bool _wrong = false, _done = false;
  void _seen(String raw) {
    if (_done) return;
    final c = codeFromQr(raw);
    if (c == null) {
      if (!_wrong) setState(() => _wrong = true);
      return;
    }
    _done = true;
    Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan QR rutinitas')),
    body: Column(
      children: [
        Expanded(child: widget.camera(_seen)),
        Padding(
          padding: const EdgeInsets.all(16),
          child: _wrong
              ? const Note(
                  'Ini bukan QR rutinitas. Minta teman membuka Kirim ke teman di rutinitasnya.',
                  mood: Mood.bad,
                )
              : const Muted('Arahkan kamera ke QR di ponsel teman.', center: true),
        ),
      ],
    ),
  );
}

class RoutineEditor extends StatefulWidget {
  const RoutineEditor(this.routine, {super.key, this.onSave});
  final Routine? routine;

  /// Diisi bila coach menyusun rutinitas untuk member. Foldernya ditentukan server.
  final Future<void> Function(Routine r)? onSave;
  @override
  State<RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends State<RoutineEditor> {
  late final _name = TextEditingController(text: widget.routine?.name);
  late final _folder = TextEditingController(text: widget.routine?.folder ?? 'Mandiri');
  late final _days = {...?widget.routine?.days};
  late final _items = [
    for (final x in widget.routine?.items ?? <RoutineItem>[]) RoutineItem(x.exercise, x.sets, x.reps, x.rest),
  ];
  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    super.dispose();
  }

  Widget _step(String label, int v, int by, int lo, int hi, ValueChanged<int> set) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Kurangi $label',
        onPressed: v <= lo ? null : () => setState(() => set((v - by).clamp(lo, hi))),
        icon: const Icon(Icons.remove),
      ),
      Text('$v $label', style: Theme.of(context).textTheme.titleSmall),
      IconButton(
        tooltip: 'Tambah $label',
        onPressed: v >= hi ? null : () => setState(() => set((v + by).clamp(lo, hi))),
        icon: const Icon(Icons.add),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = s.coach;
    return Scaffold(
      appBar: AppBar(title: Text(widget.routine == null ? 'Buat rutinitas' : 'Ubah rutinitas')),
      body: PageList(
        children: [
          TextField(
            controller: _name,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Nama', counterText: ''),
          ),
          if (widget.onSave == null)
            TextField(
              controller: _folder,
              maxLength: 20,
              decoration: const InputDecoration(labelText: 'Folder', counterText: ''),
            ),
          const Muted('Hari latihan'),
          Wrap(
            spacing: 6,
            children: [
              for (var d = 0; d < 7; d++)
                FilterChip(
                  label: Text(hari[d]),
                  selected: _days.contains(d),
                  onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
                ),
            ],
          ),
          for (final (i, x) in _items.indexed)
            Panel(
              title: x.exercise,
              action: Row(
                children: [
                  IconButton(
                    tooltip: 'Pindah ${x.exercise} ke atas',
                    onPressed: i == 0 ? null : () => setState(() => _items.insert(i - 1, _items.removeAt(i))),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Hapus ${x.exercise}',
                    onPressed: () => setState(() => _items.removeAt(i)),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              children: [
                Wrap(
                  children: [
                    _step('set', x.sets, 1, 1, 20, (v) => x.sets = v),
                    switch (c.find(x.exercise)?.unit) {
                      'detik' => _step('detik', x.reps, 5, 5, 3600, (v) => x.reps = v),
                      'menit' => _step('menit', x.reps, 5, 5, 300, (v) => x.reps = v),
                      _ => _step('rep', x.reps, 1, 1, 100, (v) => x.reps = v),
                    },
                  ],
                ),
              ],
            ),
          OutlinedButton.icon(
            onPressed: _items.length >= 40
                ? null
                : () async {
                    final e = await pickExercise(context);
                    if (e != null) {
                      setState(
                        () => _items.add(
                          RoutineItem(
                            e.name,
                            e.cardio ? 1 : 3,
                            e.cardio
                                ? 20
                                : e.unit == 'detik'
                                ? 30
                                : s.prefs.targetReps,
                          ),
                        ),
                      );
                    }
                  },
            icon: const Icon(Icons.add),
            label: const Text('Tambah gerakan'),
          ),
          BusyButton('Simpan', () async {
            final n = _name.text.trim(), f = _folder.text.trim();
            if (n.isEmpty || _items.isEmpty) return toast(context, 'Isi nama dan minimal satu gerakan.');
            final r = Routine(
              id: widget.routine?.id ?? uuid(),
              name: n,
              folder: f.isEmpty ? 'Mandiri' : f,
              days: _days.toList()..sort(),
              items: _items,
            );
            await (widget.onSave?.call(r) ?? s.put('routine', r.id, r.toJson()));
            if (context.mounted) Navigator.pop(context);
          }),
        ],
      ),
    );
  }
}
