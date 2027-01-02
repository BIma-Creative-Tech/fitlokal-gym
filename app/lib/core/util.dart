import 'dart:math';

/// Jam aplikasi. Test menggantinya supaya hasilnya tetap.
DateTime Function() now = DateTime.now;

/// Selisih zona waktu gym dari UTC dalam menit, dari server. Kosong berarti ikut ponsel.
int? gymOffset;

/// Jam di gym, untuk jadwal dan absensi. Zona ponsel bisa berbeda, misalnya saat member sedang di luar kota.
DateTime gymTime(DateTime t) {
  if (gymOffset == null) return t.toLocal();
  final u = t.toUtc().add(Duration(minutes: gymOffset!));
  return DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
}

DateTime gymNow() => gymTime(now());

final _rnd = Random.secure();
String uuid() {
  final b = List.generate(16, (_) => _rnd.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const hari = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Selisih hari kalender, aman terhadap perubahan jam musim panas.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
String isoDay(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String tgl(DateTime d, {bool year = false}) => '${d.day} ${_bulan[d.month - 1]}${year ? ' ${d.year}' : ''}';
String tglIso(String? s) => s == null ? '-' : tgl(DateTime.parse(s), year: true);
String jam(DateTime d) => '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';

/// Angka gaya Indonesia: 1.250 dan 62,5.
String ang(num x, [int dec = 0]) {
  final p = x.abs().toStringAsFixed(dec).split('.');
  final i = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '.');
  final nol = p[0] == '0' && (p.length == 1 || RegExp(r'^0+$').hasMatch(p[1]));
  return '${x < 0 && !nol ? '−' : ''}$i${p.length > 1 ? ',${p[1]}' : ''}';
}

/// Beban tanpa nol di belakang: 20, 7,5, 1,25.
String kgText(num x) {
  final r = (x * 100).round() / 100;
  return ang(r, r == r.roundToDouble() ? 0 : ((r * 10) == (r * 10).roundToDouble() ? 1 : 2));
}

String rp(num x) => 'Rp${ang(x)}';

/// Angka besar seperti kalori. Titik sebelum tiga angka dibaca sebagai pemisah ribuan: 1.200 berarti seribu dua ratus.
double? parseCount(String s) => parseNum(RegExp(r'^\s*\d{1,3}(\.\d{3})+\s*$').hasMatch(s) ? s.replaceAll('.', '') : s);
double? parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
String durasi(int seconds) =>
    '${seconds >= 3600 ? '${seconds ~/ 3600}:' : ''}${(seconds ~/ 60 % 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

/// UUID yang selalu sama untuk teks yang sama, supaya data dari luar tidak tercatat dua kali.
String idFrom(String text) {
  var a = 0x4bf29ce484222325, b = 0x2545f4914f6cdd1d;
  for (final c in text.codeUnits) {
    a = (a ^ c) * 0x100000001b3;
    b = (b ^ c) * 0x100000001b3 + 0x9e37;
  }
  final h = a.toUnsigned(64).toRadixString(16).padLeft(16, '0') + b.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-8${h.substring(17, 20)}-${h.substring(20)}';
}
