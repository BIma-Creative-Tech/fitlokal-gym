import 'api.dart';
import 'demo_calendar.dart';
import 'util.dart';

const demoFreezeRules = {'freezeMinDays': 7, 'freezeMaxDays': 30, 'freezeDaysPerYear': 60, 'freezeAheadDays': 60};

/// Data tiruan untuk menu coach, admin, dan pemilik. Semua nama, nomor, dan angka di sini contoh.
class DemoStaff {
  DemoStaff(this.packages, this.trainingDocs, this.calendar);
  final DemoCalendar calendar;
  final List<Map<String, Object?>> packages;

  /// Catatan latihan member contoh, sama dengan yang tampil bila masuk sebagai member.
  final List<Map<String, dynamic>> Function(String kind) trainingDocs;
  String role = 'owner';
  static const names = {'coach': 'Coach Arga', 'admin': 'Dewi Lestari', 'pemilik': 'Pemilik'};
  static const roles = {'coach': 'trainer', 'admin': 'admin', 'pemilik': 'owner'};
  static const _branches = [
    {'id': 'cabang-a', 'name': 'Cabang A'},
    {'id': 'cabang-b', 'name': 'Cabang B'},
  ];
  final _rules = <String, dynamic>{
    ...{'cancelHours': 5, 'swapPerMonth': 2, 'quotaReturnDays': 30, 'freeCommission': 50, 'radius': 100},
    ...demoFreezeRules,
    ...{'sessionMinutes': 60, 'bookAheadDays': 30, 'classQuota': 'quota'},
    ...{'pointVisit': 20, 'streakDays': 1, 'streakWeeks': 4, 'pointStreak': 50, 'pointReferral': 150, 'pointDays': 365},
    ...{'scanPerDay': 10, 'scanPerMonth': 3000, 'photoMax': 60, 'otpPerDay': 200, 'upgradeCredit': 'per_day'},
  };
  int _no = 40;
  final _today = dayOf(now());
  String _on(int days) => isoDay(DateTime(_today.year, _today.month, _today.day + days));
  String _ago(Duration d) => now().subtract(d).toUtc().toIso8601String();

  late final _members = [
    for (final (i, (name, branch, left, coach)) in const <(String, String, int?, String?)>[
      ('Rani Puspita', 'cabang-a', 12, 'c1'),
      ('Bagas Pratama', 'cabang-a', 3, 'c1'),
      ('Sinta Maharani', 'cabang-a', 41, 'c1'),
      ('Yusuf Hidayat', 'cabang-a', -4, null),
      ('Maya Anggraini', 'cabang-b', 6, null),
      ('Tono Wijaya', 'cabang-b', 77, 'c2'),
      ('Lina Kartika', 'cabang-a', null, null),
    ].indexed)
      <String, dynamic>{
        'id': i == 0 ? 'demo' : 'm$i',
        'code': 'GM0000${i + 1}',
        'name': name,
        'phone': '+62812000011${10 + i}',
        'email': null,
        'born': '199${i + 1}-05-12',
        'sex': i.isEven ? 'P' : 'L',
        'address': null,
        'emergency_name': null,
        'emergency_phone': null,
        'guardian_name': null,
        'branch_id': branch,
        'branch': branch == 'cabang-a' ? 'Cabang A' : 'Cabang B',
        'left': left,
        'coach': coach,
        'status': left == null ? 'registered' : 'joined',
        'account_id': left == null ? null : 'akun$i',
      },
  ];
  late final _invoices = [
    _invoice(_members[1], packages[0], due: 2),
    _invoice(_members[3], packages[0], due: -4),
    _invoice(_members[4], packages[1], due: -1, paid: 400000),
    _invoice(_members[0], packages[0], due: -18, paid: 350000, status: 'paid'),
  ];
  late final _refunds = [
    {
      'id': 'r1',
      'invoice_id': _invoices[3]['id'],
      'number': _invoices[3]['number'],
      'name': 'Rani Puspita',
      'amount': 350000,
      'scope': 'excess',
      'reason': 'paid_twice',
      'note': 'Transfer masuk dua kali, bukti sudah dicek.',
      'requester': 'Dewi Lestari',
      'requested_at': _ago(const Duration(hours: 3)),
    },
  ];
  final _inside = <String, String>{};
  final _paid = <String>{};
  late final _staff = <Map<String, dynamic>>[
    for (final (id, user, name, role, b) in const [
      ('c1', 'coach.arga', 'Coach Arga', 'trainer', ['Cabang A']),
      ('c2', 'coach.nia', 'Coach Nia', 'trainer', ['Cabang A', 'Cabang B']),
      ('s1', 'dewi.admin', 'Dewi Lestari', 'admin', ['Cabang A']),
      ('s2', 'budi.admin', 'Budi Santoso', 'admin', ['Cabang B']),
    ])
      {'id': id, 'username': user, 'name': name, 'role': role, 'active': true, 'branches': b},
  ];
  final _equipment = {'cabang-a|Smith machine': 'tidak_ada', 'cabang-b|Treadmill': 'perbaikan'};
  final _routines = <String, Map<String, dynamic>>{};
  final _workouts = <String, Map<String, dynamic>>{};

