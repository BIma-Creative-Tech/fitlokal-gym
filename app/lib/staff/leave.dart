import 'package:material_ui/material_ui.dart';

import '../calendar/common.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'common.dart';

/// Cuti sehari penuh berakhir tepat tengah malam, jadi hari terakhirnya dihitung satu menit sebelumnya.
String leaveText(Map x) {
  if (x['full_day'] != true) return waktu(x);
  final a = startOf(x), b = endOf(x).subtract(const Duration(minutes: 1));
  return dayOf(a) == dayOf(b) ? hariTgl(a) : '${hariTgl(a)} sampai ${hariTgl(b)}';
}

(String, Mood) _status(Map x) => switch (x['status']) {
  'pending' => ('Menunggu pemilik', Mood.warn),
  'approved' =>
    endOf(x).isAfter(gymNow())
        ? (startOf(x).isAfter(gymNow()) ? 'Disetujui' : 'Sedang cuti', Mood.good)
        : ('Selesai', Mood.plain),
  'rejected' => ('Ditolak', Mood.bad),
  _ => ('Dibatalkan', Mood.plain),
};

/// Pemohon membatalkan kapan saja sebelum cutinya selesai. Yang sedang berjalan diakhiri sekarang.
Future<void> _cancel(BuildContext context, Map x, Future<void> Function() reload) async {
  final running = x['status'] == 'approved' && !startOf(x).isAfter(gymNow());
  if (!await confirm(
        context,
        running ? 'Akhiri cuti sekarang?' : 'Batalkan cuti?',
        x['status'] == 'approved'
            ? 'Sisa waktunya bisa dipesan lagi. Jadwal yang sudah dipindah atau diganti coach tidak kembali.'
            : 'Jadwal yang ada tidak berubah.',
        yes: running ? 'Akhiri cuti' : 'Batalkan cuti',
        danger: true,
      ) ||
      !context.mounted) {
    return;
  }
  await AppState.read(context).ask('POST', '/leaves/${x['id']}/cancel');
  if (context.mounted) toast(context, running ? 'Cuti diakhiri' : 'Cuti dibatalkan');
  await reload();
}

class _Row extends StatelessWidget {
  const _Row(this.x, this.reload, {this.name = false});
  final Map x;
  final bool name;
  final Future<void> Function() reload;
  @override
  Widget build(BuildContext context) {
    final (label, mood) = _status(x);
    final open = x['status'] == 'pending' || x['status'] == 'approved' && endOf(x).isAfter(gymNow());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Line(name ? '${x['name']}' : leaveText(x), name ? '${leaveText(x)}\n${x['reason']}' : '${x['reason']}'),
        Wrap(children: [Pill(label, mood)]),
        if (x['note'] != null) Muted('Catatan pemilik: ${x['note']}'),
        if (open)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => guard(context, () => _cancel(context, x, reload)),
              child: Text(
                x['status'] == 'approved' && !startOf(x).isAfter(gymNow()) ? 'Akhiri sekarang' : 'Batalkan cuti',
              ),
            ),
          ),
      ],
    );
  }
}

/// Pengajuan cuti coach dan admin.
class LeaveScreen extends StatelessWidget {
  const LeaveScreen({super.key});

