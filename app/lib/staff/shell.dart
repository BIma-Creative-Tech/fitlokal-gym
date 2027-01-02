import 'package:material_ui/material_ui.dart';

import '../calendar/confirm.dart';
import '../calendar/staff.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../screens/freeze.dart';
import '../screens/account.dart';
import 'attendance.dart';
import 'billing.dart';
import 'coach.dart';
import 'desk.dart';
import 'leave.dart';
import 'manage.dart';
import 'members.dart';
import 'owner.dart';
import 'payroll.dart';

class StaffPage {
  const StaffPage(this.title, this.icon, this.build, {this.short});
  final String title;

  /// Nama pendek untuk menu bawah.
  final String? short;
  final IconData icon;
  final Widget Function() build;
}

final pages = <String, StaffPage>{
  'hari': StaffPage('Hari ini', Icons.home_outlined, DeskScreen.new),
  'scan': StaffPage('Scan member', Icons.qr_code_scanner, ScanScreen.new, short: 'Scan'),
  'member': StaffPage('Member', Icons.people_outline, MembersScreen.new),
  'daftar': StaffPage('Pendaftaran', Icons.person_add_outlined, RegistrationsScreen.new),
  'habis': StaffPage('Hampir habis', Icons.event_busy_outlined, ExpiringScreen.new),
  'freeze': StaffPage('Freeze member', Icons.ac_unit, FreezeRequests.new),
  'tagihan': StaffPage('Tagihan', Icons.receipt_long_outlined, InvoicesScreen.new),
  'paket': StaffPage('Paket dan harga', Icons.sell_outlined, PackagesScreen.new),
  'alat': StaffPage('Alat gym', Icons.fitness_center, EquipmentScreen.new),
  'dashboard': StaffPage('Dashboard', Icons.bar_chart, DashboardScreen.new, short: 'Beranda'),
  'setuju': StaffPage('Persetujuan', Icons.task_alt, ApprovalsScreen.new, short: 'Setujui'),
  'staf': StaffPage('Karyawan', Icons.badge_outlined, TeamScreen.new),
  'aturan': StaffPage('Aturan', Icons.tune, RulesScreen.new),
  'kalender': StaffPage('Kalender', Icons.calendar_month_outlined, StaffCalendar.new),
  'sesi': StaffPage('Sesi PT dan nilai', Icons.star_outline, SessionsScreen.new),
  'ruang': StaffPage('Ruang dan jam kerja', Icons.meeting_room_outlined, SetupScreen.new),
  'absen': StaffPage('Absensi', Icons.how_to_reg_outlined, AttendanceScreen.new, short: 'Absen'),
  'kehadiran': StaffPage('Absensi karyawan', Icons.how_to_reg_outlined, AttendanceReview.new),
  'cuti': StaffPage('Cuti', Icons.event_available_outlined, LeaveScreen.new),
  'cutitim': StaffPage('Cuti karyawan', Icons.event_available_outlined, TeamLeaves.new),
  'latih': StaffPage('Hari ini', Icons.home_outlined, CoachHome.new),
  'dampingi': StaffPage('Member saya', Icons.people_outline, CoachMembers.new, short: 'Member'),
  'gaji': StaffPage('Gaji karyawan', Icons.payments_outlined, PayrollScreen.new),
  'gajiku': StaffPage('Gaji saya', Icons.payments_outlined, MyPayScreen.new),
  'akun': StaffPage('Akun', Icons.person_outline, AccountScreen.new),
};
const _bottom = {
  'trainer': ['latih', 'kalender', 'absen', 'dampingi'],
  'admin': ['hari', 'member', 'scan', 'tagihan'],
  'owner': ['dashboard', 'member', 'setuju', 'tagihan'],
};
const _groups = {
  'trainer': {
    'Pekerjaan': ['latih', 'kalender', 'absen', 'cuti', 'gajiku'],
    'Member': ['dampingi'],
    'Lainnya': ['akun'],
  },
  'admin': {
    'Meja depan': ['hari', 'scan', 'absen', 'cuti', 'gajiku'],
    'Jadwal': ['kalender', 'sesi', 'ruang'],
    'Member': ['member', 'daftar', 'habis', 'freeze'],
    'Penjualan': ['tagihan', 'paket'],
    'Lainnya': ['alat', 'akun'],
  },
  'owner': {
    'Bisnis': ['dashboard', 'tagihan', 'paket'],
    'Jadwal': ['kalender', 'sesi', 'ruang'],
    'Member': ['member', 'daftar', 'habis', 'freeze', 'scan'],
    'Tim': ['setuju', 'kehadiran', 'cutitim', 'gaji', 'staf', 'aturan'],
    'Lainnya': ['alat', 'akun'],
  },
};

