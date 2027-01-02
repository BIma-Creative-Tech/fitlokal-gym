import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'core/alerts.dart';

/// Notifikasi lokal Android. Jadwalnya disimpan plugin dan dipasang lagi setelah ponsel dinyalakan ulang.
class AndroidAlerts extends Alerts {
  final _p = FlutterLocalNotificationsPlugin();
  late final _ready = () async {
    await _p.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notif')));
    // Saluran untuk push dari server (tagihan, pembayaran, jadwal). Namanya tampil di pengaturan notifikasi ponsel.
    await _a?.createNotificationChannel(
      const AndroidNotificationChannel('pemberitahuan', 'Pemberitahuan dari gym', importance: Importance.high),
    );
  }();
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
  Future<bool> allowed() async {
    await _ready.catchError(
      (_) {},
    ); // saluran push dibuat di sini, karena allowed() selalu dipanggil saat aplikasi dibuka
    return await _a?.areNotificationsEnabled() ?? false;
  }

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

  // Nomor dihitung dari waktunya, jadi pengingat yang sama selalu bernomor sama dan tidak menimpa yang lain.
  static int _id(DateTime t, int i) => _first + t.millisecondsSinceEpoch ~/ 60000 * 16 + i % 16;

  @override
  Future<void> plan(List<Reminder> l) => _queue(() async {
    for (final x in await _p.getActiveNotifications()) {
      if ((x.id ?? 0) >= _first) await _p.cancel(id: x.id!, tag: x.tag);
    }
    final t = DateTime.now();
    for (final x in await _p.pendingNotificationRequests()) {
      // Android boleh menunda alarm beberapa menit. Yang jamnya baru lewat dibiarkan muncul.
      final late = x.id >= _first && x.id < _id(t, 0) && x.id > _id(t.subtract(const Duration(hours: 1)), 0);
      if (x.id >= _first && !late) await _p.cancel(id: x.id);
    }
    for (final (i, r) in l.indexed) {
      if (!r.at.isAfter(t)) continue;
      await _p.zonedSchedule(
        id: _id(r.at, i),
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
  Future<void> clear() => _queue(_p.cancelAll);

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

const _uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';

/// Menghapus salinan yang ditinggalkan pemilih foto di folder cache: folder dan foto kamera bernama UUID, serta hasil perkecilannya.
/// Foto asli di galeri tidak berada di folder ini.
Future<void> clearPicked(Directory cache) async {
  final dir = RegExp('^$_uuid\$'), file = RegExp('^(scaled_.*|$_uuid\\d*\\.jpe?g)\$', caseSensitive: false);
  try {
    await for (final f in cache.list(followLinks: false)) {
      final n = f.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (f is Directory ? dir.hasMatch(n) : file.hasMatch(n)) await f.delete(recursive: true);
    }
  } on FileSystemException catch (_) {
    // Dicoba lagi saat memilih foto berikutnya atau saat aplikasi dibuka.
  }
}
