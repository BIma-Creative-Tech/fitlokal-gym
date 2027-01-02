import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../training/figures.dart';
import '../training/logic.dart';
import '../training/models.dart';
import 'compare.dart';
import 'exercise.dart';

void openLogger(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LoggerScreen()));
void openWorkout(BuildContext context, Workout w, {bool fresh = false}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => WorkoutScreen(w.id, fresh: fresh)));

void startRoutine(BuildContext context, Routine r) {
  final s = AppState.of(context), plan = s.prefs.plan;
  final week = plan == null || r.folder != Coach.planFolder ? null : Coach.currentWeek(plan);
  beginWorkout(context, s.coach.start(r.name, r.items, week: week));
}

/// Belum check-in berarti latihan dicatat sebagai latihan di luar gym, setelah member memilihnya.
Future<void> beginWorkout(BuildContext context, Workout w) async {
  final s = AppState.of(context);
  if (s.active != null) return openLogger(context);
  if (s.openVisit == null) {
    final ok = await confirm(
      context,
      'Anda belum check-in',
      'Check-in dulu bila sedang di gym. Lanjut tanpa check-in berarti dicatat sebagai latihan di luar gym.',
      yes: 'Di luar gym',
    );
    if (!ok || !context.mounted) return;
    w.outside = true;
  }
  s.startWorkout(w);
  openLogger(context);
}

class LoggerScreen extends StatefulWidget {
  const LoggerScreen({super.key});
  @override
  State<LoggerScreen> createState() => _LoggerScreenState();
}

class _LoggerScreenState extends State<LoggerScreen> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  @override
  void initState() {
    super.initState();
    _t.isActive;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), w = s.active;
    if (w == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Sesi sudah selesai.')),
      );
    }
    final sets = [for (final x in w.items) ...x.sets], done = sets.where((x) => x.done).length;
    final vol = w.items
        .where((x) => x.unit == 'repetisi')
        .fold(0.0, (a, x) => a + x.work.where((q) => q.done).fold(0.0, (b, q) => b + q.kg * q.reps));
    return Scaffold(
      appBar: AppBar(
        title: Text(w.name),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: Text(durasi(now().difference(w.start).inSeconds), style: context.text.headlineSmall),
          ),
        ],
      ),
      bottomNavigationBar: _saving
          ? const LinearProgressIndicator()
          : s.restLeft > 0
          ? const _RestBar()
          : null,
      body: AbsorbPointer(
        absorbing: _saving,
        child: PageList(
          children: [
            HeroCard(
              children: [
                StatRow([('$done dari ${sets.length}', 'set'), (ang(vol), 'kg volume')], onDark: true),
                LinearProgressIndicator(
                  value: sets.isEmpty ? 0 : done / sets.length,
                  color: context.tone.accent,
                  backgroundColor: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
                Text(
                  '${s.trainee == null ? '' : '${s.trainee!.$2} · '}${w.outside ? 'Di luar gym' : 'Di gym'}${w.light ? ' · latihan ringan' : ''}',
                ),
              ],
            ),
            for (final (i, x) in w.items.indexed) _ItemCard(x, i, key: ObjectKey(x)),
            OutlinedButton.icon(
              onPressed: w.items.length >= 40
                  ? null
                  : () async {
                      final e = await pickExercise(context);
                      if (e == null) return;
                      w.items.add(s.coach.item(e.name, sets: e.cardio ? 1 : 3, light: w.light));
                      s.saveActive();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tambah gerakan'),
            ),
            FilledButton(
              onPressed: done == 0 ? null : () => _finish(sets.length - done),
              child: const Text('Selesai latihan'),
            ),
            TextButton(
              onPressed: () async {
                if (!await confirm(
                      context,
                      'Buang latihan ini?',
                      'Set yang sudah dicentang tidak disimpan.',
                      yes: 'Buang',
                      danger: true,
                    ) ||
                    !context.mounted) {
                  return;
                }
                Navigator.pop(context);
                s.discardWorkout();
              },
              child: const Text('Buang latihan'),
            ),
          ],
        ),
      ),
    );
  }

  bool _saving = false;
  Future<void> _finish(int left) async {
    final s = AppState.of(context), nav = Navigator.of(context);
    if (left > 0 &&
        !await confirm(
          context,
          'Selesai sekarang?',
          '$left set belum dicentang dan tidak ikut disimpan.',
          yes: 'Selesai',
        )) {
      return;
    }
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    final Workout? w;
    try {
      w = await s.finishWorkout();
    } on ApiError catch (e) {
      if (mounted) toast(context, '${e.message} Sesi ini tetap tersimpan di ponsel, coba lagi.');
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    // Layar yang sudah ditinggalkan tidak boleh mengganti layar lain.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (w == null) {
      toast(context, 'Isi jumlah repetisi di set yang dicentang.');
      return;
    }
    unawaited(nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => WorkoutScreen(w!.id, fresh: true))));
  }
}

