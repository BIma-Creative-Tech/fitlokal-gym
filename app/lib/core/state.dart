import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../nutrition/logic.dart';
import '../training/logic.dart';
import '../training/models.dart';
import 'alerts.dart';
import 'api.dart';
import 'health.dart';
import 'photos.dart';
import 'push.dart';
import 'store.dart';
import 'util.dart';

/// Tempat menyimpan token login. Di Android memakai penyimpanan terenkripsi.
abstract class Vault {
  Future<String?> read();
  Future<void> write(String? token);
}

class MemoryVault implements Vault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
}

enum Phase { loading, login, changePassword, ready, staff }

/// Catatan latihan member yang sedang dibuka coach. Hanya di memori, tidak pernah disimpan di ponsel coach.
class Viewed {
  Viewed(this.id, this.name, this.prefs, this.workouts, this.exercises, this.unavailable);
  final String id, name;
  final Prefs prefs;
  final List<Workout> workouts;
  final List<Exercise> exercises;
  final Set<String> unavailable;
  late final coach = Coach(exercises: exercises, workouts: workouts, prefs: prefs, unavailable: unavailable);
  Viewed plus(Workout w) =>
      Viewed(id, name, prefs, [w, ...workouts.where((x) => x.id != w.id)], exercises, unavailable);
}

class AppState extends ChangeNotifier {
  AppState({
    required this.api,
    required this.disk,
    required this.vault,
    required this.library,
    required this.gym,
    Future<Uint8List?> Function(bool camera)? pickPhoto,
    Future<void> Function(String text)? shareText,
    Alerts? alerts,
    PhotoBox? photos,
    void Function(bool hide)? hideScreen,
    HealthLink? health,
    PushLink? push,
    Future<bool> Function(String url)? openLink,
    this.scanner,
    this.selfie,
    this.locate,
  }) : health = health ?? NoHealthLink(),
       push = push ?? NoPushLink(),
       pickPhoto = pickPhoto ?? ((_) async => null),
       shareText = shareText ?? ((_) async {}),
       alerts = alerts ?? Alerts(),
       photos = photos ?? MemoryPhotoBox(),
       hideScreen = hideScreen ?? ((_) {}),
       openLink = openLink ?? ((_) async => false);
  final Api api;
  final Disk disk;
  final Vault vault;
  final Library library;

  /// Mengambil foto dari kamera atau galeri, sudah diperkecil.
  final Future<Uint8List?> Function(bool camera) pickPhoto;

  /// Membuka pilihan aplikasi untuk mengirim teks.
  final Future<void> Function(String text) shareText;

  /// Membuka alamat di aplikasi lain. False bila tidak ada aplikasi yang bisa membukanya.
  final Future<bool> Function(String url) openLink;

  /// Kamera pembaca QR. Null di test.
  final Widget Function(ValueChanged<String> onCode)? scanner;

  /// Foto dengan kamera depan dan lokasi ponsel, untuk absensi karyawan.
  final Future<Uint8List?> Function()? selfie;
  final Future<Fix?> Function()? locate;

  final Alerts alerts;
  final PhotoBox photos;
  PhotoStore? photoStore;

  /// Menutup layar dari screenshot dan daftar aplikasi terakhir.
  final void Function(bool hide) hideScreen;

  final HealthLink health;
  final PushLink push;
  String? _pushSent;
  final List<StreamSubscription<Object?>> _pushSubs = [];

  /// Keadaan Health Connect di ponsel ini: 'ada', 'perbarui', atau 'tidak'. Lihat [HealthLink.status].
  String healthStatus = 'tidak';
  Set<String> healthGranted = {};
  HealthData? healthData;
  static const _healthFile = 'kesehatan.json';

  /// Kode gym dari build. Kosong berarti member mengisinya saat login.
  final String gym;

  Phase phase = Phase.loading;
  Map<String, dynamic> my = {}, consents = {};
  Map<String, dynamic> _me = {};
  Map<String, dynamic> get me => _me;
  set me(Map<String, dynamic> v) {
    _me = v;
    gymOffset = v['gym']?['utcOffset'] as int?;
  }

  List<dynamic> packages = [], equipment = [];
  Store? store;
  bool offline = false;
  String? notice;
  Workout? active;
  DateTime? restUntil;
  Timer? _tick, _syncSoon;
  static const _accountFile = 'akun.json';

  /// Naik setiap kali sesi berakhir. Jawaban server untuk sesi lama dibuang, dan semua layar ditutup.
  final session = ValueNotifier(0);
  int _consentRev = 0;