/// Rangka aplikasi untuk coach, admin, dan pemilik. Menu lengkapnya ada di laci yang kelompoknya bisa dilipat.
class StaffShell extends StatefulWidget {
  const StaffShell({super.key});
  static void go(BuildContext context, String page) => context.findAncestorStateOfType<_StaffShellState>()?.go(page);
  @override
  State<StaffShell> createState() => _StaffShellState();
}

class _StaffShellState extends State<StaffShell> {
  final _key = GlobalKey<ScaffoldState>();
  late final String _role = AppState.read(context).me['role'];
  late final List<String> _bar = _bottom[_role]!;
  late String _page = _bar.first;
  final _closed = <String>{};
  @override
  void initState() {
    super.initState();
    final s = AppState.read(context);
    if (!s.photoLost) return;
    s.photoLost = false;
    // Karyawan hanya memakai kamera foto untuk absen.
    if (_role == 'owner') return;
    _page = 'absen';
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => toast(
        context,
        'Ponsel menutup aplikasi saat kamera terbuka, jadi absennya belum terkirim. ${s.lostPhoto == null ? 'Silakan ulangi.' : 'Fotonya masih ada, tekan tombol absen untuk meneruskan.'}',
      ),
    );
  }

  void go(String p) {
    _key.currentState?.closeDrawer();
    setState(() => _page = p);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), groups = _groups[_role], i = _bar.indexOf(_page);
    return PopScope(
      canPop: _page == _bar.first,
      onPopInvokedWithResult: (done, _) {
        if (!done) go(_bar.first);
      },
      child: Scaffold(
        key: _key,
        appBar: AppBar(
          title: Text(_page == _bar.first ? '${s.me['gym']?['name'] ?? ''}' : pages[_page]!.title),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Pill(const {'trainer': 'Coach', 'admin': 'Admin', 'owner': 'Pemilik'}[_role]!),
            ),
          ],
        ),
        drawer: groups == null ? null : Drawer(child: _menu(s, groups)),
        body: KeyedSubtree(key: ValueKey(_page), child: pages[_page]!.build()),
        bottomNavigationBar: NavigationBar(
          selectedIndex: i < 0 ? _bar.length : i,
          onDestinationSelected: (n) => n < _bar.length ? go(_bar[n]) : _key.currentState?.openDrawer(),
          backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
          destinations: [
            for (final p in _bar)
              NavigationDestination(icon: Icon(pages[p]!.icon), label: pages[p]!.short ?? pages[p]!.title),
            if (groups != null) const NavigationDestination(icon: Icon(Icons.menu), label: 'Menu'),
          ],
        ),
      ),
    );
  }

  Widget _menu(AppState s, Map<String, List<String>> groups) => SafeArea(
    child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Line('${s.me['name'] ?? ''}', s.branches.map((b) => b['name']).join(', ')),
        ),
        for (final g in groups.entries)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: PageStorageKey(g.key),
              title: Text(g.key, style: context.text.titleSmall?.copyWith(color: context.tone.muted)),
              tilePadding: const EdgeInsets.symmetric(horizontal: 8),
              initiallyExpanded: !_closed.contains(g.key),
              onExpansionChanged: (v) => v ? _closed.remove(g.key) : _closed.add(g.key),
              children: [
                for (final p in g.value)
                  ListTile(
                    leading: Icon(pages[p]!.icon),
                    title: Text(pages[p]!.title),
                    selected: p == _page,
                    selectedTileColor: context.tone.soft,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onTap: () => go(p),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    return PageList(
      children: [
        Panel(
          children: [
            Line(
              '${s.me['name'] ?? ''}',
              s.me['role'] == 'owner' ? 'Semua cabang' : s.branches.map((b) => b['name']).join(', '),
              leading: const Icon(Icons.badge_outlined),
            ),
            Muted('Hari ini ${tglIso(s.me['today'])}'),
          ],
        ),
        OutlinedButton(
          onPressed: () => sheet(context, (_) => const PasswordForm()),
          child: const Text('Ganti password'),
        ),
        BusyButton('Keluar', () async {
          if (s.active == null ||
              await confirm(
                context,
                'Keluar dari aplikasi?',
                'Sesi dengan ${s.trainee?.$2 ?? 'member'} belum disimpan dan akan hilang.',
                yes: 'Keluar',
                danger: true,
              )) {
            await s.logout();
          }
        }, outlined: true),
      ],
    );
  }
}
