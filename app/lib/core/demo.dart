import 'dart:convert';

import 'api.dart';
import 'util.dart';

/// Server tiruan di dalam aplikasi, untuk mencoba tampilan tanpa server. Dipakai bila build memakai DEMO=true.
/// Semua nama dan angka di sini contoh.
class DemoApi extends Api {
  DemoApi() {
    _seed();
  }
  final _docs = <String, Map<String, dynamic>>{};
  int _rev = 0;
  final _consents = <String, dynamic>{'privacy': true, 'health': true, 'trainer': false, 'promo': false};
  late Map<String, dynamic> _my;
  static const branches = [
    {'id': 'cabang-a', 'name': 'Cabang A'},
    {'id': 'cabang-b', 'name': 'Cabang B'},
  ];
  static const _packages = [
    {
      'id': 'p1',
      'kind': 'membership',
      'name': 'Membership Bulanan',
      'price': 350000,
      'months': 1,
      'valid_days': null,
      'pt_sessions': 0,
      'class_sessions': 4,
      'free_sessions': 1,
    },
    {
      'id': 'p3',
      'kind': 'membership',
      'name': 'Membership 3 Bulan',
      'price': 960000,
      'months': 3,
      'valid_days': null,
      'pt_sessions': 0,
      'class_sessions': 12,
      'free_sessions': 1,
    },
    {
      'id': 'p2',
      'kind': 'pt',
      'name': 'PT 8 Sesi',
      'price': 2000000,
      'months': null,
      'valid_days': 60,
      'pt_sessions': 8,
      'class_sessions': 0,
      'free_sessions': 0,
    },
  ];

  void _seed() {
    final t = now(), d = dayOf(t);
    DateTime at(int days, int h, [int m = 0]) => d.add(Duration(days: days, hours: h, minutes: m));
    _my = {
      'member': {
        'id': 'demo',
        'code': 'GM00001',
        'name': 'Rani Puspita',
        'phone': '+6281200001111',
        'email': 'rani@contoh.id',
        'born': '1998-05-12',
        'sex': 'P',
        'branch_id': 'cabang-a',
      },
      'membership': {
        'active': true,
        'until': isoDay(d.add(const Duration(days: 12))),
        'periods': [
          {'start': isoDay(d.subtract(const Duration(days: 18))), 'ends': isoDay(d.add(const Duration(days: 12)))},
        ],
      },
      'quota': {'pt': 3, 'class': 2, 'free': 1},
      'invoices': [
        {
          'id': 'i1',
          'number': 'INV-0012',
          'snapshot': {'name': 'Membership Bulanan'},
          'amount': 350000,
          'paid': 350000,
          'status': 'paid',
          'due_on': isoDay(d.subtract(const Duration(days: 18))),
        },
      ],
      'visits': [
        {
          'id': 'v0',
          'in_at': t.subtract(const Duration(minutes: 20)).toUtc().toIso8601String(),
          'out_at': null,
          'estimated': false,
          'branch': 'Cabang A',
          'condition': null,
        },
        for (final x in [2, 5, 7, 10])
          {
            'id': 'v$x',
            'in_at': at(-x, 17).toUtc().toIso8601String(),
            'out_at': at(-x, 18, 15).toUtc().toIso8601String(),
            'estimated': false,
            'branch': x == 5 ? 'Cabang B' : 'Cabang A',
            'condition': null,
          },
      ],
    };
    void doc(String kind, Map<String, dynamic> data, [String? id]) =>
        _put({'kind': kind, 'id': id ?? uuid(), 'data': data, 'updatedAt': t.toUtc().toIso8601String()});
    doc('prefs', {
      'goal': 'otot',
      'level': 2,
      'heightCm': 162,
      'injury': ['lutut'],
      'favorites': ['Lat pulldown'],
      'rir': false,
    }, '00000000-0000-4000-8000-000000000000');
    Map<String, dynamic> it(String n, double kg, int reps, [int sets = 3, String unit = 'repetisi']) => {
      'exercise': n,
      'unit': unit,
      'superset': false,
      'sets': [
        for (var i = 0; i < sets; i++) {'type': 'N', 'kg': kg, 'reps': reps},
      ],
    };
    for (var i = 0; i < 12; i++) {
      final back = 2 + i * 3, n = (12 - i) ~/ 3, atas = i.isEven;
      doc('workout', {
        'name': atas ? 'Badan atas' : 'Badan bawah',
        'startedAt': at(-back, 17).toUtc().toIso8601String(),
        'endedAt': at(-back, 18, 5).toUtc().toIso8601String(),
        'outside': false,
        'light': false,
        'items': atas
            ? [
                it('Lat pulldown', 20 + n * 2.5, 10),
                it('Chest press', 15 + n * 2.5, 9),
                it('Dumbbell shoulder press', 5 + n.toDouble(), 10),
                it('Plank', 0, 30 + n * 5, 3, 'detik'),
              ]
            : [
                it('Romanian deadlift', 25 + n * 2.5, 10),
                it('Hip thrust', 30 + n * 5, 10),
                it('Calf raise', 10 + n * 2, 12),
                it('Treadmill', 0, 15, 1, 'menit'),
              ],
      });
    }
    doc('routine', {
      'name': 'Badan atas ringan',
      'folder': 'Mandiri',
      'days': [t.weekday - 1],
      'items': [
        for (final (n, r) in [
          ('Lat pulldown', 10),
          ('Chest press', 10),
          ('Dumbbell shoulder press', 10),
          ('Dumbbell curl', 12),
        ])
          {'exercise': n, 'sets': 3, 'reps': r},
      ],
    });
    for (final (x, w, p, h) in [
      (84, 72.4, 84.0, 102.0),
      (56, 71.2, 82.5, 101.0),
      (28, 69.8, 81.0, 99.5),
      (2, 68.3, 79.0, 98.0),
    ]) {
      doc('measure', {'on': isoDay(d.subtract(Duration(days: x))), 'weight': w, 'waist': p, 'hip': h, 'neck': 33});
    }
  }

