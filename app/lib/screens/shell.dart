import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'checkin.dart';
import 'home.dart';
import 'notices.dart';
import 'nutrition.dart';
import 'profile.dart';
import 'progress.dart';
import 'register.dart' show PrivacyNotice;
import 'training.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  static void go(BuildContext context, int tab) => context.findAncestorStateOfType<_ShellState>()?.go(tab);
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  StreamSubscription<void>? _opened;
  void go(int i) => setState(() => _tab = i);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = AppState.read(context);
    unawaited(s.checkAlerts());
    unawaited(_privacy(s));
    // Push yang diketuk membuka kotak pemberitahuan dengan isi terbaru.
    _opened = s.push.opened.listen((_) {
      if (!mounted) return;
      unawaited(s.refreshMy());
      openNotices(context);
    });
    if (s.photoLost) {
      s.photoLost = false;
      s.lostPhoto = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => toast(context, 'Foto terakhir belum tersimpan karena ponsel menutup aplikasi. Silakan ambil lagi.'),
      );
    }
  }

  /// Health Connect membuka aplikasi ini untuk menampilkan cara data kesehatan dipakai.
  Future<void> _privacy(AppState s) async {
    if (!await s.health.openedForPrivacy().catchError((_) => false) || !mounted) return;
    await sheet<void>(context, (_) => const SheetBody('Pemberitahuan privasi', [PrivacyNotice()]));
  }

  @override
  void dispose() {
    unawaited(_opened?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final s = AppState.read(context);
    if (state == AppLifecycleState.paused) s.background(true);
    if (state != AppLifecycleState.resumed) return;
    s.background(false);
    unawaited(s.checkAlerts());
    unawaited(_privacy(s)); // aplikasi yang sudah terbuka bisa dibuka lagi dari Health Connect
    unawaited(s.refresh());
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Beranda', 'Latihan', 'Check-in', 'Nutrisi', 'Progres'];
    final s = AppState.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? '${s.me['gym']?['name'] ?? 'Beranda'}' : titles[_tab]),
        actions: [
          if (s.offline)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Row(
                spacing: 6,
                children: [
                  Icon(Icons.cloud_off_outlined, size: 18, color: context.tone.muted),
                  Text('Offline', style: context.text.bodySmall),
                ],
              ),
            ),
          IconButton(
            tooltip: s.unread == 0 ? 'Pemberitahuan' : 'Pemberitahuan, ${s.unread} baru',
            onPressed: () => openNotices(context),
            icon: Badge(
              isLabelVisible: s.unread > 0,
              label: Text('${s.unread}'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Profil',
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
              icon: CircleAvatar(
                radius: 17,
                backgroundColor: context.tone.hero,
                child: Text(
                  '${s.member['name'] ?? '?'}'.substring(0, 1),
                  style: context.text.labelLarge?.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
      body: switch (_tab) {
        0 => const HomeScreen(),
        1 => const TrainingScreen(),
        2 => const CheckinScreen(),
        3 => const NutritionScreen(),
        _ => const ProgressScreen(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: go,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Beranda'),
          NavigationDestination(icon: Icon(Icons.fitness_center), label: 'Latihan'),
          NavigationDestination(icon: Icon(Icons.qr_code_2), label: 'QR'),
          NavigationDestination(icon: Icon(Icons.restaurant), label: 'Nutrisi'),
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Progres'),
        ],
      ),
    );
  }
}
