import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/photos.dart';
import 'package:gym_app/core/store.dart';

/// Server foto di memori, bisa dibuat putus atau menolak.
class PhotoApi extends Api {
  final all = <String, Map>{}, gone = <String>{};
  int epoch = 0;
  bool offline = false, loseReply = false, locked = false, failGet = false;
  String? refuse;

  /// Dijalankan sebelum menjawab, untuk meniru kejadian di ponsel lain.
  Future<void> Function(String method)? before;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (offline) throw ApiError('offline', 'Tidak ada koneksi internet.');
    await before?.call(method);
    if (path == '/my/photo-code') return {'ticket': 'x', 'to': '+6281••••001'};
    if (path == '/my/photo-unlock' || path == '/my/photo-code/confirm') {
      locked = false;
      return {'ok': true};
    }
    if (locked) throw ApiError('photo_locked', 'Masukkan PIN', 423);
    final id = path.split('/').last;
    switch (method) {
      case 'PUT':
        if ((body as Map)['epoch'] != epoch) throw ApiError('photo_epoch', 'Izin berubah', 409);
        if (gone.contains(id)) throw ApiError('photo_gone', 'Sudah dihapus', 410);
        if (refuse != null) throw ApiError('photo_full', refuse!, 409);
        all[id] = body;
        if (loseReply) throw ApiError('offline', 'Putus');
      case 'DELETE':
        all.remove(id);
        gone.add(id);
      case 'GET' when id != 'photos':
        if (failGet) throw ApiError('offline', 'Putus');
        return {'image': all[id]!['image']};
      case 'GET':
        return {
          'epoch': epoch,
          'pin': true,
          'photos': [
            for (final e in all.entries) {'id': e.key, 'on': e.value['on'], 'pose': e.value['pose']},
          ],
        };
    }
    return {'ok': true};
  }
}