  /// Membaca tanpa ikut digambar ulang. Aman dipakai di initState dan late final.
  static AppState read(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  Map<String, dynamic> get member => my['member'] ?? {};
  Map<String, dynamic> get membership => my['membership'] ?? {'active': false, 'until': null, 'periods': []};
  Map<String, dynamic>? get rewards => my['rewards'];
  List<dynamic> get notices => my['notices'] ?? [];
  int get unread => notices.where((n) => n['read'] != true).length;
  List<dynamic> get visits => my['visits'] ?? [];
  List<dynamic> get invoices => my['invoices'] ?? [];
  Map<String, dynamic>? get openVisit => visits
      .where((v) => v['out_at'] == null && daysBetween(DateTime.parse(v['in_at']).toLocal(), now()) == 0)
      .firstOrNull;
  String get branchName =>
      ([...?me['branches']].where((b) => b['id'] == member['branch_id']).firstOrNull?['name']) ?? '';
  bool consent(String k) => consents[k] == true;

  // ---- latihan
  Prefs get prefs => viewing?.prefs ?? Prefs(store?.get('prefs', Prefs.id)?.data ?? {});
  List<Routine> get routines =>
      [for (final d in store?.of('routine') ?? <Doc>[]) Routine.fromJson(d.id, d.data!)]
        ..sort((a, b) => a.name.compareTo(b.name));
  List<Workout> get workouts =>
      [for (final d in store?.of('workout') ?? <Doc>[]) Workout.fromJson(d.id, d.data!)]
        ..sort((a, b) => b.start.compareTo(a.start));
  List<Measure> get measures =>
      [for (final d in store?.of('measure') ?? <Doc>[]) Measure.fromJson(d.id, d.data!)]
        ..sort((a, b) => a.on.compareTo(b.on));
  // ---- makan
  List<Food> foods = [];
  String? _foodVersion;
  static const _foodFile = 'makanan.json';
  Map<String, List<Entry>>? _entries;
  Map<String, List<Entry>> get _byDay {
    if (_entries != null) return _entries!;
    final m = <String, List<Entry>>{};
    for (final d in store?.of('food') ?? <Doc>[]) {
      final e = Entry.fromJson(d.id, d.data!);
      (m[isoDay(e.on)] ??= []).add(e);
    }
    return _entries = m;
  }

  List<Entry> entriesOn(DateTime d) => _byDay[isoDay(d)] ?? const [];
  int waterOn(DateTime d) => store?.get('water', waterId(d))?.data?['glasses'] ?? 0;
  Future<void> setWater(DateTime d, int n) => put('water', waterId(d), {'on': isoDay(d), 'glasses': n});
  Future<void> saveEntry(Entry e) => put('food', e.id, e.toJson());

  /// Enam makanan yang paling sering dicatat dalam 30 hari terakhir.
  List<Entry> get recentFoods {
    final n = <String, int>{}, last = <String, Entry>{};
    for (final e in _byDay.values.expand((l) => l)) {
      if (daysBetween(e.on, now()) > 30 || e.source == 'scan') continue;
      n[e.name] = (n[e.name] ?? 0) + 1;
      if (last[e.name] == null || e.on.isAfter(last[e.name]!.on)) last[e.name] = e;
    }
    final k = n.keys.toList()..sort((a, b) => n[a] != n[b] ? n[b]! - n[a]! : a.compareTo(b));
    return [for (final x in k.take(6)) last[x]!];
  }

  /// Satu catatan berat per hari. Ukuran lain di hari yang sama tidak berubah.
  Future<void> saveWeight(double kg) {
    final t = isoDay(now()), old = measures.where((m) => isoDay(m.on) == t).firstOrNull;
    return put('measure', old?.id ?? uuid(), {...?old?.toJson(), 'on': t, 'weight': kg});
  }

  /// Makanan yang pernah diisi sendiri, supaya bisa dicari lagi.
  List<Food> get ownFoods => {
    for (final e in _byDay.values.expand((l) => l))
      if (e.source == 'sendiri') e.name: Food(name: e.name, serving: '1 porsi', per: e.per, own: true),
  }.values.toList();

  void _useFoods(Map<String, dynamic> j) {
    foods = [for (final f in j['foods']) Food.fromJson(f)];
    _foodVersion = j['version'];
  }

  /// Daftar terakhir di ponsel. Dibaca sebelum menghubungi server, supaya pencarian jalan tanpa internet.
  Future<void> _readFoods() async {
    try {
      final s = await disk.read(_foodFile);
      if (s != null) _useFoods(jsonDecode(s));
    } catch (_) {
      _foodVersion = null; // file rusak, unduh ulang
    }
  }

  /// Hanya mengunduh bila server punya versi baru.
  Future<void> _loadFoods() async {
    try {
      final r = await api.call('GET', '/foods${_foodVersion == null ? '' : '?v=$_foodVersion'}');
      if (r['foods'] == null) return;
      _useFoods(r);
      await disk.write(_foodFile, jsonEncode(r));
    } on ApiError catch (_) {
      // Tanpa koneksi, daftar terakhir tetap dipakai.
    }
  }

  Set<String> get unavailable => {
    for (final x in equipment)
      if (x['branchId'] == member['branch_id']) x['equipment'],
  };
  Coach? _coach;
  Coach get coach =>
      viewing?.coach ??
      (_coach ??= Coach(
        exercises: [
          ...library.exercises,
          for (final d in store?.of('exercise') ?? <Doc>[]) Exercise.custom(d.id, d.data!),
        ],
        workouts: workouts,
        prefs: prefs,
        unavailable: unavailable,
      ));

  @override
  void notifyListeners() {
    _coach = null;
    _entries = null;
    super.notifyListeners();
    if (_replanning) return;
    _replanning = true;
    scheduleMicrotask(_replan);
  }

  // ---- pengingat
  bool _replanning = false;
  String _planned = '';

  /// Jadwal di ponsel selalu mengikuti data terakhir. Yang isinya sama tidak dipasang ulang.
  void _replan() {
    _replanning = false;
    if (phase != Phase.ready || store == null) return;
    final t = now(), today = isoDay(t);
    final l = planReminders(
      at: t,
      prefs: prefs.remind,
      routines: routines,
      minutes: coach.minutesOf,
      doneToday:
          visits.any((v) => isoDay(DateTime.parse(v['in_at']).toLocal()) == today) ||
          workouts.any((w) => isoDay(w.start) == today),
      until: membership['until'],
      invoices: invoices,
      schedule: schedule,
    );
    if (_planned == '$l') return;
    _planned = '$l';
    unawaited(alerts.plan(l));
  }

  /// Notifikasi aplikasi ini diizinkan di ponsel. Dicek lagi setiap aplikasi dibuka.
  bool alertsAllowed = true;
  Future<void> checkAlerts({bool ask = false}) async {
    try {
      final ok = await (ask ? alerts.ask() : alerts.allowed());
      if (ok == alertsAllowed) return;
      alertsAllowed = ok;
      notifyListeners();
    } catch (_) {
      // Ponsel yang tidak bisa menjawab dianggap mengizinkan, supaya tidak muncul peringatan yang salah.
    }
  }

  /// Foto terakhir hilang karena Android menutup aplikasi saat kamera terbuka.
  bool photoLost = false;

  /// Foto itu bila masih terbaca, supaya absen bisa diteruskan tanpa membuka kamera lagi. Dipakai satu kali.
  Uint8List? lostPhoto;

  /// Dipanggil saat aplikasi ditutup ke belakang dan saat dibuka lagi.
  void background(bool hidden) => unawaited(alerts.rest(hidden && prefs.remind.rest ? restUntil : null));

  Future<void> readNotices() async {
    final n = session.value, last = notices.firstOrNull?['id'];
    if (unread == 0) return;
    try {
      await api.call('POST', '/my/notices/read', {'upTo': last});
      if (n != session.value) return;
      my = {
        ...my,
        'notices': [
          for (final x in notices) x['id'] <= last ? {...x, 'read': true} : x,
        ],
      };
      notifyListeners();
      await _saveAccount();
    } on ApiError catch (_) {
      // Tanpa koneksi, ditandai saat dibuka berikutnya.
    }
  }

  // ---- akun
  Future<void> boot() async {
    api.token = await vault.read();
    await _readFoods();
    final cached = await disk.read(_accountFile);
    if (api.token == null) {
      await disk.delete(_accountFile); // sisa sesi yang terputus, jangan sampai terbaca oleh member berikutnya
      return _to(Phase.login);
    }
    if (cached != null) {
      try {
        _read(jsonDecode(cached));
        await _openStore();
        if (store!.synced) {
          _to(Phase.ready);
          unawaited(_loadHealth());
          unawaited(_registerPush());
          unawaited(refresh());
          return;
        }
      } catch (_) {
        await disk.delete(_accountFile);
      }
    }
    await _enter();
  }

  void _to(Phase p) {
    phase = p;
    notifyListeners();
  }

  void _read(Map<String, dynamic> j) {
    me = j['me'];
    my = j['my'];
    consents = j['consents'];
    packages = j['packages'];
    equipment = j['equipment'];
  }

  Future<void> login(String gym, String username, String password) async {
    final r = await api.call('POST', '/login', {
      'gym': gym.trim().toLowerCase(),
      'username': username.trim().toLowerCase(),
      'password': password,
    });
    await _signIn(r);
  }

  static const _ticketFile = 'kode.json';

  /// Tiket kode per nomor, yang terbaru di depan. Dibuat dan disimpan di ponsel sebelum dikirim, jadi jawaban yang
  /// hilang, kiriman ulang yang ditolak server, atau aplikasi yang ditutup Android saat member membuka WhatsApp
  /// tidak membuat kode yang sudah diterima menjadi tidak berlaku.
  Future<Map<String, List<String>>> _tickets() async {
    try {
      final j = jsonDecode(await disk.read(_ticketFile) ?? '{}') as Map;
      return {for (final e in j.entries) '${e.key}': (e.value as List).cast<String>()};
    } catch (_) {
      return {};
    }
  }

  String _ticketKey(String gym, String phone) =>
      '${gym.trim().toLowerCase()}|${phone.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp('^0'), '62')}';

  /// Kode dikirim ke WhatsApp. Jawabannya sama untuk nomor yang tidak terdaftar.
  Future<void> requestCode(String gym, String phone) async {
    final all = await _tickets(), k = _ticketKey(gym, phone), t = uuid();
    await disk.write(
      _ticketFile,
      jsonEncode({
        k: [t, ...?all[k]?.take(4)],
      }),
    );
    await api.call('POST', '/login/code', {'gym': gym.trim().toLowerCase(), 'phone': phone.trim(), 'ticket': t});
  }

  /// Membuat password baru dengan kode, lalu langsung masuk. Mengembalikan username.
  Future<String> loginWithCode(String gym, String phone, String code, String password) async {
    final r = await api.call('POST', '/login/code/confirm', {
      'gym': gym.trim().toLowerCase(),
      'tickets': (await _tickets())[_ticketKey(gym, phone)] ?? const [],
      'code': code,
      'next': password,
    });
    await disk.delete(_ticketFile);
    await _signIn(r);
    return r['username'];
  }

  Future<void> _signIn(Map r) async {
    await disk.delete(_accountFile);
    api.token = r['token'];
    await vault.write(api.token);
    notice = null;
    await _enter();
    if (phase == Phase.login && notice != null) throw ApiError('offline', notice!);
  }

  Future<void> _enter() async {
    final n = session.value;
    try {
      final who = await api.call('GET', '/me');
      if (n != session.value) return;
      me = who;
      if (me['mustChange'] == true) return _to(Phase.changePassword);
      if (me['role'] != 'member') {
        await _loadSession();
        if (n != session.value) return;
        return _to(Phase.staff);
      }
      if (!await _fetch()) return;
      await _openStore();
      // Catatan lama diambil dulu, supaya daftar favorit dan rencana tidak diubah dari keadaan kosong.
      if (n == session.value && !store!.synced) await store!.sync();
      if (n != session.value) return;
      _to(Phase.ready);
      unawaited(syncNow());
      unawaited(_loadHealth());
      unawaited(_registerPush());
    } on ApiError catch (e) {
      if (n != session.value) return;
      notice = e.message;
      if (e.status == 401) await _dropSession();
      _to(Phase.login);
    }
  }

  Future<void> changePassword(String current, String next) async {
    await api.call('POST', '/password', {'current': current, 'next': next});
    if (phase == Phase.changePassword) await _enter();
  }

  Future<void> _openStore() async {
    if (store?.memberId == member['id']) return;
    store?.close();
    final n = session.value, s = Store(api, disk, member['id']);
    await s.load();
    final a = await s.loadActive();
    if (n != session.value) return s.close();
    s.addListener(notifyListeners);
    store = s;
    photoStore = PhotoStore(api, disk, photos, s.memberId);
    if (a != null) active = Workout.fromJson(a['id'], a);
  }

  /// False bila sesinya sudah berganti selama menunggu, sehingga jawabannya dibuang.
  Future<bool> _fetch() async {
    final n = session.value, c = _consentRev;
    final r = await Future.wait([
      api.call('GET', '/my'),
      api.call('GET', '/my/consents'),
      api.call('GET', '/packages'),
      api.call('GET', '/equipment'),
    ]);
    if (n != session.value) return false;
    my = r[0];
    if (c == _consentRev) consents = r[1];
    packages = r[2];
    equipment = r[3];
    offline = false;
    await _saveAccount();
    if (!consent('health')) await store?.dropHealth();
    if (!consent('photo')) await photoStore?.wipe();
    await _loadFoods();
    return n == session.value;
  }

  Future<void> _saveAccount() => disk.write(
    _accountFile,
    jsonEncode({'me': me, 'my': my, 'consents': consents, 'packages': packages, 'equipment': equipment}),
  );

  /// Hanya membership dan kunjungan. Dipakai layar QR yang mengecek berkala.
  Future<void> refreshMy() async {
    final n = session.value;
    try {
      final r = await api.call('GET', '/my');
      if (n != session.value) return;
      my = r;
      offline = false;
      notifyListeners();
      await _saveAccount();
    } on ApiError catch (e) {
      if (n == session.value) await _problem(e);
    }
  }

  /// Mengambil data terbaru. Tanpa koneksi, data terakhir tetap dipakai.
  Future<void> refresh() async {
    final n = session.value;
    try {
      if (!await _fetch()) return;
      notifyListeners();
      await store?.sync();
      if (consent('photo')) await photoStore?.push(my['photoEpoch']);
      await pullHealth();
      unawaited(_registerPush());
    } on ApiError catch (e) {
      if (n == session.value) await _problem(e);
    }
  }

  Future<void> syncNow() async {
    final n = session.value;
    try {
      await store?.sync();
      if (n != session.value) return;
      if (offline) {
        offline = false;
        notifyListeners();
      }
      if (store?.consentLost ?? false) {
        store!.consentLost = false;
        await refresh();
      }
    } on ApiError catch (e) {
      if (n == session.value) await _problem(e);
    }
  }

  Future<void> retryFailed() {
    store?.retryFailed();
    return syncNow();
  }

  Future<void> _problem(ApiError e) async {
    if (e.status == 401) {
      // Sesi habis. Catatan di ponsel tetap disimpan dan terkirim setelah login lagi.
      notice = phase == Phase.staff
          ? 'Sesi Anda sudah habis. Login lagi.'
          : 'Sesi Anda sudah habis. Login lagi, catatan latihan di ponsel ini tetap aman.';
      await _dropSession();
      return _to(Phase.login);
    }
    offline = e.offline;
    notifyListeners();
  }

  /// Semua keadaan dikosongkan sebelum menunggu apa pun, supaya tidak ada layar yang sempat membaca separuhnya.
  Future<void> _dropSession() async {
    phase = Phase.loading;
    // Pengingat milik member ini tidak boleh muncul untuk pemakai ponsel berikutnya.
    _planned = '';
    unawaited(alerts.clear());
    api.token = null;
    _syncSoon?.cancel();
    store?.close();
    store = null;
    photoStore?.close();
    photoStore = null;
    active = null;
    viewing = null;
    trainee = null;
    _stopRest();
    me = {};
    my = {};
    consents = {};
    healthGranted = {};
    healthData = null;
    session.value++;
    await disk.delete(_accountFile);
    await disk.delete(_healthFile);
    // Data Health Connect milik pemakai ponsel ini. Izinnya selalu dicabut sebelum orang lain bisa login,
    // juga bila aplikasi belum sempat membaca izinnya sejak dibuka.
    await health.revoke().timeout(const Duration(seconds: 5)).catchError((_) {});
    // Token di server terhapus bersama sesinya. Token di Firebase juga dibuang, supaya pemakai berikutnya mendapat token baru.
    _pushSent = null;
    unawaited(push.forget());
    await vault.write(null);
  }

  Future<void> logout() async {
    final n = session.value, s = store, p = photoStore;
    try {
      await api.call('POST', '/logout');
    } on ApiError catch (_) {
      // Tanpa koneksi pun member tetap keluar dari ponsel ini.
    }
    if (n != session.value) return;
    await _dropSession();
    await s?.wipe();
    await _writing;
    await disk.delete(_sessionFile);
    notice = null;
    try {
      await p?.wipe();
    } catch (_) {
      notice = 'Sebagian foto belum terhapus dari ponsel ini. Hapus data aplikasi di pengaturan ponsel.';
    }
    _to(Phase.login);
  }

  Future<void> setConsent(String k, bool v) async {
    final n = session.value;
    final r = await api.call('PATCH', '/my/consents', {k: v});
    if (n != session.value) return;
    _consentRev++;
    consents = {...consents, k: v};
    if (k == 'health' && !v) await store?.dropHealth(); // termasuk yang belum sempat terkirim
    await store?.consentChanged(r['healthEpoch']);
    if (k == 'photo' && !v) await photoStore?.wipe();
    notifyListeners();
    await refresh();
  }

  // ---- mengubah catatan
  void _soon() {
    _syncSoon?.cancel();
    _syncSoon = Timer(const Duration(seconds: 3), () => unawaited(syncNow()));
  }

  Store get _open => store ?? (throw ApiError('no_session', 'Sesi Anda sudah habis. Login lagi.'));

  Future<void> put(String kind, String id, Map<String, dynamic> data) async {
    await _open.put(kind, id, data);
    _soon();
  }

  Future<void> remove(String kind, String id) async {
    await _open.remove(kind, id);
    _soon();
  }

  /// Folder untuk rutinitas yang ditambahkan dari kode teman atau coach.
  static const sharedFolder = 'Dari kode';

  /// Kode untuk rutinitas ini. Rutinitasnya disinkronkan dulu, karena server membagikan versi yang tersimpan di sana.
  /// Teman selalu mendapat isi terbaru. Gerakan sendiri yang dipakai ikut, catatan beban dan riwayat latihan tidak.
  Future<String> shareRoutine(Routine r) async {
    await syncNow();
    return (await api.call('POST', '/my/routine-shares', {'routineId': r.id}))['code'];
  }

  Future<Map<String, dynamic>> readShare(String code) async =>
      (await api.call('GET', '/my/routine-shares/${Uri.encodeComponent(code.trim())}') as Map).cast();

  Future<void> stopShare(String code) => api.call('DELETE', '/my/routine-shares/$code');

  /// Menyimpan salinan rutinitas dari kode. Gerakan sendiri pengirim ditambahkan bila namanya belum ada di ponsel ini.
  Future<Routine> addShared(Map<String, dynamic> share) async {
    final known = {for (final e in coach.exercises) e.name.toLowerCase()};
    for (final e in share['exercises'] as List) {
      if (known.add('${e['name']}'.toLowerCase())) await put('exercise', uuid(), {...e as Map<String, dynamic>});
    }
    final r = Routine(
      id: uuid(),
      name: share['name'],
      folder: sharedFolder,
      items: [for (final x in share['items']) RoutineItem(x['exercise'], x['sets'], x['reps'], x['rest'])],
    );
    await put('routine', r.id, r.toJson());
    return r;
  }

  // ---- push notification
  /// Mendaftarkan token ponsel ini ke server untuk sesi ini. Diulang setiap aplikasi dimuat ulang sampai berhasil.
  Future<void> _registerPush() async {
    if (_pushSubs.isEmpty) {
      _pushSubs
        ..add(push.refreshed.listen((t) => unawaited(_sendToken(t))))
        ..add(
          push.arrived.listen((_) {
            if (phase == Phase.ready) unawaited(refreshMy());
          }),
        );
    }
    final t = await push.token().catchError((_) => null);
    if (t != null && t != _pushSent) await _sendToken(t);
  }

  Future<void> _sendToken(String t) async {
    if (phase != Phase.ready) return;
    final n = session.value;
    try {
      await api.call('PUT', '/my/push-token', {'token': t});
      if (n == session.value) _pushSent = t;
    } on ApiError catch (_) {
      // Dicoba lagi saat aplikasi dimuat ulang.
    }
  }

  // ---- Health Connect
  Future<void> _loadHealth() async {
    final n = session.value;
    try {
      final cached = await disk.read(_healthFile);
      if (n != session.value) return;
      if (cached != null) healthData = HealthData.fromJson(jsonDecode(cached));
      await pullHealth();
    } catch (_) {
      // Health Connect bermasalah tidak boleh menghalangi aplikasi.
    }
  }

  Future<void> connectHealth() async {
    healthStatus = await health.status().catchError((_) => healthStatus);
    if (healthStatus == 'perbarui') {
      await health.install().catchError((_) {});
      return;
    }
    final Set<String> g;
    try {
      g = await health.request();
    } on PlatformException {
      throw ApiError(
        'health',
        'Health Connect tidak bisa dibuka. Coba lagi, atau buka Health Connect dari pengaturan ponsel.',
      );
    }
    healthGranted = g;
    notifyListeners();
    if (g.isEmpty) throw ApiError('no_health', 'Belum ada data yang diizinkan di Health Connect.');
    await pullHealth();
  }

  Future<void> disconnectHealth() async {
    try {
      await health.revoke();
    } on PlatformException {
      throw ApiError('health', 'Izin belum bisa dicabut. Cabut dari pengaturan Health Connect di ponsel.');
    }
    healthGranted = {};
    healthData = null;
    await disk.delete(_healthFile);
    notifyListeners();
  }

  /// Membaca 30 hari terakhir. Langkah, detak jantung, dan aktivitas hanya disimpan di ponsel ini.
  /// Berat badan masuk ke catatan ukuran badan bila izin kondisi badan sudah diberikan.
  /// Pembacaan yang sedang berjalan dipakai bersama, supaya berat badan tidak diimpor dua kali.
  Future<void> pullHealth() => _pulling ??= _pull().whenComplete(() => _pulling = null);
  Future<void>? _pulling;

  Future<void> _pull() async {
    if (store == null) return;
    final n = session.value;
    try {
      final st = await health.status(), g = st == 'ada' ? await health.granted() : <String>{};
      if (n != session.value) return;
      healthStatus = st;
      healthGranted = g;
      if (g.isEmpty) {
        healthData = null;
        await disk.delete(_healthFile);
        return notifyListeners();
      }
      final t = now(), raw = await health.read(DateTime(t.year, t.month, t.day - 29), t);
      if (n != session.value) return;
      final d = HealthData.fromJson({...raw, 'at': t.toUtc().toIso8601String()});
      healthData = d;
      await disk.write(_healthFile, jsonEncode(d.toJson()));
      if (n == session.value && consent('health')) await _importWeights(d.weights, n);
      notifyListeners();
    } catch (_) {
      // Dicoba lagi saat aplikasi dibuka kembali.
    }
  }

  /// Satu berat per hari, yang terakhir di hari itu. Hari yang sudah punya catatan berat tidak diubah.
  /// Batas waktu yang sudah diproses disimpan di pengaturan (ikut tersinkron), jadi berat yang dihapus member
  /// tidak diimpor lagi, juga di ponsel lain.
  Future<void> _importWeights(List<HealthWeight> l, int n) async {
    final upTo = DateTime.tryParse('${prefs.j['healthUpTo']}');
    final fresh = [
      for (final w in l)
        if (upTo == null || w.at.isAfter(upTo)) w,
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (fresh.isEmpty) return;
    final last = <String, HealthWeight>{};
    for (final w in fresh) {
      if (w.kg >= 20 && w.kg <= 350) last[isoDay(w.at)] = w;
    }
    final known = {
      for (final m in measures)
        if (m.values['weight'] != null) isoDay(m.on),
    };
    for (final e in last.entries) {
      if (n != session.value) return;
      if (known.contains(e.key)) continue;
      await put('measure', idFrom('health-connect:${e.value.id}'), {
        'on': e.key,
        'weight': (e.value.kg * 10).round() / 10,
      });
    }
    if (n == session.value) await setPrefs({'healthUpTo': fresh.last.at.toUtc().toIso8601String()});
  }

  Future<void> setPrefs(Map<String, dynamic> change) async {
    final c = {
      for (final e in change.entries)
        if (consent('health') || !healthPrefs.contains(e.key)) e.key: e.value,
    };
    if (c.isEmpty) return;
    await _open.patch('prefs', Prefs.id, c);
    _soon();
  }

  /// Mengganti rencana lama. Rutinitas buatan member sendiri tidak berubah.
  Future<void> usePlan(List<Routine> l, Plan plan, Map<String, dynamic> change) async {
    for (final r in routines.where((r) => r.folder == Coach.planFolder)) {
      await remove('routine', r.id);
    }
    for (final r in l) {
      await put('routine', r.id, r.toJson());
    }
    await setPrefs({...change, 'plan': plan.toJson()});
  }

  Future<void> toggle(String key, String name) {
    final l = [...?prefs.j[key]].cast<String>();
    return setPrefs({
      key: l.contains(name) ? (l..remove(name)) : [...l, name],
    });
  }

  // ---- staf
  Viewed? viewing;

  /// Member yang sedang dilatih coach: id dan nama. Terpisah dari `viewing`, supaya sesi tidak pernah tersimpan ke member lain.
  (String, String)? trainee;
  static const _sessionFile = 'sesi.json';

  /// Permintaan dari layar staf. Sesi yang habis langsung kembali ke login.
  Future<dynamic> ask(String method, String path, [Object? body]) async {
    final n = session.value;
    try {
      return await api.call(method, path, body);
    } on ApiError catch (e) {
      if (e.status == 401 && n == session.value) await _problem(e);
      rethrow;
    }
  }

  final _keys = <String, String>{};

  /// Kunci pencatatan uang. Selama keadaan tagihannya sama, kuncinya sama, jadi mencoba lagi setelah jawaban server
  /// hilang tidak mencatat uang dua kali.
  String moneyKey(String what) => _keys.putIfAbsent(what, uuid);

  /// Dipanggil setelah server pasti menjawab berhasil, supaya kejadian berikutnya punya kunci baru.
  void moneyDone(String what) => _keys.remove(what);

  /// Jadwal member yang sudah dipesan, yang terdekat dulu.
  /// Sesi PT yang menunggu konfirmasi member.
  List<dynamic> get toConfirm => my['toConfirm'] ?? const [];

  List<dynamic> get schedule => [
    for (final e in my['schedule'] ?? const [])
      if (DateTime.parse(e['start']).isAfter(now())) e,
  ];
  List<dynamic> get branches => me['branches'] ?? [];

  /// Membuka data latihan member untuk layar gerakan, rutinitas, dan pencatatan.
  Viewed view(Map<String, dynamic> d) => viewing = Viewed(
    d['member']['id'],
    d['member']['name'],
    Prefs({...?d['prefs']}),
    [for (final x in d['workouts'] ?? []) Workout.fromJson(x['id'], x['data'])]
      ..sort((a, b) => b.start.compareTo(a.start)),
    [...library.exercises, for (final x in d['exercises'] ?? []) Exercise.custom(x['id'], x['data'])],
    {
      for (final x in d['equipment'] ?? [])
        if (x['branchId'] == d['member']['branch_id']) x['equipment'],
    },
  );

  /// Data member untuk coach, lengkap dengan alat yang tidak tersedia di cabangnya.
  Future<Map<String, dynamic>> trainingOf(String id) async {
    final r = await Future.wait([ask('GET', '/coach/members/$id'), ask('GET', '/equipment')]);
    return {...r[0], 'equipment': r[1]};
  }

  void startSession(Workout w) {
    trainee = (viewing!.id, viewing!.name);
    startWorkout(w);
  }

  Future<void>? _writing;

  /// Ditulis berurutan, supaya ketikan terakhir yang tersimpan.
  Future<void> _saveSession() {
    final t = trainee, w = active;
    final text = t == null || w == null
        ? null
        : jsonEncode({
            'by': me['id'],
            'member': [t.$1, t.$2],
            'workout': w.toJson(active: true),
          });
    return _writing = (_writing ?? Future.value())
        .then((_) => text == null ? disk.delete(_sessionFile) : disk.write(_sessionFile, text))
        .catchError((_) {});
  }

  /// Sesi yang belum selesai saat aplikasi tertutup. Hanya untuk coach yang memulainya.
  Future<void> _loadSession() async {
    try {
      final j = jsonDecode(await disk.read(_sessionFile) ?? 'null');
      if (j == null || j['by'] != me['id']) return await disk.delete(_sessionFile);
      active = Workout.fromJson(j['workout']['id'], j['workout']);
      trainee = (j['member'][0], j['member'][1]);
    } catch (_) {
      await disk.delete(_sessionFile);
    }
  }

  // ---- latihan berjalan
  void startWorkout(Workout w) {
    active = w;
    saveActive();
  }

  void saveActive() {
    if (phase == Phase.staff) {
      unawaited(_saveSession());
    } else {
      unawaited(store?.saveActive(active?.toJson(active: true)));
    }
    notifyListeners();
  }

  void discardWorkout() {
    active = null;
    trainee = null;
    _stopRest();
    saveActive();
  }

  /// Menyimpan set yang dicentang saja. Gerakan tanpa set selesai tidak ikut.
  Future<Workout?> finishWorkout() async {
    final w = active!;
    final items = [
      for (final x in w.items)
        if (x.sets.any((s) => s.done && s.reps > 0))
          WorkItem(
            exercise: x.exercise,
            unit: x.unit,
            note: x.note,
            superset: x.superset,
            sets: x.sets.where((s) => s.done && s.reps > 0).toList(),
          ),
    ];
    if (items.isEmpty) return null;
    final limit = w.start.add(const Duration(hours: 24)), t = now();
    final done = Workout(
      id: w.id,
      name: w.name,
      start: w.start,
      end: t.isAfter(limit) ? limit : t,
      outside: w.outside,
      light: w.light,
      items: items,
    );
    if (trainee case (final id, _)?) {
      final n = session.value, before = jsonEncode(w.toJson(active: true));
      try {
        await ask('PUT', '/coach/members/$id/workouts/${done.id}', done.toJson());
      } on ApiError catch (e) {
        // Kiriman pertama sudah tersimpan, hanya jawabannya yang hilang, dan batas mengubahnya sudah lewat.
        if (e.code != 'exists') rethrow;
      }
      if (n != session.value) return null;
      if (viewing?.id == id) viewing = viewing!.plus(done);
      // Selama menunggu jawaban, sesi ini bisa sudah dibuang dan diganti sesi lain.
      if (!identical(active, w)) return done;
      if (jsonEncode(w.toJson(active: true)) != before) {
        throw ApiError('changed', 'Ada set yang berubah saat dikirim. Tekan Selesai latihan sekali lagi.');
      }
      trainee = null;
    } else {
      await put('workout', done.id, done.toJson());
    }
    active = null;
    _stopRest();
    saveActive();
    return done;
  }

  int get restLeft =>
      restUntil == null ? 0 : (restUntil!.difference(now()).inMilliseconds / 1000).ceil().clamp(0, 9999);
  VoidCallback? onRestDone;
  void rest(int seconds) {
    _tick?.cancel();
    restUntil = seconds <= 0 ? null : now().add(Duration(seconds: seconds));
    notifyListeners();
    if (restUntil == null) return;
    _tick = Timer(Duration(seconds: seconds), () {
      restUntil = null;
      onRestDone?.call();
      notifyListeners();
    });
  }

  void _stopRest() {
    _tick?.cancel();
    restUntil = null;
  }

  @override
  void dispose() {
    for (final x in _pushSubs) {
      unawaited(x.cancel());
    }
    _tick?.cancel();
    _syncSoon?.cancel();
    store?.close();
    session.dispose();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
}