  Map<String, dynamic> _invoice(Map m, Map p, {int due = 1, int paid = 0, String status = 'open', int qty = 1}) => {
    'id': uuid(),
    'number': 'INV-00${_no++}',
    'kind': p['kind'],
    'member_id': m['id'],
    'name': m['name'],
    'branch': m['branch'],
    'package': p['name'],
    'snapshot': {'name': p['name']},
    'qty': qty,
    'credit': 0,
    'amount': (p['price'] as int) * qty,
    'paid': paid,
    'status': status,
    'due_on': _on(due),
    'late': status == 'open' && due < 0,
  };

  bool get _own => role == 'owner';
  Iterable<Map<String, dynamic>> get _mine => _members.where((m) => _own || m['branch_id'] == 'cabang-a');
  Map<String, dynamic> _find(String id) => _members.firstWhere(
    (m) => m['id'] == id,
    orElse: () => throw ApiError('not_found', 'Member tidak ditemukan.', 404),
  );
  bool _active(Map m) => (m['left'] as int? ?? -1) >= 0;
  String? _until(Map m) => m['left'] == null ? null : _on(m['left']);

  Map<String, dynamic> me() => {
    'id': role == 'trainer' ? 'c1' : role,
    'name': names[roles.keys.firstWhere((k) => roles[k] == role)],
    'role': role,
    'mustChange': false,
    'today': isoDay(now()),
    'gym': {'name': 'Gym Contoh', 'rules': _rules},
    'branches': _own ? _branches : [_branches.first],
  };

  Map<String, dynamic> _row(Map<String, dynamic> m) => {
    ...m,
    'until': _until(m),
    'active': _active(m),
    'owing': _invoices.any((i) => i['member_id'] == m['id'] && i['status'] == 'open'),
  };

  Map<String, dynamic> _detail(Map<String, dynamic> m) => {
    'member': m,
    'coach': m['coach'] == null ? null : _staff.firstWhere((x) => x['id'] == m['coach']),
    'membership': {
      'active': _active(m),
      'until': _until(m),
      'periods': [
        if (_active(m)) {'start': _on(m['left'] - 30), 'ends': _until(m), 'days': 30, 'value': 350000},
      ],
    },
    'quota': {'pt': m['id'] == 'demo' ? 3 : 0, 'class': 2, 'free': 1},
    'invoices': _invoices.where((i) => i['member_id'] == m['id']).toList(),
    'visits': [
      if (_active(m))
        for (final d in [2, 5, 7])
          {
            'id': 'v$d',
            'in_at': _ago(Duration(days: d, hours: 2)),
            'out_at': _ago(Duration(days: d, hours: 1)),
            'estimated': false,
            'branch': m['branch'],
          },
    ],
    'rewards': {'points': 340, 'referredBy': null, 'canRefer': m['status'] == 'registered'},
    'wa': {'on': true, 'last': null},
  };

