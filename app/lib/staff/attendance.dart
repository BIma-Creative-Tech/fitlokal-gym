import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../calendar/common.dart';
import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'common.dart';

const _flags = {
  'outside': 'Di luar radius',
  'weak': 'GPS lemah',
  'no_gps': 'Tanpa GPS',
  'no_point': 'Titik cabang belum diatur',
  'mocked': 'Lokasi palsu',
};
DateTime _at(Object? iso) => gymTime(DateTime.parse('$iso'));
String _lama(Duration d) => '${d.inHours} jam ${d.inMinutes % 60} menit';
String _jarak(Object? m) => m == null ? 'jarak tidak diketahui' : '${ang(m as num)} meter dari titik cabang';

(String, Mood) _status(Map x) => switch (x['status']) {
  'review' => ('Menunggu dicek', Mood.warn),
  'approved' => ('Disetujui', Mood.good),
  'rejected' => ('Ditolak', Mood.bad),
  _ => x['out_at'] == null ? ('Sedang bekerja', Mood.plain) : ('Tercatat', Mood.good),
};

class _Row extends StatelessWidget {
  const _Row(this.x, {this.name = false, this.onTap});
  final Map x;
  final bool name;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final i = _at(x['in_at']), o = x['out_at'] == null ? null : _at(x['out_at']);
    final (label, mood) = _status(x);
    final time = '${jam(i)}${o == null ? '' : ' sampai ${jam(o)} · ${_lama(o.difference(i))}'}';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Line(name ? '${x['name']}' : hariTgl(i), '${name ? '${hariTgl(i)}, ' : ''}$time · ${x['in_branch']}'),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Pill(label, mood),
              if (x['missed'] == true) const Pill('Lupa absen pulang', Mood.warn),
              for (final f in {...x['in_flags'] as List, ...x['out_flags'] as List}) Pill(_flags[f] ?? '$f', Mood.warn),
            ],
          ),
          if (x['note'] != null) Muted('Catatan pemilik: ${x['note']}'),
        ],
      ),
    );
  }
}

/// Absen masuk dan pulang untuk coach dan admin.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});
  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  String? _branch;

  /// Langkah yang sedang berjalan, supaya jelas apa yang ditunggu.
  String? _step;
  void _say(String? t) {
    if (mounted) setState(() => _step = t);
  }

  Future<void> _go(String phase, String branch, Future<void> Function() reload) async {
    final s = AppState.read(context);
    try {
      _say('Mencari lokasi...');
      final at = await s.locate!();
      _say('Ambil foto wajah Anda');
      final img = s.lostPhoto ?? await s.selfie!();
      s.lostPhoto = null;
      if (img == null) return;
      _say('Mengirim...');
      Future<dynamic> send([String? reason]) => s.ask('POST', '/my/attendance/$phase', {
        'branchId': branch,
        'fix': at == null ? null : {'lat': at.lat, 'lon': at.lon, 'accuracy': at.accuracy, 'mocked': at.mocked},
        'image': base64Encode(img),
        'reason': ?reason,
      });
      Object? r;
      try {
        r = await send();
      } on ApiError catch (e) {
        if (e.code != 'need_reason' || !mounted) rethrow;
        _say(null);
        r = await sheet<Object>(
          context,
          (_) => FormSheet(
            'Perlu alasan',
            const [Field.text('reason', 'Alasan', required: true, min: 5, caps: TextCapitalization.sentences)],
            (v) => send(v['reason']),
            yes: 'Kirim absen',
            top: [Note(e.message), const Muted('Absen tetap tercatat dan dicek pemilik.')],
          ),
        );
      }
      if (r is! Map || !mounted) return;
      toast(
        context,
        '${phase == 'in' ? 'Absen masuk' : 'Absen pulang'} tercatat${r['review'] == true ? ', menunggu dicek pemilik' : ''}',
      );
    } finally {
      _say(null);
      // Jawaban server bisa hilang walaupun absennya tercatat, jadi selalu dimuat ulang.
      if (mounted) await reload();
    }
  }

  @override
  Widget build(BuildContext context) => Loaded((s) => s.ask('GET', '/my/attendance'), (context, d, reload) {
    final s = AppState.of(context), open = d['open'] as Map?, l = d['branches'] as List;
    if (l.isEmpty) return const PageList(children: [Note('Anda belum ditugaskan ke cabang. Hubungi pemilik.')]);
    final branch = l.any((b) => b['id'] == _branch)
        ? _branch!
        : l.any((b) => b['id'] == open?['branchId'])
        ? open!['branchId'] as String
        : l.first['id'] as String;
    final month = (d['history'] as List).where(
      (x) => _at(x['in_at']).month == gymNow().month && _at(x['in_at']).year == gymNow().year,
    );
    final can = s.locate != null && s.selfie != null;
    return PageList(
      onRefresh: reload,
      children: [
        HeroCard(
          children: [
            Text(hariTgl(gymNow())),
            Text(
              open == null ? 'Belum absen masuk' : 'Masuk pukul ${jam(_at(open['at']))}',
              style: context.text.displaySmall?.copyWith(color: Colors.white),
            ),
            if (open != null) Text('Sudah bekerja ${_lama(gymNow().difference(_at(open['at'])))}'),
            StatRow([
              (
                '${{for (final x in month)
                  if (x['status'] != 'rejected') x['work_on']}.length}',
                'hari bulan ini',
              ),
              ('${month.where((x) => x['status'] == 'review').length}', 'menunggu dicek'),
            ], onDark: true),
          ],
        ),
        if (l.length > 1)
          Pick<String>(
            'Cabang',
            {for (final b in l) b['id']: '${b['name']}'},
            branch,
            (v) => setState(() => _branch = v),
          ),
        if (_step != null) Note(_step!),
        FilledButton(
          onPressed: can && _step == null
              ? () => guard(context, () => _go(open == null ? 'in' : 'out', branch, reload))
              : null,
          child: Text(open == null ? 'Absen masuk' : 'Absen pulang'),
        ),
        Muted(
          'Absen memakai foto wajah dan lokasi ponsel, hanya saat tombol ini ditekan. Di luar ${d['radius']} meter dari cabang, Anda diminta memberi alasan. Foto dan titik lokasi dihapus setelah ${d['keepDays']} hari.',
        ),
        Panel(
          title: 'Riwayat 2 bulan',
          children: [
            Lines([for (final x in d['history']) _Row(x)], empty: 'Belum ada absensi.'),
          ],
        ),
      ],
    );
  });
}

