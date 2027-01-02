import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../staff/common.dart';

DateTime startOf(Map e) => gymTime(DateTime.parse(e['start']));
DateTime endOf(Map e) => gymTime(DateTime.parse(e['ends']));
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
DateTime mondayOf(DateTime d) => addDays(dayOf(d), 1 - d.weekday);
const _panjang = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
String hariTgl(DateTime d) => '${_panjang[d.weekday - 1]}, ${tgl(d)}';
String waktu(Map e) => '${hariTgl(startOf(e))} pukul ${jam(startOf(e))} sampai ${jam(endOf(e))}';
const quotaNames = {'pt': 'sesi PT', 'class': 'kelas', 'free': 'sesi gratis'};

/// Tujuh hari dalam satu minggu. Titik berarti ada jadwal di hari itu.
class WeekBar extends StatelessWidget {
  const WeekBar(this.day, this.onPick, {super.key, this.marks = const {}, this.from, this.to});
  final DateTime day;
  final ValueChanged<DateTime> onPick;
  final Set<String> marks;

  /// Hari di luar batas ini tidak bisa dipilih.
  final DateTime? from, to;
  bool _ok(DateTime d) => (from == null || !d.isBefore(from!)) && (to == null || !d.isAfter(to!));
  DateTime _near(DateTime d) => from != null && d.isBefore(from!)
      ? from!
      : to != null && d.isAfter(to!)
      ? to!
      : d;

