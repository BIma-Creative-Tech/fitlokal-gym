import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/nutrition/logic.dart';
import 'package:gym_app/screens/nutrition.dart';

void main() {
  test('target memakai rumus yang benar dan tidak memotong kalori yang berisiko', () {
    final a = calcTarget(sex: 'P', age: 30, kg: 68, cm: 162, goal: 'kurus', days: 3);
    // BMR 1381,5 × 1,45 − 400
    expect(a.target.macro.kcal, 1600);
    expect(a.target.macro.protein, 110);
    final m = a.target.macro;
    expect(m.protein * 4 + m.carbs * 4 + m.fat * 9, closeTo(m.kcal, 25));
    expect(a.noDeficit, false);
    expect(calcTarget(sex: 'P', age: 30, kg: 45, cm: 165, goal: 'kurus', days: 3).noDeficit, true);
    expect(calcTarget(sex: 'L', age: 16, kg: 80, cm: 170, goal: 'kurus', days: 3).noDeficit, true);
    expect(calcTarget(sex: 'P', age: 70, kg: 48, cm: 150, goal: 'kurus', days: 1).target.macro.kcal, 1200);
    expect(calcTarget(sex: 'L', age: 30, kg: 150, cm: 170, goal: 'otot', days: 3).target.macro.protein, 125);
    expect(manualTarget(1200, 150).macro.carbs, greaterThan(0));
  });
  test('umur dan waktu makan', () {
    expect(ageOn('2000-01-05', DateTime(2027, 1, 4)), 26);
    expect(ageOn('2000-01-04', DateTime(2027, 1, 4)), 27);
    expect(ageOn(null, DateTime(2027)), isNull);
    expect([3, 7, 12, 16, 19, 23].map((h) => mealAt(DateTime(2027, 1, 4, h))), [
      'Camilan',
      'Sarapan',
      'Siang',
      'Camilan',
      'Malam',
      'Camilan',
    ]);
  });
  test('pencarian mendahulukan nama yang sama', () {
    Food f(String n, [List<String> a = const []]) => Food(name: n, serving: '1', per: const Macro(), aliases: a);
    final l = [
      f('Bihun goreng'),
      f('Nasi goreng', ['nasgor']),
      f('Nasi putih', ['nasi']),
    ];
    expect(searchFoods(l, 'NASI').map((x) => x.name), ['Nasi putih', 'Nasi goreng']);
    expect(searchFoods(l, 'goreng nasi').single.name, 'Nasi goreng');
    expect(searchFoods(l, 'nasgor').single.name, 'Nasi goreng');
    expect(searchFoods(l, 'pizza'), isEmpty);
    expect(searchFoods(l, ' ').length, 3);
  });
  test('kalori dengan pemisah ribuan', () {
    expect(['1.200', ' 1.200 ', '1200', '450,5', '12.5'].map(parseCount), [1200, 1200, 1200, 450.5, 12.5]);
    expect(manualTarget(8000, 20).toJson()['carbs'], lessThanOrEqualTo(2000), reason: 'batas di server');
  });
  test('foto selain JPEG dibuat ulang tanpa data tersembunyi', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = ui.PictureRecorder();
    ui.Canvas(c).drawRect(const ui.Rect.fromLTWH(0, 0, 9, 9), ui.Paint());
    final png = (await (await c.endRecording().toImage(1000, 500)).toByteData(format: ui.ImageByteFormat.png))!;
    final l = png.buffer.asUint8List(), crc = ByteData(4);
    var k = 0xffffffff;
    for (final b in 'tEXtRAHASIA'.codeUnits) {
      k ^= b;
      for (var j = 0; j < 8; j++) {
        k = k.isOdd ? (k >> 1) ^ 0xedb88320 : k >> 1;
      }
    }
    crc.setUint32(0, k ^ 0xffffffff);
    final text = [0, 0, 0, 7, ...'tEXtRAHASIA'.codeUnits, ...crc.buffer.asUint8List()];
    final out = await cleanPhoto(Uint8List.fromList([...l.sublist(0, 33), ...text, ...l.sublist(33)]));
    expect(out!.sublist(1, 4), 'PNG'.codeUnits);
    expect(String.fromCharCodes(out), isNot(contains('RAHASIA')));
    expect(ByteData.sublistView(out).getUint32(16), 640);
    expect(await cleanPhoto(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });
  test('id air minum tetap sama untuk satu hari dan berbentuk UUID', () {
    expect(waterId(DateTime(2027, 1, 4)), '00000000-0000-4000-8000-000020270104');
    expect(waterId(DateTime(2027, 1, 4)).length, uuid().length);
  });
  test('lokasi di dalam foto dihapus, arah fotonya dipertahankan', () {
    for (final little in [true, false]) {
      final tiff = ByteData(40), e = little ? Endian.little : Endian.big;
      tiff
        ..setUint16(0, little ? 0x4949 : 0x4d4d)
        ..setUint16(2, 42, e)
        ..setUint32(4, 8, e)
        ..setUint16(8, 2, e)
        ..setUint16(10, 0x8825, e) // penunjuk GPS
        ..setUint16(22, 0x0112, e)
        ..setUint16(24, 3, e)
        ..setUint32(26, 1, e)
        ..setUint16(30, 6, e);
      final exif = [...'Exif'.codeUnits, 0, 0, ...tiff.buffer.asUint8List(), ...'GPSRAHASIA'.codeUnits];
      final jpg = Uint8List.fromList([
        ...[0xff, 0xd8, 0xff, 0xe0, 0, 4, 1, 2],
        ...[0xff, 0xe1, 0, exif.length + 2, ...exif],
        ...[0xff, 0xfe, 0, 4, 9, 9, 0xff, 0xda, 0, 2, 5, 6, 7, 0xff, 0xd9],
      ]);
      final out = stripJpeg(jpg)!;
      expect(String.fromCharCodes(out), isNot(contains('RAHASIA')));
      expect(out.sublist(0, 4), [0xff, 0xd8, 0xff, 0xe1]);
      expect(out.sublist(out.length - 9), [0xff, 0xda, 0, 2, 5, 6, 7, 0xff, 0xd9]);
      expect(out.length, 2 + 36 + 6 + 9);
      expect(stripJpeg(out), out, reason: 'hasilnya tetap JPEG dengan arah yang sama');
    }
    expect(stripJpeg(Uint8List.fromList([1, 2, 3])), isNull);
    expect(stripJpeg(Uint8List.fromList([0xff, 0xd8, 0xff, 0xe1, 0xff, 0xff, 0])), isNull);
  });
}