class _RestBar extends StatelessWidget {
  const _RestBar();
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    final style = TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(56, 48));
    return Material(
      color: context.tone.hero,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Istirahat ${durasi(s.restLeft)}',
                  style: context.text.headlineSmall?.copyWith(color: Colors.white),
                ),
              ),
              TextButton(style: style, onPressed: () => s.rest(s.restLeft - 15), child: const Text('−15')),
              TextButton(style: style, onPressed: () => s.rest(s.restLeft + 15), child: const Text('+15')),
              TextButton(style: style, onPressed: () => s.rest(0), child: const Text('Lewati')),
            ],
          ),
        ),
      ),
    );
  }
}

const _types = {'N': 'Set kerja', 'P': 'Pemanasan', 'D': 'Drop set', 'G': 'Sampai gagal'};

class _ItemCard extends StatelessWidget {
  const _ItemCard(this.x, this.i, {super.key});
  final WorkItem x;
  final int i;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = s.coach, e = c.find(x.exercise), w = s.active!;
    final last = c.history(x.exercise).firstOrNull?.$2.work.toList() ?? [];
    final kg = e?.weighted ?? x.unit == 'repetisi', rir = s.prefs.rir && x.unit == 'repetisi';
    var no = 0;
    return Panel(
      children: [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: Line(
                x.exercise,
                e == null || e.cardio ? 'Kardio' : '${e.muscle} · ${e.equipment}',
                leading: MoveFigure(e?.pattern ?? ''),
              ),
            ),
            IconButton(
              tooltip: 'Pilihan ${x.exercise}',
              icon: const Icon(Icons.more_vert),
              onPressed: () => sheet(context, (_) => _ItemMenu(x)),
            ),
          ],
        ),
        if (x.why != null) Muted('Saran: ${x.why}.'),
        if (x.note != null) Muted('Catatan: ${x.note}'),
        Row(
          spacing: 8,
          children: [
            const SizedBox(width: 40, child: Muted('Set')),
            const Expanded(child: Muted('Terakhir')),
            if (kg) const Expanded(child: Muted('kg')),
            Expanded(
              child: Muted(
                x.unit == 'repetisi'
                    ? 'Rep'
                    : x.unit == 'detik'
                    ? 'Detik'
                    : 'Menit',
              ),
            ),
            if (rir) const SizedBox(width: 46, child: Muted('RIR')),
            const SizedBox(width: 44),
          ],
        ),
        for (final r in x.sets)
          _SetLine(
            x: x,
            r: r,
            label: r.type == 'P' ? 'P' : '${++no}${r.type == 'N' ? '' : r.type}',
            last: r.work && no <= last.length ? setText(last[no - 1], 'repetisi') : '-',
            kg: kg,
            rir: rir,
            key: ObjectKey(r),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: x.sets.length >= 40
                  ? null
                  : () {
                      final p = x.sets.lastOrNull;
                      x.sets.add(SetRow(kg: p?.kg ?? 0, reps: p?.reps ?? 10));
                      s.saveActive();
                    },
              child: const Text('Tambah set'),
            ),
            if (x.sets.length > 1)
              TextButton(
                onPressed: () {
                  x.sets.removeLast();
                  s.saveActive();
                },
                child: const Text('Hapus set terakhir'),
              ),
          ],
        ),
        if (x.superset && i < w.items.length - 1)
          Muted('Superset: lanjut ke ${w.items[i + 1].exercise} tanpa istirahat.'),
      ],
    );
  }
}

