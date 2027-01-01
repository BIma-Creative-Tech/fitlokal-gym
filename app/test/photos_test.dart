import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/photos.dart';
import 'package:gym_app/core/store.dart';

/// Server foto di memori, bisa dibuat putus atau menolak.
class PhotoApi extends Api {
  final all = <String, Map>{};
  int epoch = 0;
  bool offline = false, loseReply = false;
  String? refuse;
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    if (offline) throw ApiError('offline', 'Tidak ada koneksi internet.');
    final id = path.split('/').last;
    switch (method) {
      case 'PUT':
        if (refuse != null) throw ApiError('photo_full', refuse!, 409);
        all[id] = body as Map;
        if (loseReply) throw ApiError('offline', 'Putus');
      case 'DELETE':
        all.remove(id);
      case 'GET' when id != 'photos':
        return {'image': all[id]!['image']};
      case 'GET':
        return {
          'epoch': epoch,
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
}
