import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'common.dart';

const _nama = [
  ...['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni'],
  ...['Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'],
];
String _iso(DateTime d) => isoDay(d).substring(0, 7);
String bulan(String m) => '${_nama[int.parse(m.substring(5)) - 1]} ${m.substring(0, 4)}';
String _rp(num x) => x < 0 ? '-${rp(-x)}' : rp(x);

/// Rincian satu bulan. Dipakai pemilik sebelum menyetujui dan karyawan di slipnya, supaya angkanya sama.
List<Widget> _detail(Map x, {Widget Function(Map j)? drop}) {
  Widget row(String a, String b, num n, {Widget? end}) => Line(
    a,
    b,
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(_rp(n)), ?end]),
  );
  return [
    row('Gaji pokok', 'Per bulan', x['base']),
    if (x['daily'] > 0 || x['days'] > 0)
      row('Uang hadir', '${x['days']} hari x ${rp(x['daily'])}', x['days'] * x['daily']),
    if (x['per_session'] > 0 || x['sessions'] > 0)
      row('Komisi sesi PT', '${x['sessions']} sesi x ${rp(x['per_session'])}', x['sessions'] * x['per_session']),
    if (x['free_sessions'] > 0)
      row(
        'Komisi sesi gratis',
        '${x['free_sessions']} sesi x ${rp(x['per_free'])}',
        x['free_sessions'] * x['per_free'],
      ),
    for (final j in x['adjust'])
      row(j['amount'] < 0 ? 'Potongan' : 'Bonus', '${j['reason']}', j['amount'], end: drop?.call(j)),
  ];
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.value);
  final String label;
  final num value;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(label, style: context.text.titleSmall),
      Text(_rp(value), style: context.text.titleLarge),
    ],
  );
}

/// Rekap gaji semua karyawan dalam sebulan. Hanya untuk pemilik.
class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});
  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  late final DateTime _last = DateTime(now().year, now().month);
  late DateTime _m = _last;
  void _go(int d) => setState(() => _m = DateTime(_m.year, _m.month + d));

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(
          children: [
            IconButton(tooltip: 'Bulan sebelumnya', onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text(bulan(_iso(_m)), textAlign: TextAlign.center, style: context.text.titleMedium),
            ),
            IconButton(
              tooltip: 'Bulan berikutnya',
              onPressed: _m.isBefore(_last) ? () => _go(1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
      Expanded(
        child: Loaded(key: ValueKey(_m), (s) => s.ask('GET', '/payroll?month=${_iso(_m)}'), (context, d, reload) {
          final l = d['people'] as List;
          return PageList(
            onRefresh: reload,
            children: [
              Panel(
                children: [
                  _Total('Total gaji', l.fold<num>(0, (a, x) => a + x['total'])),
                  Muted('${l.where((x) => x['approved'] == true).length} dari ${l.length} karyawan sudah disetujui'),
                ],
              ),
              Panel(
                title: 'Karyawan',
                children: [
                  Lines([
                    for (final x in l)
                      Line(
                        '${x['name']}',
                        '${x['role'] == 'trainer' ? 'Coach' : 'Admin'}, ${_rp(x['total'])}',
                        trailing: x['approved'] == true
                            ? const Pill('Disetujui', Mood.good)
                            : x['has_scheme'] != true
                            ? const Pill('Belum diatur', Mood.warn)
                            : null,
                        onTap: () async {
                          await Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => _PersonPage(x['id'], _iso(_m))));
                          await reload();
                        },
                      ),
                  ], empty: 'Belum ada karyawan.'),
                ],
              ),
            ],
          );
        }),
      ),
    ],
  );
}

class _PersonPage extends StatelessWidget {
  const _PersonPage(this.id, this.month);
  final String id, month;

