import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'billing.dart';
import 'attendance.dart';
import 'common.dart';
import 'leave.dart';
import 'shell.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _days = 30;
  String? _branch;

  /// Lebih dari 31 batang terlalu rapat untuk ponsel, jadi 90 hari digabung per minggu.
  List<ChartPoint> _points(List daily) {
    final n = daily.length > 31 ? 7 : 1;
    return [
      for (var i = daily.length % n == 0 ? 0 : daily.length % n - n; i < daily.length; i += n)
        () {
          final part = daily.sublist(i < 0 ? 0 : i, i + n), d = DateTime.parse(part.first['on']);
          final v = part.fold<num>(0, (a, x) => a + x['amount']);
          final name = part.length == 1 ? tgl(d) : '${tgl(d)} – ${tgl(DateTime.parse(part.last['on']))}';
          return ChartPoint(tgl(d), v.toDouble(), '$name: ${rp(v)}');
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) => Loaded(
    key: ValueKey('$_days-$_branch'),
    (s) => Future.wait([
      s.ask('GET', '/report?days=$_days${_branch == null ? '' : '&branchId=$_branch'}'),
      s.ask('GET', '/refunds'),
      s.ask('GET', '/summary'),
      s.ask('GET', '/leaves/pending'),
      s.ask('GET', '/attendance/pending'),
    ]),
    (context, d, reload) {
      final r = d[0] as Map, refunds = d[1] as List, sum = d[2] as List, m = r['members'] as Map;
      final daily = r['daily'] as List, total = daily.fold<num>(0, (a, x) => a + x['amount']);
      final prev = r['previous'] as num, s = AppState.of(context);
      final diff = prev == 0 ? null : ((total - prev) / prev * 100).round();
      final waiting = [
        if (refunds.isNotEmpty) '${refunds.length} pengembalian ${rp(refunds.fold<num>(0, (a, x) => a + x['amount']))}',
        if ((d[3] as List).isNotEmpty) '${d[3].length} cuti',
        if ((d[4] as List).isNotEmpty) '${d[4].length} absensi',
      ];
      Widget split(String title, List l, Map<String, String> names) => Panel(
        title: title,
        children: [
          if (l.isEmpty) const Muted('Belum ada pembayaran.'),
          for (final x in l)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 10,
                  children: [
                    Text(names[x['key']] ?? '${x['key']}', style: context.text.titleSmall),
                    Text('${rp(x['amount'])} · ${(x['amount'] / total * 100).round()}%'),
                  ],
                ),
                LinearProgressIndicator(
                  value: x['amount'] / total,
                  minHeight: 8,
                  color: context.tone.blue,
                  backgroundColor: context.tone.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
        ],
      );
      return PageList(
        onRefresh: reload,
        children: [
          Segments(const {7: '7 hari', 30: '30 hari', 90: '90 hari'}, _days, (v) => setState(() => _days = v)),
          if (s.branches.length > 1)
            Pick<String?>(
              'Cabang',
              {null: 'Semua cabang', for (final b in s.branches) b['id']: '${b['name']}'},
              _branch,
              (v) => setState(() => _branch = v),
            ),
          HeroCard(
            children: [
              Text('Uang diterima, $_days hari terakhir'),
              Text(rp(total), style: context.text.displaySmall?.copyWith(color: Colors.white)),
              Text(
                [
                  diff == null
                      ? 'Belum ada data periode sebelumnya'
                      : diff == 0
                      ? 'Sama dengan $_days hari sebelumnya'
                      : '${diff > 0 ? 'Naik' : 'Turun'} ${diff.abs()}% dari $_days hari sebelumnya',
                  if (r['refunds'] > 0) 'dikembalikan ${rp(r['refunds'])}',
                ].join(', '),
              ),
            ],
          ),
          if (waiting.isNotEmpty)
            Panel(
              onTap: () => StaffShell.go(context, 'setuju'),
              color: context.tone.warnBg,
              children: [
                Line(
                  'Menunggu persetujuan Anda',
                  waiting.join(', '),
                  leading: Icon(Icons.task_alt, color: context.tone.warn),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          Panel(
            title: _days > 31 ? 'Penerimaan per minggu' : 'Penerimaan per hari',
            children: [Chart(_points(daily), bars: true, format: rpShort)],
          ),
          Panel(
            title: 'Member',
            children: [
              StatRow([(ang(m['active']), 'aktif'), (ang(m['joined']), 'baru'), (ang(r['visits']), 'datang')]),
              Lines([
                Line(
                  '${m['expiring']} habis dalam 7 hari',
                  'Belum memperpanjang',
                  onTap: () => StaffShell.go(context, 'habis'),
                ),
                Line('${m['lapsed']} tidak memperpanjang', 'Masa aktifnya habis dalam periode ini'),
                Line(
                  '${r['late']['n']} tagihan lewat jatuh tempo',
                  rp(r['late']['amount']),
                  onTap: () => StaffShell.go(context, 'tagihan'),
                ),
              ]),
            ],
          ),
          split('Berdasarkan jenis', r['kinds'], kinds),
          split('Berdasarkan cara bayar', r['methods'], {...methods, 'gateway': 'Online'}),
          Panel(
            title: 'Cabang hari ini',
            children: [
              Lines([
                for (final x in sum)
                  Line(
                    '${x['name']}',
                    '${x['visits']} kunjungan, ${x['inside']} sedang di gym · ${x['active']} member aktif',
                    trailing: Text(rpShort(x['received']), style: context.text.titleSmall),
                  ),
              ]),
            ],
          ),
        ],
      );
    },
  );
}

class ApprovalsScreen extends StatelessWidget {
  const ApprovalsScreen({super.key});

  Future<void> _decide(BuildContext context, Map x, bool yes, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        yes ? 'Setujui pengembalian?' : 'Tolak pengembalian?',
        [Field.text('note', yes ? 'Catatan' : 'Alasan', required: !yes, caps: TextCapitalization.sentences)],
        (v) => s.ask('POST', '/refunds/${x['id']}/decide', {'approve': yes, 'note': ?v['note']}),
        yes: yes ? 'Setujui ${rp(x['amount'])}' : 'Tolak',
        top: [
          Text(
            '${x['name']}, ${x['number']}. ${yes && x['scope'] == 'full' ? 'Paketnya langsung tidak berlaku lagi.' : ''}',
          ),
        ],
      ),
    );
    if (r == null || !context.mounted) return;
    toast(context, 'Keputusan tersimpan');
    await reload();
  }

  @override
  Widget build(BuildContext context) => Loaded(
    (s) =>
        Future.wait([s.ask('GET', '/refunds'), s.ask('GET', '/attendance/pending'), s.ask('GET', '/leaves/pending')]),
    (context, all, reload) {
      final d = all[0] as List, wait = all[1] as List, leaves = all[2] as List;
      return PageList(
        onRefresh: reload,
        children: [
          if (d.isEmpty && wait.isEmpty && leaves.isEmpty) const Muted('Tidak ada yang menunggu persetujuan Anda.'),
          for (final x in leaves) LeaveReviewCard(x, reload),
          for (final x in wait) AttendanceReviewCard(x, reload),
          for (final x in d)
            Panel(
              title: 'Pengembalian uang',
              action: Text(rp(x['amount']), style: context.text.titleMedium),
              children: [
                Text('${x['name']}', style: context.text.titleSmall),
                Muted(
                  '${x['number']} · ${reasons[x['reason']]} · ${x['scope'] == 'full' ? 'seluruh tagihan' : 'kelebihan saja'}\nDiajukan ${x['requester']}, ${tgl(DateTime.parse(x['requested_at']).toLocal(), year: true)}',
                ),
                Text('${x['note']}'),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _decide(context, x, true, reload),
                        child: const Text('Setujui'),
                      ),
                    ),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _decide(context, x, false, reload),
                        child: const Text('Tolak'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      );
    },
  );
}
