import 'package:material_ui/material_ui.dart';

import '../calendar/common.dart';
import '../calendar/staff.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../screens/logger.dart';
import '../screens/training.dart';
import '../training/figures.dart';
import '../training/models.dart';
import 'common.dart';
import 'shell.dart';

/// Data member dimuat dulu, supaya saran beban dan riwayatnya milik member yang sedang dilatih.
Future<void> _resume(BuildContext context) async {
  final s = AppState.read(context), id = s.trainee?.$1;
  if (id == null) return;
  if (s.viewing?.id != id) s.view(await s.trainingOf(id));
  if (context.mounted) openLogger(context);
}

class _Running extends StatelessWidget {
  const _Running();
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), w = s.active, t = s.trainee;
    if (w == null || t == null) return const SizedBox();
    return Panel(
      title: 'Sesi berjalan',
      color: context.tone.warnBg,
      children: [
        Text('${t.$2} · ${w.name}, mulai ${jam(w.start)}'),
        BusyButton('Lanjutkan', () => _resume(context)),
        TextButton(
          onPressed: () async {
            if (await confirm(
              context,
              'Buang sesi ini?',
              'Set yang sudah dicentang tidak disimpan.',
              yes: 'Buang',
              danger: true,
            )) {
              s.discardWorkout();
            }
          },
          child: const Text('Buang sesi'),
        ),
      ],
    );
  }
}

void _open(BuildContext context, Map x, Future<void> Function() reload) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CoachMemberPage(x['id']))).then((_) => reload());

int? _away(Map x) => x['lastVisit'] == null ? null : daysBetween(DateTime.parse(x['lastVisit']), now());

class CoachHome extends StatelessWidget {
  const CoachHome({super.key});
  @override
  Widget build(BuildContext context) => Loaded(
    (s) async {
      final r = await Future.wait([
        s.ask('GET', '/coach/members'),
        s.ask('GET', '/calendar?${rangeQuery(dayOf(now()), dayOf(now()))}'),
        s.ask('GET', '/ratings'),
      ]);
      return {'members': r[0], 'events': r[1], 'rating': (r[2]['coaches'] as List).firstOrNull, 'days': r[2]['days']};
    },
    (context, data, reload) {
      final l = data['members'] as List, events = data['events'] as List;
      final inside = l.where((x) => x['insideSince'] != null).toList();
      final away = l.where((x) => x['active'] == true && x['insideSince'] == null && (_away(x) ?? 99) >= 7).toList();
      return PageList(
        onRefresh: reload,
        children: [
          HeroCard(
            children: [
              Text('Halo, ${AppState.of(context).me['name']}'),
              Text('${inside.length} sedang di gym', style: context.text.displaySmall?.copyWith(color: Colors.white)),
              StatRow([
                ('${l.length}', 'member didampingi'),
                ('${l.where((x) => x['allowed'] == true).length}', 'mengizinkan'),
                ('${away.length}', 'lama tidak datang'),
              ], onDark: true),
              if (data['rating'] case final Map x)
                Text('Nilai dari member ${ang(x['avg'], 1)} dari 5, ${x['n']} penilaian dalam ${data['days']} hari'),
            ],
          ),
          if (AppState.of(context).active != null) const _Running(),
          Panel(
            title: 'Jadwal hari ini',
            action: TextButton(onPressed: () => StaffShell.go(context, 'kalender'), child: const Text('Kalender')),
            children: [
              Lines([
                for (final e in events)
                  Line(
                    '${jam(startOf(e))} ${e['name']}',
                    '${e['branch']}${e['kind'] == 'class' ? ' · ${e['taken']} peserta' : ''}',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => EventPage(e['id'])),
                    ).then((_) => reload()),
                  ),
              ], empty: 'Tidak ada jadwal hari ini.'),
            ],
          ),
          if (l.isEmpty) const Note('Belum ada member yang ditugaskan ke Anda. Admin memilih coach di halaman member.'),
          Panel(
            title: 'Sedang di gym',
            children: [
              Lines([
                for (final x in inside)
                  PersonLine(
                    '${x['name']}',
                    'Masuk pukul ${jam(DateTime.parse(x['insideSince']).toLocal())}',
                    pills: [if (x['allowed'] != true) const Pill('Belum mengizinkan', Mood.warn)],
                    onTap: () => _open(context, x, reload),
                  ),
              ], empty: 'Belum ada member Anda yang check-in.'),
            ],
          ),
          if (away.isNotEmpty)
            Panel(
              title: 'Perlu disapa',
              children: [
                const Muted('Tidak datang 7 hari atau lebih, padahal membership-nya masih aktif.'),
                Lines([
                  for (final x in away)
                    PersonLine(
                      '${x['name']}',
                      _away(x) == null ? 'Belum pernah datang' : 'Terakhir datang ${_away(x)} hari lalu',
                      onTap: () => _open(context, x, reload),
                    ),
                ]),
              ],
            ),
          OutlinedButton(
            onPressed: () => StaffShell.go(context, 'dampingi'),
            child: const Text('Lihat semua member saya'),
          ),
        ],
      );
    },
  );
}