  Map<String, dynamic> _report(int days, String? branch) {
    final part = branch == null ? 1.0 : (branch == 'cabang-a' ? .6 : .4);
    int n(num x) => (x * part).round();
    final daily = [
      for (var i = days - 1; i >= 0; i--)
        {
          'on': _on(-i),
          'amount': n(
            const [1050000, 350000, 2350000, 700000, 0, 960000, 1660000][(i * 3) % 7] * (1 + (i ~/ 7 * 5 % 4) / 10),
          ),
        },
    ];
    final total = daily.fold<int>(0, (a, x) => a + (x['amount'] as int));
    return {
      'daily': daily,
      'methods': [
        for (final (k, p) in [('qris', .48), ('transfer', .3), ('cash', .15), ('edc', .07)])
          {'key': k, 'amount': (total * p).round()},
      ],
      'kinds': [
        for (final (k, p) in [('membership', .62), ('pt', .26), ('program', .12)])
          {'key': k, 'amount': (total * p).round()},
      ],
      'members': {'active': n(418), 'joined': n(days * 1.1), 'expiring': 3, 'lapsed': n(days * .4)},
      'previous': (total * .91).round(),
      'refunds': 0,
      'late': {'n': 2, 'amount': 910000},
      'visits': n(days * 96),
    };
  }

  // ---- absensi
  Map<String, dynamic> _punch(
    String id,
    String name,
    int day,
    (int, int) at, {
    (int, int)? out = (16, 5),
    int m = 24,
    String? reason,
    List<String> flags = const [],
    String status = 'ok',
  }) {
    String t((int, int) x) =>
        DateTime(_today.year, _today.month, _today.day + day, x.$1, x.$2).toUtc().toIso8601String();
    return {
      'id': uuid(),
      'account_id': id,
      'name': name,
      'role': id.startsWith('c') ? 'trainer' : 'admin',
      'work_on': _on(day),
      'in_at': t(at),
      'in_distance': m,
      'in_accuracy': 14,
      'in_reason': reason,
      'in_flags': flags,
      'in_branch': 'Cabang A',
      'out_at': out == null ? null : t(out),
      'out_distance': out == null ? null : 18,
      'out_accuracy': out == null ? null : 12,
      'out_reason': null,
      'out_flags': <String>[],
      'out_branch': out == null ? null : 'Cabang A',
      'missed': out == null,
      'status': status,
      'note': null,
      'photos': ['in', if (out != null) 'out'],
    };
  }

  late final _punches = [
    for (final (id, name) in const [('c1', 'Coach Arga'), ('s1', 'Dewi Lestari')]) ...[
      _punch(id, name, -1, (7, 54)),
      _punch(id, name, -2, (8, 3)),
    ],
    _punch(
      'c1',
      'Coach Arga',
      -3,
      (8, 20),
      m: 1840,
      reason: 'Mendampingi member lomba lari',
      flags: ['outside'],
      status: 'review',
    ),
    _punch('s1', 'Dewi Lestari', -4, (7, 58), out: null, status: 'review'),
  ];
  Map<String, dynamic>? _open;
  final _points = {
    for (final b in _branches)
      b['id']!: {
        'id': b['id'],
        'name': b['name'],
        'lat': b['id'] == 'cabang-a' ? -6.2 : null,
        'lon': b['id'] == 'cabang-a' ? 106.8 : null,
      },
  };

