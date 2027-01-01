import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';

void openRewards(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RewardScreen()));

/// Ajakan singkat sesuai keadaan minggu ini.
String streakHint(Map streak, Map rules) {
  final need = rules['streakDays'] as int, left = need - (streak['thisWeek'] as int), weeks = streak['weeks'] as int;
  if (left > 0) {
    return weeks == 0
        ? 'Datang $left hari minggu ini untuk memulai streak.'
        : 'Datang $left hari lagi sebelum Minggu supaya streak berlanjut.';
  }
  final every = rules['streakWeeks'] as int, next = every - weeks % every;
  return rules['streak'] == 0
      ? 'Minggu ini sudah aman.'
      : 'Minggu ini aman. Bonus ${rules['streak']} poin $next minggu lagi.';
}

/// Delapan minggu terakhir. Lingkaran terisi berarti minggu itu memenuhi syarat streak.
class StreakWeeks extends StatelessWidget {
  const StreakWeeks(this.recent, this.need, {super.key});
  final List recent;
  final int need;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      label: '${recent.where((w) => w['days'] >= need).length} dari ${recent.length} minggu terakhir memenuhi streak',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, w) in recent.indexed)
            Expanded(
              child: Column(
                spacing: 4,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: w['days'] >= need ? c.primary : null,
                      border: Border.all(
                        color: w['days'] >= need || i == recent.length - 1 ? c.primary : c.outlineVariant,
                        width: 2,
                      ),
                    ),
                    child: w['days'] >= need ? Icon(Icons.check, size: 16, color: c.onPrimary) : null,
                  ),
                  FittedBox(
                    child: Text(
                      i == recent.length - 1
                          ? 'Ini'
                          : i.isEven
                          ? tgl(DateTime.parse(w['week']))
                          : ' ',
                      style: context.text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class RewardPanel extends StatelessWidget {
  const RewardPanel(this.r, {super.key});
  final Map<String, dynamic> r;
  @override
  Widget build(BuildContext context) => Panel(
    onTap: () => openRewards(context),
    children: [
      Line(
        r['streak']['weeks'] == 0 ? 'Mulai streak Anda' : 'Streak ${r['streak']['weeks']} minggu',
        streakHint(r['streak'], r['rules']),
        leading: const Icon(Icons.local_fire_department, color: Color(0xffd97706), size: 30),
        trailing: Text('${ang(r['points'])} poin', style: context.text.titleSmall),
      ),
    ],
  );
}

class RewardScreen extends StatelessWidget {
  const RewardScreen({super.key});
  static const _reason = {
    'visit': 'Kunjungan',
    'streak': 'Bonus streak',
    'referral': 'Mengajak teman',
    'referral_cancel': 'Reward ajakan dibatalkan',
  };
  static const _friend = {
    'pending': ('Menunggu pembayaran pertama', 'Menunggu', Mood.plain),
    'rewarded': ('Sudah bergabung', 'Bergabung', Mood.good),
    'cancelled': ('Pembayarannya dikembalikan', 'Dibatalkan', Mood.warn),
  };
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), r = s.rewards;
    return Scaffold(
      appBar: AppBar(title: const Text('Reward')),
      body: r == null
          ? PageList(onRefresh: s.refresh, children: const [Muted('Reward tampil setelah ada koneksi internet.')])
          : PageList(onRefresh: s.refresh, children: _body(context, s, r)),
    );
  }

  List<Widget> _body(BuildContext context, AppState s, Map<String, dynamic> r) {
    final streak = r['streak'] as Map, rules = r['rules'] as Map, ref = r['referral'] as Map, exp = r['expiring'];
    final code = ref['code'] as String?, friends = ref['friends'] as List, history = r['history'] as List;
    final text = 'Ayo latihan bareng di ${s.me['gym']?['name'] ?? 'gym'}. Sebut kode $code saat mendaftar.';
    return [
      HeroCard(
        children: [
          Text('${ang(r['points'])} poin', style: context.text.displaySmall?.copyWith(color: Colors.white)),
          Text(
            exp == null
                ? 'Setiap poin berlaku ${rules['days']} hari.'
                : '${ang(exp['points'])} poin habis masa berlakunya ${tglIso(exp['on'])}.',
          ),
        ],
      ),
      Panel(
        title: streak['weeks'] == 0 ? 'Belum ada streak' : 'Streak ${streak['weeks']} minggu',
        children: [StreakWeeks(streak['recent'], rules['streakDays']), Muted(streakHint(streak, rules))],
      ),
      if (code != null)
        Panel(
          title: 'Ajak teman',
          children: [
            Muted(
              'Anda mendapat ${rules['referral']} poin setelah teman melunasi membership pertamanya. Hanya untuk teman yang belum pernah terdaftar.',
            ),
            Center(
              child: FittedBox(
                child: SelectableText(code, style: context.text.displaySmall?.copyWith(letterSpacing: 2)),
              ),
            ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      if (context.mounted) toast(context, 'Kode disalin.');
                    },
                    child: const Text('Salin'),
                  ),
                ),
                Expanded(child: BusyButton('Bagikan', () => s.shareText(text))),
              ],
            ),
            if (friends.isNotEmpty)
              Lines([
                for (final f in friends)
                  Line(
                    f['name'],
                    f['status'] == 'rewarded' ? '+${f['points']} poin untuk Anda' : _friend[f['status']]!.$1,
                    trailing: Pill(_friend[f['status']]!.$2, _friend[f['status']]!.$3),
                  ),
              ]),
          ],
        ),
      Panel(
        title: 'Cara mendapat poin',
        children: [
          Lines([
            if (rules['visit'] > 0) Line('Datang ke gym', 'Sekali per hari', trailing: Text('+${rules['visit']}')),
            if (rules['streak'] > 0)
              Line(
                'Streak ${rules['streakWeeks']} minggu',
                'Minimal ${rules['streakDays']} hari kunjungan setiap minggu',
                trailing: Text('+${rules['streak']}'),
              ),
            if (rules['referral'] > 0)
              Line('Teman bergabung', 'Setelah membership pertamanya lunas', trailing: Text('+${rules['referral']}')),
          ]),
        ],
      ),
      Panel(
        title: 'Riwayat poin',
        children: [
          Lines([
            for (final h in history)
              Line(
                _reason[h['reason']] ?? 'Poin',
                tgl(DateTime.parse(h['at']).toLocal(), year: true),
                trailing: Text('${h['delta'] > 0 ? '+' : ''}${ang(h['delta'])}', style: context.text.titleSmall),
              ),
          ], empty: 'Belum ada poin. Poin pertama masuk saat Anda check-in.'),
        ],
      ),
    ];
  }
}
