import 'package:material_ui/material_ui.dart';

import '../core/alerts.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';

void openNotices(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NoticeScreen()));
void openReminders(BuildContext context) => sheet(context, (_) => const ReminderSheet());

class NoticeScreen extends StatefulWidget {
  const NoticeScreen({super.key});
  @override
  State<NoticeScreen> createState() => _NoticeScreenState();
}

class _NoticeScreenState extends State<NoticeScreen> {
  static const _icons = {
    'invoice': Icons.receipt_long_outlined,
    'payment': Icons.check_circle_outline,
    'refund': Icons.undo,
    'reward': Icons.emoji_events_outlined,
    'account': Icons.person_outline,
    'training': Icons.fitness_center,
    'schedule': Icons.calendar_month_outlined,
    'freeze': Icons.ac_unit,
  };

  /// Yang belum dibaca saat layar dibuka tetap bertanda, walaupun di server sudah dicatat terbaca.
  final _fresh = <Object?>{};
  @override
  void initState() {
    super.initState();
    for (final n in AppState.read(context).notices) {
      if (n['read'] != true) _fresh.add(n['id']);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => AppState.read(context).readNotices());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pemberitahuan'),
        actions: [
          IconButton(
            tooltip: 'Atur pengingat',
            onPressed: () => openReminders(context),
            icon: const Icon(Icons.notifications_active_outlined),
          ),
        ],
      ),
      body: PageList(
        onRefresh: s.refresh,
        children: [
          if (!s.alertsAllowed) ...[
            const Note('Notifikasi aplikasi ini belum diizinkan, jadi pengingat tidak akan muncul.'),
            OutlinedButton(onPressed: () => openReminders(context), child: const Text('Atur pengingat')),
          ],
          if (s.notices.isEmpty)
            const Muted('Belum ada pemberitahuan. Tagihan, pembayaran, dan reward akan tampil di sini.')
          else
            Panel(
              children: [
                Lines([
                  for (final n in s.notices)
                    Line(
                      '${n['title']}',
                      '${n['body']}\n${_when(DateTime.parse(n['at']).toLocal())}',
                      leading: Icon(_icons[n['kind']] ?? Icons.notifications_outlined, color: context.tone.muted),
                      trailing: _fresh.contains(n['id']) ? const Pill('Baru', Mood.good) : null,
                    ),
                ]),
              ],
            ),
        ],
      ),
    );
  }

  static String _when(DateTime t) => switch (daysBetween(t, now())) {
    0 => 'Hari ini, ${jam(t)}',
    1 => 'Kemarin, ${jam(t)}',
    _ => '${tgl(t, year: t.year != now().year)}, ${jam(t)}',
  };
}

class ReminderSheet extends StatefulWidget {
  const ReminderSheet({super.key});
  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<ReminderSheet> with WidgetsBindingObserver {
  late final AppState _s = AppState.read(context);
  bool _exact = true;
  bool get _allowed => _s.alertsAllowed;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Member bisa kembali dari pengaturan Android dengan izin yang sudah berubah.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    await _s.checkAlerts();
    final e = await _s.alerts.exact();
    if (mounted) setState(() => _exact = e);
  }

  Future<void> _save({String? Function()? workout, bool? due, bool? booking, bool? rest}) async {
    final r = _s.prefs.remind;
    await _s.setPrefs({
      'remind': {
        'workout': workout == null ? r.workout : workout(),
        'due': due ?? r.due,
        'booking': booking ?? r.booking,
        'rest': rest ?? r.rest,
      },
    });
    if ((workout?.call() != null || due == true || booking == true || rest == true) && !_allowed) await _ask();
  }

  Future<void> _ask() async {
    await _s.checkAlerts(ask: true);
    if (mounted && !_allowed) toast(context, 'Izinkan lewat Pengaturan ponsel, Aplikasi, Notifikasi.');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), r = s.prefs.remind, scheduled = s.routines.any((r) => r.days.isNotEmpty);
    final times = {
      for (var i = 10; i < 44; i++)
        '${'${i ~/ 2}'.padLeft(2, '0')}:${i.isEven ? '00' : '30'}':
            '${'${i ~/ 2}'.padLeft(2, '0')}.${i.isEven ? '00' : '30'}',
      ?r.workout: '${r.workout}'.replaceAll(':', '.'),
    };
    Widget toggle(String title, String sub, bool value, ValueChanged<bool> set) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: context.text.titleSmall),
      subtitle: Text(sub, style: context.text.bodySmall),
      value: value,
      onChanged: set,
    );
    return SheetBody('Pengingat', [
      if (!_allowed) ...[
        const Note('Notifikasi aplikasi ini belum diizinkan, jadi pengingat tidak akan muncul.'),
        BusyButton('Izinkan notifikasi', _ask),
      ],
      toggle(
        'Jadwal latihan',
        scheduled ? 'Pada hari yang ada rutinitasnya' : 'Aktif setelah Anda punya rutinitas dengan hari latihan',
        r.workout != null,
        (v) => _save(workout: () => v ? '18:00' : null),
      ),
      if (r.workout != null) Pick('Jam', times, r.workout!, (v) => _save(workout: () => v)),
      toggle('Kelas dan sesi PT', '2 jam sebelum jadwal yang sudah dipesan', r.booking, (v) => _save(booking: v)),
      toggle(
        'Masa aktif dan tagihan',
        '7, 3, dan 1 hari sebelum membership habis, dan saat tagihan jatuh tempo',
        r.due,
        (v) => _save(due: v),
      ),
      toggle('Waktu istirahat', 'Hitung mundur tampil di layar kunci', r.rest, (v) => _save(rest: v)),
      if (r.rest && _allowed && !_exact) ...[
        const Muted('Tanda selesai istirahat bisa terlambat saat layar terkunci. Izinkan alarm supaya tepat waktu.'),
        OutlinedButton(onPressed: s.alerts.askExact, child: const Text('Izinkan alarm tepat waktu')),
      ],
    ]);
  }
}

/// Jam awal pengingat dari jawaban pertanyaan awal.
Map<String, dynamic> remindFromQuiz(String time, RemindPrefs old) => {
  'workout': const {'pagi': '07:00', 'siang': '12:00', 'malam': '18:00'}[time],
  'due': old.due,
  'booking': old.booking,
  'rest': old.rest,
};