/// Foto absensi, dimuat saat dibuka.
class _Shot extends StatelessWidget {
  const _Shot(this.id, this.phase);
  final String id, phase;
  @override
  Widget build(BuildContext context) => Loaded.box(
    (s) async {
      try {
        return base64Decode((await s.ask('GET', '/attendance/$id/photo/$phase'))['image']);
      } on ApiError catch (e) {
        if (e.status == 404) return e.message;
        rethrow;
      }
    },
    (context, d, _) => d is Uint8List
        ? ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(
              d,
              height: 220,
              fit: BoxFit.contain,
              semanticLabel: phase == 'in' ? 'Foto absen masuk' : 'Foto absen pulang',
              errorBuilder: (_, _, _) => const Muted('Foto tidak bisa ditampilkan.'),
            ),
          )
        : Muted('$d'),
  );
}

Future<void> _detail(BuildContext context, Map x, Future<void> Function() reload) async {
  final s = AppState.read(context);
  Widget part(String phase, String title) => Panel(
    title: title,
    children: [
      Text('${jam(_at(x['${phase}_at']))} di ${x['${phase}_branch']}', style: context.text.titleSmall),
      Muted(
        x['${phase}_accuracy'] == null
            ? 'Ponselnya tidak mendapat lokasi'
            : '${_jarak(x['${phase}_distance'])}, ketelitian GPS ${ang(x['${phase}_accuracy'] as num)} meter',
      ),
      if (x['${phase}_reason'] != null) Text('Alasan: ${x['${phase}_reason']}'),
      if ((x['photos'] as List).contains(phase)) _Shot(x['id'], phase) else const Muted('Foto sudah dihapus.'),
    ],
  );
  final yes = await sheet<bool>(
    context,
    (c) => SheetBody('${x['name']}', [
      Muted(hariTgl(_at(x['in_at']))),
      part('in', 'Masuk'),
      if (x['out_at'] != null) part('out', 'Pulang'),
      if (x['missed'] == true) const Note('Tidak ada absen pulang.'),
      if (x['status'] != 'ok' && (x['out_at'] != null || x['missed'] == true)) ...[
        if (x['status'] != 'approved')
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Setujui')),
        if (x['status'] != 'rejected')
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tolak')),
      ],
    ]),
  );
  if (yes == null || !context.mounted) return;
  final r = await sheet<Object>(
    context,
    (_) => FormSheet(
      yes ? 'Setujui absensi?' : 'Tolak absensi?',
      [Field.text('note', yes ? 'Catatan' : 'Alasan', required: !yes, caps: TextCapitalization.sentences)],
      (v) => s.ask('POST', '/attendance/${x['id']}/decide', {'approve': yes, 'note': ?v['note']}),
      yes: yes ? 'Setujui' : 'Tolak',
      top: [Muted('${x['name']} melihat keputusan dan catatan ini di riwayatnya.')],
    ),
  );
  if (r == null || !context.mounted) return;
  toast(context, 'Keputusan tersimpan');
  await reload();
}

