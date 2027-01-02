import 'package:material_ui/material_ui.dart';

import '../core/health.dart';
import '../core/state.dart';
import '../core/util.dart';
import '../core/widgets.dart';

/// Sambungan Health Connect di Profil.
class HealthPanel extends StatelessWidget {
  const HealthPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), g = s.healthGranted, d = s.healthData;
    return Panel(
      title: 'Health Connect',
      children: [
        if (s.healthStatus == 'tidak')
          const Muted('Health Connect tidak tersedia di ponsel ini.')
        else if (g.isEmpty) ...[
          const Muted(
            'Baca langkah, detak jantung, berat badan, dan latihan dari jam tangan atau aplikasi lain. Aplikasi ini hanya membaca, tidak menulis ke Health Connect.',
          ),
          if (s.healthStatus == 'perbarui') const Muted('Pasang atau perbarui Health Connect dari Play Store dulu.'),
          BusyButton(s.healthStatus == 'perbarui' ? 'Buka Play Store' : 'Sambungkan', s.connectHealth),
        ] else ...[
          Line(
            'Tersambung',
            'Dibaca: ${[for (final e in healthKinds.entries)
              if (g.contains(e.key)) e.value].join(', ')}${d == null ? '' : '\nTerakhir dibaca ${tgl(d.at)} pukul ${jam(d.at)}'}',
          ),
          Muted(
            'Langkah, detak jantung, dan aktivitas hanya disimpan di ponsel ini. ${s.consent('health') ? 'Berat badan masuk ke catatan ukuran badan Anda, satu per hari.' : 'Berat badan baru masuk ke catatan setelah Anda mengizinkan data kondisi badan.'}',
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(child: BusyButton('Baca sekarang', s.pullHealth, outlined: true)),
              Expanded(
                child: BusyButton('Putuskan', () async {
                  if (await confirm(
                    context,
                    'Putuskan Health Connect?',
                    'Izin di Health Connect dicabut dan data yang dibaca dihapus dari ponsel ini. Berat badan yang sudah masuk ke catatan tetap ada.',
                    yes: 'Putuskan',
                  )) {
                    await s.disconnectHealth();
                  }
                }, outlined: true),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Ringkasan dari Health Connect di Progres, Badan.
class HealthSummary extends StatelessWidget {
  const HealthSummary({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), d = s.healthData;
    if (s.healthStatus == 'tidak') return const SizedBox.shrink();
    if (s.healthGranted.isEmpty) {
      return OutlinedButton(onPressed: () => _connect(context, s), child: const Text('Sambungkan Health Connect'));
    }
    if (d == null) return const SizedBox.shrink();
    final t = now(), days = [for (var i = 6; i >= 0; i--) DateTime(t.year, t.month, t.day - i)];
    final today = isoDay(t), rest = d.resting.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
    return Panel(
      title: 'Dari Health Connect',
      children: [
        if (s.healthGranted.contains('langkah')) ...[
          Line('Langkah hari ini', '${ang(d.steps[today] ?? 0)} langkah'),
          HBars([
            for (final x in days)
              if (d.steps[isoDay(x)] case final n?) ('${hari[x.weekday - 1]} ${x.day}', n.toDouble(), ang(n)),
          ]),
        ],
        if (s.healthGranted.contains('jantung') && (rest.isNotEmpty || d.average[today] != null))
          Line(
            'Detak jantung',
            [
              if (rest.isNotEmpty) 'Saat istirahat ${rest.first.value} bpm (${tgl(DateTime.parse(rest.first.key))})',
              if (d.average[today] case final a?) 'Rata-rata hari ini $a bpm',
            ].join('\n'),
          ),
        if (d.sessions.isNotEmpty) ...[
          Text('Aktivitas dari aplikasi lain', style: Theme.of(context).textTheme.titleSmall),
          Lines([
            for (final x in d.sessions.take(10))
              Line(x.name, '${hari[x.start.weekday - 1]}, ${tgl(x.start)} · ${x.minutes} menit'),
          ]),
        ],
        const Muted('Tidak dihitung sebagai latihan di gym. Dibaca ulang setiap aplikasi dibuka.'),
      ],
    );
  }

  Future<void> _connect(BuildContext context, AppState s) async {
    try {
      await s.connectHealth();
    } on Exception catch (e) {
      if (context.mounted) toast(context, '$e');
    }
  }
}