class _SetLine extends StatefulWidget {
  const _SetLine({
    super.key,
    required this.x,
    required this.r,
    required this.label,
    required this.last,
    required this.kg,
    required this.rir,
  });
  final WorkItem x;
  final SetRow r;
  final String label, last;
  final bool kg, rir;
  @override
  State<_SetLine> createState() => _SetLineState();
}

class _SetLineState extends State<_SetLine> {
  late final _kg = TextEditingController(text: kgText(widget.r.kg));
  late final _reps = TextEditingController(text: '${widget.r.reps}');
  late final _rir = TextEditingController(text: '${widget.r.rir ?? ''}');
  @override
  void dispose() {
    for (final c in [_kg, _reps, _rir]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController c, String label, ValueChanged<String> set, {bool dec = false}) => TextField(
    controller: c,
    textAlign: TextAlign.center,
    keyboardType: TextInputType.numberWithOptions(decimal: dec),
    onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
    onChanged: (v) {
      set(v);
      AppState.of(context).saveActive();
    },
    style: context.text.titleMedium,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
      hintText: label,
      fillColor: widget.r.done ? context.tone.goodBg : Theme.of(context).colorScheme.surface,
    ),
  );

  void _check() {
    final s = AppState.of(context), r = widget.r;
    if (!r.done && r.reps <= 0) return toast(context, 'Isi jumlah ${widget.x.unit} dulu.');
    r.done = !r.done;
    s.saveActive();
    FocusScope.of(context).unfocus();
    if (r.done && s.prefs.autoRest && !widget.x.superset && widget.x.rest > 0 && r.type != 'P') s.rest(widget.x.rest);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r, s = AppState.of(context);
    return Row(
      spacing: 8,
      children: [
        SizedBox(
          width: 40,
          child: PopupMenuButton<String>(
            tooltip: 'Jenis set: ${_types[r.type]}',
            padding: EdgeInsets.zero,
            onSelected: (v) {
              r.type = v;
              s.saveActive();
            },
            itemBuilder: (_) => [for (final e in _types.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: r.type == 'N' ? context.tone.soft : context.tone.warnBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(widget.label, style: context.text.titleSmall),
            ),
          ),
        ),
        Expanded(child: Muted(widget.last)),
        if (widget.kg)
          Expanded(child: _field(_kg, 'kg', (v) => r.kg = (parseNum(v) ?? 0).clamp(0, 600).toDouble(), dec: true)),
        Expanded(child: _field(_reps, '0', (v) => r.reps = (int.tryParse(v) ?? 0).clamp(0, 3600))),
        if (widget.rir) SizedBox(width: 46, child: _field(_rir, '-', (v) => r.rir = int.tryParse(v)?.clamp(0, 10))),
        SizedBox(
          width: 44,
          height: 44,
          child: IconButton.filled(
            tooltip: r.done ? 'Batalkan set ${widget.label}' : 'Set ${widget.label} selesai',
            isSelected: r.done,
            style: IconButton.styleFrom(
              backgroundColor: r.done ? context.tone.green : context.tone.soft,
              foregroundColor: r.done ? Colors.white : context.tone.muted,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _check,
            icon: const Icon(Icons.check),
          ),
        ),
      ],
    );
  }
}

class _ItemMenu extends StatefulWidget {
  const _ItemMenu(this.x);
  final WorkItem x;
  @override
  State<_ItemMenu> createState() => _ItemMenuState();
}

class _ItemMenuState extends State<_ItemMenu> {
  late final _note = TextEditingController(text: widget.x.note);
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), x = widget.x, c = s.coach, e = c.find(x.exercise), w = s.active;
    if (w == null) return const SizedBox();
    final i = w.items.indexOf(x), kg = x.work.fold(0.0, (a, r) => r.kg > a ? r.kg : a);
    void act(VoidCallback f) {
      Navigator.pop(context);
      f();
      s.saveActive();
    }

    return SheetBody(x.exercise, [
      if (e != null && !e.cardio) ...[
        Line('Cara dan riwayat', 'Lihat gerakan ini', onTap: () => openExercise(context, e.name)),
        Line(
          'Ganti gerakan',
          'Gerakan lain untuk otot yang sama',
          onTap: () async {
            final r = await sheet<Exercise>(
              context,
              (b) => SheetBody('Ganti ${e.name}', [
                for (final y in replacements(c, e).take(8)) ExerciseLine(y, onTap: () => Navigator.pop(b, y)),
              ]),
            );
            if (r == null || !context.mounted) return;
            act(() {
              final left = x.work.where((q) => !q.done).length;
              final y = c.item(r.name, sets: left.clamp(1, 20), light: w.light)..superset = x.superset;
              if (!x.sets.any((q) => q.done)) {
                w.items[i] = y;
              } else {
                // Set yang sudah dikerjakan tetap tercatat di gerakan lama.
                x.sets.removeWhere((q) => !q.done);
                x.superset = false;
                w.items.insert(i + 1, y);
              }
            });
          },
        ),
      ],
      if (e != null && e.weighted && kg > 0)
        Line(
          'Tambah pemanasan',
          'Tiga set dari 40%, 60%, dan 80% beban kerja',
          onTap: () => act(() {
            x.sets.removeWhere((r) => r.type == 'P' && !r.done);
            x.sets.insertAll(0, Coach.warmup(kg, e.stepKg));
          }),
        ),
      if (e != null && ['Barbell', 'Smith machine'].contains(e.equipment))
        Line('Hitung piringan', 'Piringan untuk setiap sisi', onTap: () => sheet(context, (_) => PlateSheet(kg))),
      if (i < w.items.length - 1)
        Line(
          x.superset ? 'Lepas superset' : 'Jadikan superset',
          'Digabung dengan gerakan berikutnya',
          onTap: () => act(() => x.superset = !x.superset),
        ),
      if (i > 0)
        Line(
          'Pindah ke atas',
          'Ubah urutan gerakan',
          onTap: () => act(() => w.items.insert(i - 1, w.items.removeAt(i))),
        ),
      Line('Hapus dari latihan ini', 'Rutinitas tidak berubah', onTap: () => act(() => w.items.remove(x))),
      if (x.unit != 'menit')
        Pick(
          'Istirahat',
          {30: '30 detik', 60: '1 menit', 90: '1,5 menit', 120: '2 menit', 180: '3 menit', x.rest: durasi(x.rest)}
            ..addAll(const {30: '30 detik', 60: '1 menit', 90: '1,5 menit', 120: '2 menit', 180: '3 menit'}),
          x.rest,
          (v) {
            x.rest = v;
            s.saveActive();
          },
        ),
      TextField(
        controller: _note,
        maxLength: 120,
        decoration: const InputDecoration(labelText: 'Catatan gerakan', counterText: ''),
        onChanged: (v) {
          x.note = v.trim().isEmpty ? null : v.trim();
          s.saveActive();
        },
      ),
    ]);
  }
}