class CoachMembers extends StatefulWidget {
  const CoachMembers({super.key});
  @override
  State<CoachMembers> createState() => _CoachMembersState();
}

class _CoachMembersState extends State<CoachMembers> {
  String _q = '';
  @override
  Widget build(BuildContext context) => Loaded((s) => s.ask('GET', '/coach/members'), (context, d, reload) {
    final l = (d as List).where((x) => '${x['name']} ${x['code']}'.toLowerCase().contains(_q)).toList();
    return PageList(
      onRefresh: reload,
      children: [
        TextField(
          decoration: const InputDecoration(labelText: 'Cari member', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
        ),
        Panel(
          children: [
            Lines([
              for (final x in l)
                PersonLine(
                  '${x['name']}',
                  '${x['code']} · ${x['branch']}',
                  pills: [
                    x['active'] == true
                        ? Pill('Sampai ${tglIso(x['until'])}', Mood.good)
                        : const Pill('Tidak aktif', Mood.bad),
                    if (x['insideSince'] != null) const Pill('Di gym'),
                    if (x['allowed'] != true) const Pill('Belum mengizinkan', Mood.warn),
                  ],
                  onTap: () => _open(context, x, reload),
                ),
            ], empty: d.isEmpty ? 'Belum ada member yang ditugaskan ke Anda.' : 'Tidak ditemukan.'),
          ],
        ),
      ],
    );
  });
}

class CoachMemberPage extends StatelessWidget {
  const CoachMemberPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Member saya')),
    body: Loaded((s) => s.trainingOf(id), (context, d, reload) => _Member(d, reload)),
  );
}

class _Member extends StatelessWidget {
  const _Member(this.d, this.reload);
  final Map<String, dynamic> d;
  final Future<void> Function() reload;
  String get _id => d['member']['id'];

