import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'common.dart';
import 'members.dart';
import 'shell.dart';

/// Layar pertama admin: kunjungan, uang hari ini, dan yang perlu ditindak.
class DeskScreen extends StatelessWidget {
  const DeskScreen({super.key});
  @override
  Widget build(BuildContext context) => Loaded(
    (s) => Future.wait([
      s.ask('GET', '/summary'),
      s.ask('GET', '/registrations'),
      s.ask('GET', '/invoices'),
      s.ask('GET', '/expiring'),
      s.ask('GET', '/sessions/review'),
      s.ask('GET', '/freezes'),
    ]),
    (context, d, reload) {
      final sum = d[0] as List, late = (d[2] as List).where((x) => x['late'] == true).toList(), exp = d[3] as List;
      num all(String k) => sum.fold(0, (a, x) => a + (x[k] as num));
      return PageList(
        onRefresh: reload,
        children: [
          HeroCard(
            children: [
              Text('Halo, ${AppState.of(context).me['name']}'),
              Text('${ang(all('visits'))} kunjungan', style: context.text.displaySmall?.copyWith(color: Colors.white)),
              StatRow([
                (ang(all('inside')), 'sedang di gym'),
                (ang(all('active')), 'member aktif'),
                (rpShort(all('received')), 'diterima'),
              ], onDark: true),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => StaffShell.go(context, 'scan'),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => newMember(context, reload),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Member baru'),
                ),
              ),
            ],
          ),
          Panel(
            title: 'Perlu ditindak',
            children: [
              Lines([
                for (final (page, n, title, sub) in [
                  ('daftar', d[1]['total'] as int, 'Pendaftaran', 'Hubungi dan lengkapi datanya'),
                  (
                    'tagihan',
                    late.length,
                    'Tagihan lewat jatuh tempo',
                    rp(late.fold<num>(0, (a, x) => a + x['amount'] - x['paid'])),
                  ),
                  ('sesi', (d[4] as List).length, 'Sesi PT perlu dicek', 'Dibantah atau belum dijawab member'),
                  ('freeze', (d[5] as List).length, 'Pengajuan freeze', 'Setujui atau tolak'),
                  ('habis', exp.length, 'Membership hampir atau baru habis', 'Tawarkan perpanjangan'),
                ])
                  Line(
                    title,
                    sub,
                    trailing: Pill('$n', n == 0 ? Mood.good : Mood.warn),
                    onTap: () => StaffShell.go(context, page),
                  ),
              ]),
            ],
          ),
          if (sum.length > 1)
            for (final x in sum)
              Panel(
                title: '${x['name']}',
                children: [
                  StatRow([('${x['visits']}', 'kunjungan'), ('${x['inside']}', 'di gym'), ('${x['active']}', 'aktif')]),
                  Muted('Diterima ${rp(x['received'])} · belum dibayar ${rp(x['outstanding'])}'),
                ],
              ),
        ],
      );
    },
  );
}