  Future<void> _ask(BuildContext context, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Ajukan cuti',
        [
          const Field.check('hours', 'Hanya beberapa jam'),
          Field.date('from', 'Tanggal', value: isoDay(addDays(gymNow(), 1)), required: true),
          Field.date('to', 'Sampai tanggal', help: 'Kosongkan bila satu hari', show: (v) => v['hours'] != true),
          Field.time('start', 'Jam mulai', required: true, show: (v) => v['hours'] == true),
          Field.time('end', 'Jam selesai', required: true, show: (v) => v['hours'] == true),
          const Field.text('reason', 'Alasan', required: true, min: 3, caps: TextCapitalization.sentences),
        ],
        (v) async {
          final range = {'from': v['from'], 'to': v['to'] ?? v['from'], 'start': ?v['start'], 'end': ?v['end']};
          final body = {...range, 'reason': v['reason']};
          final c = await s.ask('POST', '/my/leaves/check', range);
          if ((c['events'] as List).isNotEmpty) return {'body': body, 'events': c['events']};
          await s.ask('POST', '/my/leaves', body);
          return true;
        },
        yes: 'Lanjut',
        top: const [Muted('Cuti berlaku setelah disetujui pemilik.')],
      ),
    );
    if (r == null || !context.mounted) return;
    final sent =
        r is! Map ||
        await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => PlanPage(
                  'Jadwal yang bentrok',
                  r['events'],
                  note: 'Pilih penyelesaian untuk setiap jadwal. Semuanya baru berubah setelah pemilik menyetujui.',
                  yes: 'Ajukan cuti',
                  onSubmit: (plan) => s.ask('POST', '/my/leaves', {...r['body'] as Map, 'plan': plan}),
                ),
              ),
            ) ==
            true;
    if (!sent || !context.mounted) return;
    toast(context, 'Cuti diajukan ke pemilik');
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded(
    (s) => s.ask('GET', '/my/leaves'),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        FilledButton(onPressed: () => guard(context, () => _ask(context, reload)), child: const Text('Ajukan cuti')),
        const Muted('Selama menunggu keputusan, member tidak bisa memesan jam Anda di waktu itu.'),
        Panel(
          title: 'Riwayat cuti',
          children: [
            Lines([for (final x in d) _Row(x, reload)], empty: 'Belum pernah mengajukan cuti.'),
          ],
        ),
      ],
    ),
  );
}

/// Memilih penyelesaian untuk setiap jadwal yang bentrok: diganti coach lain, dipindah, atau dibatalkan.
class PlanPage extends StatefulWidget {
  const PlanPage(
    this.title,
    this.events, {
    super.key,
    required this.yes,
    required this.onSubmit,
    this.plan = const [],
    this.note,
    this.top = const [],
    this.bottom,
  });
  final String title, yes;
  final String? note;
  final List events, plan;
  final List<Widget> top;

  /// Tombol tambahan di bawah. Halaman ditutup dengan nilai yang dikembalikannya.
  final Widget? bottom;
  final Future<Object?> Function(List<Map<String, dynamic>> plan) onSubmit;
  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  late final _plan = <String, Map<String, dynamic>>{
    for (final p in widget.plan)
      if (widget.events.any((e) => e['id'] == p['eventId'] && _can(e, p))) p['eventId']: {...p as Map},
  };

  /// Coach pengganti bisa sudah terisi sejak pengajuan, jadi pilihannya dikosongkan lagi.
  static bool _can(Map e, Map p) =>
      p['action'] != 'swap' || (e['coaches'] as List).any((c) => c['id'] == p['trainerId']);

  Future<void> _move(Map e) async {
    final old = _plan[e['id']];
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Pindah ke',
        [
          Field.date('date', 'Tanggal', value: old?['date'], required: true),
          Field.time(
            'start',
            'Jam mulai',
            value: old?['start'] ?? jam(startOf(e)).replaceAll('.', ':'),
            required: true,
          ),
        ],
        (v) async => v,
        yes: 'Pilih waktu ini',
        top: [Muted('${e['name']}, ${waktu(e)}')],
      ),
    );
    if (r is! Map || !mounted) return;
    setState(() => _plan[e['id']] = {'eventId': e['id'], 'action': 'move', 'date': r['date'], 'start': r['start']});
  }

  void _pick(Map e, String? k) {
    if (k == null) return;
    if (k == 'move') {
      _move(e);
      return;
    }
    setState(
      () => _plan[e['id']] = {
        'eventId': e['id'],
        'action': k == 'cancel' ? 'cancel' : 'swap',
        if (k != 'cancel') 'trainerId': k,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.events.where((e) => !_plan.containsKey(e['id'])).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: PageList(
        children: [
          ...widget.top,
          if (widget.note != null) Muted(widget.note!),
          for (final e in widget.events)
            () {
              final p = _plan[e['id']], coaches = e['coaches'] as List;
              final out = coaches.where((c) => c['id'] == p?['trainerId'] && c['inside'] != true).firstOrNull;
              return Panel(
                key: ValueKey(e['id']),
                title: '${e['name']}',
                children: [
                  Text(waktu(e)),
                  Muted('${e['branch']}, ${e['taken']} peserta'),
                  Choice<String?>(
                    {
                      for (final c in coaches) c['id'] as String: 'Diganti ${c['name']}',
                      'move': p?['action'] == 'move' ? 'Pindah waktu' : 'Pindah waktu...',
                      'cancel': 'Batalkan jadwal',
                    },
                    p?['action'] == 'swap' ? p!['trainerId'] : p?['action'],
                    (v) => _pick(e, v),
                  ),
                  if (p?['action'] == 'move')
                    Text(
                      'Pindah ke ${hariTgl(DateTime.parse(p!['date']))} pukul ${'${p['start']}'.replaceAll(':', '.')}',
                      style: context.text.titleSmall,
                    ),
                  if (p?['action'] == 'cancel') const Muted('Kuota semua peserta kembali.'),
                  if (out != null) Note('Jam ini di luar jam kerja ${out['name']}.'),
                  if (coaches.isEmpty) const Muted('Tidak ada coach lain yang kosong di jam ini.'),
                ],
              );
            }(),
          BusyButton(
            left == 0 ? widget.yes : 'Selesaikan $left jadwal dulu',
            left > 0
                ? null
                : () async {
                    final nav = Navigator.of(context);
                    await widget.onSubmit(_plan.values.toList());
                    if (mounted) nav.pop(true);
                  },
          ),
          ?widget.bottom,
        ],
      ),
    );
  }
}

