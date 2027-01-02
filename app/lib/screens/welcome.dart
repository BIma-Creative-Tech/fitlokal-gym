import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'profile.dart';
import 'quiz.dart';

/// Tampil sekali setelah login pertama: memilih izin data, lalu pertanyaan awal.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), nav = Navigator.of(context);
    return Scaffold(
      body: SafeArea(
        child: PageList(
          children: [
            Text('Selamat datang, ${'${s.member['name'] ?? ''}'.split(' ').first}', style: context.text.displaySmall),
            const Text('Pilih data yang boleh dipakai aplikasi. Semuanya bisa diubah lagi di Profil.'),
            Panel(children: [for (final e in consentTexts.entries) ConsentSwitch(e.key, e.value.$1, e.value.$2)]),
            const Text(
              'Berikutnya, 10 pertanyaan singkat untuk menyusun latihan dan target Anda. Setelah itu aplikasi meminta izin notifikasi untuk pengingat jadwal dan masa aktif.',
            ),
            BusyButton('Mulai', () async {
              await s.setPrefs({'welcomed': true});
              nav.push(MaterialPageRoute<void>(builder: (_) => const QuizScreen()));
            }),
            BusyButton('Nanti saja', () async {
              await s.setPrefs({'welcomed': true});
              await s.checkAlerts(ask: true);
            }, outlined: true),
          ],
        ),
      ),
    );
  }
}
