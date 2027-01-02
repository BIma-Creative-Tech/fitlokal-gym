import 'api.dart';
import 'util.dart';

/// Kalender tiruan untuk semua peran. Member contoh adalah 'demo', coach contoh adalah 'c1'.
class DemoCalendar {
  static const _branch = {'cabang-a': 'Cabang A', 'cabang-b': 'Cabang B'},
      _coach = {'c1': 'Coach Arga', 'c2': 'Coach Nia'};
  static const _people = {
    'demo': 'Rani Puspita',
    'm1': 'Bagas Pratama',
    'm2': 'Sinta Maharani',
    'm4': 'Maya Anggraini',
    'm5': 'Tono Wijaya',
  };
  final _today = dayOf(now());
  final quota = {'pt': 3, 'class': 2, 'free': 1};
  final notices = <(String, String)>[];
  late final rooms = [
    {'id': 'r1', 'branch_id': 'cabang-a', 'branch': 'Cabang A', 'name': 'Studio 1', 'active': true},
    {'id': 'r2', 'branch_id': 'cabang-b', 'branch': 'Cabang B', 'name': 'Studio Lantai 2', 'active': true},
  ];
  final _hours = <String, List<Map>>{
    'c1': [
      for (var d = 0; d < 6; d++)
        {'weekday': d, 'branchId': 'cabang-a', 'branch': 'Cabang A', 'start': '08:00', 'end': '12:00'},
      for (var d = 0; d < 5; d++)
        {'weekday': d, 'branchId': 'cabang-a', 'branch': 'Cabang A', 'start': '16:00', 'end': '20:00'},
    ],
    'c2': [
      for (var d = 1; d < 7; d++)
        {'weekday': d, 'branchId': 'cabang-b', 'branch': 'Cabang B', 'start': '13:00', 'end': '18:00'},
    ],
  };
  late final _events = <Map<String, dynamic>>[
    for (var w = -1; w < 6; w++)
      for (final (name, day, h, coach, branch, room, n) in const [
        ('Yoga', 1, 18, 'c2', 'cabang-a', 'r1', 15),
        ('HIIT', 3, 20, 'c1', 'cabang-a', 'r1', 12),
        ('Body Combat', 5, 9, 'c2', 'cabang-b', 'r2', 3),
      ])
        _event(
          'class',
          name,
          _at(w * 7 + day - _today.weekday + 1, h),
          coach,
          branch,
          room: room,
          capacity: n,
          series: name,
        ),
    _event('pt', 'PT bersama Coach Arga', _at(0, _today.weekday == 7 ? 15 : 7), 'c1', 'cabang-a'),
    _event('pt', 'PT bersama Coach Arga', _at(2, 15), 'c1', 'cabang-a'),
    for (final d in const [-1, -3, -6]) _event('pt', 'PT bersama Coach Arga', _at(d, 17), 'c1', 'cabang-a'),
  ];
  late final _books = <Map<String, dynamic>>[
    for (final e in _events.where((e) => e['kind'] == 'class'))
      for (final m in const ['m1', 'm2', 'm4', 'm5'].take((e['capacity'] as int) == 3 ? 3 : 2)) _book(e, m, 'class'),
    _book(_events[_events.length - 5], 'm2', 'pt'),
    _book(_events[_events.length - 4], 'demo', 'pt'),
    _book(_events[_events.length - 3], 'demo', 'pt')..['status'] = 'attended',
    _book(_events[_events.length - 2], 'm1', 'pt')
      ..['status'] = 'attended'
      ..['review'] = 'disputed'
      ..['review_note'] = 'Saya tidak datang hari itu, sudah kabari coach.',
    _book(_events.last, 'm2', 'pt')
      ..['status'] = 'attended'
      ..['review'] = 'confirmed'
      ..['rating'] = 5
      ..['rating_note'] = 'Penjelasannya mudah diikuti.',
    _book(_events.firstWhere((e) => e['name'] == 'Yoga' && DateTime.parse(e['start']).isAfter(now())), 'demo', 'class'),
  ];

