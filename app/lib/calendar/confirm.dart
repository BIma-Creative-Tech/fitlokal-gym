import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../staff/common.dart';
import 'common.dart';

/// Lima bintang. Nol berarti belum dinilai.
class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.onPick, this.size = 18});
  final num value;
  final ValueChanged<int>? onPick;
  final double size;
  @override
  Widget build(BuildContext context) {
    Widget star(int i) => Icon(
      i <= value.round() ? Icons.star : Icons.star_border,
      size: size,
      color: i <= value.round() ? context.tone.accent : context.tone.muted,
    );
    return onPick == null
        ? Semantics(
            label: 'Nilai ${ang(value, 1)} dari 5',
            excludeSemantics: true,
            child: Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 1; i <= 5; i++) star(i)]),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i bintang',
                  isSelected: i == value,
                  padding: EdgeInsets.zero,
                  onPressed: () => onPick!(i),
                  icon: star(i),
                ),
            ],
          );
  }
}

/// Sesi PT yang dicatat hadir oleh coach dan belum dijawab member. Tampil di Beranda.
class ConfirmPanel extends StatelessWidget {
  const ConfirmPanel(this.e, {super.key});
  final Map e;

  Future<void> _done(BuildContext context, String text) async {
    toast(context, text);
    await AppState.read(context).refreshMy();
  }

  Future<void> _yes(BuildContext context) async {
    final r = await sheet<bool>(context, (_) => _RateSheet(e));
    if (r == true && context.mounted) await _done(context, 'Terima kasih, sesi dikonfirmasi');
  }

  Future<void> _no(BuildContext context) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        'Sesi ini tidak terjadi?',
        const [Field.text('note', 'Apa yang terjadi', required: true, min: 3, caps: TextCapitalization.sentences)],
        (v) => s.ask('POST', '/my/sessions/${e['id']}', {'ok': false, 'note': v['note']}),
        yes: 'Kirim ke admin',
        top: [
          Muted('${e['name']}, ${waktu(e)}.'),
          const Muted('Admin akan mengecek. Bila sesinya memang tidak terjadi, kuota Anda kembali.'),
        ],
      ),
    );
    if (r != null && context.mounted) await _done(context, 'Terkirim ke admin');
  }

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Konfirmasi sesi PT',
    children: [
      Text('${e['name']}', style: context.text.titleSmall),
      Muted('${waktu(e)}, ${e['branch']}'),
      FilledButton(onPressed: () => _yes(context), child: const Text('Benar, saya latihan')),
      OutlinedButton(onPressed: () => _no(context), child: const Text('Sesi ini tidak terjadi')),
    ],
  );
}

class _RateSheet extends StatefulWidget {
  const _RateSheet(this.e);
  final Map e;
  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  int _n = 0;
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetBody('Bagaimana sesinya?', [
    Muted('${widget.e['name']}, ${waktu(widget.e)}'),
    Stars(_n, size: 36, onPick: (v) => setState(() => _n = v)),
    if (_n > 0)
      TextField(
        key: const ValueKey('note'),
        controller: _note,
        textCapitalization: TextCapitalization.sentences,
        maxLength: 300,
        decoration: const InputDecoration(labelText: 'Catatan', helperText: 'Boleh kosong'),
      ),
    const Muted(
      'Coach hanya melihat rata-rata dari setiap lima penilaian. Nama dan catatan Anda hanya dilihat admin dan pemilik.',
    ),
    BusyButton(_n == 0 ? 'Konfirmasi tanpa nilai' : 'Kirim', () async {
      final nav = Navigator.of(context), t = _note.text.trim();
      if (_n > 0 && t.isNotEmpty && t.length < 3) throw FormError('Catatan minimal 3 huruf.');
      await AppState.read(context).ask('POST', '/my/sessions/${widget.e['id']}', {
        'ok': true,
        if (_n > 0) 'rating': _n,
        if (_n > 0 && t.isNotEmpty) 'note': t,
      });
      if (mounted) nav.pop(true);
    }),
  ]);
}

/// Sesi yang dibantah atau tidak dijawab member, dan nilai dari member. Untuk admin dan pemilik.
class SessionsScreen extends StatelessWidget {
  const SessionsScreen({super.key});

  Future<void> _decide(BuildContext context, Map x, bool yes, Future<void> Function() reload) async {
    final s = AppState.read(context);
    final r = await sheet<Object>(
      context,
      (_) => FormSheet(
        yes ? 'Sesi ini terjadi?' : 'Sesi ini tidak terjadi?',
        [Field.text('note', yes ? 'Catatan' : 'Alasan', required: !yes, caps: TextCapitalization.sentences)],
        (v) => s.ask('POST', '/sessions/${x['id']}/decide', {'approve': yes, 'note': ?v['note']}),
        yes: yes ? 'Ya, terjadi' : 'Batalkan sesi',
        top: [
          Muted(
            yes
                ? 'Sesi dihitung untuk komisi ${x['trainer']}.'
                : 'Kuota ${x['member']} kembali dan sesi tidak dihitung untuk komisi.',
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
    (s) => Future.wait([s.ask('GET', '/sessions/review'), s.ask('GET', '/ratings')]),
    (context, d, reload) {
      final l = d[0] as List, r = d[1] as Map;
      return PageList(
        onRefresh: reload,
        children: [
          if (l.isEmpty) const Muted('Tidak ada sesi yang perlu dicek.'),
          for (final x in l)
            Panel(
              title: '${x['member']}',
              children: [
                Text('${x['name']}, ${waktu(x)}'),
                Wrap(
                  children: [
                    x['review'] == 'disputed'
                        ? const Pill('Dibantah member', Mood.bad)
                        : const Pill('Belum dijawab member', Mood.warn),
                  ],
                ),
                if (x['review_note'] != null) Text('"${x['review_note']}"'),
                Muted('${x['branch']}. Dicatat hadir oleh ${x['marked_by'] ?? 'staf'}.'),
                FilledButton(onPressed: () => _decide(context, x, true, reload), child: const Text('Sesi terjadi')),
                OutlinedButton(onPressed: () => _decide(context, x, false, reload), child: const Text('Tidak terjadi')),
              ],
            ),
          Panel(
            title: 'Nilai coach, ${r['days']} hari terakhir',
            children: [
              Lines([
                for (final x in r['coaches'])
                  Line(
                    '${x['name']}',
                    '${x['n']} penilaian',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Text(ang(x['avg'], 1), style: context.text.titleSmall),
                        Icon(Icons.star, size: 18, color: context.tone.accent),
                      ],
                    ),
                  ),
              ], empty: 'Belum ada penilaian.'),
            ],
          ),
          if ((r['latest'] as List).isNotEmpty)
            Panel(
              title: 'Penilaian terbaru',
              children: [
                Lines([
                  for (final x in r['latest'])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 4,
                      children: [
                        Text('${x['member']} untuk ${x['trainer']}', style: context.text.titleSmall),
                        Align(alignment: Alignment.centerLeft, child: Stars(x['rating'])),
                        if (x['rating_note'] != null) Text('${x['rating_note']}'),
                        Muted(hariTgl(startOf(x))),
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
