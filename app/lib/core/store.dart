import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'util.dart';

/// Field pengaturan yang termasuk data kesehatan.
const healthPrefs = ['heightCm', 'injury', 'nutrition', 'targetKg'], healthKinds = ['measure', 'food', 'water'];

class Doc {
  Doc(this.kind, this.id, this.data, this.updatedAt, {this.dirty = false, this.error, this.patch});
  final String kind, id;
  final Map<String, dynamic>? data;
  final DateTime updatedAt;
  bool dirty;

  /// Hanya untuk `prefs`: field yang berubah dan belum diterima server. Null berarti field dihapus.
  Map<String, dynamic>? patch;
  String? error;

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'id': id,
    'data': data,
    'at': updatedAt.toIso8601String(),
    if (dirty) 'dirty': true,
    'error': ?error,
    'patch': ?patch,
  };
  factory Doc.fromJson(Map<String, dynamic> j) => Doc(
    j['kind'],
    j['id'],
    j['data'],
    DateTime.parse(j['at']),
    dirty: j['dirty'] == true,
    error: j['error'],
    patch: j['patch'],
  );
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

  /// Penanda pencabutan izin kesehatan terakhir yang diketahui ponsel ini. Dikirim supaya catatan lama tidak masuk lagi.
  int? _healthEpoch;
  Future<void>? _running;
  bool _again = false, _closed = false;

  /// Sudah pernah mengambil semua catatan dari server di ponsel ini.
  bool synced = false;

  /// Server menolak data kesehatan karena izinnya sudah dicabut di ponsel lain.
  bool consentLost = false;
  String get _file => 'latihan-$memberId.json';
  String get _activeFile => 'aktif-$memberId.json';

  int get pending => _docs.values.where((d) => d.dirty).length;

  /// Belum ada di server, termasuk yang ditolak. Semuanya hilang bila member keluar.
  int get unsaved => _docs.values.where((d) => d.dirty || d.error != null).length;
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
      _healthEpoch = j['healthEpoch'];
      synced = j['synced'] == true;
    } catch (_) {
      // File rusak disimpan sebagai cadangan, isinya diambil ulang dari server.
      await disk.write('rusak-$_file', s);
      _docs.clear();
      _cursor = 0;
    }
  }

  Future<void> _save() async {
    if (!_closed) {
      await disk.write(
        _file,
        jsonEncode({'cursor': _cursor, 'synced': synced, 'healthEpoch': ?_healthEpoch, 'docs': _docs.values.toList()}),
      );
    }
  }

  Future<void> put(String kind, String id, Map<String, dynamic>? data) => _put(kind, id, data);

  /// Mengubah sebagian field. Yang dikirim hanya field itu, supaya perubahan dari ponsel lain tidak tertimpa.
  Future<void> patch(String kind, String id, Map<String, dynamic> change) {
    final old = get(kind, id);
    return _put(
      kind,
      id,
      {...?old?.data, ...change}..removeWhere((_, v) => v == null),
      patch: jsonDecode(jsonEncode({...?old?.patch, ...change})),
    );
  }

  Future<void> _put(String kind, String id, Map<String, dynamic>? data, {Map<String, dynamic>? patch}) async {
    final old = get(kind, id)?.updatedAt;
    var t = now().toUtc();
    if (old != null && !t.isAfter(old)) t = old.add(const Duration(milliseconds: 1));
    // Disalin lewat JSON supaya bentuknya sama dengan yang datang dari server dan tidak ikut berubah dari layar.
    final copy = data == null ? null : jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
    _docs['$kind:$id'] = Doc(kind, id, copy, t, dirty: true, patch: patch);
    notifyListeners();
    await _save();
  }

  Future<void> remove(String kind, String id) => put(kind, id, null);

  /// Mengirim ulang catatan yang pernah ditolak server.
  void retryFailed() {
    for (final d in failed) {
      d.dirty = true;
      d.error = null;
    }
    notifyListeners();
  }

  /// Dipanggil setelah member mengubah izinnya sendiri di ponsel ini.
  Future<void> consentChanged(int? epoch) {
    _healthEpoch = epoch;
    return _save();
  }

  /// Menghapus data kesehatan dari ponsel. Server menghapus miliknya sendiri saat izin dicabut.
  Future<void> dropHealth() async {
    final n = _docs.length;
    _docs.removeWhere((_, d) => healthKinds.contains(d.kind));
    var changed = n != _docs.length;
    for (final d in _docs.values.where((d) => d.kind == 'prefs')) {
      for (final k in healthPrefs) {
        if (d.data?.containsKey(k) ?? false) changed = true;
        d.data?.remove(k);
        d.patch?.remove(k);
      }
    }
    if (!changed) return;
    notifyListeners();
    await _save();
  }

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
        'healthEpoch': ?_healthEpoch,
        'changes': [
          for (final d in send)
            {
              'kind': d.kind,
              'id': d.id,
              'updatedAt': d.updatedAt.toIso8601String(),
              if (d.data == null) 'deleted': true else 'data': d.patch ?? d.data,
            },
        ],
      });
      if (_closed) return;
      for (final d in send) {
        d.dirty = false;
        d.error = null;
      }
      for (final x in r['rejected']) {
        final d = send.where((d) => d.kind == x['kind'] && d.id == x['id']).firstOrNull;
        if (d == null) continue;
        if (x['error'] == 'no_consent') {
          _docs.remove('${d.kind}:${d.id}');
          consentLost = true;
        } else {
          d.error = x['message'];
        }
      }
      for (final d in send) {
        if (d.error == null) d.patch = null;
      }
      // Izin dicabut di ponsel lain: semua data kesehatan yang dibuat sebelumnya dibuang, lalu diisi dari jawaban server.
      if (_healthEpoch != null && _healthEpoch != r['healthEpoch']) await dropHealth();
      _healthEpoch = r['healthEpoch'];
      for (final x in r['docs']) {
        final k = '${x['kind']}:${x['id']}';
        final mine = _docs[k], at = DateTime.parse(x['updatedAt']);
        if (mine?.dirty ?? false) continue; // diubah lagi selama pengiriman, tunggu giliran berikutnya
        if (mine?.error != null && !at.isAfter(mine!.updatedAt)) continue; // versi yang ditolak belum ada di server
        if (x['deleted'] == true) {
          _docs.remove(k);
        } else {
          _docs[k] = Doc(x['kind'], x['id'], x['data'], at);
        }
      }
      _cursor = r['cursor'];
      more = r['more'] == true || dirty.length > send.length;
      if (!more) synced = true;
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