  DateTime _at(int day, int h, [int m = 0]) => DateTime(_today.year, _today.month, _today.day + day, h, m);
  Map<String, dynamic> _event(
    String kind,
    String name,
    DateTime at,
    String? coach,
    String branch, {
    String? room,
    int capacity = 1,
    String? series,
    int minutes = 60,
  }) => {
    'id': uuid(),
    'kind': kind,
    'name': name,
    'branch_id': branch,
    'branch': _branch[branch],
    'room_id': room,
    'room': room == null ? null : rooms.firstWhere((r) => r['id'] == room)['name'],
    'trainer_id': coach,
    'trainer': _coach[coach],
    'start': at.toUtc().toIso8601String(),
    'ends': at.add(Duration(minutes: minutes)).toUtc().toIso8601String(),
    'capacity': capacity,
    'status': 'planned',
    'cancel_reason': null,
    'leave': false,
    'series_id': series,
  };

  /// Kelas penuh yang ditunggu member contoh. Selalu ada satu orang lain di depannya.
  final _waits = <String>{};
  List<Map> _waiting(Map e) => [
    if (e['kind'] == 'class' && _of(e).length >= e['capacity']) ...[
      {'id': 'm6', 'name': 'Lina Kartika', 'code': 'GM00007'},
      if (_waits.contains(e['id'])) {'id': 'demo', 'name': 'Rani Puspita', 'code': 'GM00001'},
    ],
  ];
  Map<String, dynamic> _book(Map e, String m, String? kind) => {
    'id': uuid(),
    'event': e['id'],
    'member_id': m,
    'name': _people[m] ?? 'Member',
    'code': 'GM00001',
    'status': 'booked',
    'quota_kind': kind,
    'review': null,
    'review_note': null,
    'rating': null,
    'rating_note': null,
  };

  DateTime _start(Map e) => DateTime.parse(e['start']).toLocal();
  Iterable<Map<String, dynamic>> _of(Map e) =>
      _books.where((b) => b['event'] == e['id'] && !['cancelled', 'moved'].contains(b['status']));
  Map<String, dynamic> _view(Map<String, dynamic> e) => {...e, 'taken': _of(e).length};
  Map<String, dynamic> _find(String id) => _events.firstWhere(
    (e) => e['id'] == id,
    orElse: () => throw ApiError('not_found', 'Jadwal tidak ditemukan.', 404),
  );
  Map<String, dynamic>? _mine(Map e) => _of(e).where((b) => b['member_id'] == 'demo').firstOrNull;
  bool _busy(DateTime a, DateTime b, bool Function(Map e) same, [Object? skip]) => _events.any(
    (e) =>
        e['id'] != skip &&
        e['status'] == 'planned' &&
        same(e) &&
        _start(e).isBefore(b) &&
        DateTime.parse(e['ends']).toLocal().isAfter(a),
  );
  DateTime _time(Map b) {
    final d = DateTime.parse(b['date']);
    final [h, m] = '${b['start']}'.split(':').map(int.parse).toList();
    return DateTime(d.year, d.month, d.day, h, m);
  }

  List<Map<String, dynamic>> upcoming() => [
    for (final e in _events)
      if (e['status'] == 'planned' && _start(e).isAfter(now()) && _mine(e) != null) _view(e),
  ]..sort((a, b) => '${a['start']}'.compareTo(b['start']));

  List<Map> _slots(String coach, String date) => [
    for (final h in _hours[coach] ?? const <Map>[])
      if (h['weekday'] == DateTime.parse(date).weekday - 1)
        for (var x = int.parse('${h['start']}'.split(':').first); x < int.parse('${h['end']}'.split(':').first); x++)
          if (_time({'date': date, 'start': '$x:00'}) case final t
              when t.isAfter(now()) && !_busy(t, t.add(const Duration(hours: 1)), (e) => e['trainer_id'] == coach))
            {'branch_id': h['branchId'], 'branch': h['branch'], 'start': '${'$x'.padLeft(2, '0')}:00'},
  ];

  String? _take(List<String> kinds) {
    final k = kinds.where((k) => quota[k]! > 0).firstOrNull;
    if (k == null) {
      throw ApiError(
        'no_quota',
        kinds.first == 'class' ? 'Kuota kelas habis.' : 'Kuota PT habis. Beli paket PT dulu.',
        409,
      );
    }
    quota[k] = quota[k]! - 1;
    return k;
  }

