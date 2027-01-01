import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'store.dart';
import 'util.dart';

const poses = {'depan': 'Depan', 'samping': 'Samping', 'belakang': 'Belakang'};

/// Satu foto perkembangan. Nama filenya sudah memuat tanggal dan posisi, jadi tidak ada daftar terpisah yang bisa rusak.
class Shot {
  Shot(this.member, this.id, this.on, this.pose);
  final String member, id, pose;
  final DateTime on;
  String get file => '${isoDay(on)}_${pose}_$id.jpg';
  static Shot? parse(String member, String file) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2})_([a-z]+)_([0-9a-f-]{36})\.jpg$').firstMatch(file);
    return m == null || !poses.containsKey(m[2]) ? null : Shot(member, m[3]!, DateTime.parse(m[1]!), m[2]!);
  }
}

/// Salinan foto di ponsel, supaya tetap tampil tanpa internet. Tidak ikut backup Android.
abstract class PhotoBox {
  Future<List<Shot>> list(String member);
  Future<void> add(Shot s, Uint8List bytes);
  Future<Uint8List?> read(Shot s);
  Future<void> remove(Shot s);
  Future<void> wipe(String member);
  static List<Shot> sorted(Iterable<Shot?> l) => l.nonNulls.toList()..sort((a, b) => a.file.compareTo(b.file));
}

class MemoryPhotoBox implements PhotoBox {
  final _all = <String, Map<String, Uint8List>>{};
  @override
  Future<List<Shot>> list(String member) async =>
      PhotoBox.sorted([for (final f in (_all[member] ?? {}).keys) Shot.parse(member, f)]);
  @override
  Future<void> add(Shot s, Uint8List bytes) async => (_all[s.member] ??= {})[s.file] = bytes;
  @override
  Future<Uint8List?> read(Shot s) async => _all[s.member]?[s.file];
  @override
  Future<void> remove(Shot s) async => _all[s.member]?.remove(s.file);
  @override
  Future<void> wipe(String member) async => _all.remove(member);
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
  Future<void> add(Shot s, Uint8List bytes) async {
    final d = await _dir(s.member).create(recursive: true), n = s.file, t = File('${d.path}/$n.tmp');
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

  @override
  Future<void> wipe(String member) async {
    final d = _dir(member);
    if (await d.exists()) await d.delete(recursive: true);
  }
}

/// Foto satu member di ponsel dan di server. Foto baru dan penghapusan dicatat di ponsel dulu, lalu dikirim saat ada koneksi.
class PhotoStore extends ChangeNotifier {
  PhotoStore(this.api, this.disk, this.box, this.member);
  final Api api;
  final Disk disk;
  final PhotoBox box;
  final String member;

  /// Yang sudah ada di server, dan yang dihapus di ponsel tetapi belum di server.
  Set<String> _sent = {}, _deleted = {};

  /// Penanda pencabutan izin terakhir yang diketahui ponsel ini.
  int? _epoch;
  bool _loaded = false, _closed = false;
  Future<void>? _running;
  bool _again = false;

  /// Naik setiap semua foto dihapus, supaya sinkronisasi yang sedang berjalan tidak mengisinya lagi.
  int _wiped = 0;

  /// Alasan foto belum terkirim, untuk ditampilkan. Null bila tidak ada masalah selain koneksi.
  String? problem;
  String get _file => 'foto-$member.json';

  Future<void> _load() async {
    if (_loaded) return;
    try {
      final s = await disk.read(_file);
      if (s != null) {
        final j = jsonDecode(s);
        _sent = {...(j['sent'] as List).cast()};
        _deleted = {...(j['deleted'] as List).cast()};
        _epoch = j['epoch'];
      }
    } catch (_) {
      // Catatan rusak. Daftar di server menjadi acuan saat sinkronisasi berikutnya.
    }
    _loaded = true;
  }

  Future<void> _save() async {
    if (_closed) return;
    await disk.write(
      _file,
      jsonEncode({
        'sent': [..._sent],
        'deleted': [..._deleted],
        'epoch': ?_epoch,
      }),
    );
  }

