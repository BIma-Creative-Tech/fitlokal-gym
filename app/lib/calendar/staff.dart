import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../staff/common.dart';
import 'common.dart';

Future<T?> _open<T>(BuildContext context, Widget w) => Navigator.push<T>(context, MaterialPageRoute(builder: (_) => w));

/// Memesankan sesi PT. Dipakai di kalender dan di halaman member milik coach.
Future<void> bookPtFor(BuildContext context, Map member) async {
  final s = AppState.read(context);
  final r = await _open<Object>(
    context,
    PtScreen(
      'PT untuk ${'${member['name']}'.split(' ').first}',
      (v) => s.ask('POST', '/members/${member['id']}/pt', v),
      trainerId: s.me['role'] == 'trainer' ? s.me['id'] : null,
      days: 60,
      anyTime: true,
    ),
  );
  if (r == null || !context.mounted) return;
  toast(context, 'Sesi dijadwalkan. Member diberi tahu.');
  await showWarnings(context, r);
}

class StaffCalendar extends StatefulWidget {
  const StaffCalendar({super.key});
  @override
  State<StaffCalendar> createState() => _StaffCalendarState();
}

class _StaffCalendarState extends State<StaffCalendar> {
  DateTime _day = dayOf(gymNow());
  String? _branch;
  int _n = 0;

  Future<void> _class(BuildContext context, String kind) async {
    final s = AppState.read(context), r = await Future.wait([s.ask('GET', '/trainers'), s.ask('GET', '/rooms')]);
    if (!context.mounted) return;
    final saved = await sheet<Object>(context, (_) => EventForm(kind, _day, r[0], r[1]));
    if (saved is! Map || !context.mounted) return;
    final skipped = saved['skipped'] as List? ?? const [];
    toast(
      context,
      '${(saved['ids'] as List).length} jadwal dibuat${skipped.isEmpty ? '' : ', ${skipped.length} minggu dilewati'}',
    );
    setState(() => _n++);
    await showWarnings(context, saved);
  }

  Future<void> _pt(BuildContext context) async {
    final m = await sheet<Map>(context, (_) => const MemberPicker());
    if (m == null || !context.mounted) return;
    await bookPtFor(context, m);
    if (mounted) setState(() => _n++);
  }

  Future<void> _add(BuildContext context) async {
    if (AppState.read(context).me['role'] == 'trainer') return _pt(context);
    final k = await sheet<String>(
      context,
      (c) => SheetBody('Tambah jadwal', [
        for (final (k, t, d, i) in const [
          ('class', 'Kelas', 'Bisa berulang setiap minggu', Icons.groups_outlined),
          ('pt', 'Sesi PT', 'Untuk satu member', Icons.fitness_center),
          ('block', 'Tutup jadwal', 'Coach atau ruang tidak bisa dipesan', Icons.block),
        ])
          Line(t, d, leading: Icon(i), onTap: () => Navigator.pop(c, k)),
      ]),
    );
    if (k == null || !context.mounted) return;
    await guard(context, () => k == 'pt' ? _pt(context) : _class(context, k));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), m = mondayOf(_day), coach = s.me['role'] == 'trainer';
    return Loaded(
      key: ValueKey('${isoDay(m)} $_branch $_n'),
      (s) => s.ask('GET', '/calendar?${rangeQuery(m, addDays(m, 6))}${_branch == null ? '' : '&branchId=$_branch'}'),
      (context, d, reload) {
        final l = d as List, day = eventsOn(l, _day);
        return PageList(
          onRefresh: reload,
          children: [
            WeekBar(_day, (v) => setState(() => _day = v), marks: daysOf(l)),
            if (!coach && s.branches.length > 1)
              Choice<String?>(
                {null: 'Semua cabang', for (final b in s.branches) b['id'] as String: '${b['name']}'},
                _branch,
                (v) => setState(() => _branch = v),
              ),
            Row(
              spacing: 8,
              children: [
                Expanded(child: Text(hariTgl(_day), style: context.text.titleLarge)),
                FilledButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Tambah'),
                ),
              ],
            ),
            if (day.isEmpty) const Muted('Belum ada jadwal di hari ini.'),
            for (final e in day)
              EventCard(
                e,
                showBranch: coach || _branch == null && s.branches.length > 1,
                pills: [
                  if (e['kind'] == 'class') seats(e),
                  if (e['kind'] == 'pt' && endOf(e).isBefore(gymNow())) const Pill('Selesai'),
                ],
                onTap: e['leave'] == true ? null : () => _open<void>(context, EventPage(e['id'])).then((_) => reload()),
              ),
          ],
        );
      },
    );
  }
}

