import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../staff/common.dart';

String freezeText(Map x) => '${tglIso(x['start'])} – ${tglIso(x['ends'])}, ${x['days']} hari';

bool _running(Map x, String today) => x['status'] == 'approved' && '${x['ends']}'.compareTo(today) >= 0;

(String, Mood) _status(Map x, String today) => switch (x['status']) {
  'pending' => ('Menunggu persetujuan', Mood.warn),
  'approved' =>
    !_running(x, today)
        ? ('Selesai', Mood.plain)
        : '${x['start']}'.compareTo(today) > 0
        ? ('Dijadwalkan', Mood.good)
        : ('Sedang freeze', Mood.warn),
  'rejected' => ('Ditolak', Mood.bad),
  _ => ('Dibatalkan', Mood.plain),
};

/// Formulir yang sama untuk member dan staf. Batasnya diperiksa server, di sini hanya ditampilkan.
Future<bool> _ask(BuildContext context, String path, Map r, {required bool staff}) async {
  final s = AppState.read(context);
  final ok = await sheet<Object>(
    context,
    (_) => FormSheet(
      staff ? 'Freeze membership' : 'Ajukan freeze',
      [
        Field.date('start', 'Mulai tanggal', value: isoDay(gymNow()), required: true, help: 'Contoh 15-02-2027'),
        Field.count('days', 'Berapa hari', value: r['freezeMinDays'], required: true),
        const Field.text('reason', 'Alasan', required: true, min: 3, caps: TextCapitalization.sentences),
      ],
      (v) => s.ask('POST', path, v),
      yes: staff ? 'Freeze sekarang' : 'Kirim pengajuan',
      top: [
        Muted(
          '${r['freezeMinDays']} sampai ${r['freezeMaxDays']} hari sekali freeze, paling banyak ${r['freezeDaysPerYear']} hari setahun.',
        ),
        const Muted('Kelas dan sesi PT selama freeze dibatalkan, dan kuotanya kembali.'),
      ],
    ),
  );
  return ok != null;
}

class _Row extends StatelessWidget {
  const _Row(this.x, this.today, {this.button});
  final Map x;
  final String today;
  final Widget? button;
  @override
  Widget build(BuildContext context) {
    final (label, mood) = _status(x, today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Line(freezeText(x), '${x['reason']}'),
        Wrap(children: [Pill(label, mood)]),
        if (x['decision_note'] != null) Muted('Catatan: ${x['decision_note']}'),
        ?button,
      ],
    );
  }
}

/// Freeze milik member: mengajukan, membatalkan pengajuan, dan melihat riwayat.
class FreezeScreen extends StatelessWidget {
  const FreezeScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Freeze membership')),
    body: Loaded((s) => s.ask('GET', '/my/freezes'), (context, d, reload) {
      final s = AppState.of(context), r = s.my['freezeRules'] as Map? ?? const {}, l = d as List;
      final today = isoDay(gymNow()), pending = l.any((x) => x['status'] == 'pending');
      Future<void> done(String text) async {
        toast(context, text);
        await reload();
        await s.refreshMy();
      }

      return PageList(
        onRefresh: reload,
        children: [
          Panel(
            title: 'Cara kerjanya',
            children: [
              const Text(
                'Selama freeze, Anda tidak bisa check-in. Masa aktif diperpanjang sebanyak hari yang dibekukan.',
              ),
              if (r.isNotEmpty)
                Muted(
                  '${r['freezeMinDays']} sampai ${r['freezeMaxDays']} hari sekali freeze, paling banyak ${r['freezeDaysPerYear']} hari setahun. '
                  'Bisa diajukan sampai ${r['freezeAheadDays']} hari sebelumnya.',
                ),
            ],
          ),
          if (pending)
            const Muted('Pengajuan Anda sedang diperiksa gym.')
          else if (r.isNotEmpty && s.membership['until'] != null)
            FilledButton(
              onPressed: () async {
                if (await _ask(context, '/my/freezes', r, staff: false) && context.mounted) {
                  await done('Pengajuan terkirim');
                }
              },
              child: const Text('Ajukan freeze'),
            )
          else
            const Muted('Freeze hanya untuk membership yang aktif.'),
          Panel(
            title: 'Riwayat',
            children: [
              Lines([
                for (final x in l)
                  _Row(
                    x,
                    today,
                    button: x['status'] == 'pending'
                        ? BusyButton('Batalkan pengajuan', () async {
                            await s.ask('POST', '/my/freezes/${x['id']}/cancel');
                            if (context.mounted) await done('Pengajuan dibatalkan');
                          }, outlined: true)
                        : _running(x, today)
                        ? const Muted('Ingin berhenti lebih awal? Hubungi meja depan.')
                        : null,
                  ),
              ], empty: 'Anda belum pernah freeze.'),
            ],
          ),
        ],
      );
    }),
  );
}

