import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../staff/common.dart';
import 'common.dart';

void openCalendar(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MemberCalendar()));

/// Jadwal terdekat di Beranda. Tetap tampil tanpa internet.
class SchedulePanel extends StatelessWidget {
  const SchedulePanel({super.key});
  @override
  Widget build(BuildContext context) {
    final l = AppState.of(context).schedule;
    return Panel(
      title: 'Jadwal Anda',
      onTap: () => openCalendar(context),
      action: const Icon(Icons.calendar_month_outlined, size: 20),
      children: [
        Lines([
          for (final e in l.take(3))
            Line(
              '${e['name']}',
              '${hariTgl(startOf(e))} pukul ${jam(startOf(e))} · ${e['branch']}',
              leading: Icon(
                e['kind'] == 'pt' ? Icons.fitness_center : Icons.groups_outlined,
                color: context.tone.muted,
              ),
            ),
        ], empty: 'Belum ada jadwal. Pesan kelas atau sesi PT di sini.'),
        if (l.length > 3) Muted('Dan ${l.length - 3} jadwal lain.'),
      ],
    );
  }
}

class MemberCalendar extends StatefulWidget {
  const MemberCalendar({super.key});
  @override
  State<MemberCalendar> createState() => _MemberCalendarState();
}

class _MemberCalendarState extends State<MemberCalendar> {
  DateTime _day = dayOf(gymNow());
  String? _branch;
  bool _mine = false;

  /// Cabang yang pernah muncul, supaya pilihannya tidak hilang saat minggunya berganti.
  final _branches = <String, String>{};

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Jadwal')),
    body: Loaded(
      key: ValueKey(isoDay(mondayOf(_day))),
      (s) => s.ask('GET', '/my/calendar?${rangeQuery(mondayOf(_day), addDays(mondayOf(_day), 6))}'),
      (context, d, reload) {
        final s = AppState.of(context), r = d['rules'] as Map, all = d['events'] as List, q = s.my['quota'] ?? const {};
        final l = [
          for (final e in all)
            if (e['booking'] != null || e['place'] != null || !_mine && (_branch == null || e['branch_id'] == _branch))
              e,
        ];
        final today = eventsOn(l, _day),
            branches = _branches..addAll({for (final e in all) e['branch_id'] as String: '${e['branch']}'});
        Future<void> done(String text) async {
          toast(context, text);
          await reload();
          await s.refreshMy();
        }

        return PageList(
          onRefresh: reload,
          children: [
            WeekBar(
              _day,
              (v) => setState(() => _day = v),
              marks: daysOf(l),
              from: mondayOf(gymNow()),
              to: addDays(dayOf(gymNow()), 180),
            ),
            Panel(
              children: [
                StatRow([
                  ('${q['pt'] ?? 0}', 'sesi PT'),
                  if (r['classQuota'] == true) ('${q['class'] ?? 0}', 'kelas') else ('Gratis', 'kelas'),
                  ('${q['free'] ?? 0}', 'sesi gratis'),
                ]),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      label: const Text('Jadwal saya'),
                      selected: _mine,
                      onSelected: (v) => setState(() => _mine = v),
                    ),
                    if (!_mine && branches.length > 1)
                      for (final b in branches.entries)
                        FilterChip(
                          label: Text(b.value),
                          selected: _branch == b.key,
                          onSelected: (v) => setState(() => _branch = v ? b.key : null),
                        ),
                  ],
                ),
              ],
            ),
            Text(hariTgl(_day), style: context.text.titleLarge),
            if (today.isEmpty) Muted(_mine ? 'Anda tidak punya jadwal di hari ini.' : 'Tidak ada kelas di hari ini.'),
            for (final e in today)
              EventCard(
                e,
                pills: [_status(e), if (e['kind'] == 'class' && e['booking'] == null) seats(e)],
                onTap: () async {
                  final t = await sheet<String>(context, (_) => _Detail(e, r));
                  if (t != null && context.mounted) await done(t);
                },
              ),
            FilledButton.icon(
              onPressed: () async {
                final ok = await Navigator.push<Object>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PtScreen(
                      'Pesan sesi PT',
                      (v) => s.ask('POST', '/my/pt', v),
                      days: r['aheadDays'],
                      note: (q['pt'] ?? 0) + (q['free'] ?? 0) == 0
                          ? 'Kuota sesi PT Anda habis. Beli paket PT di menu Profil atau di meja depan.'
                          : null,
                    ),
                  ),
                );
                if (ok != null && context.mounted) await done('Sesi PT dipesan');
              },
              icon: const Icon(Icons.add),
              label: const Text('Pesan sesi PT'),
            ),
            Muted(
              'Batal atau tukar hari paling lambat ${r['cancelHours']} jam sebelum jadwal. Lewat dari itu, kuotanya hangus.',
            ),
          ],
        );
      },
    ),
  );

  Widget _status(Map e) => switch (e['booking']?['status']) {
    null =>
      startOf(e).isBefore(gymNow())
          ? const Pill('Sudah mulai')
          : e['place'] != null
          ? Pill('Menunggu, urutan ${e['place']}', Mood.warn)
          : const Pill('Bisa dipesan'),
    'attended' => const Pill('Hadir', Mood.good),
    'no_show' => const Pill('Tidak datang', Mood.bad),
    _ => const Pill('Sudah dipesan', Mood.good),
  };
}