/// Membuat kelas atau menutup jadwal. Minggu yang bentrok disebutkan dulu, lalu bisa dilewati.
class EventForm extends StatefulWidget {
  const EventForm(this.kind, this.day, this.trainers, this.rooms, {super.key});
  final String kind;
  final DateTime day;
  final List trainers, rooms;
  @override
  State<EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<EventForm> {
  late String _branch = AppState.read(context).branches.first['id'];
  @override
  Widget build(BuildContext context) {
    final s = AppState.read(context), k = widget.kind == 'class';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (s.branches.length > 1)
          Pick<String>(
            'Cabang',
            {for (final b in s.branches) b['id']: '${b['name']}'},
            _branch,
            (v) => setState(() => _branch = v),
          ),
        FormSheet(
          key: ValueKey(_branch),
          k ? 'Kelas baru' : 'Tutup jadwal',
          [
            Field.text(
              'name',
              k ? 'Nama kelas' : 'Alasan',
              required: true,
              min: 2,
              caps: TextCapitalization.sentences,
              help: k ? null : 'Misalnya rapat atau perbaikan studio',
            ),
            Field.pick('trainerId', k ? 'Instruktur' : 'Coach', {
              null: k ? 'Pilih instruktur' : 'Tidak ada',
              for (final t in widget.trainers) t['id']: '${t['name']}',
            }),
            Field.pick('roomId', 'Ruang', {
              null: 'Tanpa ruang',
              for (final r in widget.rooms)
                if (r['branch_id'] == _branch && r['active'] == true) r['id']: '${r['name']}',
            }),
            Field.date('date', 'Tanggal', value: isoDay(widget.day), required: true),
            const Field.time('start', 'Jam mulai', required: true),
            const Field.count('minutes', 'Lama (menit)', value: 60, required: true),
            if (k) const Field.count('capacity', 'Jumlah tempat', value: 15, required: true),
            if (k)
              const Field.count(
                'weeks',
                'Diulang berapa minggu',
                value: 1,
                required: true,
                help: 'Isi 1 untuk sekali saja, paling banyak 26',
              ),
            if (k)
              const Field.check(
                'skip',
                'Lewati minggu yang bentrok',
                help: 'Bila tidak dicentang, Anda diberi tahu tanggal yang bentrok dan belum ada yang disimpan',
              ),
          ],
          (v) => s.ask('POST', '/events', {
            for (final e in v.entries)
              if (e.value != null) e.key: e.value,
            'kind': widget.kind,
            'branchId': _branch,
          }),
        ),
      ],
    );
  }
}

class EventPage extends StatelessWidget {
  const EventPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail jadwal')),
    body: Loaded((s) => s.ask('GET', '/events/$id'), (context, d, reload) => _Event(d, reload)),
  );
}

class _Event extends StatelessWidget {
  const _Event(this.e, this.reload);
  final Map e;
  final Future<void> Function() reload;

