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

  /// Terkunci setelah gym membuat ulang password, sampai PIN foto dimasukkan. hasPin null berarti belum diketahui.
  bool locked = false;
  bool? hasPin;

  /// Nomor yang akan dicatat untuk memulihkan PIN, sudah disamarkan.
  String? recovery;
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

  /// Perubahan file dan catatannya berjalan satu per satu. Tanpa ini, unduhan yang sedang ditulis bisa tertinggal setelah semua foto dihapus.
  Future<void>? _tail;
  Future<void> _io(Future<void> Function() f) {
    final before = _tail, r = before == null ? f() : before.then((_) => f());
    late final Future<void> mine;
    mine = r.then((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_tail, mine)) _tail = null;
    });
    _tail = mine;
    return r;
  }

  Future<void> add(DateTime on, String pose, Uint8List bytes) async {
    final g = _wiped;
    await _load();
    await _io(() async {
      if (!_closed && g == _wiped) await box.add(Shot(member, uuid(), on, pose), bytes);
    });
    _tell();
    unawaited(sync());
  }

  Future<void> remove(Shot s) async {
    await _load();
    await _io(() async {
      if (_closed) return;
      _deleted.add(s.id);
      await _save();
      await box.remove(s);
    });
    _tell();
    unawaited(sync());
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  /// Foto dan penghapusan yang belum sampai ke server.
  Future<int> pending() async => (await unsent()).length + _deleted.length;

  /// Dipanggil setiap aplikasi mengambil data terbaru. [epoch] dari server menandai izin yang dicabut di ponsel lain.
  Future<void> push([int? epoch]) async {
    await _load();
    if ((epoch != null && _epoch != null && epoch != _epoch) || await pending() > 0) await sync();
  }

  Future<void> setPin(String pin) async {
    await api.call('POST', '/my/photo-pin', {'pin': pin});
    hasPin = true;
    _tell();
    await sync();
  }

  /// Lupa PIN. Kode dikirim ke nomor yang dibuktikan saat PIN dibuat. Mengembalikan nomor itu, sudah disamarkan.
  final _tickets = <String>[];
  Future<String> askCode() async {
    final t = uuid();
    _tickets.insert(0, t); // dicatat dulu, karena kodenya bisa tetap tiba walaupun jawabannya hilang
    if (_tickets.length > 5) _tickets.removeLast();
    return (await api.call('POST', '/my/photo-code', {'ticket': t}))['to'];
  }

  Future<void> recover(String code, String pin) async {
    await api.call('POST', '/my/photo-code/confirm', {'tickets': _tickets, 'code': code, 'pin': pin});
    _tickets.clear();
    locked = false;
    _tell();
    await sync();
  }

  Future<void> unlock(String pin) async {
    await api.call('POST', '/my/photo-unlock', {'pin': pin});
    locked = false;
    _tell();
    await sync();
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
        locked = e.code == 'photo_locked' || (locked && e.offline);
        problem = e.offline || locked ? null : e.message;
      } on FileSystemException catch (_) {
        problem = 'Foto belum tersimpan di ponsel. Cek sisa penyimpanannya.';
      }
      _tell();
    } while (_again && !_closed);
  }

  Future<void> _once() async {
    await _load();
    var g = _wiped;
    bool stop() => _closed || g != _wiped;

    /// Mengubah file dan catatan hanya bila fotonya belum dihapus selama menunggu server.
    Future<void> change(Future<void> Function() f) => _io(() async {
      if (stop()) return;
      await f();
      await _save();
    });
    final r = await api.call('GET', '/my/photos');
    await change(() async {
      if (_epoch != null && _epoch != r['epoch']) {
        g = ++_wiped; // izin dicabut di ponsel lain
        await _forget();
      }
      _epoch = r['epoch'];
    });
    if (stop()) return;
    problem = null;
    locked = false;
    hasPin = r['pin'];
    recovery = r['recovery'];
    if (hasPin != true) return;
    final remote = {
      for (final p in r['photos']) p['id'] as String: Shot(member, p['id'], DateTime.parse(p['on']), p['pose']),
    };
    for (final id in [..._deleted]) {
      // Selalu dikirim, karena kiriman foto yang lambat bisa tiba setelah daftar di atas dibuat.
      await api.call('DELETE', '/my/photos/$id');
      remote.remove(id);
      await change(() async {
        _deleted.remove(id);
        _sent.remove(id);
      });
      if (stop()) return;
    }
    final local = await box.list(member);
    for (final s in local) {
      if (stop()) return;
      if (_deleted.contains(s.id) || (remote.containsKey(s.id) && _sent.contains(s.id))) continue;
      if (remote.containsKey(s.id)) {
        await change(() async => _sent.add(s.id));
      } else if (_sent.contains(s.id)) {
        await change(() => _drop(s)); // dihapus di ponsel lain
      } else {
        final b = await box.read(s);
        if (b == null) continue;
        try {
          await api.call('PUT', '/my/photos/${s.id}', {
            'epoch': _epoch,
            'on': isoDay(s.on),
            'pose': s.pose,
            'image': base64Encode(b),
          });
          await change(() async => _sent.add(s.id));
        } on ApiError catch (e) {
          if (e.code == 'photo_gone') {
            await change(() => _drop(s)); // sudah dihapus di ponsel lain sebelum ponsel ini tahu fotonya terkirim
          } else if (e.code == 'photo_epoch') {
            _again = true;
            return;
          } else if (e.offline || e.status >= 500 || const [401, 403, 423].contains(e.status)) {
            rethrow;
          } else {
            problem = e.message; // satu foto yang ditolak tidak menahan foto lain
          }
        }
      }
    }
    final have = {for (final s in local) s.id};
    for (final s in remote.values) {
      if (stop()) return;
      if (have.contains(s.id) || _deleted.contains(s.id)) continue;
      final dynamic d;
      try {
        d = await api.call('GET', '/my/photos/${s.id}');
      } on ApiError catch (e) {
        if (e.status == 404) continue; // baru saja dihapus di ponsel lain
        rethrow;
      }
      await change(() async {
        if (_deleted.contains(s.id)) return;
        await box.add(s, base64Decode(d['image']));
        _sent.add(s.id);
      });
      _tell();
    }
  }

  Future<void> _drop(Shot s) async {
    await box.remove(s);
    _sent.remove(s.id);
  }

  Future<void> _forget() async {
    _sent = {};
    _deleted = {};
    problem = null;
    hasPin = null;
    locked = false;
    await box.wipe(member);
  }

  /// Menghapus semua foto dari ponsel ini: saat izin dicabut, atau saat member keluar.
  Future<void> wipe() async {
    _wiped++;
    await _load();
    await _io(() async {
      _epoch = null;
      await _forget();
      await disk.delete(_file);
    });
    _tell();
  }

  void close() => _closed = true;
}
