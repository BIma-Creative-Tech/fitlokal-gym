import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../nutrition/logic.dart';
import '../training/logic.dart';
import '../training/models.dart';
import '../training/quiz.dart';
import 'notices.dart' show remindFromQuiz;
import 'training.dart' show goals;

class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key});
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  late final AppState _s = AppState.read(context);
  final _a = QuizAnswers(), _picked = <int, Object>{};
  int _i = 0;
  List<Routine>? _plan;
  String? _error;
  bool _ordered = false, _planUsed = false;
  late final _kg = TextEditingController(text: _last == null ? '' : kgText(_last!)),
      _target = TextEditingController(text: _s.prefs.targetKg == null ? '' : kgText(_s.prefs.targetKg!)),
      _cm = TextEditingController(text: _s.prefs.heightCm == null ? '' : kgText(_s.prefs.heightCm!)),
      _age = TextEditingController(text: '${_known ?? ''}');

  /// Umur dari data member. Bila ada, tidak bisa diganti di sini karena menentukan batas kalori.
  late final int? _known = ageOn(_s.member['born'], now());
  double? get _last => _s.measures.where((m) => m.values['weight'] != null).lastOrNull?.values['weight'];

  static const _count = 10, _body = 8, _injury = 9;
  late final _questions = <(String, Map<Object, (String, String)>, void Function(Object))>[
    (
      'Apa tujuan utama Anda?',
      {
        'kurus': ('Menurunkan berat', 'Mengurangi lemak secara bertahap'),
        'otot': ('Menambah otot', 'Kekuatan dan massa otot'),
        'sehat': ('Lebih bugar', 'Stamina dan kebiasaan rutin'),
        'pulih': ('Kembali aktif', 'Mulai lagi setelah lama berhenti'),
      },
      (v) => _a.goal = v as String,
    ),
    (
      'Seberapa sering Anda ke gym sebelumnya?',
      {
        'baru': ('Baru mulai', 'Belum mengenal alat'),
        'kadang': ('Kadang-kadang', 'Beberapa kali sebulan'),
        'rutin': ('Rutin', 'Lebih dari 6 bulan'),
      },
      (v) => _a.experience = v as String,
    ),
    (
      'Apa yang paling sering menghambat?',
      {
        'waktu': ('Waktu', 'Jadwal padat'),
        'bingung': ('Bingung mulai', 'Tidak tahu harus latihan apa'),
        'bosan': ('Cepat bosan', 'Perlu variasi'),
        'makan': ('Makan', 'Sulit menjaga pola makan'),
      },
      (v) => _a.obstacle = v as String,
    ),
    (
      'Bagian badan mana yang ingin diutamakan?',
      {
        'semua': ('Seimbang', 'Semua bagian'),
        for (final m in ['Perut', 'Glute', 'Dada', 'Punggung', 'Bahu']) m: (m, ''),
      },
      (v) => _a.priority = v == 'semua' ? null : v as String,
    ),
    (
      'Mau menyertakan kardio?',
      {
        'ya': ('Ya', '10 sampai 15 menit setelah latihan beban'),
        'sedikit': ('Secukupnya', '5 menit untuk pemanasan'),
        'tidak': ('Tidak', 'Latihan beban saja'),
      },
      (v) => _a.cardio = v as String,
    ),
    (
      'Berapa hari latihan per minggu?',
      {
        for (final n in [2, 3, 4, 5]) n: ('$n hari', ''),
      },
      (v) => _a.days = v as int,
    ),
    (
      'Berapa lama setiap latihan?',
      {
        for (final n in [30, 45, 60, 75]) n: ('$n menit', ''),
      },
      (v) => _a.minutes = v as int,
    ),
    (
      'Kapan biasanya Anda latihan?',
      {
        'pagi': ('Pagi', 'Pengingat pukul 07.00'),
        'siang': ('Siang', 'Pengingat pukul 12.00'),
        'malam': ('Malam', 'Pengingat pukul 18.00'),
        'bebas': ('Tidak tentu', 'Tanpa pengingat'),
      },
      (v) => _a.time = v as String,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _a.sex = _s.member['sex'];
    _a.injury = {..._s.prefs.injury};
  }

  @override
  void dispose() {
    for (final c in [_kg, _target, _cm, _age]) {
      c.dispose();
    }
    super.dispose();
  }

  void _go(int i) => setState(() {
    _error = null;
    _i = i;
  });

  /// Umur, tinggi, dan berat yang tidak masuk akal ditolak. Berat target tidak boleh di bawah berat sehat.
  void _saveBody() {
    double? num(TextEditingController c, double lo, double hi) {
      final x = parseNum(c.text);
      return x == null || x < lo || x > hi ? null : x;
    }

    final kg = num(_kg, 20, 350), cm = num(_cm, 100, 250), age = num(_age, 10, 100);
    // Batas berat sehat orang dewasa tidak berlaku untuk remaja, jadi target berat tidak dipakai di bawah 18 tahun.
    final minor = age != null && age < 18, goal = minor ? null : num(_target, 20, 350);
    final low = cm == null ? null : lowestHealthy(cm);
    final e = kg == null || cm == null || age == null || _a.sex == null
        ? 'Isi jenis kelamin, umur, berat, dan tinggi dengan benar.'
        : !minor && _target.text.trim().isNotEmpty && goal == null
        ? 'Cek lagi berat targetnya, atau kosongkan.'
        : goal != null && goal < low!
        ? 'Berat target itu di bawah berat sehat untuk tinggi Anda. Pilih minimal ${ang(low, 1)} kg, atau kosongkan.'
        : null;
    if (e != null) return setState(() => _error = e);
    _a
      ..kg = kg
      ..cm = cm
      ..age = age!.floor()
      ..targetKg = goal;
    _go(_injury);
  }

  /// Jawaban langsung tersimpan saat hasil tampil. Target yang diisi sendiri oleh member tidak ditimpa.
  Future<void> _finish() async {
    final health = _s.consent('health'), t = _a.target?.target, manual = _s.prefs.target?.manual ?? false;
    await _s.setPrefs({
      'goal': _a.trainGoal,
      'level': _a.level,
      'quiz': {
        'on': isoDay(now()),
        'goal': _a.goal,
        'obstacle': _a.obstacle,
        'cardio': _a.cardio,
        'time': _a.time,
        'days': _a.days,
        'minutes': _a.minutes,
        'priority': ?_a.priority,
      },
      'remind': remindFromQuiz(_a.time, _s.prefs.remind),
      if (health) 'injury': [..._a.injury],
      if (health && _a.hasBody) ...{'heightCm': _a.cm, 'targetKg': _a.targetKg},
      if (health && t != null && !manual) 'nutrition': t.toJson(),
    });
    if (health && _a.kg != null && _a.kg != _last) await _s.saveWeight(_a.kg!);
    if (!mounted) return;
    if (_a.time != 'bebas') unawaited(_s.alerts.ask().catchError((_) => false));
    _plan = _a.plan(_s.coach);
    _go(_count);
  }

  @override
  Widget build(BuildContext context) {
    final done = _i >= _count;
    return PopScope(
      canPop: _i == 0 || done,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _go(_i - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(done ? 'Hasil untuk Anda' : 'Pertanyaan ${_i + 1} dari $_count'),
          bottom: done
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(value: (_i + 1) / _count),
                ),
        ),
        body: PageList(
          key: ValueKey(_i),
          children: done
              ? _result()
              : _i == _body
              ? _bodyForm()
              : _i == _injury
              ? _injuryForm()
              : _choices(),
        ),
      ),
    );
  }

  List<Widget> _choices() {
    final (title, options, save) = _questions[_i];
    final c = Theme.of(context).colorScheme;
    return [
      Text(title, style: context.text.headlineMedium),
      for (final e in options.entries)
        Semantics(
          selected: _picked[_i] == e.key,
          child: Panel(
            color: _picked[_i] == e.key ? c.primaryContainer : null,
            onTap: () {
              _picked[_i] = e.key;
              save(e.key);
              _go(_i + 1);
            },
            children: [Line(e.value.$1, e.value.$2, trailing: const Icon(Icons.chevron_right))],
          ),
        ),
    ];
  }

  /// Ukuran badan dan cedera adalah data kesehatan, jadi izinnya diminta di sini.
  List<Widget>? _askConsent(String title, String why, VoidCallback skip) => AppState.of(context).consent('health')
      ? null
      : [
          Text(title, style: context.text.headlineMedium),
          Text(why),
          const Muted('Data ini hanya dipakai setelah Anda mengizinkan, dan bisa dihapus kapan saja dari Profil.'),
          BusyButton('Izinkan dan isi', () => _s.setConsent('health', true)),
          OutlinedButton(onPressed: skip, child: const Text('Lewati')),
        ];

  List<Widget> _bodyForm() {
    final ask = _askConsent('Ukuran badan Anda', 'Dipakai untuk menghitung target kalori dan protein.', () {
      _a
        ..kg = null
        ..cm = null;
      _go(_injury);
    });
    if (ask != null) return ask;
    Widget field(String label, TextEditingController c, [String? help]) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, helperText: help),
    );
    return [
      Text('Ukuran badan Anda', style: context.text.headlineMedium),
      Choice(const {'P': 'Perempuan', 'L': 'Laki-laki'}, _a.sex, (v) => setState(() => _a.sex = v)),
      if (_known == null) field('Umur (tahun)', _age) else Muted('Umur $_known tahun, dari data member.'),
      field('Berat sekarang (kg)', _kg),
      field('Tinggi (cm)', _cm),
      if ((_known ?? 99) >= 18) field('Berat target (kg)', _target, 'Boleh kosong'),
      if (_error != null) Note(_error!, mood: Mood.bad),
      FilledButton(onPressed: _saveBody, child: const Text('Lanjut')),
      TextButton(
        onPressed: () {
          _a
            ..kg = null
            ..cm = null;
          _go(_injury);
        },
        child: const Text('Lewati'),
      ),
    ];
  }

  List<Widget> _injuryForm() {
    final ask = _askConsent(
      'Ada cedera yang perlu dihindari?',
      'Gerakan yang membebani bagian itu tidak dimasukkan ke rencana.',
      () => _finish(),
    );
    if (ask != null) return ask;
    return [
      Text('Ada cedera yang perlu dihindari?', style: context.text.headlineMedium),
      const Muted('Boleh pilih lebih dari satu. Biarkan kosong bila tidak ada.'),
      for (final x in ['lutut', 'punggung', 'bahu'])
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${x[0].toUpperCase()}${x.substring(1)}', style: context.text.titleSmall),
          value: _a.injury.contains(x),
          onChanged: (v) => setState(() => v! ? _a.injury.add(x) : _a.injury.remove(x)),
        ),
      const Muted('Bila cederanya masih terasa nyeri, tanyakan dulu ke dokter sebelum latihan.'),
      BusyButton('Lihat hasil', _finish),
    ];
  }

  List<Widget> _result() {
    final s = AppState.of(context), t = _a.target, p = _a.programIn(s.packages), plan = _plan!;
    final old = s.routines.any((r) => r.folder == Coach.planFolder) && !_planUsed;
    return [
      HeroCard(
        children: [
          Text(
            _a.goal == 'pulih' ? 'Kembali aktif' : goals[_a.trainGoal]!,
            style: context.text.displaySmall?.copyWith(color: Colors.white),
          ),
          Text('${_a.days} hari per minggu, ${_a.minutes} menit setiap latihan'),
        ],
      ),
      Panel(
        children: [
          Muted(switch (_a.obstacle) {
            'waktu' =>
              'Waktu Anda terbatas. Di menu Latihan ada latihan cepat yang bisa disesuaikan dengan waktu Anda.',
            'bosan' => 'Setiap gerakan punya pengganti untuk otot yang sama, jadi latihannya bisa diganti-ganti.',
            'makan' => 'Catat makanan lewat scan foto atau pencarian di menu Nutrisi, lalu lihat sisa kalorinya.',
            _ => 'Setiap gerakan punya cara melakukan dan saran beban, jadi Anda tinggal mengikuti urutannya.',
          }),
        ],
      ),
      if (p != null)
        Panel(
          title: '${p['name']}',
          action: const Pill('Disarankan', Mood.good),
          children: [
            if (p['description'] != null) Text('${p['description']}'),
            Muted(
              [
                rp(p['price']),
                if (p['pt_sessions'] > 0) '${p['pt_sessions']} sesi PT',
                if (p['class_sessions'] > 0) '${p['class_sessions']} kelas',
                'berlaku ${p['valid_days']} hari',
              ].join(' · '),
            ),
            if (_ordered)
              const Note('Tagihan sudah dibuat. Bayar di meja depan untuk mengaktifkan.', mood: Mood.good)
            else if (s.membership['active'] == true)
              BusyButton('Pesan program', () async {
                await s.api.call('POST', '/my/invoices', {'packageId': p['id']});
                await s.refresh();
                if (mounted) setState(() => _ordered = true);
              })
            else
              const Muted('Program bisa dipesan setelah membership aktif.'),
          ],
        ),
      Panel(
        title: p == null ? 'Rencana latihan Anda' : 'Atau latihan mandiri',
        children: [
          Lines([
            for (final r in plan)
              Line(
                '${hari[r.days.first]}, ${r.name}',
                '${r.items.length} gerakan, sekitar ${s.coach.minutesOf(r)} menit',
              ),
          ]),
          if (_planUsed)
            const Note('Rencana 4 minggu sudah aktif. Lihat di menu Latihan.', mood: Mood.good)
          else ...[
            if (old) const Muted('Rencana yang sedang berjalan akan diganti. Rutinitas buatan Anda sendiri tetap ada.'),
            BusyButton(
              'Pakai rencana ini',
              plan.any((r) => r.items.isEmpty)
                  ? null
                  : () async {
                      await s.usePlan(plan, Plan(start: dayOf(now()), weeks: 4), {
                        'goal': _a.trainGoal,
                        'level': _a.level,
                      });
                      if (mounted) setState(() => _planUsed = true);
                    },
              outlined: p != null,
            ),
          ],
        ],
      ),
      if (t != null)
        Panel(
          title: 'Target makan harian',
          children: [
            StatRow([
              (ang(t.target.macro.kcal), 'kkal'),
              ('${ang(t.target.macro.protein)} g', 'protein'),
              ('${ang(t.target.macro.carbs)} g', 'karbo'),
            ]),
            if (_a.weeks case final w?)
              Muted(
                'Dengan target ini, ${ang(_a.targetKg!, 1)} kg diperkirakan tercapai dalam $w minggu. Hasil setiap orang berbeda.',
              ),
            if (t.noDeficit) const Muted('Kalori tidak dikurangi karena berat badan atau usia Anda.'),
            Muted(
              s.prefs.target?.manual ?? false
                  ? 'Target yang Anda isi sendiri di menu Nutrisi tidak diubah.'
                  : 'Target ini sudah dipakai di menu Nutrisi. Angkanya perkiraan, bukan saran medis.',
            ),
          ],
        ),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai')),
    ];
  }
}