/// Freeze satu member, dibuka dari halaman member. Yang dicatat staf langsung berlaku.
class MemberFreezes extends StatelessWidget {
  const MemberFreezes(this.id, this.name, {super.key, required this.active});
  final String id, name;
  final bool active;

  Future<void> _end(BuildContext context, Map x, bool started, Future<void> Function() reload) async {
    final wait = x['status'] == 'pending';
    if (!await confirm(
          context,
          started ? 'Hentikan freeze sekarang?' : 'Batalkan freeze?',
          wait
              ? 'Pengajuan $name dibatalkan.'
              : started
              ? '$name aktif lagi hari ini. Hari yang belum terpakai dikurangi dari masa aktifnya.'
              : 'Masa aktif $name kembali seperti sebelum freeze.',
          yes: started ? 'Hentikan' : 'Batalkan freeze',
          danger: true,
        ) ||
        !context.mounted) {
      return;
    }
    await guard(context, () async {
      await AppState.read(context).ask('POST', '/freezes/${x['id']}/end');
      if (context.mounted) toast(context, started ? 'Freeze dihentikan' : 'Freeze dibatalkan');
      await reload();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Freeze')),
    body: Loaded((s) => s.ask('GET', '/members/$id/freezes'), (context, d, reload) {
      final l = d as List, today = isoDay(gymNow()), rules = AppState.of(context).me['gym']['rules'] as Map;
      return PageList(
        onRefresh: reload,
        children: [
          if (active && !l.any((x) => x['status'] == 'pending'))
            FilledButton(
              onPressed: () async {
                if (await _ask(context, '/members/$id/freezes', rules, staff: true) && context.mounted) {
                  toast(context, 'Freeze dicatat');
                  await reload();
                }
              },
              child: const Text('Freeze membership'),
            ),
          Panel(
            title: name,
            children: [
              Lines([
                for (final x in l)
                  _Row(
                    x,
                    today,
                    button: x['status'] == 'pending'
                        ? const Muted('Putuskan di menu Freeze member.')
                        : _running(x, today)
                        ? OutlinedButton(
                            onPressed: () => _end(context, x, '${x['start']}'.compareTo(today) <= 0, reload),
                            child: Text('${x['start']}'.compareTo(today) <= 0 ? 'Hentikan sekarang' : 'Batalkan'),
                          )
                        : null,
                  ),
              ], empty: 'Belum pernah freeze.'),
            ],
          ),
        ],
      );
    }),
  );
}

/// Pengajuan freeze dari member. Untuk admin dan pemilik.
class FreezeRequests extends StatelessWidget {
  const FreezeRequests({super.key});

  Future<void> _decide(BuildContext context, Map x, bool yes, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        yes ? 'Setujui freeze?' : 'Tolak freeze?',
        [Field.text('note', yes ? 'Catatan' : 'Alasan', required: !yes, caps: TextCapitalization.sentences)],
        (v) => s.ask('POST', '/freezes/${x['id']}/decide', {'approve': yes, 'note': ?v['note']}),
        yes: yes ? 'Ya, setujui' : 'Tolak pengajuan',
        top: [
          Muted(
            yes
                ? 'Masa aktif ${x['name']} diperpanjang ${x['days']} hari. Jadwalnya selama freeze dibatalkan dan kuotanya kembali.'
                : 'Alasannya dikirim ke ${x['name']}.',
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
    (s) => s.ask('GET', '/freezes'),
    (context, d, reload) => PageList(
      onRefresh: reload,
      children: [
        if ((d as List).isEmpty) const Muted('Tidak ada pengajuan freeze.'),
        for (final x in d)
          Panel(
            title: '${x['name']}',
            children: [
              Text('Mulai ${tglIso(x['start'])}, ${x['days']} hari'),
              Text('${x['reason']}'),
              if (x['note'] != null) Muted('${x['note']}'),
              Muted('${x['code']}, ${x['branch']}'),
              FilledButton(onPressed: () => _decide(context, x, true, reload), child: const Text('Setujui')),
              OutlinedButton(onPressed: () => _decide(context, x, false, reload), child: const Text('Tolak')),
            ],
          ),
      ],
    ),
  );
}