  Map<String, dynamic> _pt(Map b) {
    final t = _time(b);
    if (_busy(t, t.add(const Duration(hours: 1)), (e) => e['trainer_id'] == b['trainerId'])) {
      throw ApiError('clash', 'Coach sudah punya jadwal lain di jam itu.', 409);
    }
    final e = _event('pt', 'PT bersama ${_coach[b['trainerId']]}', t, b['trainerId'], b['branchId']);
    _events.add(e);
    return e;
  }

  // ---- konfirmasi sesi PT
  Map<String, dynamic> _session(Map b) {
    final e = _find(b['event']);
    return {...e, ...b, 'name': e['name'], 'member': b['name'], 'marked_by': 'Coach Arga'};
  }

  Iterable<Map<String, dynamic>> get _attended =>
      _books.where((b) => b['status'] == 'attended' && _find(b['event'])['kind'] == 'pt');
  List<Map> toConfirm() => [
    for (final b in _attended)
      if (b['member_id'] == 'demo' && b['review'] == null) _session(b),
  ];
  Object? _sessionAnswer(String method, List<String> p, Map b, String role) {
    switch ((method, p)) {
      case ('GET', ['sessions', 'review']):
        return [
          for (final x in _attended)
            if (x['review'] == 'disputed') _session(x),
        ];
      case ('POST', ['sessions', final id, 'decide']):
        final k = _books.firstWhere((x) => x['id'] == id)..['review'] = b['approve'] == true ? 'approved' : 'rejected';
        if (b['approve'] != true) {
          k['status'] = 'cancelled';
          _find(k['event'])['status'] = 'cancelled';
        }
        return {'ok': true, 'returned': b['approve'] != true};
      case ('POST', ['my', 'sessions', final id]):
        _books.firstWhere((x) => x['id'] == id)
          ..['review'] = b['ok'] == true ? 'confirmed' : 'disputed'
          ..['review_note'] = b['ok'] == true ? null : b['note']
          ..['rating'] = b['rating']
          ..['rating_note'] = b['ok'] == true ? b['note'] : null;
        return {'ok': true};
      case ('GET', ['ratings']):
        final l = _attended.where((x) => x['rating'] != null).toList();
        return {
          'days': 90,
          'coaches': [
            // Coach melihat angka yang hanya berubah per lima penilaian.
            if (role == 'trainer')
              {'id': 'c1', 'name': 'Coach Arga', 'n': 15, 'avg': 4.7}
            else if (l.isNotEmpty)
              {
                'id': 'c1',
                'name': 'Coach Arga',
                'n': l.length,
                'avg': l.fold<num>(0, (a, x) => a + x['rating']) / l.length,
              },
          ],
          'latest': [
            if (role != 'trainer')
              for (final x in l) _session(x),
          ],
        };
    }
    return null;
  }

  // ---- cuti
  late final _leaves = <Map<String, dynamic>>[
    _leave('c2', 'Coach Nia', _at(9, 0), _at(11, 0), 'Acara keluarga'),
    _leave('s1', 'Dewi Lestari', _at(5, 0), _at(6, 0), 'Keperluan keluarga'),
    _leave('c1', 'Coach Arga', _at(-20, 0), _at(-19, 0), 'Sakit')..['status'] = 'approved',
  ];
  Map<String, dynamic> _leave(String id, String name, DateTime a, DateTime b, String why, {bool full = true}) => {
    'id': uuid(),
    'account_id': id,
    'name': name,
    'role': id.startsWith('c') ? 'trainer' : 'admin',
    'start': a.toUtc().toIso8601String(),
    'ends': b.toUtc().toIso8601String(),
    'full_day': full,
    'reason': why,
    'status': 'pending',
    'note': null,
    'plan': <Map>[],
    'branches': [if (id == 'c2') ..._branch.values else 'Cabang A'],
  };
  List<Map<String, dynamic>> _hit(Object id, String a, String b) => [
    for (final e in _events)
      if (e['trainer_id'] == id &&
          e['status'] == 'planned' &&
          e['kind'] != 'block' &&
          _start(e).isAfter(now()) &&
          _start(e).isBefore(DateTime.parse(b).toLocal()) &&
          DateTime.parse(e['ends']).isAfter(DateTime.parse(a)))
        {
          ..._view(e),
          'coaches': [
            for (final c in _coach.entries)
              if (c.key != id &&
                  !_busy(_start(e), DateTime.parse(e['ends']).toLocal(), (x) => x['trainer_id'] == c.key))
                {'id': c.key, 'name': c.value, 'inside': c.key == 'c1'},
          ],
        },
  ]..sort((a, b) => '${a['start']}'.compareTo(b['start']));

