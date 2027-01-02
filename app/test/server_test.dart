@Tags(['server'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/calendar/common.dart';
import 'package:gym_app/core/api.dart';
import 'package:gym_app/core/state.dart';
import 'package:gym_app/core/store.dart';
import 'package:gym_app/core/util.dart';
import 'package:gym_app/staff/leave.dart';
import 'package:gym_app/nutrition/logic.dart';
import 'package:gym_app/screens/notices.dart';
import 'package:gym_app/staff/manage.dart';
import 'package:gym_app/training/models.dart';
import 'package:gym_app/training/quiz.dart';

/// Aplikasi dengan backend asli. Jalankan `npm run dev` dulu, lalu isi SERVER=http://127.0.0.1:3900.
void main() {
  final url = Platform.environment['SERVER'];
  test('login pertama, ganti password, tagihan, dan sinkronisasi dua ponsel', () async {
    HttpOverrides.global = null;
    final guest = HttpApi(url!), g = await guest.call('GET', '/gyms/contoh/branches');
    final reg = '0813${DateTime.now().millisecondsSinceEpoch % 100000000}'.padRight(12, '0');
    Future<dynamic> register(Map<String, dynamic> x) => guest.call('POST', '/register', {
      'gym': 'contoh',
      'name': 'Calon Member',
      'phone': reg,
      'email': 'calon@contoh.id',
      'sex': 'L',
      'branchId': g['branches'][0]['id'],
      'privacyAccepted': true,
      'consents': {'promo': false},
      ...x,
    });
    await expectLater(register({'born': '2012-05-05'}), throwsA(isA<ApiError>()));
    await register({'born': '2012-05-05', 'guardianName': 'Ibu Sari'});
    final adm = HttpApi(url), lib = Library.parse(File('assets/gerakan.json').readAsStringSync());
    adm.token = (await adm.call('POST', '/login', {
      'gym': 'contoh',
      'username': 'dewi.admin',
      'password': 'contoh-password',
    }))['token'];
    final branch = (await adm.call('GET', '/me'))['branches'][0]['id'];
    final pkg = (await adm.call('GET', '/packages')).firstWhere((p) => p['name'] == 'Membership Bulanan');
    final phone = '0812${DateTime.now().millisecondsSinceEpoch % 100000000}'.padRight(12, '0');
    final m = await adm.call('POST', '/members', {
      'name': 'Uji Aplikasi',
      'phone': phone,
      'branchId': branch,
      'privacyAccepted': true,
    });
    final inv = await adm.call('POST', '/members/${m['id']}/invoices', {'packageId': pkg['id']});
    await adm.call('POST', '/invoices/${inv['id']}/payments', {'amount': 350000, 'method': 'cash', 'key': uuid()});
    final l = await adm.call('POST', '/members/${m['id']}/login');
    AppState phoneOf() =>
        AppState(api: HttpApi(url), disk: MemoryDisk(), vault: MemoryVault(), library: lib, gym: 'contoh');

    final a = phoneOf();
    await expectLater(a.login('contoh', l['username'], 'salah-password'), throwsA(isA<ApiError>()));
    await a.login('contoh', l['username'], l['temporaryPassword']);
    expect(a.phase, Phase.changePassword);
    await a.changePassword(l['temporaryPassword'], 'password-baru-uji');
    expect(a.phase, Phase.ready);
    expect(a.membership['active'], true);
    expect((await a.api.call('PUT', '/my/push-token', {'token': 'token-uji-ponsel-a-0123456789:x'}))['ok'], true);
    await adm.call('PUT', '/branches/$branch/equipment', {'equipment': 'Leg press', 'status': 'perbaikan'});
    await adm.call('POST', '/visits/scan', {'branchId': branch, 'token': (await a.api.call('GET', '/my/qr'))['token']});
    await a.refresh();
    expect(a.unavailable, {'Leg press'});
    expect(a.openVisit, isNotNull);
    expect([a.rewards!['points'], a.rewards!['streak']['weeks']], [20, 1]);
    expect(a.rewards!['referral']['code'], matches(r'^[A-Z]+[A-Z2-9]{4}$'));

    // Semua jenis catatan diterima server dengan bentuk yang dikirim aplikasi.
    await a.setConsent('health', true);
    a.startWorkout(
      a.coach.start('Uji', [
        RoutineItem('Lat pulldown', 3, 10),
        RoutineItem('Plank', 2, 30),
        RoutineItem('Treadmill', 1, 20),
      ]),
    );
    for (final x in a.active!.items) {
      x.note = 'Catatan';
      for (final r in x.sets) {
        r
          ..rir = 2
          ..done = true;
      }
    }
    a.active!.items.first.sets.insert(0, SetRow(type: 'P', kg: 10, reps: 10, done: true));
    expect(await a.finishWorkout(), isNotNull);
    for (final r in a.coach.composePlan(days: 3, minutes: 45)) {
      await a.put('routine', r.id, r.toJson());
    }
    await a.setPrefs({
      'goal': 'kuat',
      'level': 2,
      'heightCm': 165.5,
      'injury': ['lutut'],
      'rir': true,
      'restCompound': 90,
      'plan': Plan(start: DateTime(2027, 1, 4), weeks: 6).toJson(),
    });
    final quiz = QuizAnswers();
    await a.setPrefs({
      'welcomed': true,
      'targetKg': 62.5,
      'quiz': {
        'on': isoDay(now()),
        'goal': 'pulih',
        'obstacle': quiz.obstacle,
        'cardio': quiz.cardio,
        'time': quiz.time,
        'days': quiz.days,
        'minutes': quiz.minutes,
        'priority': 'Perut',
      },
    });
    expect((QuizAnswers()..goal = 'pulih').programIn(a.packages)!['name'], 'Pemula 4 Minggu');
    expect(a.notices.map((n) => n['title']), containsAll(['Pembayaran lunas', 'Tagihan baru']));
    await a.readNotices();
    await a.refresh();
    expect(a.unread, 0);
    await a.setPrefs({'remind': remindFromQuiz('malam', a.prefs.remind)});
    // Foto: terenkripsi di server, lalu muncul di ponsel kedua.
    await adm.call('PATCH', '/members/${m['id']}', {'born': '1995-03-02'});
    await a.setConsent('photo', true);
    await a.photoStore!.setPin('482915');
    final shot = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, ...List.filled(5000, 9)]);
    await a.photoStore!.add(dayOf(now()), 'depan', shot);
    await a.photoStore!.sync();
    expect([a.photoStore!.problem, (await a.photoStore!.unsent()).length], [null, 0]);
    await a.toggle('favorites', 'Plank');
    await a.put('exercise', uuid(), {
      'name': 'Gerakan saya',
      'equipment': 'Dumbbell',
      'muscle': 'Dada',
      'pattern': 'bench',
      'startKg': 7.5,
    });
    final mid = uuid();
    await a.put('measure', mid, Measure(mid, DateTime(2027, 1, 4), {'weight': 68.5, 'waist': 80}).toJson());
    expect(a.foods.length, greaterThan(50));
    final day = DateTime(2027, 1, 4), rice = searchFoods(a.foods, 'nasi').first;
    await a.saveEntry(
      Entry(id: uuid(), on: day, meal: 'Siang', name: rice.name, serving: rice.serving, qty: 1.5, per: rice.per),
    );
    await a.setWater(day, 4);
    await a.setPrefs({
      'nutrition': calcTarget(sex: 'P', age: 30, kg: 68, cm: 165, goal: 'kuat', days: 3).target.toJson(),
    });
    await a.syncNow();
    expect(a.store!.failed.map((d) => '${d.kind}: ${d.error}'), isEmpty);
    expect(a.store!.pending, 0);
    await a.api.call('PUT', '/my/visits/${a.openVisit!['id']}/condition', {
      'phase': 'in',
      'energy': 4,
      'sleepHours': 7,
      'weightKg': 68.5,
      'pain': 'bahu',
    });
    await a.api.call('POST', '/my/invoices', {'packageId': pkg['id'], 'qty': 3});

    await a.setConsent('scan_ai', true);
    final photo = base64Encode([0xff, 0xd8, 0xff, 0xe0, ...List.filled(200, 7)]);
    final r = await a.api.call('POST', '/my/food-scan', {'image': photo});
    expect(r['items'].map((x) => x['name']), ['Nasi putih', 'Sambal matah']);
    expect(r['scan'], {'used': 1, 'limit': 10});

    final b = phoneOf();
    await b.login('contoh', l['username'], 'password-baru-uji');
    await b.syncNow();
    expect(b.workouts.single.items.first.sets.length, 4);
    expect(b.routines.length, 3);
    expect(b.prefs.plan!.weeks, 6);
    await b.photoStore!.sync();
    expect(await b.photos.read((await b.photoStore!.list()).single), shot);
    await b.setConsent('photo', false);
    expect(await b.photoStore!.list(), isEmpty);
    await a.refresh();
    expect(await a.photoStore!.list(), isEmpty);
    expect([b.prefs.remind.workout, b.prefs.remind.due], ['18:00', true]);
    expect([b.prefs.welcomed, b.prefs.targetKg], [true, 62.5]);
    expect(b.prefs.quizOn, isNotNull);
    expect(b.entriesOn(day).single.total.kcal, rice.per.kcal * 1.5);
    expect(b.waterOn(day), 4);
    expect(b.prefs.target!.macro.protein, 110);
    expect(b.coach.find('Gerakan saya')!.startKg, 7.5);
    expect(b.measures.single.values['waist'], 80);
    expect(b.invoices.where((i) => i['status'] == 'open').single['amount'], 1050000);
    expect(b.openVisit!['condition']['in']['energy'], 4);

    // Rutinitas dikirim lewat kode, lengkap dengan gerakan sendiri yang dipakai. Catatan beban tidak ikut.
    final sent = Routine(
      id: uuid(),
      name: 'Kiriman',
      items: [RoutineItem('Gerakan saya', 3, 10, 60), RoutineItem('Plank', 2, 30)],
    );
    await a.put('routine', sent.id, sent.toJson());
    final code = await a.shareRoutine(sent);
    expect(await a.shareRoutine(sent), code, reason: 'kirim ulang memakai kode yang sama');
    await expectLater(a.shareRoutine(Routine(id: uuid(), name: 'Belum ada', items: [])), throwsA(isA<ApiError>()));
    final got = await b.readShare('${code.substring(0, 5).toLowerCase()}-${code.substring(5)}');
    expect([got['by'], got['mine'], got['items'][0]['rest']], ['Uji', true, 60]);
    expect(got['exercises'], [
      {'name': 'Gerakan saya', 'equipment': 'Dumbbell', 'muscle': 'Dada', 'pattern': 'bench'},
    ]);
    await b.addShared(got);
    expect(b.routines.singleWhere((r) => r.folder == AppState.sharedFolder).items.length, 2);
    await a.stopShare(code);
    await expectLater(b.readShare(code), throwsA(isA<ApiError>()));

    // A mencatat saat offline, lalu izin dicabut di B. Tidak ada data kesehatan yang tertinggal di A.
    await a.setPrefs({'heightCm': 170, 'level': 3});
    await a.put('measure', uuid(), {'on': '2027-01-05', 'weight': 67});
    await b.setConsent('health', false);
    await b.toggle('favorites', 'Lat pulldown');
    await b.syncNow();
    await a.syncNow();
    expect(a.consent('health'), false);
    expect(a.store!.unsaved, 0);
    expect(a.prefs.j['level'], 3, reason: 'pengaturan lain tetap tersimpan');
    expect(a.prefs.j['favorites'], ['Plank', 'Lat pulldown']);
    expect(a.measures, isEmpty);
    expect(a.entriesOn(day), isEmpty);
    expect(a.prefs.target, isNull);
    expect(a.prefs.heightCm, isNull);
    expect(a.prefs.goal, 'kuat');
    // Lupa password: kode WhatsApp dicetak backend contoh ke log-nya.
    final log = Platform.environment['SERVER_LOG'];
    if (log != null) {
      final c = phoneOf();
      await c.requestCode('contoh', phone);
      await c.requestCode('contoh', phone); // ditolak diam-diam, kode pertama tetap berlaku
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final line = File(log).readAsLinesSync().lastWhere((x) => x.startsWith('KODE')), code = line.split(' ').last;
      await expectLater(c.loginWithCode('contoh', phone, 'abcdef', 'x' * 12), throwsA(isA<ApiError>()));
      expect(await c.loginWithCode('contoh', phone, code, 'password-baru-uji'), l['username']);
      expect(c.phase, Phase.ready);
      await a.refresh();
      expect(a.phase, Phase.login, reason: 'ponsel lain keluar setelah password baru dibuat');
    }
    a.dispose();
    b.dispose();
  }, skip: url == null ? 'SERVER belum diisi' : false);

  test('admin, coach, dan pemilik memakai backend asli', () async {
    HttpOverrides.global = null;
    final lib = Library.parse(File('assets/gerakan.json').readAsStringSync());
    Future<AppState> login(String user, String password, [MemoryDisk? disk]) async {
      final s = AppState(
        api: HttpApi(url!),
        disk: disk ?? MemoryDisk(),
        vault: MemoryVault(),
        library: lib,
        gym: 'contoh',
      );
      await s.login('contoh', user, password);
      return s;
    }

    final adm = await login('dewi.admin', 'contoh-password'), own = await login('pemilik', 'contoh-password');
    final tr = await login('coach.arga', 'contoh-password');
    expect([adm.phase, own.phase, tr.phase], List.filled(3, Phase.staff));
    expect(own.branches.length, greaterThan(1));

    // Semua alamat yang dibuka layar staf ada di server untuk peran itu.
    const both = ['summary', 'registrations?offset=0', 'invoices?status=paid', 'expiring', 'members?q=a', 'packages'];
    for (final (s, l) in [
      (adm, [...both, 'equipment', 'coaches']),
      (own, [...both, 'equipment', 'coaches', 'report?days=90', 'refunds', 'staff']),
      (tr, ['coach/members', 'equipment']),
    ]) {
      for (final p in l) {
        await s.ask('GET', '/$p');
      }
    }
    final rules = (own.me['gym']['rules'] as Map).cast<String, dynamic>();
    for (final k in staffRules) {
      expect(rules.containsKey(k), true, reason: k);
    }
    expect((await own.ask('PATCH', '/rules', {'radius': rules['radius']}))['radius'], rules['radius']);

    final m = await adm.ask('POST', '/members', {
      'name': 'Uji Coach',
      'phone': '0814${DateTime.now().millisecondsSinceEpoch % 100000000}'.padRight(12, '0'),
      'branchId': adm.branches.first['id'],
      'born': '1998-05-12',
      'privacyAccepted': true,
      'consents': {'health': true},
      'health': {'heightCm': 165, 'injury': 'lutut'},
    });
    final pkg = (await adm.ask('GET', '/packages')).firstWhere((p) => p['kind'] == 'membership');
    final inv = await adm.ask('POST', '/members/${m['id']}/invoices', {
      'packageId': pkg['id'],
      'qty': 1,
      'upgrade': false,
    });
    final pay = await adm.ask('POST', '/invoices/${inv['id']}/payments', {
      'amount': inv['amount'],
      'method': 'cash',
      'key': uuid(),
    });
    expect(pay['invoice']['status'], 'paid');
    await adm.ask('PUT', '/members/${m['id']}/coach', {'coachId': (await adm.ask('GET', '/coaches'))[0]['id']});
    final d = await adm.ask('GET', '/members/${m['id']}');
    expect([d['coach']['name'], d['membership']['active']], ['Coach Arga', true]);

    final l = await adm.ask('POST', '/members/${m['id']}/login');
    final phone = await login(l['username'], l['temporaryPassword']);
    await phone.changePassword(l['temporaryPassword'], 'password-baru-uji');
    expect((await tr.trainingOf(m['id']))['allowed'], false);
    await phone.setConsent('trainer', true);

    // Bentuk rutinitas dan latihan dari aplikasi diterima server, lalu sampai di ponsel member.
    final v = tr.view(await tr.trainingOf(m['id']));
    for (final r in v.coach.composePlan(days: 3, minutes: 45)) {
      await tr.ask('PUT', '/coach/members/${v.id}/routines/${r.id}', r.toJson());
    }
    tr.startSession(tr.coach.start('Sesi bersama', [RoutineItem('Lat pulldown', 3, 10)]));
    for (final x in tr.active!.items.first.sets) {
      x
        ..kg = 20
        ..done = true;
    }
    expect(await tr.finishWorkout(), isNotNull);
    expect([tr.active, tr.trainee, tr.coach.workouts.length], [null, null, 1]);
    await phone.refresh();
    expect([phone.routines.length, phone.routines.first.folder], [3, 'Coach']);
    expect(phone.workouts.single.coach, 'Coach Arga');
    expect(phone.my['coach']['name'], 'Coach Arga');

    // Absensi: di luar radius meminta alasan, lalu diperiksa pemilik.
    final home = tr.branches.first['id'], jpeg = base64Encode([0xff, 0xd8, 0xff, 0xe0, ...List.filled(200, 7)]);
    await own.ask('PUT', '/branches/$home/point', {'lat': -6.2, 'lon': 106.8, 'accuracy': 9, 'mocked': false});
    expect((await own.ask('GET', '/branches/points') as List).firstWhere((x) => x['id'] == home)['lat'], -6.2);
    Map<String, dynamic> absen(double lat, [String? reason]) => {
      'branchId': home,
      'fix': {'lat': lat, 'lon': 106.8, 'accuracy': 12.5, 'mocked': false},
      'image': jpeg,
      'reason': ?reason,
    };
    await expectLater(
      tr.ask('POST', '/my/attendance/in', absen(-6.3)),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'need_reason')),
    );
    final a = await tr.ask('POST', '/my/attendance/in', absen(-6.3, 'Antar member ke klinik'));
    expect((await tr.ask('GET', '/my/attendance'))['open']['id'], a['id']);
    await tr.ask('POST', '/my/attendance/out', absen(-6.2));
    expect((await own.ask('GET', '/attendance/pending') as List).any((x) => x['id'] == a['id']), true);
    expect((await own.ask('GET', '/attendance/${a['id']}/photo/in'))['image'], jpeg);
    await own.ask('POST', '/attendance/${a['id']}/decide', {'approve': true});
    final done = (await own.ask(
      'GET',
      '/attendance?${rangeQuery(addDays(now(), -1), addDays(now(), 1))}',
    )).firstWhere((x) => x['id'] == a['id']);
    expect(
      [done['status'], done['in_flags'], done['photos']],
      [
        'approved',
        ['outside'],
        ['in', 'out'],
      ],
    );

    // Kalender: jam kerja, ruang, kelas, lalu member memesan dan menukar.
    final hari = rangeQuery(addDays(now(), -1), addDays(now(), 40)), branch = adm.branches.first['id'];
    final coach = (await adm.ask('GET', '/trainers')).firstWhere((x) => x['name'] == 'Coach Arga');
    await adm.ask('PUT', '/trainers/${coach['id']}/hours', {
      'hours': [
        for (var i = 0; i < 7; i++) {'weekday': i, 'branchId': branch, 'start': '08:00', 'end': '12:00'},
      ],
    });
    final room = await adm.ask('POST', '/rooms', {'branchId': branch, 'name': 'Studio ${uuid().substring(0, 6)}'});
    final c = await adm.ask('POST', '/events', {
      'kind': 'class',
      'name': 'Yoga',
      'branchId': branch,
      'roomId': room['id'],
      'trainerId': coach['id'],
      'date': isoDay(addDays(now(), 3)),
      'start': '18:00',
      'minutes': 60,
      'capacity': 10,
      'weeks': 2,
      'skip': true,
    });
    expect((c['ids'] as List).length, 2);
    final b = await phone.ask('POST', '/my/bookings', {'eventId': c['ids'][0]});
    await phone.ask('POST', '/my/bookings/${b['id']}/move', {'eventId': c['ids'][1]});
    final date = isoDay(addDays(now(), 4)), free = await phone.ask('GET', '/trainers/${coach['id']}/slots?date=$date');
    await phone.ask('POST', '/my/pt', {
      'trainerId': coach['id'],
      'branchId': free[0]['branch_id'],
      'date': date,
      'start': free[0]['start'],
    });
    await phone.refreshMy();
    expect([for (final x in phone.schedule) x['kind']], ['pt', 'class']);
    final cal = await phone.ask('GET', '/my/calendar?$hari');
    expect((cal['events'] as List).where((x) => x['booking'] != null).length, 2);
    expect(cal['rules'].keys, containsAll(['cancelHours', 'swapLeft', 'swapPerMonth', 'aheadDays', 'classQuota']));
    expect((await tr.ask('GET', '/calendar?$hari') as List).length, greaterThanOrEqualTo(3));
    expect((await adm.ask('GET', '/events/${c['ids'][1]}'))['people'].single['name'], 'Uji Coach');

    // Cuti: kelas yang bentrok dibatalkan saat pemilik menyetujui, lalu waktunya tertutup.
    final off = {'from': isoDay(addDays(now(), 10)), 'to': isoDay(addDays(now(), 10))};
    final hit = (await tr.ask('POST', '/my/leaves/check', off))['events'] as List;
    expect((hit.single['name'], hit.single['taken'], hit.single['coaches'] is List), ('Yoga', 1, true));
    final plan = [
      {'eventId': hit.single['id'], 'action': 'cancel'},
    ];
    final cuti = await tr.ask('POST', '/my/leaves', {...off, 'reason': 'Acara keluarga', 'plan': plan});
    final wait = (await own.ask('GET', '/leaves/pending') as List).firstWhere((x) => x['id'] == cuti['id']);
    expect([leaveText(wait), wait['plan']], [hariTgl(addDays(now(), 10)), plan]);
    await own.ask('POST', '/leaves/${cuti['id']}/decide', {'approve': true, 'plan': plan});
    expect((await adm.ask('GET', '/calendar?$hari') as List).where((x) => x['leave'] == true).length, 1);
    await tr.ask('POST', '/leaves/${cuti['id']}/cancel');
    expect((await tr.ask('GET', '/my/leaves') as List).first['status'], 'cancelled');

    // Daftar tunggu: kelas yang masih punya tempat langsung dipesan saja.
    final kelas = (cal['events'] as List).firstWhere((x) => x['kind'] == 'class');
    expect([kelas['waiting'], kelas['place']], [0, null]);
    expect((await adm.ask('GET', '/events/${kelas['id']}'))['waiting'], isEmpty);
    await expectLater(
      phone.ask('POST', '/my/waitlist', {'eventId': c['ids'][0]}),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'not_full')),
    );

    // Konfirmasi sesi: bentuk jawabannya sama dengan yang dibaca aplikasi.
    expect(phone.toConfirm, isEmpty);
    expect(await adm.ask('GET', '/sessions/review'), isA<List>());
    final nilai = await tr.ask('GET', '/ratings');
    expect([nilai['days'], nilai['block'], nilai['coaches'], nilai['latest']], [90, 5, isEmpty, isEmpty]);

    // Gaji: skema, potongan, persetujuan, lalu slip dengan password.
    final month = isoDay(now()).substring(0, 7);
    await own.ask('PUT', '/payroll/${coach['id']}/scheme', {
      'month': month,
      'base': 2000000,
      'daily': 50000,
      'perSession': 100000,
    });
    Future<Map> gaji() async =>
        ((await own.ask('GET', '/payroll?month=$month'))['people'] as List).firstWhere((x) => x['id'] == coach['id']);
    final awal = await gaji();
    expect([awal['days'], awal['approved'], awal['total']], [1, false, 2050000]);
    final potong = {
      'accountId': coach['id'],
      'month': month,
      'amount': -50000,
      'reason': 'Uji potongan',
      'key': uuid(),
    };
    await own.ask('POST', '/payroll/adjust', potong);
    await own.ask('POST', '/payroll/approve', {'accountId': coach['id'], 'month': month, 'total': 2000000});
    expect((await gaji())['approved'], true);
    final slip = (await tr.ask('POST', '/my/payslips', {'password': 'contoh-password'}) as List).single;
    expect([slip['month'], slip['total'], slip['adjust'].single['amount']], [month, 2000000, -50000]);
    for (final id in [c['ids'][0]]) {
      await adm.ask('POST', '/events/$id/cancel', {'reason': 'Selesai diuji', 'series': false});
    }
    await phone.refreshMy();
    expect(phone.notices.any((x) => x['kind'] == 'schedule'), true);
  }, skip: url == null ? 'Isi SERVER untuk menjalankan' : false);
}