class _Detail extends StatelessWidget {
  const _Detail(this.e, this.rules);
  final Map e, rules;

  @override
  Widget build(BuildContext context) {
    final s = AppState.read(context), b = e['booking'] as Map?, future = startOf(e).isAfter(gymNow());
    final pt = e['kind'] == 'pt', full = e['taken'] >= e['capacity'];
    final tooFar = daysBetween(gymNow(), startOf(e)) > rules['aheadDays'];
    final quota = b?['quota'] == null ? null : quotaNames[b!['quota']];
    void close(String t) => Navigator.pop(context, t);
    Future<void> cancel() async {
      final free = b!['free'] == true;
      if (!await confirm(
        context,
        'Batalkan ${e['name']}?',
        quota == null
            ? 'Tempat Anda diberikan ke member lain.'
            : free
            ? 'Kuota $quota Anda kembali.'
            : 'Batas waktunya sudah lewat, jadi 1 kuota $quota hangus.',
        yes: 'Batalkan',
        danger: !free,
      )) {
        return;
      }
      final r = await s.ask('POST', '/my/bookings/${b['id']}/cancel');
      if (context.mounted) close(r['returned'] == true ? 'Dibatalkan, kuota kembali' : 'Jadwal dibatalkan');
    }

    Future<void> move() async {
      Future<Object?> send(Map<String, dynamic> v) => s.ask('POST', '/my/bookings/${b!['id']}/move', v);
      final r = pt
          ? await Navigator.push<Object>(
              context,
              MaterialPageRoute(
                builder: (_) => PtScreen('Tukar hari', send, days: rules['aheadDays'], yes: 'Pindah ke'),
              ),
            )
          : await sheet<Object>(context, (_) => _MoveClass(e, rules, send));
      if (r != null && context.mounted) close('Jadwal dipindah');
    }

    return SheetBody('${e['name']}', [
      Panel(
        children: [
          Line(waktu(e), 'Waktu', leading: const Icon(Icons.schedule)),
          Line(
            [e['branch'], if (e['room'] != null) e['room']].join(', '),
            'Tempat',
            leading: const Icon(Icons.place_outlined),
          ),
          if (e['trainer'] != null) Line('${e['trainer']}', 'Coach', leading: const Icon(Icons.person_outline)),
        ],
      ),
      if (!pt) Align(alignment: Alignment.centerLeft, child: seats(e)),
      if (b == null && future) ...[
        if (full && !tooFar) ...[
          if (e['place'] != null)
            Note('Anda di daftar tunggu, urutan ${e['place']} dari ${e['waiting']}.')
          else if (e['waiting'] > 0)
            Muted('${e['waiting']} orang sedang menunggu.'),
          Muted(
            'Bila ada yang batal, tempatnya otomatis dipesankan sesuai urutan'
            '${rules['classQuota'] == true ? ' dan 1 kuota kelas terpakai' : ''}. '
            'Mulai ${rules['cancelHours'] + 2} jam sebelum kelas, Anda hanya diberi tahu dan memesan sendiri.',
          ),
        ],
        if (tooFar) Muted('Pemesanan dibuka ${rules['aheadDays']} hari sebelum jadwal.'),
        if (!tooFar && !full)
          Muted(
            rules['classQuota'] == true
                ? 'Memakai 1 kuota kelas. Sisa Anda ${s.my['quota']?['class'] ?? 0}.'
                : 'Kelas gratis untuk membership aktif.',
          ),
        if (full && e['place'] == null)
          BusyButton(
            'Masuk daftar tunggu',
            tooFar
                ? null
                : () async {
                    await s.ask('POST', '/my/waitlist', {'eventId': e['id']});
                    if (context.mounted) close('Anda masuk daftar tunggu');
                  },
          )
        else if (!full)
          BusyButton(
            'Pesan tempat',
            tooFar
                ? null
                : () async {
                    await s.ask('POST', '/my/bookings', {'eventId': e['id']});
                    if (context.mounted) close('${e['name']} dipesan');
                  },
          ),
        if (e['place'] != null)
          BusyButton('Keluar dari daftar tunggu', () async {
            try {
              await s.ask('DELETE', '/my/waitlist/${e['id']}');
              if (context.mounted) close('Anda keluar dari daftar tunggu');
            } on ApiError catch (x) {
              // Sudah dipesankan sementara layar ini terbuka. Kalender dimuat ulang supaya pesanannya terlihat.
              if (x.code != 'booked') rethrow;
              if (context.mounted) close(x.message);
            }
          }, outlined: true),
      ],
      if (b != null && b['status'] == 'booked' && future) ...[
        if (b['free'] != true && quota != null)
          Note('Batas ${rules['cancelHours']} jam sudah lewat. Bila dibatalkan, kuota $quota hangus.'),
        if (b['free'] == true)
          Muted('Sisa tukar hari bulan ini ${rules['swapLeft']} dari ${rules['swapPerMonth']} kali.'),
        if (b['free'] == true) FilledButton(onPressed: () => guard(context, move), child: const Text('Tukar hari')),
        OutlinedButton(onPressed: () => guard(context, cancel), child: const Text('Batalkan')),
      ],
      if (b != null && !future)
        Note(switch (b['status']) {
          'attended' => 'Anda tercatat hadir.',
          'no_show' => 'Anda tercatat tidak datang. Bila keliru, hubungi coach atau admin.',
          _ => 'Jadwal ini sudah mulai. Kehadiran dicatat coach.',
        }),
    ]);
  }
}

