import 'dart:convert';

import 'api.dart';
import 'demo_calendar.dart';
import 'demo_staff.dart';
import 'util.dart';

/// Server tiruan di dalam aplikasi, untuk mencoba tampilan tanpa server. Dipakai bila build memakai DEMO=true.
/// Semua nama dan angka di sini contoh.
class DemoApi extends Api {
  DemoApi() {
    _seed();
  }
  final _docs = <String, Map<String, dynamic>>{};
  int _rev = 0;
  final _calendar = DemoCalendar();
  late final _staff = DemoStaff(
    [
      for (final p in _packages) {...p},
    ],
    (kind) => [
      for (final d in _docs.values)
        if (d['kind'] == kind && d['deleted'] != true) {'id': d['id'], 'data': d['data']},
    ],
    _calendar,
  );
  bool _asStaff = false;
  final _photos = <String, Map<String, dynamic>>{};
  bool _pin = false;
  final _consents = <String, dynamic>{
    'privacy': true,
    'health': true,
    'trainer': false,
    'promo': false,
    'scan_ai': false,
  };
  late Map<String, dynamic> _my;
  static const branches = [
    {'id': 'cabang-a', 'name': 'Cabang A'},
    {'id': 'cabang-b', 'name': 'Cabang B'},
  ];
  static const _foods = [
    ('Nasi putih', '1 piring kecil', 200, 4, 44, .5),
    ('Gado-gado', '1 piring', 360, 15, 32, 20),
    ('Dada ayam panggang', '100 gram', 165, 31, 0, 3.6),
    ('Telur rebus', '1 butir', 78, 6.3, .6, 5.3),
    ('Oatmeal', '1 mangkuk', 150, 5, 27, 3),
    ('Pisang', '1 buah', 95, 1.1, 23, .3),
    ('Tempe goreng', '2 potong', 170, 10, 8, 11.5),
    ('Ayam goreng', '1 potong', 260, 24, 6, 16),
    ('Soto ayam', '1 mangkuk', 240, 19, 15, 12),
    ('Tumis kangkung', '1 porsi', 85, 3, 6, 6),
    ('Susu rendah lemak', '1 gelas', 90, 7, 10, 2.5),
  ];
  int _scans = 0;
  static final _packages = <Map<String, Object?>>[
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
    for (final (id, name, goal, price, days, pt, kelas, text) in [
      ('p4', 'Turun Berat 8 Minggu', 'kurus', 2400000, 56, 8, 16, 'Sesi PT, kelas grup, dan evaluasi tiap 2 minggu.'),
      ('p5', 'Otot Dasar 6 Minggu', 'otot', 1650000, 42, 6, 0, 'Sesi PT dan beban yang naik setiap minggu.'),
      ('p6', 'Pemula 4 Minggu', 'pemula', 650000, 28, 2, 8, 'Pengenalan alat bersama trainer dan kelas grup.'),
    ])
      {
        'id': id,
        'kind': 'program',
        'name': name,
        'goal': goal,
        'description': text,
        'price': price,
        'months': null,
        'valid_days': days,
        'pt_sessions': pt,
        'class_sessions': kelas,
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
      'quota': _calendar.quota,
      'notices': [
        for (final (id, kind, title, body, ago) in [
          (3, 'reward', 'Anda mendapat 150 poin', 'Teman yang Anda ajak sudah bergabung.', 3),
          (
            2,
            'payment',
            'Pembayaran lunas',
            'Membership Bulanan berlaku sampai ${tgl(d.add(const Duration(days: 12)))}.',
            432,
          ),
          (1, 'invoice', 'Tagihan baru', 'Membership Bulanan, Rp350.000.', 433),
        ])
          {
            'id': id,
            'kind': kind,
            'title': title,
            'body': body,
            'at': t.subtract(Duration(hours: ago)).toUtc().toIso8601String(),
            'read': id < 3,
          },
      ],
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
          // Tidak lebih awal dari tengah malam, supaya tetap kunjungan hari ini.
          'in_at': (t.difference(d).inMinutes < 20 ? d : t.subtract(const Duration(minutes: 20)))
              .toUtc()
              .toIso8601String(),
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
      'rewards': {
        'points': 340,
        'expiring': null,
        'streak': {
          'weeks': 5,
          'thisWeek': 1,
          'safe': true,
          'bonusIn': 3,
          'recent': [
            for (final (i, n) in [2, 0, 1, 2, 3, 2, 2, 1].indexed)
              {
                'week': isoDay(DateTime(d.year, d.month, d.day - (d.weekday - 1) - 7 * (7 - i))),
                'days': n,
                'ok': n > 0,
              },
          ],
        },
        'history': [
          for (final (i, (x, n, why)) in [
            (0, 20, 'visit'),
            (2, 20, 'visit'),
            (5, 50, 'streak'),
            (5, 20, 'visit'),
            (9, 150, 'referral'),
            (10, 20, 'visit'),
          ].indexed)
            {
              'id': 9 - i,
              'delta': n,
              'reason': why,
              'at': at(-x, 17).toUtc().toIso8601String(),
              'expires_on': isoDay(d.add(Duration(days: 365 - x))),
            },
        ],
        'referral': {
          'code': 'RANI7K2M',
          'friends': [
            {'id': 'r2', 'name': 'Sinta', 'status': 'pending', 'points': 0},
            {'id': 'r1', 'name': 'Budi', 'status': 'rewarded', 'points': 150},
          ],
        },
        'rules': {'visit': 20, 'streakDays': 1, 'streakWeeks': 4, 'streak': 50, 'referral': 150, 'days': 365},
      },
    };
    void doc(String kind, Map<String, dynamic> data, [String? id]) =>
        _put({'kind': kind, 'id': id ?? uuid(), 'data': data, 'updatedAt': t.toUtc().toIso8601String()});
    doc('prefs', {
      'welcomed': true,
      'goal': 'otot',
      'level': 2,
      'heightCm': 162,
      'injury': ['lutut'],
      'favorites': ['Lat pulldown'],
      'rir': false,
      'nutrition': {'kcal': 1750, 'protein': 110, 'carbs': 205, 'fat': 55, 'manual': false},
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
    for (var i = 0; i < 13; i++) {
      if (i == 5) continue;
      for (final (meal, n, q) in [
        ('Sarapan', 4, 1.0),
        ('Sarapan', 3, 2.0),
        if (i > 0) ('Siang', 0, 1.0),
        if (i > 0) ('Siang', 2, i % 3 == 0 ? 1.0 : 1.5),
        if (i > 0) ('Malam', i.isEven ? 1 : 2, 1.0),
        if (i % 4 == 1) ('Camilan', 5, 1.0),
      ]) {
        final (name, serving, kcal, p, c, f) = _foods[n];
        doc('food', {
          'on': isoDay(DateTime(d.year, d.month, d.day - i)),
          'meal': meal,
          'name': name,
          'serving': serving,
          'qty': q,
          'kcal': kcal,
          'protein': p,
          'carbs': c,
          'fat': f,
          'source': 'daftar',
        });
      }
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

  /// Kode rutinitas. Di versi contoh ada satu kode dari coach, dan kode yang dibuat sendiri hanya berlaku di ponsel ini.
  static const demoShare = 'BAGAS23456';
  final _shares = <String, Map<String, dynamic>>{
    demoShare: {
      'name': 'Kaki Coach Bagas',
      'by': 'Bagas',
      'items': [
        {'exercise': 'Leg press', 'sets': 3, 'reps': 12, 'rest': 90},
        {'exercise': 'Romanian deadlift', 'sets': 3, 'reps': 10},
        {'exercise': 'Lompat kotak', 'sets': 3, 'reps': 8},
      ],
      'exercises': [
        {'name': 'Lompat kotak', 'equipment': 'Tanpa alat', 'muscle': 'Paha depan', 'pattern': 'squat'},
      ],
    },
  };

  /// Seperti server: isi dibaca dari rutinitas yang tersimpan, gerakan sendiri ikut tanpa beban awal.
  final _mine = <String, String>{};
  Object? _share(String method, String? code, Map b) {
    if (method == 'POST') {
      if (_docs['routine:${b['routineId']}']?['data'] == null) {
        throw ApiError('not_synced', 'Rutinitas ini belum tersimpan di server.', 404);
      }
      final k =
          _mine.entries.where((e) => e.value == b['routineId']).firstOrNull?.key ?? 'RANYKDEZ${_mine.length + 22}';
      _mine[k] = b['routineId'];
      return {'code': k};
    }
    final k = Uri.decodeComponent(code ?? '').toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    final own = _docs['routine:${_mine[k]}']?['data'] as Map?;
    final r = own == null
        ? _shares[k]
        : {
            'by': 'Rani',
            'mine': true,
            'name': own['name'],
            'items': own['items'],
            'exercises': [
              for (final d in _docs.values)
                if (d['kind'] == 'exercise' &&
                    d['data'] != null &&
                    (own['items'] as List).any((x) => x['exercise'] == d['data']['name']))
                  {...d['data'] as Map}..remove('startKg'),
            ],
          };
    if (r == null) {
      throw ApiError('not_found', 'Kode rutinitas tidak ditemukan. Di versi contoh, coba BAGAS-23456.', 404);
    }
    if (method == 'DELETE') {
      _mine.remove(k);
      return {'ok': true};
    }
    return {'code': k, 'mine': false, ...r};
  }

  final _freezes = <Map<String, dynamic>>[];

  /// Lewat JSON, supaya bentuk datanya sama persis dengan jawaban server asli.
  @override
  Future<dynamic> call(String method, String path, [Object? body]) async =>
      jsonDecode(jsonEncode(_answer(method, path, jsonDecode(jsonEncode(body)))));

  Object? _answer(String method, String path, Object? body) {
    final b = body as Map? ?? const {};
    if ('$method $path' == 'POST /login') {
      final role = DemoStaff.roles[b['username']];
      _asStaff = role != null;
      _staff.role = role ?? '';
      return {'token': 'demo', 'role': role ?? 'member'};
    }
    if (path.startsWith('/login/code')) _asStaff = false;
    if (_asStaff && !['/password', '/logout'].contains(path)) {
      return path == '/me' ? _staff.me() : _staff.answer(method, path, b);
    }
    if (_calendar.answer(method, path, b, 'member') case final r?) return r;
    if (path.startsWith('/my/freezes/')) return _freezes.first..['status'] = 'cancelled';
    if (path.startsWith('/my/routine-shares')) return _share(method, path.split('/').skip(3).firstOrNull, b);
    switch ('$method $path') {
      case 'POST /login/code':
        return {'minutes': 10};
      case 'POST /login/code/confirm':
        if (b['code'] != '123456') throw ApiError('bad_code', 'Kode salah. Di versi contoh, kodenya 123456.', 422);
        return {'token': 'demo', 'role': 'member', 'username': 'rani.puspita'};
      case 'POST /my/photo-code':
        return {'to': '+6281••••001'};
      case 'POST /my/photo-code/confirm':
        return {'ok': true};
      case 'GET /me':
        return {
          'name': 'Rani Puspita',
          'role': 'member',
          'mustChange': false,
          'gym': {'name': 'Gym Contoh'},
          'branches': branches,
        };
      case 'GET /gyms/contoh/branches':
        return {'name': 'Gym Contoh', 'branches': branches};
      case 'POST /register':
        if (b['referralCode'] == 'SALAH') throw ApiError('bad_referral', 'Kode ajakan tidak ditemukan.', 422);
        return {'ok': true};
      case 'GET /my/freezes':
        return _freezes;
      case 'POST /my/freezes':
        final a = DateTime.parse(b['start']);
        _freezes.insert(0, {
          ...{'id': uuid(), 'status': 'pending', 'decision_note': null},
          ...b,
          'ends': isoDay(DateTime(a.year, a.month, a.day + (b['days'] as int) - 1)),
        });
        return _freezes.first;
      case 'GET /my':
        return {
          ..._my,
          'schedule': _calendar.upcoming(),
          'toConfirm': _calendar.toConfirm(),
          'freezeRules': demoFreezeRules,
        };
      case 'POST /my/notices/read':
        _my['notices'] = [
          for (final n in _my['notices']) {...n as Map, 'read': true},
        ];
        return {'ok': true};
      case 'GET /my/photos':
        return {
          'epoch': 0,
          'pin': _pin,
          'recovery': '+6281••••001',
          'limit': 60,
          'photos': [
            for (final e in _photos.entries) {'id': e.key, 'on': e.value['on'], 'pose': e.value['pose']},
          ],
        };
      case 'POST /my/photo-pin':
        _pin = true;
        return {'ok': true};
      case final p when p.contains(' /my/photos/'):
        final id = path.split('/').last;
        if (method == 'GET') return {'image': _photos[id]!['image']};
        method == 'PUT' ? _photos[id] = b.cast() : _photos.remove(id);
        return {'ok': true};
      case 'GET /my/consents':
        return {..._consents};
      case 'PATCH /my/consents':
        _consents.addAll(b.cast());
        if (b['photo'] == false) {
          _photos.clear();
          _pin = false;
        }
        if (b['health'] == false) _docs.removeWhere((_, d) => ['measure', 'food', 'water'].contains(d['kind']));
        return {'ok': true, 'healthEpoch': 0};
      case 'GET /packages':
        return _packages;
      case 'GET /equipment':
        return [
          {'branchId': 'cabang-a', 'equipment': 'Smith machine', 'status': 'tidak_ada'},
        ];
      case 'GET /foods':
        return {
          'version': 'contoh',
          'foods': [
            for (final (name, serving, kcal, p, c, f) in _foods)
              {'name': name, 'serving': serving, 'kcal': kcal, 'protein': p, 'carbs': c, 'fat': f, 'aliases': []},
          ],
        };
      case 'GET /foods?v=contoh':
        return {'version': 'contoh'};
      case 'POST /my/food-scan':
        // Hasil tetap. Di versi contoh, foto tidak dikirim ke mana pun.
        return {
          'isFood': true,
          'items': [
            for (final (name, grams, kcal, p, c, f, y) in [
              ('Nasi putih', 150, 200, 4, 44, .5, .94),
              ('Ayam goreng', 100, 260, 24, 6, 16, .9),
              ('Tumis kangkung', 90, 75, 3, 5, 5, .62),
            ])
              {'name': name, 'grams': grams, 'kcal': kcal, 'protein': p, 'carbs': c, 'fat': f, 'confidence': y},
          ],
          'scan': {'used': ++_scans, 'limit': 10},
        };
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
          'healthEpoch': 0,
        };
      case 'POST /my/invoices':
        final p = _packages.firstWhere((p) => p['id'] == b['packageId']);
        if (_my['invoices'].any((i) => i['status'] == 'open')) {
          throw ApiError('open_invoice', 'Masih ada tagihan yang belum dibayar.', 409);
        }
        final i = {
          'id': uuid(),
          'number': 'INV-0031',
          'kind': p['kind'],
          'snapshot': {'name': p['name']},
          'amount': (p['price'] as int) * ((b['qty'] as int?) ?? 1),
          'paid': 0,
          'status': 'open',
          'due_on': isoDay(now().add(const Duration(days: 1))),
        };
        _my['invoices'] = [i, ..._my['invoices']];
        return i;
      case 'POST /password' || 'POST /logout' || 'PUT /my/push-token' || 'DELETE /my/push-token':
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