  void _put(Map<String, dynamic> c) {
    if (c['kind'] == 'prefs') {
      final old = _docs['prefs:${c['id']}']?['data'] as Map? ?? {};
      c = {
        ...c,
        'data': {...old, ...c['data']}..removeWhere((_, v) => v == null),
      };
    }
    _store(c);
  }

  void _store(Map<String, dynamic> c) => _docs['${c['kind']}:${c['id']}'] = {
    'kind': c['kind'],
    'id': c['id'],
    'data': c['deleted'] == true ? null : c['data'],
    'deleted': c['deleted'] == true,
    'updatedAt': c['updatedAt'],
    'rev': ++_rev,
  };

  /// Lewat JSON, supaya bentuk datanya sama persis dengan jawaban server asli.
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async =>
      jsonDecode(jsonEncode(_answer(method, path, jsonDecode(jsonEncode(body)))));

  Object? _answer(String method, String path, Object? body) {
    final b = body as Map? ?? const {};
    switch ('$method $path') {
      case 'POST /login':
        return {'token': 'demo', 'role': 'member'};
      case 'GET /me':
        return {
          'name': 'Rani Puspita',
          'role': 'member',
          'mustChange': false,
          'gym': {'name': 'Gym Contoh'},
          'branches': branches,
        };
      case 'GET /my':
        return _my;
      case 'GET /my/consents':
        return {..._consents};
      case 'PATCH /my/consents':
        _consents.addAll(b.cast());
        return {'ok': true};
      case 'GET /packages':
        return _packages;
      case 'GET /equipment':
        return [
          {'branchId': 'cabang-a', 'equipment': 'Smith machine', 'status': 'tidak_ada'},
        ];
      case 'GET /my/qr':
        return {'token': 'contoh.${now().millisecondsSinceEpoch ~/ 30000}.demo', 'expiresIn': 30 - now().second % 30};
      case 'POST /my/sync':
        for (final c in b['changes']) {
          _put((c as Map).cast());
        }
        final since = b['since'] as int;
        return {
          'docs': [
            for (final d in _docs.values.where((d) => d['rev'] > since)) {...d},
          ],
          'cursor': _rev,
          'more': false,
          'rejected': [],
        };
      case 'POST /my/invoices':
        final p = _packages.firstWhere((p) => p['id'] == b['packageId']);
        if (_my['invoices'].any((i) => i['status'] == 'open')) {
          throw ApiError('open_invoice', 'Masih ada tagihan yang belum dibayar.', 409);
        }
        final i = {
          'id': uuid(),
          'number': 'INV-0031',
          'snapshot': {'name': p['name']},
          'amount': (p['price'] as int) * ((b['qty'] as int?) ?? 1),
          'paid': 0,
          'status': 'open',
          'due_on': isoDay(now().add(const Duration(days: 1))),
        };
        _my['invoices'] = [i, ..._my['invoices']];
        return i;
      case 'POST /password' || 'POST /logout':
        return {'ok': true};
    }
    if (method == 'PUT' && path.endsWith('/condition')) {
      final v = (_my['visits'] as List).first;
      v['condition'] = {
        ...?v['condition'],
        '${b['phase']}': {...b}..remove('phase'),
      };
      return v;
    }
    throw ApiError('not_found', 'Belum tersedia di contoh.', 404);
  }
}