class PlateSheet extends StatefulWidget {
  const PlateSheet(this.kg, {super.key});
  final double kg;
  @override
  State<PlateSheet> createState() => _PlateSheetState();
}

class _PlateSheetState extends State<PlateSheet> {
  late double _kg = widget.kg, _bar = 20;
  @override
  Widget build(BuildContext context) {
    final p = Coach.plates(_kg, _bar);
    return SheetBody('Hitung piringan', [
      TextFormField(
        initialValue: kgText(_kg),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Beban total (kg)'),
        onChanged: (v) => setState(() => _kg = (parseNum(v) ?? 0).clamp(0, 600).toDouble()),
      ),
      const Muted('Berat barbell'),
      Choice({20.0: '20 kg', 15.0: '15 kg', 10.0: '10 kg'}, _bar, (v) => setState(() => _bar = v)),
      Panel(
        children: [
          if (_kg < _bar)
            const Text('Beban lebih ringan dari barbell. Pakai barbell yang lebih ringan atau dumbbell.')
          else ...[
            Text(
              'Setiap sisi: ${p.side.isEmpty ? 'kosong' : '${p.side.map(kgText).join(' + ')} kg'}',
              style: context.text.titleMedium,
            ),
            if (p.left > 0) Muted('Yang bisa dipasang ${kgText(_kg - p.left)} kg.'),
          ],
        ],
      ),
    ]);
  }
}

