import 'dart:math';
import 'dart:typed_data';

import '../core/util.dart';
import '../training/logic.dart' show bmi;

double _d(dynamic x) => (x as num?)?.toDouble() ?? 0;

/// Kalori dan gizi.
class Macro {
  const Macro([this.kcal = 0, this.protein = 0, this.carbs = 0, this.fat = 0]);
  final double kcal, protein, carbs, fat;
  Macro operator +(Macro o) => Macro(kcal + o.kcal, protein + o.protein, carbs + o.carbs, fat + o.fat);
  Macro operator *(double n) => Macro(kcal * n, protein * n, carbs * n, fat * n);
  Map<String, dynamic> toJson() => {
    'kcal': _r(kcal, 5000),
    'protein': _r(protein, 500),
    'carbs': _r(carbs, 1000),
    'fat': _r(fat, 500),
  };
  static double _r(double x, double hi) => (x.clamp(0, hi) * 10).round() / 10;
  factory Macro.fromJson(Map j) => Macro(_d(j['kcal']), _d(j['protein']), _d(j['carbs']), _d(j['fat']));
}

/// Makanan dari daftar. Gizinya untuk satu takaran saji.
class Food {
  Food({required this.name, required this.serving, required this.per, this.aliases = const [], this.own = false});
  final String name, serving;
  final Macro per;
  final List<String> aliases;

  /// Diisi sendiri oleh member, bukan dari daftar gym.
  final bool own;
  factory Food.fromJson(Map<String, dynamic> j) =>
      Food(name: j['name'], serving: j['serving'], per: Macro.fromJson(j), aliases: [...?j['aliases']]);
}

const meals = ['Sarapan', 'Siang', 'Malam', 'Camilan'];
String mealAt(DateTime t) => switch (t.hour) {
  >= 4 && < 10 => 'Sarapan',
  >= 10 && < 15 => 'Siang',
  >= 17 && < 22 => 'Malam',
  _ => 'Camilan',
};

/// Satu makanan yang dicatat member.
class Entry {
  Entry({
    required this.id,
    required this.on,
    required this.meal,
    required this.name,
    this.serving,
    required this.qty,
    required this.per,
    this.source = 'daftar',
  });
  final String id, meal, name, source;
  final String? serving;
  final DateTime on;
  final double qty;
  final Macro per;
  Macro get total => per * qty;
  Entry copyWith({String? id, DateTime? on, String? meal, double? qty}) => Entry(
    id: id ?? this.id,
    on: on ?? this.on,
    meal: meal ?? this.meal,
    name: name,
    serving: serving,
    qty: qty ?? this.qty,
    per: per,
    source: source,
  );
  Map<String, dynamic> toJson() => {
    'on': isoDay(on),
    'meal': meal,
    'name': name,
    'serving': ?serving,
    'qty': qty,
    ...per.toJson(),
    'source': source,
  };
  factory Entry.fromJson(String id, Map<String, dynamic> j) => Entry(
    id: id,
    on: DateTime.parse(j['on']),
    meal: j['meal'],
    name: j['name'],
    serving: j['serving'],
    qty: _d(j['qty']),
    per: Macro.fromJson(j),
    source: j['source'] ?? 'daftar',
  );
}

Macro totalOf(Iterable<Entry> l) => l.fold(const Macro(), (a, x) => a + x.total);

/// Target harian. `manual` berarti angkanya diisi sendiri, bukan hasil hitungan.
class Target {
  const Target(this.macro, {this.manual = false});
  final Macro macro;
  final bool manual;
  Map<String, dynamic> toJson() => {
    'kcal': macro.kcal.round(),
    'protein': macro.protein.round(),
    'carbs': macro.carbs.round(),
    'fat': macro.fat.round(),
    'manual': manual,
  };
  factory Target.fromJson(Map<String, dynamic> j) => Target(Macro.fromJson(j), manual: j['manual'] == true);
}

int? ageOn(String? born, DateTime t) {
  final b = born == null ? null : DateTime.tryParse(born);
  if (b == null) return null;
  return t.year - b.year - (t.month < b.month || t.month == b.month && t.day < b.day ? 1 : 0);
}