  Future<void> _push(BuildContext context, Widget w) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => w)).then((_) => reload());

  Future<void> _routine(BuildContext context, Routine? r) {
    final s = AppState.read(context)..view(d);
    return _push(
      context,
      RoutineEditor(r, onSave: (x) => s.ask('PUT', '/coach/members/$_id/routines/${x.id}', x.toJson())),
    );
  }

  Future<void> _session(BuildContext context, Workout w) async {
    final s = AppState.read(context);
    if (s.active != null) return toast(context, 'Selesaikan sesi yang sedang berjalan dulu.');
    s
      ..view(d)
      ..startSession(w);
    await _push(context, const LoggerScreen());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), m = d['member'] as Map, q = d['quota'] as Map, ok = d['allowed'] == true;
    final head = [
      HeroCard(
        children: [
          Text('${m['name']}', style: context.text.headlineMedium?.copyWith(color: Colors.white)),
          Text(d['active'] == true ? 'Membership sampai ${tglIso(d['until'])}' : 'Membership tidak aktif'),
          StatRow([
            ('${q['pt']}', 'sesi PT'),
            ('${q['free']}', 'sesi gratis'),
            ('${q['class']}', 'kelas'),
          ], onDark: true),
        ],
      ),
      if (s.active != null) const _Running(),
      OutlinedButton.icon(
        onPressed: () => bookPtFor(context, m).then((_) => reload()),
        icon: const Icon(Icons.event_available_outlined),
        label: const Text('Jadwalkan sesi PT'),
      ),
    ];
    if (!ok) {
      return PageList(
        onRefresh: reload,
        children: [
          ...head,
          const Note(
            'Member belum mengizinkan coach melihat catatan latihannya. Minta member membuka Profil, Izin data pribadi, lalu mengaktifkan "Coach boleh melihat latihan".',
          ),
          BusyButton('Cek lagi', reload, outlined: true),
        ],
      );
    }
    // Dihitung dari data halaman ini, bukan dari member yang terakhir dibuka di layar lain.
    final v = Viewed(
      _id,
      m['name'],
      Prefs({...?d['prefs']}),
      [for (final x in d['workouts']) Workout.fromJson(x['id'], x['data'])],
      [...s.library.exercises, for (final x in d['exercises']) Exercise.custom(x['id'], x['data'])],
      {
        for (final x in d['equipment'])
          if (x['branchId'] == m['branch_id']) x['equipment'],
      },
    );
    final c = v.coach, rec = c.recovery();
    final routines = [for (final x in d['routines']) Routine.fromJson(x['id'], x['data'])]
      ..sort((a, b) => a.folder == b.folder ? a.name.compareTo(b.name) : (a.folder == 'Coach' ? -1 : 1));
    final weights = [
      for (final x in (d['measures'] as List).reversed)
        if (x['data']['weight'] != null) x['data'],
    ];
    final cond = (d['condition'] as Map?)?['in'] as Map?;
    return PageList(
      onRefresh: reload,
      children: [
        ...head,
        if (s.active == null)
          FilledButton.icon(
            onPressed: () async {
              s.view(d);
              final w = await sheet<Workout>(context, (_) => _StartSheet(routines));
              if (w != null && context.mounted) await _session(context, w);
            },
            icon: const Icon(Icons.play_arrow),
            label: const Text('Mulai sesi'),
          ),
        Panel(
          title: 'Kondisi hari ini',
          children: [
            if (d['health'] != true)
              const Muted('Member tidak membagikan data kondisi badan.')
            else if (cond == null)
              const Muted('Belum diisi member saat check-in.')
            else ...[
              StatRow([
                (cond['energy'] == null ? '-' : '${cond['energy']} dari 5', 'energi'),
                (cond['sleepHours'] == null ? '-' : '${kgText(cond['sleepHours'])} jam', 'tidur'),
              ]),
              if (cond['pain'] != null) Note('Nyeri: ${cond['pain']}'),
            ],
            if (v.prefs.injury.isNotEmpty)
              Note('Pernah cedera: ${v.prefs.injury.join(', ')}. Gerakan yang membebaninya tidak disarankan.'),
            Muted('Tujuan: ${goals[v.prefs.goal]} · ${levels[v.prefs.level]}'),
          ],
        ),
        Panel(
          title: 'Program',
          children: [
            Lines([
              for (final r in routines)
                Line(
                  r.name,
                  '${r.folder == 'Coach' ? 'Dari coach' : 'Buatan member'} · ${r.items.length} gerakan${r.days.isEmpty ? '' : ' · ${r.days.map((d) => hari[d]).join(', ')}'}',
                  trailing: r.folder != 'Coach'
                      ? null
                      : PopupMenuButton<String>(
                          tooltip: 'Pilihan ${r.name}',
                          onSelected: (x) async {
                            if (x == 'ubah') return _routine(context, r);
                            if (!await confirm(
                              context,
                              'Hapus ${r.name}?',
                              'Rutinitas ini hilang dari ponsel member. Riwayat latihannya tetap ada.',
                              yes: 'Hapus',
                              danger: true,
                            )) {
                              return;
                            }
                            try {
                              await s.ask('DELETE', '/coach/members/$_id/routines/${r.id}');
                            } catch (e) {
                              if (context.mounted) toast(context, '$e');
                            }
                            await reload();
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'ubah', child: Text('Ubah')),
                            PopupMenuItem(value: 'hapus', child: Text('Hapus')),
                          ],
                        ),
                ),
            ], empty: 'Belum ada rutinitas.'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () async {
                    final n = await sheet<int>(context, (_) => _PlanSheet(v));
                    if (n == null || !context.mounted) return;
                    toast(context, '$n rutinitas dikirim ke member');
                    await reload();
                  },
                  child: const Text('Susun otomatis'),
                ),
                OutlinedButton(onPressed: () => _routine(context, null), child: const Text('Buat sendiri')),
              ],
            ),
          ],
        ),
        Panel(
          title: 'Pemulihan otot',
          children: [
            BodyMap(rec, onTap: (x) => toast(context, '$x pulih ${rec[x]}%')),
            Muted('${rec.values.where((x) => x >= 80).length} dari ${rec.length} otot siap dilatih.'),
          ],
        ),
        if (weights.isNotEmpty)
          Panel(
            title: 'Berat badan',
            children: [
              Chart([
                for (final x in weights)
                  ChartPoint(
                    tgl(DateTime.parse(x['on'])),
                    (x['weight'] as num).toDouble(),
                    '${tgl(DateTime.parse(x['on']))}: ${kgText(x['weight'])} kg',
                  ),
              ], format: (x) => '${kgText(x)} kg'),
            ],
          ),
        Panel(
          title: 'Latihan terakhir',
          children: [
            Lines([
              for (final w in c.workouts.take(10))
                Line(
                  w.name,
                  '${tgl(w.start, year: true)} · ${w.minutes} menit · ${ang(w.volume)} kg${w.coach == null ? '' : ' · ${w.coach}'}',
                  onTap: () {
                    s.view(d);
                    openWorkout(context, w);
                  },
                ),
            ], empty: 'Belum ada latihan yang dicatat.'),
          ],
        ),
      ],
    );
  }
}