  Object? _attendance(String method, List<String> p, Map b) {
    final me = role == 'trainer' ? 'c1' : 's1';
    switch ((method, p)) {
      case ('GET', ['my', 'attendance']):
        return {
          'open': _open == null ? null : {'id': _open!['id'], 'at': _open!['in_at'], 'branchId': 'cabang-a'},
          'radius': _rules['radius'],
          'keepDays': 90,
          'branches': [
            {..._branches.first, 'located': true},
          ],
          'history': _punches.where((x) => x['account_id'] == me).toList()
            ..sort((a, b) => '${b['in_at']}'.compareTo(a['in_at'])),
        };
      case ('POST', ['my', 'attendance', final phase]):
        final t = now();
        if (phase == 'in') {
          _open = _punch(me, me == 'c1' ? 'Coach Arga' : 'Dewi Lestari', 0, (t.hour, t.minute), out: null)
            ..['missed'] = false;
          _punches.add(_open!);
        } else {
          _open!
            ..['out_at'] = t.toUtc().toIso8601String()
            ..['out_distance'] = 20
            ..['out_branch'] = 'Cabang A';
          _open = null;
        }
        return {'id': 'x', 'review': false};
      case ('GET', ['attendance', 'pending']) when _own:
        return _punches.where((x) => x['status'] == 'review').toList();
      case ('GET', ['attendance']) when _own:
        return [..._punches]..sort((a, b) => '${b['in_at']}'.compareTo(a['in_at']));
      case ('POST', ['attendance', final id, 'decide']) when _own:
        _punches.firstWhere((x) => x['id'] == id)
          ..['status'] = b['approve'] == true ? 'approved' : 'rejected'
          ..['note'] = b['note'];
        return {'ok': true};
      case ('GET', ['attendance', _, 'photo', _]):
        throw ApiError('not_found', 'Foto tidak disediakan di versi contoh.', 404);
      case ('GET', ['branches', 'points']) when _own:
        return _points.values.toList();
      case ('PUT', ['branches', final id, 'point']) when _own:
        return _points[id]!..addAll({'lat': b['lat'], 'lon': b['lon']});
    }
    return null;
  }

  // ---- freeze
  late final _freezes = <Map<String, dynamic>>[
    {
      ...{'id': 'f1', 'member_id': 'm2', 'name': 'Sinta Maharani', 'code': 'GM00003', 'branch': 'Cabang A'},
      ...{'start': _on(5), 'ends': _on(18), 'days': 14, 'reason': 'Operasi gigi', 'note': null},
      ...{'status': 'pending', 'decision_note': null},
    },
  ];
  Object? _freeze(String method, List<String> p, Map b) {
    switch ((method, p)) {
      case ('GET', ['freezes']):
        return _freezes.where((x) => x['status'] == 'pending').toList();
      case ('GET', ['members', final id, 'freezes']):
        return _freezes.where((x) => x['member_id'] == id).toList();
      case ('POST', ['members', final id, 'freezes']):
        final a = DateTime.parse(b['start']);
        _freezes.insert(0, {
          ...{'id': uuid(), 'member_id': id, 'status': 'approved', 'decision_note': null},
          ...b,
          'ends': isoDay(DateTime(a.year, a.month, a.day + (b['days'] as int) - 1)),
        });
        return _freezes.first;
      case ('POST', ['freezes', final id, final what]):
        return _freezes.firstWhere((x) => x['id'] == id)
          ..['status'] = what == 'end' ? 'cancelled' : (b['approve'] == true ? 'approved' : 'rejected')
          ..['decision_note'] = b['note'];
    }
    return null;
  }

  // ---- gaji
  final _schemes = <String, Map<String, dynamic>>{
    'c1': {'base': 2500000, 'daily': 50000, 'per_session': 100000},
    's1': {'base': 4000000, 'daily': 40000, 'per_session': 0},
  };
  final _adjusts = <Map<String, dynamic>>[];
  late final _slips = <Map<String, dynamic>>[
    for (final (id, name, role) in const [('c1', 'Coach Arga', 'trainer'), ('s1', 'Dewi Lestari', 'admin')])
      {..._pay(id, name, role, _month(-1)), 'approved': true, 'approved_at': _ago(const Duration(days: 5))},
  ];
  String _month(int d) => isoDay(DateTime(_today.year, _today.month + d)).substring(0, 7);
  Map<String, dynamic> _pay(String id, String name, String role, String month) {
    final s = _schemes[id] ?? const {'base': 0, 'daily': 0, 'per_session': 0}, old = month != _month(0);
    final days = s['daily'] == 0 ? 0 : (old ? 24 : 4), sessions = id == 'c1' ? (old ? 21 : 2) : 0;
    final free = id == 'c1' ? 1 : 0, perFree = s['per_session']! * (_rules['freeCommission'] as int) ~/ 100;
    final adjust = _adjusts.where((j) => j['who'] == id && j['month'] == month).toList();
    return {
      ...{'id': id, 'name': name, 'role': role, 'month': month, 'has_scheme': _schemes.containsKey(id), ...s},
      ...{'days': days, 'sessions': sessions, 'free_sessions': free, 'per_free': perFree, 'adjust': adjust},
      ...{'days_open': old ? 0 : 1, 'sessions_open': id == 'c1' && !old ? 2 : 0, 'approved': false},
      'total':
          s['base']! +
          days * s['daily']! +
          sessions * s['per_session']! +
          free * perFree +
          adjust.fold<int>(0, (a, j) => a + j['amount'] as int),
    };
  }