  Future<void> _form(
    BuildContext context,
    Future<void> Function() reload,
    String title,
    List<Field> fields,
    Future<Object?> Function(AppState s, Map<String, dynamic> v) send, {
    List<Widget> top = const [],
  }) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(context, (_) => FormSheet(title, fields, (v) => send(s, v), top: top));
    if (r == null || !context.mounted) return;
    toast(context, 'Tersimpan');
    await reload();
  }

  Future<void> _scheme(BuildContext context, Map x, Future<void> Function() reload) => _form(
    context,
    reload,
    'Skema gaji ${x['name']}',
    [
      Field.count(
        'base',
        'Gaji pokok per bulan',
        value: x['scheme_base'] ?? x['base'],
        required: true,
        help: 'Isi 0 untuk freelance',
      ),
      Field.count('daily', 'Uang hadir per hari', value: x['daily'], required: true),
      if (x['role'] == 'trainer')
        Field.count('perSession', 'Komisi per sesi PT', value: x['per_session'], required: true),
    ],
    (s, v) => s.ask('PUT', '/payroll/$id/scheme', {'month': month, 'perSession': 0, ...v}),
    top: [Muted('Berlaku mulai ${bulan(month)} dan seterusnya. Bulan sebelumnya tidak berubah.')],
  );

  Future<void> _adjust(BuildContext context, Future<void> Function() reload) {
    // Kunci tetap sama selama lembarnya terbuka, jadi menekan Simpan lagi setelah koneksi putus tidak mencatat dua kali.
    final key = uuid();
    return _form(
      context,
      reload,
      'Bonus atau potongan',
      const [
        Field.pick('kind', 'Jenis', {'plus': 'Bonus', 'minus': 'Potongan'}, value: 'plus'),
        Field.count('amount', 'Jumlah', required: true),
        Field.text('reason', 'Alasan', required: true, min: 3, caps: TextCapitalization.sentences),
      ],
      (s, v) {
        final n = v['amount'] as int;
        if (n <= 0) throw FormError('Jumlah harus lebih dari nol.');
        return s.ask('POST', '/payroll/adjust', {
          'accountId': id,
          'month': month,
          'amount': v['kind'] == 'minus' ? -n : n,
          'reason': v['reason'],
          'key': key,
        });
      },
    );
  }

  Future<void> _approve(BuildContext context, Map x, bool running, Future<void> Function() reload) async {
    if (!await confirm(
          context,
          'Setujui ${_rp(x['total'])}?',
          'Gaji ${x['name']} untuk ${bulan(month)} terkunci dan slipnya bisa dibuka karyawan. '
              '${running ? 'Bulan ini belum selesai. Absensi dan sesi setelah ini masuk ke gaji bulan berikutnya.' : 'Koreksi setelah ini dicatat di bulan berikutnya.'}',
          yes: 'Setujui',
        ) ||
        !context.mounted) {
      return;
    }
    await guard(context, () async {
      await AppState.read(context)
          .ask('POST', '/payroll/approve', {'accountId': id, 'month': month, 'total': x['total']});
      if (context.mounted) toast(context, 'Gaji disetujui');
    });
    await reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(bulan(month))),
    body: Loaded((s) => s.ask('GET', '/payroll?month=$month'), (context, d, reload) {
      final x = (d['people'] as List).firstWhere((x) => x['id'] == id, orElse: () => null);
      if (x == null) return const PageList(children: [Muted('Tidak ada data gaji di bulan ini.')]);
      final done = x['approved'] == true;
      final open = [
        if (!done && x['sessions_open'] > 0) '${x['sessions_open']} sesi PT belum dikonfirmasi',
        if (!done && x['days_open'] > 0) '${x['days_open']} absensi belum selesai diperiksa',
      ];
      return PageList(
        onRefresh: reload,
        children: [
          Panel(
            title: '${x['name']}',
            children: [
              if (done)
                Wrap(children: [Pill('Disetujui ${tgl(DateTime.parse(x['approved_at']).toLocal())}', Mood.good)]),
              _Total('Total', x['total']),
              Lines(
                _detail(
                  x,
                  drop: done
                      ? null
                      : (j) => IconButton(
                          tooltip: 'Hapus ${j['reason']}',
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => guard(context, () async {
                            await AppState.read(context).ask('DELETE', '/payroll/adjust/${j['id']}');
                            await reload();
                          }),
                        ),
                ),
              ),
            ],
          ),
          if (open.isNotEmpty)
            Note('${open.join(' dan ')}. Yang disahkan setelah gaji disetujui masuk bulan berikutnya.'),
          if (!done) ...[
            if (x['active'] == false)
              const Note(
                'Karyawan ini sudah nonaktif, jadi gaji pokoknya tidak dihitung. Bila masih ada haknya, tambahkan sebagai bonus.',
              ),
            if (x['has_scheme'] != true)
              const Note('Skema gaji belum diisi untuk bulan ini.')
            else
              FilledButton(
                onPressed: () => _approve(context, x, d['running'] == true, reload),
                child: const Text('Setujui gaji'),
              ),
            OutlinedButton(onPressed: () => _adjust(context, reload), child: const Text('Tambah bonus atau potongan')),
            OutlinedButton(onPressed: () => _scheme(context, x, reload), child: const Text('Atur skema gaji')),
          ] else
            const Muted('Gaji ini terkunci. Koreksi dicatat sebagai bonus atau potongan di bulan berikutnya.'),
        ],
      );
    }),
  );
}

/// Slip gaji karyawan. Password diminta setiap kali halaman dibuka, dan slip tertutup lagi saat aplikasi ditinggalkan.
class MyPayScreen extends StatefulWidget {
  const MyPayScreen({super.key});
  @override
  State<MyPayScreen> createState() => _MyPayScreenState();
}

class _MyPayScreenState extends State<MyPayScreen> {
  final _pass = TextEditingController();
  List? _slips;
  late final AppLifecycleListener _life;
  late final AppState _s = AppState.read(context);

  /// Naik setiap kali aplikasi ditinggalkan. Jawaban server yang datang terlambat tidak membuka slip lagi.
  int _n = 0;
  @override
  void initState() {
    super.initState();
    _s.hideScreen(true);
    _life = AppLifecycleListener(
      onHide: () => setState(() {
        _n++;
        _slips = null;
      }),
    );
  }

  @override
  void dispose() {
    _s.hideScreen(false);
    _life.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_pass.text.isEmpty) throw FormError('Isi password dulu.');
    final n = _n, r = await _s.ask('POST', '/my/payslips', {'password': _pass.text});
    if (!mounted) return;
    _pass.clear();
    if (n == _n) setState(() => _slips = r as List);
  }

  @override
  Widget build(BuildContext context) {
    final l = _slips;
    if (l == null) {
      return PageList(
        children: [
          Panel(
            title: 'Slip gaji terkunci',
            children: [
              const Muted('Masukkan password akun Anda. Slip terkunci lagi saat Anda pindah menu.'),
              TextField(
                key: const ValueKey('pass'),
                controller: _pass,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              BusyButton('Buka slip gaji', _open),
            ],
          ),
        ],
      );
    }
    return PageList(
      children: [
        if (l.isEmpty) const Muted('Belum ada slip gaji yang disetujui.'),
        for (final x in l)
          Panel(
            title: bulan(x['month']),
            children: [
              _Total('Diterima', x['total']),
              Lines(_detail(x)),
              Muted('Disetujui ${tgl(DateTime.parse(x['approved_at']).toLocal(), year: true)}'),
            ],
          ),
      ],
    );
  }
}
