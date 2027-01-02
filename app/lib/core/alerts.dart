import '../training/models.dart';
import 'util.dart';

class Reminder {
  const Reminder(this.at, this.title, this.body);
  final DateTime at;
  final String title, body;
  @override
  String toString() => '${at.toIso8601String()} $title: $body';
}

/// Pilihan pengingat member, tersimpan bersama pengaturan lain dan ikut ke ponsel berikutnya.
class RemindPrefs {
  RemindPrefs(Map<String, dynamic>? j)
    : workout = j?['workout'],
      due = j?['due'] ?? true,
      booking = j?['booking'] ?? true,
      rest = j?['rest'] ?? true;

  /// Jam pengingat latihan, misalnya 18:00. Null berarti mati.
  final String? workout;
  final bool due, booking, rest;
}

/// Notifikasi di ponsel. Di test dan di luar Android tidak melakukan apa-apa.
class Alerts {
  Future<bool> allowed() async => true;
  Future<bool> ask() async => true;

  /// Apakah tanda akhir istirahat bisa muncul tepat waktu saat layar terkunci.
  Future<bool> exact() async => true;
  Future<void> askExact() async {}

  /// Mengganti semua jadwal lama, termasuk yang sudah tampil tetapi tidak berlaku lagi.
  Future<void> plan(List<Reminder> l) async {}

  /// Menghapus semua jadwal dan yang masih tampil.
  Future<void> clear() async {}

  /// Hitung mundur istirahat selama aplikasi tidak terbuka. Null menghapusnya.
  Future<void> rest(DateTime? until) async {}
}

/// Jadwal 14 hari ke depan, disusun ulang setiap kali data berubah. Member yang lama tidak membuka aplikasi
/// berhenti menerima pengingat latihan dengan sendirinya.
List<Reminder> planReminders({
  required DateTime at,
  required RemindPrefs prefs,
  required List<Routine> routines,
  required int Function(Routine) minutes,
  required bool doneToday,
  required String? until,
  required List<dynamic> invoices,
  List<dynamic> schedule = const [],
}) {
  final l = <Reminder>[],
      end = until == null ? null : DateTime.parse(until),
      open = [
        for (final i in invoices)
          if (i['status'] == 'open') i,
      ];
  DateTime on(DateTime day, int shift, int h, [int m = 0]) => DateTime(day.year, day.month, day.day + shift, h, m);
  if (prefs.workout != null && end != null) {
    final [h, m] = prefs.workout!.split(':').map(int.parse).toList();
    for (var i = doneToday ? 1 : 0; i < 14; i++) {
      final t = on(at, i, h, m), r = routines.where((r) => r.days.contains(t.weekday - 1)).toList();
      if (r.isEmpty || dayOf(t).isAfter(end)) continue;
      l.add(
        Reminder(
          t,
          'Waktunya latihan',
          r.length == 1
              ? '${r.first.name}, ${r.first.items.length} gerakan, sekitar ${minutes(r.first)} menit.'
              : 'Jadwal hari ini: ${r.map((r) => r.name).join(', ')}.',
        ),
      );
    }
  }
  if (prefs.due) {
    // Tagihan yang belum dibayar belum memperpanjang apa pun, jadi masa aktif tetap diingatkan.
    final renewing = open.any((i) => i['kind'] == 'membership');
    if (end != null) {
      for (final n in const [7, 3, 1, 0]) {
        l.add(
          Reminder(
            on(end, -n, 9),
            n == 0 ? 'Membership habis hari ini' : 'Membership habis $n hari lagi',
            renewing
                ? 'Berlaku sampai ${tglIso(until)}. Bayar tagihan perpanjangan Anda di meja depan.'
                : 'Berlaku sampai ${tglIso(until)}. Perpanjang lewat Profil atau di meja depan.',
          ),
        );
      }
    }
    for (final i in open) {
      final due = DateTime.parse(i['due_on']);
      l.add(
        Reminder(
          on(due, 0, 9),
          'Tagihan jatuh tempo hari ini',
          '${i['snapshot']['name']}, sisa ${rp(i['amount'] - i['paid'])}. Bayar di meja depan.',
        ),
      );
    }
  }
  if (prefs.booking) {
    for (final e in schedule) {
      final t = DateTime.parse(e['start']).toLocal();
      l.add(
        Reminder(
          t.subtract(const Duration(hours: 2)),
          '${e['name']} pukul ${jam(gymTime(t))}',
          [e['branch'], if (e['room'] != null) e['room']].join(', '),
        ),
      );
    }
  }
  return l.where((r) => r.at.isAfter(at)).toList()..sort((a, b) => a.at.compareTo(b.at));
}