class _MoveClass extends StatelessWidget {
  const _MoveClass(this.e, this.rules, this.send);
  final Map e, rules;
  final Future<Object?> Function(Map<String, dynamic> v) send;
  @override
  Widget build(BuildContext context) => SheetBody('Tukar ke kelas lain', [
    Loaded.box((s) {
      final a = dayOf(gymNow()), days = rules['aheadDays'] as int;
      return s.ask('GET', '/my/calendar?${rangeQuery(a, addDays(a, days > 45 ? 45 : days))}');
    }, (context, d, _) => _list(context, d['events'])),
  ]);

  Widget _list(BuildContext context, List all) {
    final l =
        [
          for (final x in all)
            if (x['kind'] == 'class' &&
                x['booking'] == null &&
                startOf(x).isAfter(gymNow()) &&
                x['taken'] < x['capacity'] &&
                daysBetween(gymNow(), startOf(x)) <= rules['aheadDays'])
              x as Map,
        ]..sort(
          (a, b) => (a['name'] == e['name']) == (b['name'] == e['name'])
              ? startOf(a).compareTo(startOf(b))
              : (a['name'] == e['name'] ? -1 : 1),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (l.isEmpty) const Muted('Belum ada kelas lain yang bisa dipilih.'),
        for (final x in l.take(20))
          EventCard(
            x,
            pills: [Pill(hariTgl(startOf(x))), seats(x)],
            onTap: () async {
              if (!await confirm(context, 'Pindah ke ${x['name']}?', '${waktu(x)}, ${x['branch']}.', yes: 'Pindah')) {
                return;
              }
              if (!context.mounted) return;
              final nav = Navigator.of(context);
              await guard(context, () async => nav.pop(await send({'eventId': x['id']})));
            },
          ),
      ],
    );
  }
}
