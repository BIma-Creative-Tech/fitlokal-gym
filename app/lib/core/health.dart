import 'package:flutter/services.dart';

/// Jenis data yang dibaca dari Health Connect. Aplikasi ini hanya membaca, tidak menulis.
const healthKinds = {'langkah': 'langkah', 'jantung': 'detak jantung', 'berat': 'berat badan', 'latihan': 'latihan'};

/// Nama jenis latihan dari Health Connect. Jenis lain tampil sebagai "Aktivitas".
const activityNames = {
  'lari': 'Lari',
  'jalan': 'Jalan kaki',
  'sepeda': 'Bersepeda',
  'sepeda_statis': 'Sepeda statis',
  'renang': 'Berenang',
  'mendaki': 'Mendaki',
  'yoga': 'Yoga',
  'beban': 'Latihan beban',
  'hiit': 'HIIT',
  'elliptical': 'Elliptical',
  'dayung': 'Rowing',
  'pilates': 'Pilates',
  'bulu_tangkis': 'Bulu tangkis',
  'sepak_bola': 'Sepak bola',
  'basket': 'Basket',
  'tenis': 'Tenis',
};

class HealthSession {
  HealthSession(this.id, this.kind, this.title, this.start, this.end, this.app);
  final String id, kind, app;
  final String? title;
  final DateTime start, end;
  String get name => title?.trim().isNotEmpty == true ? title!.trim() : activityNames[kind] ?? 'Aktivitas';
  int get minutes => end.difference(start).inMinutes;
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'title': ?title,
    'start': start.toUtc().toIso8601String(),
    'end': end.toUtc().toIso8601String(),
    'app': app,
  };
  factory HealthSession.fromJson(Map j) => HealthSession(
    '${j['id']}',
    '${j['kind']}',
    j['title'],
    DateTime.parse(j['start']).toLocal(),
    DateTime.parse(j['end']).toLocal(),
    '${j['app']}',
  );
}

class HealthWeight {
  HealthWeight(this.id, this.at, this.kg, this.app);
  final String id, app;
  final DateTime at;
  final double kg;
  Map<String, dynamic> toJson() => {'id': id, 'at': at.toUtc().toIso8601String(), 'kg': kg, 'app': app};
  factory HealthWeight.fromJson(Map j) =>
      HealthWeight('${j['id']}', DateTime.parse(j['at']).toLocal(), (j['kg'] as num).toDouble(), '${j['app']}');
}

/// Hasil satu kali membaca. Langkah dan detak jantung per hari dengan kunci tanggal (2027-01-04).
class HealthData {
  HealthData({
    required this.at,
    this.steps = const {},
    this.resting = const {},
    this.average = const {},
    this.weights = const [],
    this.sessions = const [],
  });
  final DateTime at;
  final Map<String, int> steps, resting, average;
  final List<HealthWeight> weights;
  final List<HealthSession> sessions;

  static Map<String, int> _days(Object? m) => {
    for (final e in (m as Map? ?? {}).entries) '${e.key}': (e.value as num).round(),
  };
  factory HealthData.fromJson(Map j) => HealthData(
    at: DateTime.parse(j['at']).toLocal(),
    steps: _days(j['steps']),
    resting: _days(j['resting']),
    average: _days(j['average']),
    weights: [for (final w in j['weights'] ?? []) HealthWeight.fromJson(w)],
    sessions: [for (final x in j['sessions'] ?? []) HealthSession.fromJson(x)]
      ..sort((a, b) => b.start.compareTo(a.start)),
  );
  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'steps': steps,
    'resting': resting,
    'average': average,
    'weights': [for (final w in weights) w.toJson()],
    'sessions': [for (final x in sessions) x.toJson()],
  };
}

/// Sambungan ke Health Connect di ponsel.
abstract class HealthLink {
  /// 'ada', 'perbarui' (Health Connect perlu dipasang atau diperbarui), atau 'tidak'.
  Future<String> status();

  /// Jenis data yang sudah diizinkan, dari [healthKinds].
  Future<Set<String>> granted();

  /// Membuka layar izin Health Connect. Hasilnya jenis data yang diizinkan.
  Future<Set<String>> request();

  /// Membuka Play Store untuk memasang atau memperbarui Health Connect.
  Future<void> install();

