import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'core/alerts.dart';

/// Notifikasi lokal Android. Jadwalnya disimpan plugin dan dipasang lagi setelah ponsel dinyalakan ulang.
class AndroidAlerts extends Alerts {
  final _p = FlutterLocalNotificationsPlugin();
  late final _ready = _p.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notif')),
  );
  AndroidFlutterLocalNotificationsPlugin? get _a =>
      _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  static const _countdown = 1, _restOver = 2, _first = 100;
  Future<void> _last = Future.value();

  /// Antre satu per satu, supaya jadwal lama tidak tercampur jadwal baru. Notifikasi yang gagal tidak mengganggu aplikasi.
  Future<void> _queue(Future<void> Function() f) => _last = _last.then((_) async {
    try {
      await _ready;
      await f();
    } catch (e) {
      debugPrint('Notifikasi gagal: $e');
    }
  });

  @override
  Future<bool> allowed() async => await _a?.areNotificationsEnabled() ?? false;
  @override
  Future<bool> ask() async {
    await _ready;
    if (await _a?.requestNotificationsPermission() ?? false) return true;
    // Setelah dua kali ditolak, Android tidak menampilkan pertanyaannya lagi. Jalannya tinggal lewat pengaturan.
    return allowed();
  }

  @override
  Future<bool> exact() async => await _a?.canScheduleExactNotifications() ?? false;
  @override
  Future<void> askExact() async => _a?.requestExactAlarmsPermission();

  // Waktunya sudah berupa titik waktu yang pasti, jadi zona waktunya cukup UTC.
  static tz.TZDateTime _at(DateTime t) => tz.TZDateTime.from(t, tz.UTC);

  @override
  Future<void> plan(List<Reminder> l) => _queue(() async {
    for (final x in await _p.pendingNotificationRequests()) {
      if (x.id >= _first) await _p.cancel(id: x.id);
    }
    for (final (i, r) in l.indexed) {
      if (!r.at.isAfter(DateTime.now())) continue;
      await _p.zonedSchedule(
        id: _first + i,
        scheduledDate: _at(r.at),
        title: r.title,
        body: r.body,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('pengingat', 'Pengingat', styleInformation: BigTextStyleInformation('')),
        ),
      );
    }
  });

  @override
  Future<void> rest(DateTime? until) => _queue(() async {
    await _p.cancel(id: _countdown);
    await _p.cancel(id: _restOver);
    final left = until?.difference(DateTime.now()).inMilliseconds ?? 0;
    if (left < 1000) return;
    await _p.show(
      id: _countdown,
      title: 'Istirahat',
      body: 'Set berikutnya setelah hitungan habis.',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'istirahat',
          'Hitung mundur istirahat',
          importance: Importance.low,
          ongoing: true,
          usesChronometer: true,
          chronometerCountDown: true,
          when: until!.millisecondsSinceEpoch,
          timeoutAfter: left,
          visibility: NotificationVisibility.public,
        ),
      ),
    );
    await _p.zonedSchedule(
      id: _restOver,
      scheduledDate: _at(until),
      title: 'Istirahat selesai',
      body: 'Lanjut ke set berikutnya.',
      androidScheduleMode: await exact()
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'istirahat_selesai',
          'Istirahat selesai',
          importance: Importance.high,
          priority: Priority.high,
          timeoutAfter: 120000,
          visibility: NotificationVisibility.public,
        ),
      ),
    );
  });
}