/// Rangkuman satu latihan. Setelah latihan selesai, rekor baru dan tombol simpan rutinitas ikut tampil.
class WorkoutScreen extends StatelessWidget {
  const WorkoutScreen(this.id, {super.key, this.fresh = false});
  final String id;
  final bool fresh;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = s.coach, w = c.workouts.where((x) => x.id == id).firstOrNull;
    if (w == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Latihan sudah dihapus.')),
      );
    }
    final pr = c.newRecords(w), m = <String, double>{};
    for (final x in w.items) {
      final e = c.find(x.exercise);
      if (e == null || e.cardio) continue;
      m[e.muscle] = (m[e.muscle] ?? 0) + x.work.length;
      for (final o in e.helpers) {
        m[o] = (m[o] ?? 0) + x.work.length / 2;
      }
    }
    final top = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      appBar: AppBar(title: Text(fresh ? 'Latihan selesai' : w.name)),
      body: PageList(
        children: [
          HeroCard(
            children: [
              Text('${w.name} · ${tgl(w.start, year: true)}'),
              Text('${ang(w.volume)} kg', style: context.text.displaySmall?.copyWith(color: Colors.white)),
              StatRow([
                ('${w.minutes}', 'menit'),
                ('${w.setCount}', 'set'),
                ('${pr.length}', 'rekor baru'),
              ], onDark: true),
              Text(
                '${w.outside ? 'Di luar gym' : 'Di gym'}${w.light ? ' · latihan ringan' : ''}${w.coach == null ? '' : ' · bersama ${w.coach}'}',
              ),
            ],
          ),
          if (pr.isNotEmpty)
            Panel(
              title: 'Rekor baru',
              children: [
                Lines([for (final p in pr) Line(p.exercise, p.text, trailing: const Pill('Rekor', Mood.good))]),
              ],
            ),
          Panel(
            title: 'Yang dilakukan',
            children: [
              Lines([
                for (final x in w.items)
                  Line(
                    x.exercise,
                    '${x.sets.map((r) => '${r.type == 'N' ? '' : '${r.type} '}${setText(r, x.unit)}').join(', ')}${x.note == null ? '' : '\n${x.note}'}',
                  ),
              ]),
            ],
          ),
          if (top.isNotEmpty)
            Panel(
              title: 'Otot yang dilatih',
              children: [
                HBars([for (final e in top) (e.key, e.value, '${ang(e.value, e.value % 1 == 0 ? 0 : 1)} set')]),
              ],
            ),
          if (WorkoutDiff.previous(c.workouts, w) case final p?)
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CompareScreen(newId: w.id, oldId: p.id),
                ),
              ),
              child: const Text('Bandingkan dengan latihan sebelumnya'),
            ),
          if (s.viewing == null) ...[
            BusyButton('Simpan sebagai rutinitas', () async {
              final r = Routine(
                id: uuid(),
                name: w.name,
                items: [
                  for (final x in w.items)
                    RoutineItem(
                      x.exercise,
                      x.work.length.clamp(1, 20),
                      x.sets.fold(1, (a, q) => q.reps > a ? q.reps : a),
                    ),
                ],
              );
              await s.put('routine', r.id, r.toJson());
              if (context.mounted) toast(context, 'Tersimpan di tab Rutinitas.');
            }, outlined: true),
            TextButton(
              onPressed: () async {
                if (!await confirm(
                      context,
                      'Hapus latihan ini?',
                      'Rekor dan grafik dihitung ulang tanpa latihan ini.',
                      yes: 'Hapus',
                      danger: true,
                    ) ||
                    !context.mounted) {
                  return;
                }
                Navigator.pop(context);
                await s.remove('workout', w.id);
              },
              child: const Text('Hapus latihan'),
            ),
          ],
        ],
      ),
    );
  }
}
