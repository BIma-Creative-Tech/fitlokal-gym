import 'dart:io';
import 'dart:typed_data';

import 'util.dart';

const poses = {'depan': 'Depan', 'samping': 'Samping', 'belakang': 'Belakang'};

/// Satu foto perkembangan. Nama filenya sudah memuat tanggal dan posisi, jadi tidak ada daftar terpisah yang bisa rusak.
class Shot {
  Shot(this.member, this.file, this.on, this.pose);
  final String member, file, pose;
  final DateTime on;
  static String name(DateTime on, String pose) => '${isoDay(on)}_${pose}_${uuid()}.jpg';
  static Shot? parse(String member, String file) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2})_([a-z]+)_[0-9a-f-]+\.jpg$').firstMatch(file);
    return m == null || !poses.containsKey(m[2]) ? null : Shot(member, file, DateTime.parse(m[1]!), m[2]!);
  }
}

/// Foto hanya ada di ponsel ini. Tidak pernah dikirim ke server, dan tidak ikut backup Android.
abstract class PhotoBox {
  Future<List<Shot>> list(String member);
  Future<void> add(String member, DateTime on, String pose, Uint8List bytes);
  Future<Uint8List?> read(Shot s);
  Future<void> remove(Shot s);
  static List<Shot> sorted(Iterable<Shot?> l) => l.nonNulls.toList()..sort((a, b) => a.file.compareTo(b.file));
}

class MemoryPhotoBox implements PhotoBox {
  final _all = <String, Map<String, Uint8List>>{};
  @override
  Future<List<Shot>> list(String member) async =>
      PhotoBox.sorted([for (final f in (_all[member] ?? {}).keys) Shot.parse(member, f)]);
  @override
  Future<void> add(String member, DateTime on, String pose, Uint8List bytes) async =>
      (_all[member] ??= {})[Shot.name(on, pose)] = bytes;
  @override
  Future<Uint8List?> read(Shot s) async => _all[s.member]?[s.file];
  @override
  Future<void> remove(Shot s) async => _all[s.member]?.remove(s.file);
}

class FilePhotoBox implements PhotoBox {
  FilePhotoBox(this.root);
  final String root;
  Directory _dir(String member) => Directory('$root/foto/$member');
  @override
  Future<List<Shot>> list(String member) async {
    final d = _dir(member);
    if (!await d.exists()) return [];
    return PhotoBox.sorted([await for (final f in d.list()) Shot.parse(member, f.uri.pathSegments.last)]);
  }

  @override
  Future<void> add(String member, DateTime on, String pose, Uint8List bytes) async {
    final d = await _dir(member).create(recursive: true), n = Shot.name(on, pose), t = File('${d.path}/$n.tmp');
    await t.writeAsBytes(bytes, flush: true);
    await t.rename('${d.path}/$n');
  }

  @override
  Future<Uint8List?> read(Shot s) async {
    final f = File('${_dir(s.member).path}/${s.file}');
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> remove(Shot s) async {
    final f = File('${_dir(s.member).path}/${s.file}');
    if (await f.exists()) await f.delete();
  }
}