  Future<void> _edit(BuildContext context) async {
    final s = AppState.read(context), coach = s.me['role'] == 'trainer', k = e['kind'] == 'class';
    final r = coach ? const [[], []] : await Future.wait([s.ask('GET', '/trainers'), s.ask('GET', '/rooms')]);
    if (!context.mounted) return;
    final fields = [
      if (!coach && e['kind'] != 'pt')
        Field.text('name', 'Nama', value: e['name'], required: true, min: 2, caps: TextCapitalization.sentences),
      Field.date('date', 'Tanggal', value: isoDay(startOf(e)), required: true),
      Field.time('start', 'Jam mulai', value: jam(startOf(e)).replaceAll('.', ':'), required: true),
      Field.count('minutes', 'Lama (menit)', value: endOf(e).difference(startOf(e)).inMinutes, required: true),
      if (!coach && e['trainer_id'] != null)
        Field.pick('trainerId', 'Coach', {
          e['trainer_id']: '${e['trainer']}',
          for (final t in r[0]) t['id']: '${t['name']}',
        }, value: e['trainer_id']),
      if (!coach)
        Field.pick('roomId', 'Ruang', {
          null: 'Tanpa ruang',
          if (e['room_id'] != null) e['room_id']: '${e['room']}',
          for (final x in r[1])
            if (x['branch_id'] == e['branch_id'] && x['active'] == true) x['id']: '${x['name']}',
        }, value: e['room_id']),
      if (k) Field.count('capacity', 'Jumlah tempat', value: e['capacity'], required: true),
    ];
    final saved = await sheet<Object>(
      context,
      (_) => FormSheet('Ubah jadwal', fields, (v) async {
        final c = {
          for (final f in fields)
            if (v[f.key] != f.value) f.key: v[f.key],
        };
        return c.isEmpty ? true : await s.ask('PATCH', '/events/${e['id']}', c);
      }, top: [if (e['taken'] > 0) Muted('${e['taken']} peserta diberi tahu bila hari, jam, atau coach-nya berubah.')]),
    );
    if (saved == null || !context.mounted) return;
    final out = saved is Map ? saved['released'] as int? ?? 0 : 0;
    toast(
      context,
      out == 0 ? 'Jadwal diubah' : 'Jadwal diubah. $out peserta dilepas karena tidak bisa ikut di waktu baru.',
    );
    await showWarnings(context, saved);
    await reload();
  }