  Future<List<Shot>> list() async {
    await _load();
    return [
      for (final s in await box.list(member))
        if (!_deleted.contains(s.id)) s,
    ];
  }

  bool isSent(Shot s) => _sent.contains(s.id);
  Future<List<Shot>> unsent() async => [
    for (final s in await list())
      if (!isSent(s)) s,
  ];

  Future<void> add(DateTime on, String pose, Uint8List bytes) async {
    await _load();
    await box.add(Shot(member, uuid(), on, pose), bytes);
    notifyListeners();
    unawaited(sync());
  }

  Future<void> remove(Shot s) async {
    await _load();
    _deleted.add(s.id);
    await _save();
    await box.remove(s);
    notifyListeners();
    unawaited(sync());
  }

  /// Hanya bila ada yang belum terkirim. Dipanggil setiap aplikasi mengambil data terbaru.
  Future<void> push() async {
    if ((await unsent()).isNotEmpty || _deleted.isNotEmpty) await sync();
  }

  /// Satu sinkronisasi pada satu waktu. Permintaan di tengah jalan diulang sekali setelahnya.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await _once();
      } on ApiError catch (e) {
        problem = e.offline ? null : e.message;
      } on FileSystemException catch (_) {
        problem = 'Foto belum tersimpan di ponsel. Cek sisa penyimpanannya.';
      }
      if (!_closed) notifyListeners();
    } while (_again && !_closed);
  }

  Future<void> _once() async {
    await _load();
    final g = _wiped;
    bool stop() => _closed || g != _wiped;
    final r = await api.call('GET', '/my/photos');
    if (stop()) return;
    if (_epoch != null && _epoch != r['epoch']) await _forget(); // izin dicabut di ponsel lain
    _epoch = r['epoch'];
    problem = null;
    final remote = {
      for (final p in r['photos']) p['id'] as String: Shot(member, p['id'], DateTime.parse(p['on']), p['pose']),
    };
    for (final id in [..._deleted]) {
      if (remote.containsKey(id)) await api.call('DELETE', '/my/photos/$id');
      if (stop()) return;
      remote.remove(id);
      _deleted.remove(id);
      _sent.remove(id);
      await _save();
    }
    final local = await box.list(member);
    for (final s in local) {
      if (stop()) return;
      if (_deleted.contains(s.id)) continue;
      if (remote.containsKey(s.id)) {
        _sent.add(s.id);
      } else if (_sent.contains(s.id)) {
        await box.remove(s); // dihapus di ponsel lain
        _sent.remove(s.id);
      } else {
        final b = await box.read(s);
        if (b == null) continue;
        try {
          await api.call('PUT', '/my/photos/${s.id}', {'on': isoDay(s.on), 'pose': s.pose, 'image': base64Encode(b)});
          _sent.add(s.id);
        } on ApiError catch (e) {
          // Satu foto yang ditolak tidak menahan foto lain.
          if (e.offline || e.status >= 500 || e.status == 401 || e.status == 403) rethrow;
          problem = e.message;
        }
      }
      await _save();
    }
    final have = {for (final s in local) s.id};
    for (final s in remote.values) {
      if (stop()) return;
      if (have.contains(s.id) || _deleted.contains(s.id)) continue;
      final b = base64Decode((await api.call('GET', '/my/photos/${s.id}'))['image']);
      if (stop()) return;
      if (_deleted.contains(s.id)) continue;
      await box.add(s, b);
      _sent.add(s.id);
      await _save();
      notifyListeners();
    }
    await _save();
  }

  Future<void> _forget() async {
    _sent = {};
    _deleted = {};
    problem = null;
    await box.wipe(member);
  }

  /// Menghapus semua foto dari ponsel ini: saat izin dicabut, atau saat member keluar.
  Future<void> wipe() async {
    _wiped++;
    await _load();
    await _forget();
    _epoch = null;
    await disk.delete(_file);
    if (!_closed) notifyListeners();
  }

  void close() => _closed = true;
}