  (DateTime, DateTime) _span(Map b) => b['start'] == null
      ? (
          _time({'date': b['from'], 'start': '0:0'}),
          _time({'date': b['to'], 'start': '0:0'}).add(const Duration(days: 1)),
        )
      : (_time({'date': b['from'], 'start': b['start']}), _time({'date': b['from'], 'start': b['end']}));

  Object? _leaveAnswer(String method, List<String> p, Map b, String role) {
    final me = role == 'trainer' ? 'c1' : 's1', own = role == 'owner';
    switch ((method, p)) {
      case ('GET', ['my', 'leaves']):
        return _leaves.where((x) => x['account_id'] == me).toList().reversed.toList();
      case ('POST', ['my', 'leaves', 'check']):
        final (x, y) = _span(b);
        if (!y.isAfter(now())) throw ApiError('past', 'Waktu cuti sudah lewat.', 422);
        return {'events': _hit(me, x.toUtc().toIso8601String(), y.toUtc().toIso8601String())};
      case ('POST', ['my', 'leaves']):
        final (x, y) = _span(b);
        final l = _leave(me, _coach[me] ?? 'Dewi Lestari', x, y, b['reason'], full: b['start'] == null)
          ..['plan'] = b['plan'] ?? <Map>[];
        _leaves.add(l);
        return {'id': l['id'], 'status': 'pending'};
      case ('GET', ['leaves', 'pending']) when own:
        return [
          for (final x in _leaves)
            if (x['status'] == 'pending') {...x, 'events': _hit(x['account_id'], x['start'], x['ends'])},
        ];
      case ('GET', ['leaves']) when own:
        return _leaves.where((x) => x['status'] != 'pending').toList();
      case ('POST', ['leaves', final id, 'cancel']):
        _leaves.firstWhere((x) => x['id'] == id)['status'] = 'cancelled';
        for (final e in _events.where((e) => e['leave_id'] == id)) {
          e['status'] = 'cancelled';
        }
        return {'ok': true};
      case ('POST', ['leaves', final id, 'decide']) when own:
        final l = _leaves.firstWhere((x) => x['id'] == id);
        if (b['approve'] != true) {
          l
            ..['status'] = 'rejected'
            ..['note'] = b['note'];
          return {'ok': true, 'changed': 0, 'warnings': []};
        }
        for (final x in b['plan'] as List? ?? const []) {
          x['action'] == 'cancel'
              ? answer('POST', '/events/${x['eventId']}/cancel', {'reason': 'Coach sedang cuti.'}, role)
              : answer('PATCH', '/events/${x['eventId']}', {...x as Map}, role);
        }
        l['status'] = 'approved';
        if (l['role'] == 'trainer') {
          final a = DateTime.parse(l['start']).toLocal(), z = DateTime.parse(l['ends']).toLocal();
          _events.add(
            _event('block', 'Cuti', a, l['account_id'], 'cabang-a', minutes: z.difference(a).inMinutes)
              ..['leave'] = true
              ..['leave_id'] = id,
          );
        }
        return {'ok': true, 'changed': 0, 'warnings': []};
    }
    return null;
  }

  static const _rules = {
    'cancelHours': 5,
    'swapLeft': 2,
    'swapPerMonth': 2,
    'aheadDays': 30,
    'minutes': 60,
    'classQuota': true,
    'returnDays': 30,
  };
  bool _free(Map e) => _start(e).difference(now()).inMinutes >= 300;