/// Kamera langsung terbuka. Satu scan mengenali member yang masuk atau pulang.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  late String? _branch = AppState.read(context).branches.firstOrNull?['id'];
  final _q = TextEditingController();
  bool _busy = false;
  String? _token, _member;
  DateTime _seen = DateTime(0), _wait = DateTime(0);
  List<dynamic>? _found;
  Widget? _result;
  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Kamera membaca kode yang sama berkali-kali, dan kode member berganti tiap 30 detik. Member yang sudah berhasil baru
  /// diproses lagi setelah QR-nya tidak terlihat 10 detik, supaya yang baru masuk tidak langsung tercatat pulang.
  void _code(String t) {
    final n = now(), id = t.split('.').first, gone = n.difference(_seen).inSeconds >= 10;
    if (t == _token || id == _member) _seen = n;
    if (_busy || _branch == null || n.isBefore(_wait) || ((t == _token || id == _member) && !gone)) return;
    _token = t;
    _seen = n;
    _send({'token': t}, id);
  }

  Future<void> _send(Map<String, dynamic> who, [String? id]) async {
    if (_busy || _branch == null) return;
    setState(() => _busy = true);
    try {
      final r = await AppState.read(context).ask('POST', '/visits/scan', {'branchId': _branch, ...who});
      if (!mounted) return;
      _member = id;
      final ok = r['result'] == 'in' || r['result'] == 'out';
      _show(
        '${r['member']['name']}',
        switch (r['result']) {
          'in' => 'Check-in berhasil',
          'out' => 'Check-out berhasil, ${r['minutes']} menit',
          'already_in' => 'Baru saja check-in',
          _ => 'Baru saja check-out',
        },
        'Aktif sampai ${tglIso(r['until'])}${(r['points'] ?? 0) > 0 ? ' · +${r['points']} poin' : ''}',
        ok ? Mood.good : Mood.warn,
      );
      _found = null;
      _q.clear();
    } on ApiError catch (e) {
      if (id != null && e.offline) {
        // Dicoba lagi otomatis setelah koneksi kembali.
        _token = null;
        if (_member == id) _member = null;
        _wait = now().add(const Duration(seconds: 3));
      }
      if (mounted) _show('Ditolak', e.message, '', Mood.bad);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String title, String text, String sub, Mood m) => _result = Semantics(
    liveRegion: true,
    child: Panel(
      color: switch (m) {
        Mood.good => context.tone.goodBg,
        Mood.bad => context.tone.badBg,
        _ => context.tone.warnBg,
      },
      children: [
        Row(
          spacing: 12,
          children: [
            Icon(
              m == Mood.good
                  ? Icons.check_circle
                  : m == Mood.bad
                  ? Icons.cancel
                  : Icons.info,
              size: 34,
              color: switch (m) {
                Mood.good => context.tone.good,
                Mood.bad => context.tone.bad,
                _ => context.tone.warn,
              },
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.headlineSmall),
                  Text(text, style: context.text.bodyMedium),
                  if (sub.isNotEmpty) Muted(sub),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Future<void> _search() async {
    if (_q.text.trim().length < 3) return toast(context, 'Ketik minimal 3 huruf.');
    final l = await AppState.read(context)
        .ask('GET', '/frontdesk/search?q=${Uri.encodeQueryComponent(_q.text.trim())}');
    if (mounted) setState(() => _found = l);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    return PageList(
      children: [
        if (s.branches.length > 1)
          Pick(
            'Cabang',
            {for (final b in s.branches) b['id'] as String: '${b['name']}'},
            _branch!,
            (v) => setState(() => _branch = v),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 260,
            child: Stack(
              fit: StackFit.expand,
              children: [
                s.scanner?.call(_code) ?? const ColoredBox(color: Colors.black),
                Center(
                  child: IgnorePointer(
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white70, width: 3),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ),
                if (_busy) const Align(alignment: Alignment.bottomCenter, child: LinearProgressIndicator()),
              ],
            ),
          ),
        ),
        ?_result,
        const Muted('Arahkan ke QR di aplikasi member. Scan pertama untuk masuk, scan berikutnya untuk pulang.'),
        TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search().catchError((Object e) => mounted ? toast(this.context, '$e') : null),
          decoration: const InputDecoration(labelText: 'Nama atau kode member', prefixIcon: Icon(Icons.search)),
        ),
        BusyButton('Cari', _search, outlined: true),
        if (_found != null)
          Panel(
            children: [
              Lines([
                for (final x in _found!)
                  PersonLine(
                    '${x['name']}',
                    '${x['code']}',
                    pills: [
                      x['inside'] == true
                          ? const Pill('Sedang di gym', Mood.good)
                          : x['active'] == true
                          ? const Pill('Aktif')
                          : const Pill('Tidak aktif', Mood.bad),
                    ],
                    trailing: TextButton(
                      onPressed: _busy ? null : () => _send({'memberId': x['id']}),
                      child: Text(x['inside'] == true ? 'Check-out' : 'Check-in'),
                    ),
                  ),
              ], empty: 'Member tidak ditemukan.'),
            ],
          ),
      ],
    );
  }
}