class LeaveReviewCard extends StatelessWidget {
  const LeaveReviewCard(this.x, this.reload, {super.key});
  final Map x;
  final Future<void> Function() reload;

  Future<void> _open(BuildContext context) async {
    final s = AppState.read(context), n = (x['events'] as List).length;
    Future<Object?> decide(bool yes, {List? plan, String? note}) =>
        s.ask('POST', '/leaves/${x['id']}/decide', {'approve': yes, 'plan': ?plan, 'note': ?note});
    Object? answer;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanPage(
          'Cuti ${x['name']}',
          x['events'],
          plan: x['plan'],
          yes: 'Setujui cuti',
          onSubmit: (plan) async => answer = await decide(true, plan: plan),
          note: n == 0 ? 'Tidak ada jadwal yang terdampak.' : 'Penyelesaian di bawah bisa Anda ganti.',
          top: [
            Panel(
              children: [
                Text(leaveText(x), style: context.text.titleMedium),
                Text('${x['reason']}'),
                Muted((x['branches'] as List).join(', ')),
              ],
            ),
          ],
          bottom: Builder(
            builder: (c) => OutlinedButton(
              onPressed: () async {
                final nav = Navigator.of(c);
                final r = await sheet<Object>(
                  c,
                  (_) => FormSheet(
                    'Tolak cuti?',
                    const [Field.text('note', 'Alasan', required: true, caps: TextCapitalization.sentences)],
                    (v) => decide(false, note: v['note']),
                    yes: 'Tolak',
                  ),
                );
                if (r != null) nav.pop(true);
              },
              child: const Text('Tolak'),
            ),
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    if (done == true) {
      toast(context, 'Keputusan tersimpan');
      await showWarnings(context, answer);
    }
    await reload(); // jadwalnya bisa berubah selama halaman terbuka
  }

  @override
  Widget build(BuildContext context) {
    final n = (x['events'] as List).length;
    return Panel(
      title: 'Cuti ${x['name']}',
      children: [
        Text(leaveText(x), style: context.text.titleSmall),
        Text('${x['reason']}'),
        Muted(n == 0 ? 'Tidak ada jadwal yang terdampak.' : '$n jadwal terdampak'),
        FilledButton(onPressed: () => guard(context, () => _open(context)), child: const Text('Periksa')),
      ],
    );
  }
}

/// Riwayat cuti semua karyawan, untuk pemilik.
class TeamLeaves extends StatelessWidget {
  const TeamLeaves({super.key});
  @override
  Widget build(BuildContext context) => Loaded(
    (s) => Future.wait([s.ask('GET', '/leaves/pending'), s.ask('GET', '/leaves')]),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        for (final x in d[0]) LeaveReviewCard(x, reload),
        Panel(
          title: 'Riwayat',
          children: [
            Lines([for (final x in d[1]) _Row(x, reload, name: true)], empty: 'Belum ada cuti.'),
          ],
        ),
      ],
    ),
  );
}