  Map<String, dynamic> _recap(String month) => {
    'month': month,
    'running': month == _month(0),
    'people': [
      for (final (id, name, role) in const [
        ('c1', 'Coach Arga', 'trainer'),
        ('c2', 'Coach Nia', 'trainer'),
        ('s1', 'Dewi Lestari', 'admin'),
      ])
        _slips.where((x) => x['id'] == id && x['month'] == month).firstOrNull ?? _pay(id, name, role, month),
    ],
  };
  Object? _payroll(String method, List<String> p, Map b, String? month) {
    switch ((method, p)) {
      case ('GET', ['payroll']) when _own:
        return _recap(month!);
      case ('PUT', ['payroll', final id, 'scheme']) when _own:
        _schemes[id] = {'base': b['base'], 'daily': b['daily'], 'per_session': b['perSession']};
        return {'ok': true};
      case ('POST', ['payroll', 'adjust']) when _own:
        _adjusts.add({'id': uuid(), 'who': b['accountId'], ...b});
        return {'id': _adjusts.last['id']};
      case ('DELETE', ['payroll', 'adjust', final id]) when _own:
        _adjusts.removeWhere((j) => j['id'] == id);
        return {'ok': true};
      case ('POST', ['payroll', 'approve']) when _own:
        final x = (_recap(b['month'])['people'] as List).firstWhere((x) => x['id'] == b['accountId']);
        _slips.add({...x, 'approved': true, 'approved_at': now().toUtc().toIso8601String()});
        return {'id': uuid()};
      case ('POST', ['my', 'payslips']):
        final me = role == 'trainer' ? 'c1' : 's1';
        return [
          for (final x in _slips.reversed)
            if (x['id'] == me) x,
        ];
    }
    return null;
  }