/// Target dari rumus Mifflin-St Jeor. Kalori tidak dikurangi untuk yang berat badannya kurang atau di bawah 18 tahun.
({Target target, bool noDeficit, double deficit}) calcTarget({
  required String sex,
  required int age,
  required double kg,
  required double cm,
  required String goal,
  required int days,
}) {
  final base = 10 * kg + 6.25 * cm - 5 * age + (sex == 'L' ? 5 : -161), use = base * (1.3 + .05 * days);
  final noDeficit = goal == 'kurus' && (bmi(kg, cm) < 18.5 || age < 18);
  final add = switch (goal) {
    'kurus' => noDeficit ? 0 : -400,
    'otot' => 250,
    'kuat' => 150,
    _ => 0,
  };
  final floor = sex == 'L' ? 1500.0 : 1200.0;
  final kcal = ((max(floor, use + add) / 50).round() * 50).toDouble();
  // Protein memakai berat pada BMI 27, supaya target orang dengan berat berlebih tetap masuk akal.
  final ref = min(kg, 27 * pow(cm / 100, 2)), protein = (ref * (goal == 'sehat' ? 1.2 : 1.6) / 5).round() * 5.0;
  final fat = (kcal * .28 / 9 / 5).round() * 5.0;
  final carbs = max(0, ((kcal - protein * 4 - fat * 9) / 4 / 5).round() * 5).toDouble();
  return (target: Target(Macro(kcal, protein, carbs, fat)), noDeficit: noDeficit, deficit: use - kcal);
}

/// Mengisi gizi lain dari kalori dan protein yang diketik sendiri.
Target manualTarget(double kcal, double protein) {
  final fat = (kcal * .28 / 9).roundToDouble();
  return Target(Macro(kcal, protein, max(0, ((kcal - protein * 4 - fat * 9) / 4).roundToDouble()), fat), manual: true);
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

/// Semua kata harus cocok. Nama yang diawali kata pencarian tampil lebih dulu.
List<Food> searchFoods(List<Food> l, String query) {
  final q = _norm(query), words = q.split(' ');
  if (q.isEmpty) return l;
  int? score(Food f) {
    final names = [f.name, ...f.aliases].map(_norm);
    if (names.contains(q)) return 0;
    if (names.any((n) => n.startsWith(q))) return 1;
    return names.any((n) => words.every(n.contains)) ? 2 : null;
  }

  final hits = [
    for (final f in l)
      if (score(f) case final s?) (s, f),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2.name.compareTo(b.$2.name));
  return [for (final h in hits) h.$2];
}

/// Catatan air per hari memakai id yang dihitung dari tanggal, supaya dua ponsel mengubah catatan yang sama.
String waterId(DateTime d) => '00000000-0000-4000-8000-0000${isoDay(d).replaceAll('-', '')}';

/// Membuang data tersembunyi di foto JPEG, termasuk lokasi GPS. Yang dipertahankan hanya arah putaran foto.
/// Null bila bukan JPEG yang utuh, supaya foto yang belum bersih tidak pernah terkirim.
Uint8List? stripJpeg(Uint8List b) {
  if (b.length < 4 || b[0] != 0xff || b[1] != 0xd8) return null;
  final out = BytesBuilder(copy: false);
  int? turn;
  var i = 2;
  while (i + 4 <= b.length && b[i] == 0xff) {
    final m = b[i + 1];
    if (m == 0xff) {
      i++;
      continue;
    }
    if (m == 0xda) break;
    final end = i + 2 + (b[i + 2] << 8 | b[i + 3]);
    if (end > b.length || end < i + 4) return null;
    // APP1 sampai APP15 dan komentar dibuang. APP2 (profil warna) dan APP14 (cara baca warna) tetap dipakai.
    final hidden = m >= 0xe1 && m <= 0xef && m != 0xe2 && m != 0xee || m == 0xfe;
    if (m == 0xe1) turn ??= _orientation(Uint8List.sublistView(b, i + 4, end));
    if (!hidden) out.add(Uint8List.sublistView(b, i, end));
    i = end;
  }
  if (i + 4 > b.length || b[i] != 0xff || b[i + 1] != 0xda) return null;
  final exif = turn == null || turn == 1
      ? <int>[]
      : [
          ...[0xff, 0xe1, 0, 34, 0x45, 0x78, 0x69, 0x66, 0, 0, 0x4d, 0x4d, 0, 42, 0, 0, 0, 8, 0, 1],
          ...[0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, turn, 0, 0, 0, 0, 0, 0],
        ];
  return Uint8List.fromList([0xff, 0xd8, ...exif, ...out.takeBytes(), ...Uint8List.sublistView(b, i)]);
}

int? _orientation(Uint8List e) {
  if (e.length < 14 || String.fromCharCodes(e, 0, 4) != 'Exif') return null;
  final d = ByteData.sublistView(e, 6), end = d.getUint8(0) == 0x49 ? Endian.little : Endian.big;
  final at = d.getUint32(4, end);
  if (at + 2 > d.lengthInBytes) return null;
  for (var k = 0, n = d.getUint16(at, end); k < n; k++) {
    final p = at + 2 + k * 12;
    if (p + 12 > d.lengthInBytes) return null;
    if (d.getUint16(p, end) != 0x0112) continue;
    final v = d.getUint16(p + 8, end);
    return v >= 1 && v <= 8 ? v : null;
  }
  return null;
}