  /// Null bila alamatnya bukan milik kalender.
  Object? answer(String method, String path, Map b, String role) {
    final u = Uri.parse(path), p = u.pathSegments, q = u.queryParameters;
    if (_sessionAnswer(method, p, b, role) case final r?) return r;
    if (_leaveAnswer(method, p, b, role) case final r?) return r;
    List<Map<String, dynamic>> range(bool Function(Map e) ok) => [
      for (final e in _events)
        if (e['status'] == 'planned' &&
            ok(e) &&
            isoDay(e['leave'] == true ? DateTime.parse(e['ends']).toLocal() : _start(e)).compareTo(q['from']!) >= 0 &&
            isoDay(_start(e)).compareTo(q['to']!) <= 0)
          _view(e),
    ]..sort((a, b) => '${a['start']}'.compareTo(b['start']));
    switch ((method, p)) {
      case ('GET', ['calendar']):
        return range(
          (e) =>
              (role != 'trainer' || e['trainer_id'] == 'c1') &&
              (role != 'admin' || e['branch_id'] == 'cabang-a') &&
              (q['branchId'] == null || e['branch_id'] == q['branchId']),
        );
      case ('GET', ['my', 'calendar']):
        return {
          'rules': _rules,
          'events': [
            for (final e in range((e) => e['kind'] == 'class' || _mine(e) != null))
              {
                ...e,
                'waiting': _waiting(e).length,
                'place': _waits.contains(e['id']) ? 2 : null,
                'booking': switch (_mine(e)) {
                  final k? => {'id': k['id'], 'status': k['status'], 'quota': k['quota_kind'], 'free': _free(e)},
                  null => null,
                },
              },
          ],
        };
      case ('POST', ['my', 'bookings']):
        final e = _find(b['eventId']);
        if (_of(e).length >= e['capacity']) throw ApiError('full', 'Kelas ini sudah penuh. Pilih jadwal lain.', 409);
        final k = _book(e, 'demo', _take(['class']));
        _books.add(k);
        return {'id': k['id']};
      case ('POST', ['my', 'waitlist']):
        _waits.add(b['eventId']);
        return {'ok': true};
      case ('DELETE', ['my', 'waitlist', final id]):
        _waits.remove(id);
        return {'ok': true};
      case ('POST', ['my', 'pt']):
        final kind = _take(['free', 'pt']), e = _pt(b), k = _book(e, 'demo', kind);
        _books.add(k);
        return {'id': k['id'], 'eventId': e['id'], 'warnings': []};
      case ('POST', ['my', 'bookings', final id, final what]):
        final k = _books.firstWhere((x) => x['id'] == id), e = _find(k['event']), back = _free(e);
        if (what == 'move') {
          if (!back) throw ApiError('late', 'Tukar hari paling lambat 5 jam sebelum jadwal.', 409);
          k['status'] = 'moved';
          final to = b['eventId'] == null ? _pt(b) : _find(b['eventId']), n = _book(to, 'demo', k['quota_kind']);
          _books.add(n);
          if (e['kind'] == 'pt') e['status'] = 'cancelled';
          return {'id': n['id'], 'left': 1};
        }
        k['status'] = 'cancelled';
        if (e['kind'] == 'pt') e['status'] = 'cancelled';
        if (back) quota[k['quota_kind']] = quota[k['quota_kind']]! + 1;
        return {'ok': true, 'returned': back};
      case ('GET', ['trainers']):
        return [
          for (final c in _coach.entries) {'id': c.key, 'name': c.value, 'hours': _hours[c.key]},
        ];
      case ('GET', ['trainers', final id, 'slots']):
        return _slots(id, q['date']!);
      case ('PUT', ['trainers', final id, 'hours']):
        _hours[id] = [
          for (final h in b['hours']) {...h as Map, 'branch': _branch[h['branchId']]},
        ];
        return {'ok': true};
      case ('GET', ['rooms']):
        return [
          for (final r in rooms)
            if (role == 'owner' || r['branch_id'] == 'cabang-a') r,
        ];
      case ('POST', ['rooms']):
        final r = {
          'id': uuid(),
          'branch_id': b['branchId'],
          'branch': _branch[b['branchId']],
          'name': b['name'],
          'active': true,
        };
        rooms.add(r.cast<String, Object>());
        return r;
      case ('PATCH', ['rooms', final id]):
        return rooms.firstWhere((r) => r['id'] == id)..addAll(b.cast<String, Object>());
      case ('POST', ['events']):
        final first = _time(b),
            clash = <String>[],
            out = <Map<String, dynamic>>[],
            long = Duration(minutes: b['minutes']);
        if (b['kind'] == 'class' && b['trainerId'] == null) {
          throw ApiError('no_trainer', 'Pilih instruktur kelas.', 422);
        }
        if (first.isBefore(now())) throw ApiError('past', 'Jadwal tidak bisa dibuat di waktu yang sudah lewat.', 422);
        for (var w = 0; w < (b['weeks'] ?? 1); w++) {
          final t = DateTime(first.year, first.month, first.day + w * 7, first.hour, first.minute);
          _busy(
                t,
                t.add(long),
                (e) =>
                    e['trainer_id'] != null && e['trainer_id'] == b['trainerId'] ||
                    e['room_id'] != null && e['room_id'] == b['roomId'],
              )
              ? clash.add(isoDay(t))
              : out.add(
                  _event(
                    b['kind'],
                    b['name'],
                    t,
                    b['trainerId'],
                    b['branchId'],
                    room: b['roomId'],
                    capacity: b['capacity'] ?? 1,
                    minutes: b['minutes'],
                    series: (b['weeks'] ?? 1) > 1 ? 'seri-${b['name']}' : null,
                  ),
                );
        }
        if (clash.isNotEmpty && (b['skip'] != true || out.isEmpty)) {
          throw ApiError('clash', 'Coach atau ruang sudah terisi di ${clash.map(tglIso).join(', ')}.', 409);
        }
        _events.addAll(out);
        return {
          'ids': [for (final e in out) e['id']],
          'skipped': clash,
          'warnings': [],
        };
      case ('GET', ['events', final id]):
        final e = _find(id);
        return {
          ..._view(e),
          'waiting': _waiting(e),
          'people': [
            for (final x in _of(e)) {...x, 'late': !_free(e)},
          ],
        };
      case ('PATCH', ['events', final id]):
        final e = _find(id),
            old = _start(e),
            long = b['minutes'] ?? DateTime.parse(e['ends']).difference(DateTime.parse(e['start'])).inMinutes;
        final t = _time({'date': b['date'] ?? isoDay(old), 'start': b['start'] ?? jam(old).replaceAll('.', ':')});
        final coach = b['trainerId'] ?? e['trainer_id'];
        if (_busy(t, t.add(Duration(minutes: long)), (x) => x['trainer_id'] == coach, id)) {
          throw ApiError('clash', 'Coach sudah punya jadwal lain di jam itu.', 409);
        }
        e
          ..['start'] = t.toUtc().toIso8601String()
          ..['ends'] = t.add(Duration(minutes: long)).toUtc().toIso8601String()
          ..['name'] = b['name'] ?? e['name']
          ..['capacity'] = b['capacity'] ?? e['capacity']
          ..['trainer_id'] = coach
          ..['trainer'] = _coach[coach];
        if (b.containsKey('roomId')) {
          e['room_id'] = b['roomId'];
          e['room'] = rooms.where((r) => r['id'] == b['roomId']).firstOrNull?['name'];
        }
        return {'ok': true, 'told': _of(e).length, 'released': 0, 'warnings': []};
      case ('POST', ['events', final id, 'cancel']):
        final e = _find(id),
            all = b['series'] == true
                ? _events.where((x) => x['series_id'] == e['series_id'] && !_start(x).isBefore(_start(e))).toList()
                : [e];
        for (final x in all) {
          x['status'] = 'cancelled';
          x['cancel_reason'] = b['reason'];
        }
        return {'ok': true, 'cancelled': all.length, 'people': 0};
      case ('POST', ['events', final id, 'bookings']):
        final e = _find(id);
        if (_of(e).any((k) => k['member_id'] == b['memberId'])) {
          throw ApiError('clash', 'Member sudah punya jadwal lain di jam itu.', 409);
        }
        _books.add(_book(e, b['memberId'], 'class'));
        return {'id': _books.last['id']};
      case ('POST', ['bookings', final id, 'cancel']):
        final k = _books.firstWhere((x) => x['id'] == id)..['status'] = 'cancelled', e = _find(k['event']);
        if (e['kind'] == 'pt') e['status'] = 'cancelled';
        return {'ok': true, 'returned': b['giveBack']};
      case ('POST', ['bookings', final id, 'mark']):
        _books.firstWhere((x) => x['id'] == id)['status'] = b['status'];
        return {'ok': true};
      case ('POST', ['members', final id, 'pt']):
        final e = _pt(b);
        _books.add(_book(e, id, 'pt'));
        return {'id': _books.last['id'], 'eventId': e['id'], 'warnings': []};
    }
    return null;
  }
}