class _StartSheet extends StatelessWidget {
  const _StartSheet(this.routines);
  final List<Routine> routines;
  @override
  Widget build(BuildContext context) {
    final c = AppState.of(context).coach;
    return SheetBody('Mulai sesi', [
      const Muted('Beban disarankan dari latihan terakhir member. Hasilnya langsung masuk ke ponsel member.'),
      Lines([
        for (final r in routines)
          Line(
            r.name,
            '${r.items.length} gerakan, sekitar ${c.minutesOf(r)} menit',
            onTap: () => Navigator.pop(context, c.start(r.name, r.items)),
          ),
      ], empty: 'Belum ada rutinitas.'),
      OutlinedButton(
        onPressed: () async {
          final w = await sheet<Workout>(context, (_) => const QuickSheet());
          if (w != null && context.mounted) Navigator.pop(context, w);
        },
        child: const Text('Latihan cepat'),
      ),
      OutlinedButton(
        onPressed: () => Navigator.pop(context, c.start('Sesi bebas', [])),
        child: const Text('Catat bebas'),
      ),
    ]);
  }
}

/// Rutinitas dari tujuan, pengalaman, cedera, dan alat member. Semuanya bisa diubah setelah dikirim.
class _PlanSheet extends StatefulWidget {
  const _PlanSheet(this.v);
  final Viewed v;
  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  int _days = 3, _min = 60;
  late List<Routine> _plan = _make();
  List<Routine> _make() => widget.v.coach.composePlan(days: _days, minutes: _min);
  @override
  Widget build(BuildContext context) => SheetBody('Susun otomatis', [
    Muted('Disesuaikan dengan tujuan, pengalaman, cedera, dan alat di cabang ${widget.v.name}.'),
    const Muted('Hari latihan per minggu'),
    Choice(const {2: '2', 3: '3', 4: '4', 5: '5'}, _days, (v) {
      _days = v;
      setState(() => _plan = _make());
    }),
    Choice(const {30: '30 menit', 45: '45 menit', 60: '60 menit', 75: '75 menit'}, _min, (v) {
      _min = v;
      setState(() => _plan = _make());
    }),
    for (final r in _plan)
      Panel(
        title: '${hari[r.days.first]}, ${r.name}',
        children: [Muted(r.items.map((x) => '${x.exercise} ${x.sets}×${x.reps}').join('\n'))],
      ),
    // Id rutinitas tetap sama selama lembar terbuka, jadi mengirim ulang setelah gagal tidak membuat salinan.
    BusyButton(
      'Kirim ke member',
      _plan.any((r) => r.items.isEmpty)
          ? null
          : () async {
              final s = AppState.read(context);
              for (final r in _plan) {
                await s.ask('PUT', '/coach/members/${widget.v.id}/routines/${r.id}', r.toJson());
              }
              if (context.mounted) Navigator.pop(context, _plan.length);
            },
    ),
  ]);
}