  Future<void> _cancel(BuildContext context) async {
    final s = AppState.read(context), nav = Navigator.of(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Batalkan jadwal',
        [
          const Field.text('reason', 'Alasan', required: true, min: 5, caps: TextCapitalization.sentences),
          if (e['series_id'] != null)
            const Field.check(
              'series',
              'Batalkan juga semua minggu berikutnya',
              help: 'Hanya jadwal dari seri yang sama',
            ),
        ],
        (v) => s.ask('POST', '/events/${e['id']}/cancel', v),
        yes: 'Batalkan jadwal',
        top: [
          if (e['taken'] > 0) Note('${e['taken']} peserta diberi tahu dengan alasan ini, dan semua kuotanya kembali.'),
        ],
      ),
    );
    if (r is! Map || !context.mounted) return;
    toast(context, '${r['cancelled']} jadwal dibatalkan');
    nav.pop();
  }

  Future<void> _addPerson(BuildContext context) async {
    final m = await sheet<Map>(context, (_) => const MemberPicker());
    if (m == null || !context.mounted) return;
    await AppState.read(context).ask('POST', '/events/${e['id']}/bookings', {'memberId': m['id']});
    if (context.mounted) toast(context, '${m['name']} ditambahkan');
    await reload();
  }

  Future<void> _remove(BuildContext context, Map p) async {
    final s = AppState.read(context), quota = quotaNames[p['quota_kind']];
    final late = quota != null && p['late'] == true; // sebelum batas batal, kuota selalu kembali
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Keluarkan ${p['name']}?',
        [if (late) Field.check('giveBack', 'Kembalikan 1 kuota $quota', value: true)],
        (v) => s.ask('POST', '/bookings/${p['id']}/cancel', {'giveBack': !late || v['giveBack'] == true}),
        yes: 'Keluarkan',
        top: [
          Muted(
            'Member diberi tahu lewat aplikasinya.${quota == null || late ? '' : ' Kuota $quota miliknya kembali.'}',
          ),
        ],
      ),
    );
    if (r != null) await reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), coach = s.me['role'] == 'trainer', started = !startOf(e).isAfter(gymNow());
    final people = e['people'] as List,
        off = e['status'] != 'planned',
        pt = e['kind'] == 'pt',
        block = e['kind'] == 'block';
    final waiting = people.where((p) => p['status'] == 'booked').length;
    return PageList(
      onRefresh: reload,
      children: [
        HeroCard(
          children: [
            Text('${e['name']}', style: context.text.headlineMedium?.copyWith(color: Colors.white)),
            Text(waktu(e)),
            Text(
              [
                e['branch'],
                if (e['room'] != null) e['room'],
                if (!pt && e['trainer'] != null) e['trainer'],
              ].join(' · '),
            ),
            if (!block && !pt)
              StatRow([
                ('${e['taken']}', 'peserta'),
                ('${e['capacity']}', 'tempat'),
                ('${people.where((p) => p['status'] == 'attended').length}', 'hadir'),
              ], onDark: true),
          ],
        ),
        if (off) Note('Jadwal ini dibatalkan. ${e['cancel_reason'] ?? ''}', mood: Mood.bad),
        if (!block)
          Panel(
            title: pt ? 'Member' : 'Peserta',
            children: [
              if (!off && started && waiting > 0) Muted('$waiting orang belum dicatat kehadirannya.'),
              Lines([
                for (final p in people)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      PersonLine(
                        '${p['name']}',
                        '${p['code']}${quotaNames[p['quota_kind']] == null ? '' : ' · memakai kuota ${quotaNames[p['quota_kind']]}'}',
                        trailing: coach || off || p['status'] != 'booked'
                            ? null
                            : IconButton(
                                tooltip: 'Keluarkan ${p['name']}',
                                onPressed: () => _remove(context, p),
                                icon: const Icon(Icons.person_remove_outlined),
                              ),
                      ),
                      if (pt && p['status'] == 'attended')
                        Wrap(
                          children: [
                            switch (p['review']) {
                              'confirmed' => const Pill('Dikonfirmasi member', Mood.good),
                              'approved' => const Pill('Disahkan admin', Mood.good),
                              'disputed' => const Pill('Dibantah member', Mood.bad),
                              'answered' => const Pill('Sudah dijawab'),
                              _ => const Pill('Menunggu konfirmasi member'),
                            },
                          ],
                        ),
                      if (!coach && p['review'] == 'disputed')
                        const Muted('Putuskan di menu Sesi PT dan nilai.')
                      else if (started && !off && !(coach && p['review'] != null))
                        Choice<String>(const {'attended': 'Hadir', 'no_show': 'Tidak datang'}, p['status'], (v) async {
                          // Sesi yang sudah dikonfirmasi tidak boleh terhapus karena salah ketuk.
                          if (p['review'] != null &&
                              (v == p['status'] ||
                                  !await confirm(
                                    context,
                                    'Ubah kehadiran ${p['name']}?',
                                    'Konfirmasi dan nilai dari member dihapus.',
                                    yes: 'Ubah',
                                    danger: true,
                                  ))) {
                            return;
                          }
                          if (!context.mounted) return;
                          await guard(context, () async {
                            await s.ask('POST', '/bookings/${p['id']}/mark', {
                              'status': v == p['status'] ? 'booked' : v,
                            });
                            await reload();
                          });
                        }),
                    ],
                  ),
              ], empty: off ? 'Tidak ada peserta.' : 'Belum ada peserta.'),
              if (!coach && !off && !pt && !started && e['taken'] < e['capacity'])
                OutlinedButton(
                  onPressed: () => guard(context, () => _addPerson(context)),
                  child: const Text('Tambah peserta'),
                ),
            ],
          ),
        if (!off && !started && (e['waiting'] as List? ?? const []).isNotEmpty)
          Panel(
            title: 'Daftar tunggu',
            children: [
              Lines([
                for (final (i, w) in (e['waiting'] as List).indexed) Line('${i + 1}. ${w['name']}', '${w['code']}'),
              ]),
            ],
          ),
        if (!off && !started && (!coach || pt)) ...[
          OutlinedButton(onPressed: () => guard(context, () => _edit(context)), child: const Text('Ubah jadwal')),
          OutlinedButton(onPressed: () => guard(context, () => _cancel(context)), child: const Text('Batalkan jadwal')),
        ],
        if (block && !coach && started && !off && endOf(e).isAfter(gymNow()))
          OutlinedButton(
            onPressed: () => guard(context, () => _cancel(context)),
            child: const Text('Buka lagi jadwalnya'),
          ),
        if (coach && !pt && !off) const Muted('Perubahan kelas dilakukan admin.'),
      ],
    );
  }
}