void main() {
  final on = DateTime(2027, 1, 4), b = Uint8List.fromList([1, 2, 3]);
  PhotoStore phone(PhotoApi a) => PhotoStore(a, MemoryDisk(), MemoryPhotoBox(), 'm');

  test('foto pindah ke ponsel lain, dan yang dihapus hilang di keduanya', () async {
    final api = PhotoApi(), a = phone(api), c = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    await c.sync();
    final s = (await c.list()).single;
    expect([await c.box.read(s), c.isSent(s), s.on, s.pose], [b, true, on, 'depan']);
    await c.remove(s);
    await c.sync();
    await a.sync();
    expect([await a.list(), api.all], [isEmpty, isEmpty]);
  });
  test('tanpa internet foto dan penghapusan menunggu, tidak dobel, dan tidak muncul lagi', () async {
    final api = PhotoApi()..offline = true, a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    expect([(await a.unsent()).length, a.problem], [1, null]);
    api
      ..offline = false
      ..loseReply = true;
    await a.push();
    api.loseReply = false;
    await a.push();
    expect([api.all.length, (await a.unsent()).length, (await a.list()).length], [1, 0, 1]);
    api.offline = true;
    await a.remove((await a.list()).single);
    await a.sync();
    expect([(await a.list()).length, api.all.length], [0, 1]);
    api.offline = false;
    await a.push();
    await a.sync();
    expect([(await a.list()).length, api.all.length], [0, 0]);
  });
  test('izin yang dicabut di ponsel lain menghapus foto lama, termasuk yang belum terkirim', () async {
    final api = PhotoApi(), a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    api.offline = true;
    await a.add(on, 'samping', b);
    await a.sync();
    api
      ..offline = false
      ..all.clear()
      ..epoch = 7;
    await a.sync();
    expect([await a.list(), api.all], [isEmpty, isEmpty]);
  });
  test('foto yang ditolak tetap di ponsel dan alasannya ditampilkan', () async {
    final api = PhotoApi()..refuse = 'Batas 60 foto sudah tercapai.', a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    expect([(await a.unsent()).length, a.problem], [1, 'Batas 60 foto sudah tercapai.']);
  });

  test('foto yang dihapus di ponsel lain tidak muncul lagi walaupun jawaban kirimnya hilang', () async {
    final api = PhotoApi()..loseReply = true, a = phone(api), c = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    api.loseReply = false;
    await c.sync();
    await c.remove((await c.list()).single);
    await c.sync();
    await a.sync();
    await c.sync();
    expect([api.all, await a.list(), await c.list()], [isEmpty, isEmpty, isEmpty]);
  });
  test('izin dicabut lalu diberikan lagi saat ponsel ini sedang mengirim', () async {
    final api = PhotoApi(), a = phone(api);
    api.offline = true;
    await a.add(on, 'depan', b);
    await a.add(on, 'samping', b);
    await a.sync();
    api.offline = false;
    var n = 0;
    api.before = (m) async {
      if (m == 'PUT' && ++n == 2) {
        api.all.clear();
        api.epoch = 9;
      }
    };
    await a.sync();
    expect([api.all, await a.list()], [isEmpty, isEmpty]);
  });
  test('pencabutan izin diketahui walaupun tidak ada yang perlu dikirim, dan foto baru setelahnya aman', () async {
    final api = PhotoApi(),
        disk = MemoryDisk(),
        box = MemoryPhotoBox(),
        a = PhotoStore(api, disk, box, 'm'),
        c = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    api
      ..all.clear()
      ..epoch = 5;
    await c.sync();
    await c.add(on, 'belakang', b);
    await c.sync();
    api.failGet = true; // unduhan gagal setelah foto lama dihapus
    await a.push(5);
    expect(await a.list(), isEmpty);
    api.offline = true;
    await a.add(on, 'samping', b);
    await a.sync();
    final again = PhotoStore(api, disk, box, 'm'); // aplikasi dibuka ulang
    api
      ..offline = false
      ..failGet = false;
    await again.sync();
    expect([(await again.list()).length, api.all.length], [2, 2]);
  });
  test('penghapusan yang belum terkirim ikut dihitung sebelum keluar', () async {
    final api = PhotoApi(), a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    api.offline = true;
    await a.remove((await a.list()).single);
    await a.sync();
    expect(await a.pending(), 1);
  });
  test('terkunci sampai PIN dimasukkan, tanpa kehilangan foto', () async {
    final api = PhotoApi()..locked = true, a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    expect([a.locked, a.problem, await a.pending()], [true, null, 1]);
    await a.unlock('482915');
    expect([a.locked, await a.pending(), api.all.length], [false, 0, 1]);
  });
  test('lupa PIN: kode, PIN baru, lalu foto tersinkron', () async {
    final api = PhotoApi()..locked = true, a = phone(api);
    await a.add(on, 'depan', b);
    await a.sync();
    final (ticket, to) = await a.askCode();
    expect(to, '+6281••••001');
    await a.recover(ticket, '123456', '482915');
    expect([a.locked, await a.pending(), api.all.length], [false, 0, 1]);
  });
  test('menghapus semua foto di tengah unduhan tidak meninggalkan file', () async {
    final dir = await Directory.systemTemp.createTemp('foto');
    addTearDown(() => dir.delete(recursive: true));
    final api = PhotoApi(), big = Uint8List(300000), src = phone(api);
    for (var i = 0; i < 6; i++) {
      await src.add(on, 'depan', big);
    }
    await src.sync();
    for (var i = 0; i < 60; i++) {
      final a = PhotoStore(api, MemoryDisk(), FilePhotoBox(dir.path), 'm'), run = a.sync();
      await Future<void>.delayed(Duration(microseconds: i * 250));
      if (i.isEven) a.close(); // keluar, selain itu izin dicabut
      await a.wipe();
      await run;
      final left = dir.listSync(recursive: true).whereType<File>();
      expect(left, isEmpty, reason: 'putaran $i');
    }
  });
}