  /// Mencabut semua izin aplikasi ini di Health Connect.
  Future<void> revoke();

  /// Membaca data antara dua waktu. Hanya jenis yang diizinkan yang terisi.
  Future<Map<String, dynamic>> read(DateTime from, DateTime to);

  /// Benar sekali bila aplikasi dibuka dari Health Connect untuk menampilkan pemberitahuan privasi.
  Future<bool> openedForPrivacy();
}

/// Untuk ponsel tanpa Health Connect, dan untuk test yang tidak memakainya.
class NoHealthLink implements HealthLink {
  @override
  Future<String> status() async => 'tidak';
  @override
  Future<Set<String>> granted() async => {};
  @override
  Future<Set<String>> request() async => {};
  @override
  Future<void> install() async {}
  @override
  Future<void> revoke() async {}
  @override
  Future<Map<String, dynamic>> read(DateTime from, DateTime to) async => {};
  @override
  Future<bool> openedForPrivacy() async => false;
}

class AndroidHealthLink implements HealthLink {
  static const _ch = MethodChannel('gym/kesehatan');
  static Set<String> _set(Object? l) => {for (final x in l as List? ?? []) '$x'};
  @override
  Future<String> status() async => await _ch.invokeMethod<String>('status') ?? 'tidak';
  @override
  Future<Set<String>> granted() async => _set(await _ch.invokeMethod('izin'));
  @override
  Future<Set<String>> request() async => _set(await _ch.invokeMethod('minta'));
  @override
  Future<void> install() => _ch.invokeMethod('pasang');
  @override
  Future<void> revoke() => _ch.invokeMethod('cabut');
  @override
  Future<Map<String, dynamic>> read(DateTime from, DateTime to) async =>
      (await _ch.invokeMethod<Map>('baca', {
                'dari': from.millisecondsSinceEpoch,
                'sampai': to.millisecondsSinceEpoch,
              }) ??
              {})
          .cast<String, dynamic>();
  @override
  Future<bool> openedForPrivacy() async => await _ch.invokeMethod<bool>('privasi') ?? false;
}

/// Data contoh untuk versi contoh dan test.
class FakeHealthLink implements HealthLink {
  FakeHealthLink({this.state = 'ada', this.allow = const {'langkah', 'jantung', 'berat', 'latihan'}});
  String state;
  Set<String> allow, _granted = {};
  bool privacy = false;
  int reads = 0;
  @override
  Future<String> status() async => state;
  @override
  Future<Set<String>> granted() async => {..._granted};
  @override
  Future<Set<String>> request() async => {
    ..._granted = {...allow},
  };
  @override
  Future<void> install() async => state = 'ada';
  @override
  Future<void> revoke() async => _granted = {};
  @override
  Future<bool> openedForPrivacy() async {
    final p = privacy;
    privacy = false;
    return p;
  }

  @override
  Future<Map<String, dynamic>> read(DateTime from, DateTime to) async {
    reads++;
    String day(int back) {
      final d = DateTime(to.year, to.month, to.day - back);
      return '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    }

    DateTime at(int back, int h) => DateTime(to.year, to.month, to.day - back, h);
    return {
      if (_granted.contains('langkah')) 'steps': {for (var i = 0; i < 7; i++) day(i): 4200 + i * 750},
      if (_granted.contains('jantung')) ...{
        'resting': {day(0): 62, day(1): 64},
        'average': {day(0): 78},
      },
      if (_granted.contains('berat'))
        'weights': [
          {'id': 'timbangan-1', 'at': at(1, 6).toUtc().toIso8601String(), 'kg': 61.8, 'app': 'com.contoh.timbangan'},
          {'id': 'timbangan-2', 'at': at(1, 20).toUtc().toIso8601String(), 'kg': 62.4, 'app': 'com.contoh.timbangan'},
        ],
      if (_granted.contains('latihan'))
        'sessions': [
          {
            'id': 'lari-1',
            'kind': 'lari',
            'start': at(2, 6).toUtc().toIso8601String(),
            'end': at(2, 6).add(const Duration(minutes: 34)).toUtc().toIso8601String(),
            'app': 'com.contoh.jamtangan',
          },
        ],
    };
  }
}
