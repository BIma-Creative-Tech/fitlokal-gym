import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/api.dart';
import 'core/demo.dart';
import 'core/health.dart';
import 'core/photos.dart';
import 'core/push.dart';
import 'core/state.dart';
import 'core/store.dart';
import 'core/theme.dart';
import 'device.dart';
import 'screens/account.dart';
import 'screens/shell.dart';
import 'screens/welcome.dart';
import 'staff/shell.dart';
import 'training/models.dart';

const _demo = bool.fromEnvironment('DEMO');
const _apiUrl = String.fromEnvironment('API_URL');
const _gym = String.fromEnvironment('GYM');
const appName = String.fromEnvironment('APP_NAME', defaultValue: 'Gym');

class SecureVault implements Vault {
  static const _s = FlutterSecureStorage(), _key = 'token';
  @override
  Future<String?> read() async {
    try {
      return await _s.read(key: _key);
    } on PlatformException {
      // Kunci ponsel berubah, misalnya setelah pindah perangkat. Member login lagi.
      await _s.deleteAll();
      return null;
    }
  }

  @override
  Future<void> write(String? token) => token == null ? _s.delete(key: _key) : _s.write(key: _key, value: token);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!_demo && _apiUrl.isEmpty) throw StateError('Build tanpa API_URL. Lihat app/README.md.');
  // Foto dan data kesehatan hanya boleh lewat koneksi terenkripsi.
  if (kReleaseMode && !_demo && !_apiUrl.startsWith('https://')) throw StateError('API_URL harus memakai https.');
  final lib = Library.parse(await rootBundle.loadString('assets/gerakan.json'));
  final dir = (await getApplicationSupportDirectory()).path;
  final cache = await getTemporaryDirectory();
  Future<Uint8List?> take(ImageSource from, double size, [CameraDevice side = CameraDevice.rear]) async {
    final f = await ImagePicker().pickImage(
      source: from,
      maxWidth: size,
      maxHeight: size,
      imageQuality: 80,
      preferredCameraDevice: side,
    );
    try {
      return await f?.readAsBytes();
    } finally {
      await clearPicked(cache);
    }
  }

  final state = AppState(
    api: _demo ? DemoApi() : HttpApi(_apiUrl),
    disk: _demo ? MemoryDisk() : FileDisk(dir),
    vault: _demo ? MemoryVault() : SecureVault(),
    library: lib,
    gym: _gym,
    pickPhoto: (camera) => take(camera ? ImageSource.camera : ImageSource.gallery, 1024),
    selfie: () async {
      try {
        return await take(ImageSource.camera, 640, CameraDevice.front);
      } on PlatformException {
        throw ApiError('camera', 'Kamera tidak bisa dibuka. Izinkan kamera lewat Pengaturan ponsel, Aplikasi, Izin.');
      }
    },
    locate: readLocation,
    shareText: (t) => const MethodChannel('gym/bagikan').invokeMethod('teks', t),
    alerts: AndroidAlerts(),
    photos: _demo ? MemoryPhotoBox() : FilePhotoBox(dir),
    openLink: (url) async {
      try {
        return await const MethodChannel('gym/tautan').invokeMethod<bool>('buka', url) ?? false;
      } on PlatformException {
        return false;
      }
    },
    scanner: QrCamera.new,
    hideScreen: (hide) => const MethodChannel('gym/layar').invokeMethod('rahasia', hide),
    health: _demo ? FakeHealthLink() : AndroidHealthLink(),
    push: _demo ? NoPushLink() : FirebasePushLink(),
  );
  state.onRestDone = () => HapticFeedback.vibrate();
  if (Platform.isAndroid) {
    final lost = await ImagePicker().retrieveLostData(), f = lost.file;
    state.photoLost = !lost.isEmpty;
    try {
      // Foto lama tidak boleh dipakai untuk absen sekarang.
      if (f != null && DateTime.now().difference(await f.lastModified()).inMinutes < 5) {
        state.lostPhoto = await f.readAsBytes();
      }
    } on FileSystemException catch (_) {
      // Sudah dihapus Android, jadi diambil ulang.
    }
    await clearPicked(cache);
  }
  runApp(GymApp(state, demo: _demo));
  await state.boot();
}

class GymApp extends StatelessWidget {
  const GymApp(this.state, {super.key, this.demo = false, this.mode = ThemeMode.system});
  final AppState state;
  final bool demo;
  final ThemeMode mode;
  @override
  Widget build(BuildContext context) => AppScope(
    state: state,
    // Sesi baru berarti Navigator baru, jadi layar dan dialog dari sesi lama ikut tertutup.
    child: ValueListenableBuilder(
      valueListenable: state.session,
      builder: (_, n, _) => MaterialApp(
        key: ValueKey(n),
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: gymTheme(Brightness.light),
        darkTheme: gymTheme(Brightness.dark),
        themeMode: mode,
        home: Builder(
          builder: (c) => switch (AppState.of(c).phase) {
            Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
            Phase.login => LoginScreen(demo: demo),
            Phase.changePassword => const Scaffold(body: SafeArea(child: PasswordForm(first: true))),
            Phase.staff => const StaffShell(),
            Phase.ready => AppState.of(c).prefs.welcomed ? const Shell() : const WelcomeScreen(),
          },
        ),
      ),
    ),
  );
}
