import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

/// Push notification dari server. Isinya hanya jenis dan nomor pemberitahuan; teks lengkapnya dibaca di kotak pemberitahuan.
abstract class PushLink {
  /// Token ponsel ini, atau null bila push tidak tersedia (build tanpa Firebase, atau Google Play Services tidak ada).
  Future<String?> token();

  /// Token baru dari Firebase, misalnya setelah aplikasi dipasang ulang.
  Stream<String> get refreshed;

  /// Push yang diketuk member, atau yang membuka aplikasi.
  Stream<void> get opened;

  /// Push yang datang saat aplikasi sedang terbuka. Android tidak menampilkannya, jadi kotak pemberitahuan dimuat ulang.
  Stream<void> get arrived;

  /// Menghapus token di Firebase saat member keluar.
  Future<void> forget();
}

class NoPushLink implements PushLink {
  @override
  Future<String?> token() async => null;
  @override
  Stream<String> get refreshed => const Stream.empty();
  @override
  Stream<void> get opened => const Stream.empty();
  @override
  Stream<void> get arrived => const Stream.empty();
  @override
  Future<void> forget() async {}
}

/// Firebase Cloud Messaging. Bila APK dibuat tanpa google-services.json, Firebase gagal dimulai dan push dianggap tidak ada.
///
/// Memakai token FCM (getToken, onTokenRefresh, deleteToken). API ini ditandai usang di firebase_messaging 17 demi
/// pendaftaran lewat Firebase Installation ID, tetapi masih berjalan, dan server mengirim ke `message.token` FCM HTTP v1.
/// Pindah ke register() butuh pengirim server yang ikut diubah, jadi dikerjakan bersama saat dibutuhkan.
class FirebasePushLink implements PushLink {
  final _opened = StreamController<void>.broadcast();
  late final Future<FirebaseMessaging?> _fm = () async {
    try {
      await Firebase.initializeApp();
      final m = FirebaseMessaging.instance;
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _opened.add(null));
      if (await m.getInitialMessage() != null) Timer.run(() => _opened.add(null));
      return m;
    } catch (_) {
      return null;
    }
  }();

  @override
  Future<String?> token() async {
    try {
      // ignore: deprecated_member_use
      return await (await _fm)?.getToken();
    } catch (_) {
      return null; // tanpa Google Play Services atau tanpa internet; dicoba lagi saat aplikasi dibuka
    }
  }

  @override
  Stream<String> get refreshed async* {
    // ignore: deprecated_member_use
    if (await _fm != null) yield* FirebaseMessaging.instance.onTokenRefresh;
  }

  @override
  Stream<void> get opened => _opened.stream;
  @override
  Stream<void> get arrived async* {
    if (await _fm != null) yield* FirebaseMessaging.onMessage.map((_) {});
  }

  @override
  Future<void> forget() async {
    try {
      // ignore: deprecated_member_use
      await (await _fm)?.deleteToken();
    } catch (_) {
      // Token di server sudah terhapus bersama sesinya.
    }
  }
}

class FakePushLink implements PushLink {
  FakePushLink([this.value = 'token-contoh-ponsel-0123456789']);
  String? value;
  int forgotten = 0;
  final refresh = StreamController<String>.broadcast(),
      open = StreamController<void>.broadcast(),
      arrive = StreamController<void>.broadcast();
  @override
  Future<String?> token() async => value;
  @override
  Stream<String> get refreshed => refresh.stream;
  @override
  Stream<void> get opened => open.stream;
  @override
  Stream<void> get arrived => arrive.stream;
  @override
  Future<void> forget() async {
    forgotten++;
    value = null;
  }
}