  Object? answer(String method, String path, Map b) {
    final u = Uri.parse(path), p = u.pathSegments, q = (u.queryParameters['q'] ?? '').toLowerCase();
    if (method == 'GET' && path == '/packages') return packages;
    if (_attendance(method, p, b) case final r?) return r;
    if (_freeze(method, p, b) case final r?) return r;
    if (_payroll(method, p, b, u.queryParameters['month']) case final r?) return r;
    if (calendar.answer(method, path, b, role) case final r?) return r;
    final open = _invoices.where((i) => _own || i['branch'] == 'Cabang A');
    switch ((method, p)) {
      case ('GET', ['summary']):
        return [
          for (final (i, x) in (_own ? _branches : [_branches.first]).indexed)
            {
              ...x,
              'visits': [58, 41][i],
              'inside': [14, 9][i] + _inside.length,
              'active': [251, 167][i],
              'received': [2360000, 1310000][i],
              'outstanding': [700000, 560000][i],
            },
        ];
      case ('GET', ['members']):
        return [
              for (final m in _mine)
                if ('${m['name']} ${m['code']} ${m['phone']}'.toLowerCase().contains(q)) _row(m),
            ]
            .where(
              (m) => switch (u.queryParameters['status']) {
                'active' => m['active'] == true,
                'inactive' => m['active'] != true,
                'owing' => m['owing'] == true,
                _ => true,
              },
            )
            .toList();
      case ('GET', ['frontdesk', 'search']):
        return [
          for (final m in _members)
            if (m['status'] == 'joined' && '${m['name']} ${m['code']}'.toLowerCase().contains(q))
              {..._row(m), 'inside': _inside.containsKey(m['id'])},
        ];
      case ('POST', ['visits', 'scan']):
        final m = _find(b['memberId'] ?? 'demo');
        if (!_active(m)) throw ApiError('inactive', 'Membership ${m['name']} sudah tidak aktif.', 422);
        final out = _inside.remove(m['id']) != null;
        if (!out) _inside[m['id']] = now().toUtc().toIso8601String();
        return {
          'result': out ? 'out' : 'in',
          'member': {'name': m['name']},
          'until': _until(m),
          'minutes': 64,
          'points': out ? 0 : 20,
        };
      case ('POST', ['members']):
        final m = <String, dynamic>{
          ..._members.last,
          'id': uuid(),
          'code': 'GM000${_members.length + 1}',
          'name': b['name'],
          'phone': b['phone'],
          'born': b['born'],
          'sex': b['sex'],
          'branch_id': b['branchId'],
          'branch': _branches.firstWhere((x) => x['id'] == b['branchId'])['name'],
        };
        _members.add(m);
        return m;
      case ('GET', ['members', final id]):
        return _detail(_find(id));
      case ('PATCH', ['members', final id]):
        const col = {
          'emergencyName': 'emergency_name',
          'emergencyPhone': 'emergency_phone',
          'guardianName': 'guardian_name',
        };
        final m = _find(id);
        b.forEach((k, v) => m[col[k] ?? k] = v);
        return m;
      case ('DELETE', ['members', final id]):
        _members.remove(_find(id));
        return {'ok': true};
      case ('PUT', ['members', final id, 'coach']):
        _find(id)['coach'] = b['coachId'];
        return {'ok': true};
      case ('POST', ['members', _, 'login']):
        return {
          'username': 'member.contoh',
          'temporaryPassword': 'contoh-sementara',
          'expiresAt': _ago(const Duration(days: -3)),
        };
      case ('POST', ['members', _, 'invite' || 'referral']):
        return {'ok': true};
      case ('POST', ['members', final id, 'invoices']):
        final i = _invoice(_find(id), packages.firstWhere((x) => x['id'] == b['packageId']), qty: b['qty'] ?? 1);
        _invoices.insert(0, i);
        return i;
      case ('GET', ['invoices']):
        return open.where((i) => i['status'] == (u.queryParameters['status'] ?? 'open')).toList();
      case ('POST', ['invoices', final id, final what]):
        final i = _invoices.firstWhere((x) => x['id'] == id);
        if (what == 'void') return i..['status'] = 'void';
        if (what == 'refund') return {'id': 'r2', 'status': 'pending'};
        if (!_paid.add('${b['key']}')) return {'invoice': i, 'duplicate': true};
        final paid = (i['paid'] as int) + (b['amount'] as int);
        if (paid > i['amount']) throw ApiError('too_much', 'Nominal melebihi sisa tagihan.', 422);
        i['paid'] = paid;
        if (paid == i['amount']) {
          final m = _find(i['member_id']);
          i['status'] = 'paid';
          i['late'] = false;
          m['status'] = 'joined';
          m['left'] = (_active(m) ? m['left'] as int : 0) + 30;
        }
        return {'invoice': i};
      case ('GET', ['registrations']):
        return {
          'total': 1,
          'rows': [
            {
              'id': 'm6',
              'name': 'Lina Kartika',
              'phone': '+6281200001116',
              'branch': 'Cabang A',
              'status': 'registered',
              'at': _ago(const Duration(hours: 5)),
              'again': false,
              'again_branch': null,
            },
          ],
        };
      case ('GET', ['expiring']):
        return [
          for (final m in _mine)
            if (m['left'] != null && m['left'] >= -14 && m['left'] <= 7) _row(m),
        ]..sort((a, b) => (a['left'] as int).compareTo(b['left'] as int));
      case ('GET', ['coaches']):
        return [
          for (final x in _staff)
            if (x['role'] == 'trainer' && x['active'] == true)
              {...x, 'members': _members.where((m) => m['coach'] == x['id']).length},
        ];
      case ('POST', ['packages']):
        final x = <String, Object?>{
          'id': uuid(),
          'kind': b['kind'],
          'name': b['name'],
          'price': b['price'],
          'months': b['months'],
          'valid_days': b['validDays'],
          'pt_sessions': b['ptSessions'] ?? 0,
          'class_sessions': b['classSessions'] ?? 0,
          'free_sessions': b['freeSessions'] ?? 0,
          'goal': b['goal'],
          'description': b['description'],
        };
        packages.add(x);
        return x;
      case ('PATCH', ['packages', final id]):
        return packages.firstWhere((x) => x['id'] == id)..addAll(b.cast());
      case ('GET', ['equipment']):
        return [
          for (final e in _equipment.entries)
            {'branchId': e.key.split('|').first, 'equipment': e.key.split('|').last, 'status': e.value},
        ];
      case ('PUT', ['branches', final id, 'equipment']):
        _equipment['$id|${b['equipment']}'] = b['status'];
        return {'ok': true};
      case ('GET', ['report']) when _own:
        return _report(int.parse(u.queryParameters['days'] ?? '30'), u.queryParameters['branchId']);
      case ('GET', ['refunds']) when _own:
        return _refunds;
      case ('POST', ['refunds', final id, 'decide']) when _own:
        _refunds.removeWhere((x) => x['id'] == id);
        return {'ok': true};
      case ('GET', ['staff']) when _own:
        return _staff;
      case ('POST', ['staff']) when _own:
        _staff.add({
          'id': uuid(),
          'username': b['username'],
          'name': b['name'],
          'role': b['role'],
          'active': true,
          'branches': [
            for (final x in _branches)
              if ((b['branchIds'] as List).contains(x['id'])) x['name'],
          ],
        });
        return answer('POST', '/members/x/login', {}).also((r) => (r as Map)['username'] = b['username']);
      case ('PATCH', ['staff', final id]) when _own:
        final x = _staff.firstWhere((x) => x['id'] == id);
        if (b['active'] != null) x['active'] = b['active'];
        return b['resetPassword'] == true
            ? answer('POST', '/members/x/login', {}).also((r) => (r as Map)['username'] = x['username'])
            : {'ok': true};
      case ('PATCH', ['rules']) when _own:
        return _rules..addAll(b.cast());
      case ('GET', ['coach', 'members']):
        return [
          for (final m in _members)
            if (m['coach'] == 'c1')
              {
                ..._row(m),
                'allowed': m['id'] != 'm1',
                'insideSince': m['id'] == 'demo' ? _ago(const Duration(minutes: 20)) : null,
                'lastVisit': _on(m['id'] == 'm2' ? -11 : 0),
              },
        ];
      case ('GET', ['coach', 'members', final id]):
        final m = _find(id), rani = id == 'demo';
        final base = {
          'member': {
            for (final k in ['id', 'code', 'name', 'sex', 'branch_id']) k: m[k],
          },
          'active': _active(m),
          'until': _until(m),
          'quota': _detail(m)['quota'],
          'allowed': id != 'm1',
          'health': rani,
        };
        if (id == 'm1') return base;
        List<Map<String, dynamic>> docs(String k) => rani ? trainingDocs(k) : [];
        final prefs = docs('prefs').firstOrNull?['data'] as Map? ?? {'goal': 'sehat'};
        return {
          ...base,
          'prefs': {...prefs}..remove('nutrition'),
          'workouts': [..._of(_workouts, id), ...docs('workout')],
          'routines': [..._of(_routines, id), ...docs('routine')],
          'exercises': docs('exercise'),
          'measures': docs('measure').reversed.toList(),
          'condition': rani
              ? {
                  'in': {'energy': 4, 'sleepHours': 6.5, 'pain': 'Lutut kiri agak kaku'},
                }
              : null,
        };
      case ('PUT', ['coach', 'members', final id, final kind, final doc]):
        (kind == 'routines' ? _routines : _workouts)['$id|$doc'] = {
          ...b,
          if (kind == 'routines') 'folder': 'Coach' else 'coach': 'Coach Arga',
        };
        return {'ok': true};
      case ('DELETE', ['coach', 'members', final id, 'routines', final doc]):
        _routines.remove('$id|$doc');
        return {'ok': true};
    }
    throw ApiError('not_found', 'Belum tersedia di contoh.', 404);
  }

  List<Map<String, dynamic>> _of(Map<String, Map<String, dynamic>> all, String member) => [
    for (final e in all.entries)
      if (e.key.startsWith('$member|')) {'id': e.key.split('|').last, 'data': e.value},
  ];
}

extension<T> on T {
  T also(void Function(T x) f) {
    f(this);
    return this;
  }
}
