import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ApiError implements Exception {
  ApiError(this.code, this.message, [this.status = 0]);
  final String code, message;
  final int status;

  /// Tidak sampai ke server. Catatan latihan tetap aman di ponsel.
  bool get offline => code == 'offline';
  @override
  String toString() => message;
}

/// Lokasi ponsel. `accuracy` dalam meter, `mocked` berarti dari aplikasi lokasi palsu.
typedef Fix = ({double lat, double lon, double accuracy, bool mocked});

abstract class Api {
  String? token;
  Future<dynamic> call(String method, String path, [Object? body]);
}

class HttpApi extends Api {
  HttpApi(this.base, [http.Client? client]) : _client = client ?? http.Client();
  final String base;
  final http.Client _client;

  @override
  Future<dynamic> call(String method, String path, [Object? body]) async {
    // Mengirim dan menilai foto jauh lebih lama daripada permintaan biasa.
    final wait = Duration(
      seconds: path == '/my/food-scan' || path.startsWith('/my/photo') || path.startsWith('/my/attendance/') ? 60 : 15,
    );
    final req = http.Request(method, Uri.parse('$base/v1$path'));
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(req).timeout(wait)).timeout(wait);
    } on SocketException {
      throw ApiError('offline', 'Tidak ada koneksi internet.');
    } on TimeoutException {
      throw ApiError('offline', 'Server tidak menjawab. Coba lagi sebentar.');
    } on http.ClientException {
      throw ApiError('offline', 'Tidak ada koneksi internet.');
    } on HandshakeException {
      throw ApiError('offline', 'Koneksi aman ke server gagal.');
    }
    dynamic d;
    try {
      d = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      throw ApiError('server', 'Jawaban server tidak bisa dibaca.', r.statusCode);
    }
    if (r.statusCode >= 400) {
      final m = d is Map ? d : const {};
      throw ApiError('${m['error'] ?? 'server'}', '${m['message'] ?? 'Terjadi kesalahan di server.'}', r.statusCode);
    }
    return d;
  }
}
