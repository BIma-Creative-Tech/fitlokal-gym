import 'package:material_ui/material_ui.dart';

import '../calendar/confirm.dart';
import '../calendar/member.dart';
import '../core/state.dart';
import '../core/util.dart';
import '../nutrition/logic.dart';
import '../core/widgets.dart';
import '../training/logic.dart';
import 'logger.dart';
import 'nutrition.dart';
import 'profile.dart';
import 'quiz.dart';
import 'rewards.dart';
import 'shell.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), m = s.membership, until = m['until'] as String?;
    final left = until == null ? null : daysBetween(now(), DateTime.parse(until)), q = s.my['quota'] ?? const {};
    final today = s.routines.where((r) => r.days.contains(now().weekday - 1)).toList();
    final plan = s.prefs.plan, week = plan == null ? null : Coach.currentWeek(plan), c = s.coach;
    final owing = s.invoices.where((i) => i['status'] == 'open').toList(), rec = c.recovery();
    final ready = rec.values.where((x) => x >= 80).length;
    return PageList(
      onRefresh: s.refresh,
      children: [
        HeroCard(
          children: [
            Text('Halo, ${'${s.member['name'] ?? ''}'.split(' ').first}'),
            Text(
              left == null
                  ? 'Membership belum aktif'
                  : left == 0
                  ? 'Habis hari ini'
                  : '$left hari lagi',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(color: Colors.white),
            ),
            Text(until == null ? 'Hubungi admin untuk mengaktifkan.' : 'Membership berlaku sampai ${tglIso(until)}'),
            StatRow([
              ('${q['pt'] ?? 0}', 'sesi PT'),
              ('${q['class'] ?? 0}', 'kelas'),
              ('${q['free'] ?? 0}', 'sesi gratis'),
            ], onDark: true),
            if (left != null && left <= 7)
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => sheet(context, (_) => const RenewSheet()),
                child: const Text('Perpanjang'),
              ),
          ],
        ),
        for (final e in s.toConfirm) ConfirmPanel(e),
        for (final i in owing)
          Panel(
            title: 'Tagihan belum dibayar',
            action: Text(rp(i['amount'] - i['paid']), style: Theme.of(context).textTheme.titleMedium),
            children: [
              Muted(
                '${i['snapshot']['name']} · ${i['number']} · jatuh tempo ${tglIso(i['due_on'])}. Bayar di meja depan.',
              ),
            ],
          ),
        if (s.active != null)
          Panel(
            title: 'Latihan berjalan',
            children: [
              Muted('${s.active!.name}, mulai pukul ${jam(s.active!.start)}'),
              FilledButton(onPressed: () => openLogger(context), child: const Text('Lanjutkan')),
            ],
          ),
        for (final r in s.active == null ? today : const [])
          Panel(
            title: 'Jadwal hari ini: ${r.name}',
            children: [
              Muted(
                '${r.items.length} gerakan, sekitar ${s.coach.minutesOf(r)} menit${week != null && r.folder == Coach.planFolder ? ' · minggu ${week.number} dari ${plan!.weeks}' : ''}',
              ),
              FilledButton(onPressed: () => startRoutine(context, r), child: const Text('Mulai')),
            ],
          ),
        const SchedulePanel(),
        if (s.openVisit != null)
          Panel(
            onTap: () => Shell.go(context, 2),
            children: [
              Line(
                'Anda sedang di ${s.openVisit!['branch']}',
                'Masuk pukul ${jam(DateTime.parse(s.openVisit!['in_at']).toLocal())}',
                trailing: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (s.prefs.quizOn == null)
          Panel(
            title: 'Temukan program yang cocok',
            children: [
              const Muted(
                'Jawab 10 pertanyaan singkat untuk mendapat saran program, rencana latihan, dan target makan.',
              ),
              FilledButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const QuizScreen())),
                child: const Text('Mulai'),
              ),
            ],
          ),
        if (s.rewards case final r?) RewardPanel(r),
        if (s.prefs.target case final t?)
          Panel(
            title: 'Makan hari ini',
            onTap: () => Shell.go(context, 3),
            children: [MacroSummary(totalOf(s.entriesOn(now())), t.macro)],
          ),
        Panel(
          onTap: () => Shell.go(context, 1),
          children: [Line('$ready dari ${rec.length} otot siap dilatih', 'Dihitung dari latihan 4 hari terakhir')],
        ),
        Panel(
          title: 'Latihan terakhir',
          children: [
            Lines([
              for (final w in c.workouts.take(3))
                Line(
                  w.name,
                  '${tgl(w.start)} · ${w.minutes} menit · ${ang(w.volume)} kg',
                  onTap: () => openWorkout(context, w),
                ),
            ], empty: 'Belum ada latihan. Mulai dari menu Latihan.'),
          ],
        ),
      ],
    );
  }
}