/// Coach memilih dari member yang didampingi. Admin mencari semua member.
class MemberPicker extends StatefulWidget {
  const MemberPicker({super.key});
  @override
  State<MemberPicker> createState() => _MemberPickerState();
}

class _MemberPickerState extends State<MemberPicker> {
  final _q = TextEditingController();
  List? _found;
  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_q.text.trim().length < 3) return toast(context, 'Ketik minimal 3 huruf.');
    final l = await AppState.read(context)
        .ask('GET', '/frontdesk/search?q=${Uri.encodeQueryComponent(_q.text.trim())}');
    if (mounted) setState(() => _found = l);
  }

  Widget _list(List l) => Lines([
    for (final x in l)
      PersonLine(
        '${x['name']}',
        '${x['code']}',
        pills: [if (x['active'] != true) const Pill('Tidak aktif', Mood.bad)],
        onTap: () => Navigator.pop(context, x),
      ),
  ], empty: 'Tidak ditemukan.');

  @override
  Widget build(BuildContext context) => SheetBody('Pilih member', [
    if (AppState.read(context).me['role'] == 'trainer')
      Loaded.box((s) => s.ask('GET', '/coach/members'), (context, d, _) => _list(d))
    else ...[
      TextField(
        controller: _q,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(labelText: 'Nama, kode, atau nomor', prefixIcon: Icon(Icons.search)),
        onSubmitted: (_) => guard(context, _search),
      ),
      BusyButton('Cari', _search),
      if (_found != null) _list(_found!),
    ],
  ]);
}

/// Ruang dan jam kerja coach, dasar dari semua jadwal.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  Future<void> _room(BuildContext context, Map? r, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final ok = await sheet<Object>(
      context,
      (_) => FormSheet(
        r == null ? 'Ruang baru' : 'Ubah ruang',
        [
          if (r == null && s.branches.length > 1)
            Field.pick('branchId', 'Cabang', {
              for (final b in s.branches) b['id']: '${b['name']}',
            }, value: s.branches.first['id']),
          Field.text('name', 'Nama ruang', value: r?['name'], required: true, min: 2, caps: TextCapitalization.words),
          if (r != null) Field.check('active', 'Bisa dipakai', value: r['active']),
        ],
        (v) {
          if (r != null) return s.ask('PATCH', '/rooms/${r['id']}', v);
          return s.ask('POST', '/rooms', {'branchId': s.branches.first['id'], ...v});
        },
      ),
    );
    if (ok != null) await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded(
    (s) => Future.wait([s.ask('GET', '/rooms'), s.ask('GET', '/trainers')]),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        Panel(
          title: 'Jam kerja coach',
          children: [
            const Muted('Member hanya bisa memesan sesi PT di jam kerja.'),
            Lines([
              for (final t in d[1])
                PersonLine(
                  '${t['name']}',
                  _summary(t['hours']),
                  pills: [if ((t['hours'] as List).isEmpty) const Pill('Belum diatur', Mood.warn)],
                  onTap: () => _open<void>(context, HoursPage(t)).then((_) => reload()),
                ),
            ], empty: 'Belum ada coach di cabang ini.'),
          ],
        ),
        Panel(
          title: 'Ruang',
          children: [
            Lines([
              for (final r in d[0])
                Line(
                  '${r['name']}',
                  '${r['branch']}${r['active'] == true ? '' : ' · tidak dipakai'}',
                  onTap: () => _room(context, r, reload),
                ),
            ], empty: 'Belum ada ruang. Tambahkan studio atau area yang dipakai kelas.'),
            OutlinedButton(onPressed: () => _room(context, null, reload), child: const Text('Tambah ruang')),
          ],
        ),
      ],
    ),
  );

  static String _summary(List h) {
    final days = {for (final x in h) x['weekday'] as int}.toList()..sort();
    return days.isEmpty ? '' : days.map((d) => hari[d]).join(', ');
  }
}

class HoursPage extends StatefulWidget {
  const HoursPage(this.trainer, {super.key});
  final Map trainer;
  @override
  State<HoursPage> createState() => _HoursPageState();
}

class _HoursPageState extends State<HoursPage> {
  late final AppState _s = AppState.read(context);
  late final _mine = {for (final b in _s.branches) b['id']};