  @override
  Widget build(BuildContext context) {
    final m = mondayOf(day), last = addDays(m, 6), color = Theme.of(context).colorScheme, today = dayOf(gymNow());
    return Panel(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Minggu sebelumnya',
              onPressed: _ok(addDays(m, -1)) ? () => onPick(_near(addDays(day, -7))) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text('${tgl(m)} sampai ${tgl(last)}', textAlign: TextAlign.center, style: context.text.titleSmall),
            ),
            IconButton(
              tooltip: 'Minggu berikutnya',
              onPressed: _ok(addDays(last, 1)) ? () => onPick(_near(addDays(day, 7))) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          spacing: 4,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final d = addDays(m, i), on = d == day, ok = _ok(d), busy = marks.contains(isoDay(d));
                    final ink = on
                        ? color.onPrimary
                        : ok
                        ? color.onSurface
                        : context.tone.muted;
                    return Semantics(
                      button: ok,
                      selected: on,
                      label: '${hariTgl(d)}${busy ? ', ada jadwal' : ''}',
                      excludeSemantics: true,
                      child: Material(
                        color: on ? color.primary : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: d == today ? BorderSide(color: color.primary, width: 1.5) : BorderSide.none,
                        ),
                        child: InkWell(
                          key: ValueKey('hari-${isoDay(d)}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: ok ? () => onPick(d) : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                spacing: 2,
                                children: [
                                  Text(hari[i], style: context.text.labelSmall?.copyWith(color: ink)),
                                  Text('${d.day}', style: context.text.titleMedium?.copyWith(color: ink)),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: busy ? (on ? color.onPrimary : context.tone.accent) : Colors.transparent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Satu jadwal dengan jamnya di kiri.
class EventCard extends StatelessWidget {
  const EventCard(this.e, {super.key, this.pills = const [], this.onTap, this.showBranch = true});
  final Map e;
  final List<Widget> pills;
  final VoidCallback? onTap;
  final bool showBranch;
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final DateTime from = e['dayFrom'] ?? startOf(e), to = e['dayTo'] ?? endOf(e);
    final (bar, icon) = switch (e['kind']) {
      'class' => (t.blue, Icons.groups_outlined),
      'pt' => (t.green, Icons.fitness_center),
      _ => (t.muted, e['leave'] == true ? Icons.event_available_outlined : Icons.block),
    };
    final sub = [
      if (e['trainer'] != null && !'${e['name']}'.contains('${e['trainer']}')) e['trainer'],
      if (e['room'] != null) e['room'],
      if (showBranch) e['branch'],
    ].join(' · ');
    return Panel(
      onTap: onTap,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (from == dayOf(from) && to == addDays(from, 1))
                    Text('Seharian', style: context.text.titleSmall)
                  else ...[
                    Text(jam(from), style: context.text.titleMedium),
                    Text(jam(to), style: context.text.bodySmall),
                  ],
                ],
              ),
              Container(
                width: 4,
                decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(2)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Icon(icon, size: 18, color: t.muted),
                        Expanded(child: Text('${e['name']}', style: context.text.titleSmall)),
                      ],
                    ),
                    if (sub.isNotEmpty) Text(sub, style: context.text.bodySmall),
                    if (pills.isNotEmpty) Wrap(spacing: 6, runSpacing: 4, children: pills),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget seats(Map e) {
  final left = (e['capacity'] as int) - (e['taken'] as int);
  return left <= 0
      ? const Pill('Penuh', Mood.bad)
      : Pill('${e['taken']} dari ${e['capacity']} tempat terisi', left <= 2 ? Mood.warn : Mood.plain);
}

/// Memilih coach, hari, dan jam kosong. Mengembalikan isian untuk server lewat `onPick`, lalu tertutup sendiri bila berhasil.
class PtScreen extends StatefulWidget {
  const PtScreen(
    this.title,
    this.onPick, {
    super.key,
    this.trainerId,
    this.days = 30,
    this.note,
    this.yes = 'Pesan',
    this.anyTime = false,
  });
  final String title, yes;
  final String? note;

  /// Diisi bila coach-nya tidak bisa dipilih.
  final String? trainerId;
  final int days;

  /// Staf boleh memilih jam di luar jam kerja coach.
  final bool anyTime;
  final Future<Object?> Function(Map<String, dynamic> v) onPick;
  @override
  State<PtScreen> createState() => _PtScreenState();
}

class _PtScreenState extends State<PtScreen> {
  late String? _coach = widget.trainerId;
  DateTime _day = dayOf(gymNow());
  Map? _slot;

  Future<void> _other(BuildContext context, Map c) async {
    final l = AppState.read(context).branches, nav = Navigator.of(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Jam lain, ${hariTgl(_day)}',
        [
          const Field.time('start', 'Jam mulai', required: true),
          if (l.length > 1)
            Field.pick('branchId', 'Cabang', {for (final b in l) b['id']: '${b['name']}'}, value: l.first['id']),
        ],
        (v) => widget.onPick({
          'trainerId': c['id'],
          'branchId': v['branchId'] ?? l.first['id'],
          'date': isoDay(_day),
          'start': v['start'],
        }),
        yes: widget.yes,
        top: const [Muted('Boleh di luar jam kerja coach. Anda akan diingatkan setelah tersimpan.')],
      ),
    );
    if (mounted && r != null) nav.pop(r);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Loaded((s) => s.ask('GET', '/trainers'), (context, d, reload) {
      final l = [
        for (final x in d as List)
          if (widget.trainerId == null
              ? widget.anyTime || (x['hours'] as List).isNotEmpty
              : x['id'] == widget.trainerId)
            x,
      ];
      if (l.isEmpty || !widget.anyTime && (l.first['hours'] as List).isEmpty && l.length == 1) {
        return const PageList(children: [Note('Jam kerja coach belum diatur. Hubungi admin.')]);
      }
      final c = l.firstWhere((x) => x['id'] == _coach, orElse: () => l.first), free = (c['hours'] as List);
      return PageList(
        children: [
          if (widget.note != null) Note(widget.note!),
          if (widget.trainerId == null)
            Panel(
              title: 'Coach',
              children: [
                Choice<String>(
                  {for (final x in l) x['id']: '${x['name']}'},
                  c['id'],
                  (v) => setState(() {
                    _coach = v;
                    _slot = null;
                  }),
                ),
              ],
            ),
          WeekBar(
            _day,
            (v) => setState(() {
              _day = v;
              _slot = null;
            }),
            from: dayOf(gymNow()),
            to: addDays(dayOf(gymNow()), widget.days),
            marks: {
              for (var i = 0; i <= widget.days; i++)
                if (free.any((h) => h['weekday'] == addDays(gymNow(), i).weekday - 1)) isoDay(addDays(gymNow(), i)),
            },
          ),
          Panel(
            title: 'Jam kosong, ${hariTgl(_day)}',
            children: [
              Loaded.box(
                key: ValueKey('${c['id']} ${isoDay(_day)}'),
                (s) => s.ask('GET', '/trainers/${c['id']}/slots?date=${isoDay(_day)}'),
                (context, d, _) {
                  final l = d as List, at = <String, List>{};
                  for (final x in l) {
                    at.putIfAbsent('${x['branch']}', () => []).add(x);
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      if (l.isEmpty)
                        const Muted('Tidak ada jam kosong di hari ini. Titik di atas menandai hari kerja coach.'),
                      for (final e in at.entries) ...[
                        Text(e.key, style: context.text.titleSmall),
                        Choice<Object?>(
                          {
                            for (final x in e.value)
                              '${x['branch_id']} ${x['start']}': '${x['start']}'.replaceAll(':', '.'),
                          },
                          _slot == null ? null : '${_slot!['branch_id']} ${_slot!['start']}',
                          (v) => setState(
                            () => _slot = e.value.firstWhere((x) => '${x['branch_id']} ${x['start']}' == v) as Map,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
          BusyButton(
            _slot == null
                ? 'Pilih jam dulu'
                : '${widget.yes} ${hariTgl(_day)} pukul ${'${_slot!['start']}'.replaceAll(':', '.')}',
            _slot == null
                ? null
                : () async {
                    final nav = Navigator.of(context);
                    final r = await widget.onPick({
                      'trainerId': c['id'],
                      'branchId': _slot!['branch_id'],
                      'date': isoDay(_day),
                      'start': _slot!['start'],
                    });
                    if (mounted && r != null) nav.pop(r);
                  },
          ),
          if (widget.anyTime) OutlinedButton(onPressed: () => _other(context, c), child: const Text('Pilih jam lain')),
        ],
      );
    }),
  );
}

/// Peringatan dari server setelah jadwal disimpan. Jadwalnya tetap tersimpan.
Future<void> showWarnings(BuildContext context, Object? r) async {
  final l = r is Map ? (r['warnings'] as List? ?? const []) : const [];
  if (l.isEmpty) return;
  await sheet<void>(
    context,
    (c) => SheetBody('Jadwal tersimpan, tetapi perlu dicek', [
      for (final x in l) Note('$x'),
      FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Mengerti')),
    ]),
  );
}

/// Cuti bisa berhari-hari, jadi tampil di setiap harinya dengan jam untuk hari itu saja.
List<Map> eventsOn(List l, DateTime d) => [
  for (final e in l)
    if (e['leave'] != true)
      if (dayOf(startOf(e)) == d) e as Map else ...const []
    else if (startOf(e).isBefore(addDays(d, 1)) && endOf(e).isAfter(d))
      {
        ...e as Map,
        'dayFrom': startOf(e).isBefore(d) ? d : startOf(e),
        'dayTo': endOf(e).isAfter(addDays(d, 1)) ? addDays(d, 1) : endOf(e),
      },
];
Set<String> daysOf(Iterable l) => {
  for (final e in l)
    if (e['leave'] != true)
      isoDay(startOf(e))
    else
      for (var d = dayOf(startOf(e)); d.isBefore(endOf(e)); d = addDays(d, 1)) isoDay(d),
};
String rangeQuery(DateTime a, DateTime b) => 'from=${isoDay(a)}&to=${isoDay(b)}';
bool isOwner(AppState s) => s.me['role'] == 'owner';