class AttendanceReviewCard extends StatelessWidget {
  const AttendanceReviewCard(this.x, this.reload, {super.key});
  final Map x;
  final Future<void> Function() reload;
  @override
  Widget build(BuildContext context) => Panel(
    title: 'Absensi perlu dicek',
    children: [
      _Row(x, name: true),
      if (x['in_reason'] != null) Text('${x['in_reason']}'),
      if (x['out_reason'] != null && x['out_reason'] != x['in_reason']) Text('${x['out_reason']}'),
      FilledButton(onPressed: () => _detail(context, x, reload), child: const Text('Periksa')),
    ],
  );
}

/// Absensi semua karyawan dan titik lokasi cabang, untuk pemilik.
class AttendanceReview extends StatefulWidget {
  const AttendanceReview({super.key});
  @override
  State<AttendanceReview> createState() => _AttendanceReviewState();
}

class _AttendanceReviewState extends State<AttendanceReview> {
  String? _branch, _person;
  int _days = 7;

  Future<void> _point(BuildContext context, Map b, Future<void> Function() reload) async {
    final s = AppState.read(context), at = await s.locate!();
    if (at == null) throw ApiError('gps', 'Lokasi tidak ditemukan. Coba lagi di dekat jendela atau pintu masuk.');
    if (!context.mounted) return;
    if (!await confirm(
      context,
      'Jadikan titik ${b['name']}?',
      'Lokasi Anda sekarang menjadi titik absensi cabang ini, dengan ketelitian ${ang(at.accuracy)} meter. Pastikan Anda sedang berada di cabang.',
      yes: 'Simpan titik',
    )) {
      return;
    }
    await s.ask('PUT', '/branches/${b['id']}/point', {
      'lat': at.lat,
      'lon': at.lon,
      'accuracy': at.accuracy,
      'mocked': at.mocked,
    });
    if (context.mounted) toast(context, 'Titik ${b['name']} disimpan');
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final to = dayOf(gymNow());
    return Loaded(
      key: ValueKey('$_branch $_days'),
      (s) => Future.wait([
        s.ask(
          'GET',
          '/attendance?${rangeQuery(addDays(to, 1 - _days), to)}${_branch == null ? '' : '&branchId=$_branch'}',
        ),
        s.ask('GET', '/branches/points'),
      ]),
      (context, d, reload) {
        final all = d[0] as List, people = {for (final x in all) x['account_id'] as String: '${x['name']}'};
        final l = all.where((x) => !people.containsKey(_person) || x['account_id'] == _person).toList();
        return PageList(
          onRefresh: reload,
          children: [
            Choice<int>(const {7: '7 hari', 30: '30 hari', 90: '90 hari'}, _days, (v) => setState(() => _days = v)),
            Choice<String?>(
              {null: 'Semua cabang', for (final b in d[1]) b['id'] as String: '${b['name']}'},
              _branch,
              (v) => setState(() => _branch = v),
            ),
            if (people.length > 1)
              Pick<String?>(
                'Karyawan',
                {null: 'Semua karyawan', ...people},
                people.containsKey(_person) ? _person : null,
                (v) => setState(() => _person = v),
              ),
            Panel(
              children: [
                StatRow([
                  (
                    '${{for (final x in l)
                      if (x['status'] != 'rejected') '${x['account_id']}${x['work_on']}'}.length}',
                    'hari hadir',
                  ),
                  ('${l.where((x) => x['missed'] == true).length}', 'lupa pulang'),
                  ('${l.where((x) => x['status'] == 'review').length}', 'perlu dicek'),
                ]),
              ],
            ),
            Panel(
              title: 'Riwayat',
              children: [
                Lines([
                  for (final x in l) _Row(x, name: true, onTap: () => _detail(context, x, reload)),
                ], empty: 'Belum ada absensi di rentang ini.'),
                if (all.length == 500) const Muted('Menampilkan 500 terbaru. Persempit rentang atau cabangnya.'),
              ],
            ),
            Panel(
              title: 'Titik lokasi cabang',
              children: [
                const Muted('Berdiri di dalam cabang, lalu simpan lokasinya. Absensi dibandingkan dengan titik ini.'),
                Lines([
                  for (final b in d[1])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        Line(
                          '${b['name']}',
                          b['lat'] == null ? 'Belum diatur, semua absennya harus dicek' : 'Sudah diatur',
                          leading: Icon(
                            b['lat'] == null ? Icons.location_off_outlined : Icons.location_on_outlined,
                            color: b['lat'] == null ? context.tone.warn : context.tone.good,
                          ),
                        ),
                        BusyButton(
                          b['lat'] == null ? 'Simpan lokasi saya sekarang' : 'Ganti dengan lokasi saya sekarang',
                          AppState.read(context).locate == null ? null : () => _point(context, b, reload),
                          outlined: true,
                        ),
                      ],
                    ),
                ]),
              ],
            ),
          ],
        );
      },
    );
  }
}