  /// Jam di cabang yang tidak dikelola admin ini hanya ditampilkan.
  late final List<Map> _l = [
    for (final h in widget.trainer['hours'])
      if (_mine.contains(h['branchId'])) h as Map,
  ];
  late final List _other = [
    for (final h in widget.trainer['hours'])
      if (!_mine.contains(h['branchId'])) h,
  ];
  bool _dirty = false;

  Future<void> _add() async {
    final ok = await sheet<Object>(
      context,
      (_) => _HoursForm((days, v) {
        setState(() {
          _dirty = true;
          for (final d in days) {
            _l.add({
              'weekday': d,
              'branchId': v['branchId'],
              'branch': _s.branches.firstWhere((b) => b['id'] == v['branchId'])['name'],
              'start': v['start'],
              'end': v['end'],
            });
          }
        });
      }),
    );
    if (ok != null) setState(() {});
  }

  Future<void> _save() async {
    final nav = Navigator.of(context);
    await _s.ask('PUT', '/trainers/${widget.trainer['id']}/hours', {
      'hours': [
        for (final h in _l) {'weekday': h['weekday'], 'branchId': h['branchId'], 'start': h['start'], 'end': h['end']},
      ],
    });
    if (!mounted) return;
    toast(context, 'Jam kerja disimpan');
    nav.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty,
    onPopInvokedWithResult: (done, _) async {
      if (done) return;
      final nav = Navigator.of(context);
      if (await confirm(
        context,
        'Keluar tanpa menyimpan?',
        'Perubahan jam kerja akan hilang.',
        yes: 'Keluar',
        danger: true,
      )) {
        setState(() => _dirty = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => nav.pop());
      }
    },
    child: Scaffold(
      appBar: AppBar(title: Text('${widget.trainer['name']}')),
      body: PageList(
        children: [
          for (var d = 0; d < 7; d++)
            Panel(
              title: hariTgl(addDays(mondayOf(gymNow()), d)).split(',').first,
              children: [
                Lines([
                  for (final h in [
                    ..._l.where((h) => h['weekday'] == d),
                  ]..sort((a, b) => '${a['start']}'.compareTo(b['start'])))
                    Line(
                      '${h['start']} sampai ${h['end']}'.replaceAll(':', '.'),
                      '${h['branch']}',
                      trailing: IconButton(
                        tooltip: 'Hapus jam ini',
                        onPressed: () => setState(() {
                          _l.remove(h);
                          _dirty = true;
                        }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  for (final h in _other.where((h) => h['weekday'] == d))
                    Line(
                      '${h['start']} sampai ${h['end']}'.replaceAll(':', '.'),
                      '${h['branch']}, diatur admin cabang itu',
                    ),
                ], empty: 'Libur'),
              ],
            ),
          OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Tambah jam kerja')),
          BusyButton('Simpan', _dirty ? _save : null),
        ],
      ),
    ),
  );
}

class _HoursForm extends StatefulWidget {
  const _HoursForm(this.onDone);
  final void Function(Set<int> days, Map<String, dynamic> v) onDone;
  @override
  State<_HoursForm> createState() => _HoursFormState();
}

class _HoursFormState extends State<_HoursForm> {
  final _days = <int>{};
  @override
  Widget build(BuildContext context) {
    final s = AppState.read(context);
    return FormSheet(
      'Tambah jam kerja',
      [
        Field.pick('branchId', 'Cabang', {
          for (final b in s.branches) b['id']: '${b['name']}',
        }, value: s.branches.first['id']),
        const Field.time('start', 'Mulai', required: true),
        const Field.time('end', 'Selesai', required: true),
      ],
      (v) async {
        if (_days.isEmpty) throw FormError('Pilih minimal satu hari.');
        if ('${v['end']}'.compareTo('${v['start']}') <= 0) throw FormError('Jam selesai harus setelah jam mulai.');
        widget.onDone(_days, v);
        return true;
      },
      yes: 'Tambahkan',
      top: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var i = 0; i < 7; i++)
              FilterChip(
                label: Text(hari[i]),
                selected: _days.contains(i),
                onSelected: (v) => setState(() => v ? _days.add(i) : _days.remove(i)),
              ),
          ],
        ),
      ],
    );
  }
}
