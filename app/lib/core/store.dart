import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'util.dart';

class Doc {
  Doc(this.kind, this.id, this.data, this.updatedAt, {this.dirty = false, this.error});
  final String kind, id;
  final Map<String, dynamic>? data;
  final DateTime updatedAt;
  bool dirty;
  String? error;

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'id': id,
    'data': data,
    'at': updatedAt.toIso8601String(),
    if (dirty) 'dirty': true,
    'error': ?error,
  };
  factory Doc.fromJson(Map<String, dynamic> j) =>
      Doc(j['kind'], j['id'], j['data'], DateTime.parse(j['at']), dirty: j['dirty'] == true, error: j['error']);
}

/// Tempat menyimpan isi file. Di test cukup di memori.
abstract class Disk {
  Future<String?> read(String name);
  Future<void> write(String name, String text);
  Future<void> delete(String name);
}

class MemoryDisk implements Disk {
  final files = <String, String>{};
  @override
  Future<String?> read(String name) async => files[name];
  @override
  Future<void> write(String name, String text) async => files[name] = text;
  @override
  Future<void> delete(String name) async => files.remove(name);
}

class FileDisk implements Disk {
  FileDisk(this.dir);
  final String dir;
  Future<void> _last = Future.value();
  // Antre satu per satu, supaya tulisan lama tidak menimpa tulisan baru.
  Future<void> _queue(Future<void> Function() f) => _last = _last.then((_) => f(), onError: (_) => f());
  @override
  Future<String?> read(String name) async {
    final f = File('$dir/$name');
    return await f.exists() ? f.readAsString() : null;
  }

  // Tulis ke file sementara lalu ganti nama: aplikasi yang mati di tengah jalan tidak merusak catatan lama.
  @override
  Future<void> write(String name, String text) => _queue(() async {
    final t = File('$dir/$name.tmp');
    await t.writeAsString(text, flush: true);
    await t.rename('$dir/$name');
  });
  @override
  Future<void> delete(String name) => _queue(() async {
    final f = File('$dir/$name');
    if (await f.exists()) await f.delete();
  });
}

/// Catatan latihan satu member. Semua perubahan disimpan di ponsel dulu, lalu dikirim saat ada koneksi.
class Store extends ChangeNotifier {
  Store(this.api, this.disk, this.memberId);
  final Api api;
  final Disk disk;
  final String memberId;
  final _docs = <String, Doc>{};
  int _cursor = 0;
  Future<void>? _running;
  bool _again = false, _closed = false;
  String get _file => 'latihan-$memberId.json';
  String get _activeFile => 'aktif-$memberId.json';

  int get pending => _docs.values.where((d) => d.dirty).length;
  List<Doc> get failed => _docs.values.where((d) => d.error != null).toList();
  Iterable<Doc> of(String kind) => _docs.values.where((d) => d.kind == kind && d.data != null);
  Doc? get(String kind, String id) => _docs['$kind:$id'];

  Future<void> load() async {
    final s = await disk.read(_file);
    if (s == null) return;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      for (final d in (j['docs'] as List).map((x) => Doc.fromJson(x))) {
        _docs['${d.kind}:${d.id}'] = d;
      }
      _cursor = j['cursor'];
    } catch (_) {
      // File rusak disimpan sebagai cadangan, isinya diambil ulang dari server.
      await disk.write('rusak-$_file', s);
      _docs.clear();
      _cursor = 0;
    }
  }

  Future<void> _save() async {
    if (!_closed) await disk.write(_file, jsonEncode({'cursor': _cursor, 'docs': _docs.values.toList()}));
  }

  Future<void> put(String kind, String id, Map<String, dynamic>? data) async {
    final old = get(kind, id)?.updatedAt;
    var t = now().toUtc();
    if (old != null && !t.isAfter(old)) t = old.add(const Duration(milliseconds: 1));
    // Disalin lewat JSON supaya bentuknya sama dengan yang datang dari server dan tidak ikut berubah dari layar.
    final copy = data == null ? null : jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
    _docs['$kind:$id'] = Doc(kind, id, copy, t, dirty: true);
    notifyListeners();
    await _save();
  }

  Future<void> remove(String kind, String id) => put(kind, id, null);

  /// Hanya satu sinkronisasi berjalan. Permintaan yang datang di tengah jalan diulang sekali setelahnya.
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
      await _once();
    } while (_again && !_closed);
  }

  Future<void> _once() async {
    for (var more = true; more && !_closed;) {
      final dirty = _docs.values.where((d) => d.dirty).toList(), send = dirty.sublist(0, min(dirty.length, 50));
      final r = await api.call('POST', '/my/sync', {
        'since': _cursor,
        'changes': [
          for (final d in send)
            {
              'kind': d.kind,
              'id': d.id,
              'updatedAt': d.updatedAt.toIso8601String(),
              if (d.data == null) 'deleted': true else 'data': d.data,
            },
        ],
      });
      if (_closed) return;
      for (final d in send) {
        d.dirty = false;
        d.error = null;
      }
      for (final x in r['rejected']) {
        _docs['${x['kind']}:${x['id']}']?.error = x['message'];
      }
      for (final x in r['docs']) {
        final k = '${x['kind']}:${x['id']}';
        if (_docs[k]?.dirty ?? false) continue; // diubah lagi selama pengiriman, tunggu giliran berikutnya
        if (x['deleted'] == true) {
          _docs.remove(k);
        } else {
          _docs[k] = Doc(x['kind'], x['id'], x['data'], DateTime.parse(x['updatedAt']));
        }
      }
      _cursor = r['cursor'];
      more = r['more'] == true || dirty.length > send.length;
      await _save();
      notifyListeners();
    }
  }

  // Latihan yang sedang berjalan disimpan terpisah supaya ringan ditulis setiap set dicentang.
  Future<Map<String, dynamic>?> loadActive() async {
    try {
      final s = await disk.read(_activeFile);
      return s == null ? null : jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveActive(Map<String, dynamic>? w) =>
      w == null ? disk.delete(_activeFile) : disk.write(_activeFile, jsonEncode(w));

  void close() => _closed = true;
  Future<void> wipe() async {
    close();
    await disk.delete(_file);
    await disk.delete(_activeFile);
  }
}
