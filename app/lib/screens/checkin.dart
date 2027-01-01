import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import 'rewards.dart';

class CheckinScreen extends StatefulWidget {
  const CheckinScreen({super.key});
  @override
  State<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends State<CheckinScreen> {
  String? _token, _error;
  Timer? _next, _poll;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // Status berubah setelah petugas memindai, jadi dicek berkala selama layar ini terbuka.
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      final front = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
      if (mounted && front == AppLifecycleState.resumed) AppState.of(context).refreshMy();
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    _next?.cancel();
    var wait = 10;
    try {
      final r = await AppState.of(context).api.call('GET', '/my/qr');
      _token = r['token'];
      _error = null;
      wait = max(2, r['expiresIn'] as int);
    } on ApiError catch (e) {
      // Kode lama tidak ditampilkan, karena petugas akan menolaknya.
      _token = null;
      _error = e.message;
    }
    if (!mounted) return;
    setState(() {});
    _next = Timer(Duration(seconds: wait), _load);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), v = s.openVisit;
    final done = v == null
        ? s.visits
              .where((x) => x['out_at'] != null && daysBetween(DateTime.parse(x['in_at']).toLocal(), now()) == 0)
              .firstOrNull
        : null;
    return PageList(
      onRefresh: () async {
        await Future.wait([_load(), s.refresh()]);
      },
      children: [
        if (v != null)
          Panel(
            color: context.tone.goodBg,
            children: [
              Line('Sudah check-in di ${v['branch']}', 'Masuk pukul ${jam(DateTime.parse(v['in_at']).toLocal())}'),
              if (s.rewards case final r?)
                Muted('${streakHint(r['streak'], r['rules'])} Saldo ${ang(r['points'])} poin.'),
            ],
          ),
        Panel(
          children: [
            Center(
              child: Container(
                width: 250,
                height: 250,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: _token != null
                    ? Semantics(
                        label: 'Kode QR member',
                        child: CustomPaint(painter: QrPainter(_token!)),
                      )
                    : Center(
                        child: _error == null
                            ? const CircularProgressIndicator()
                            : Text(
                                '$_error\n\nPetugas bisa mencari nama Anda.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xff14202d)),
                              ),
                      ),
              ),
            ),
            Text('${s.member['name'] ?? ''}', style: context.text.headlineSmall, textAlign: TextAlign.center),
            Muted('${s.member['code'] ?? ''} · kode berganti setiap 30 detik', center: true),
            Muted(
              v == null ? 'Tunjukkan ke petugas saat masuk.' : 'Tunjukkan lagi ke petugas saat pulang.',
              center: true,
            ),
          ],
        ),
        if (v != null) ConditionForm(v, 'in', key: ValueKey('in${v['id']}')),
        if (done != null) ConditionForm(done, 'out', key: ValueKey('out${done['id']}')),
      ],
    );
  }
}

class QrPainter extends CustomPainter {
  QrPainter(this.data) : _img = QrImage(QrCode(payload: QrPayload.fromString(data)));
  final String data;
  final QrImage _img;
  @override
  void paint(Canvas canvas, Size size) {
    final n = _img.moduleCount, c = size.shortestSide / n, p = Paint()..color = const Color(0xff10161d);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * c, y * c, c + .3, c + .3), p);
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.data != data;
}

class ConditionForm extends StatefulWidget {
  const ConditionForm(this.visit, this.phase, {super.key});
  final Map<String, dynamic> visit;
  final String phase;
  @override
  State<ConditionForm> createState() => _ConditionFormState();
}

class _ConditionFormState extends State<ConditionForm> {
  int? _energy, _sleep;
  final _pain = TextEditingController(), _weight = TextEditingController();
  bool _edit = false;
  @override
  void dispose() {
    _pain.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _change(Map saved) => setState(() {
    _energy = saved['energy'];
    _sleep = (saved['sleepHours'] as num?)?.round();
    _weight.text = saved['weightKg'] == null ? '' : '${saved['weightKg']}'.replaceAll('.', ',');
    _pain.text = saved['pain'] ?? '';
    _edit = true;
  });

  Future<void> _save() async {
    final s = AppState.of(context), w = _weight.text.trim().isEmpty ? null : parseNum(_weight.text);
    if (_weight.text.trim().isNotEmpty && (w == null || w < 20 || w > 350)) {
      return toast(context, 'Isi berat badan antara 20 dan 350 kg.');
    }
    final body = {
      'energy': ?_energy,
      'sleepHours': ?_sleep,
      if (_pain.text.trim().isNotEmpty) 'pain': _pain.text.trim(),
      'weightKg': ?w,
    };
    if (body.isEmpty) return toast(context, 'Isi minimal satu hal.');
    await s.api.call('PUT', '/my/visits/${widget.visit['id']}/condition', {'phase': widget.phase, ...body});
    if (w != null && w != widget.visit['condition']?[widget.phase]?['weightKg']) {
      // Berat badan dari kunjungan ikut masuk ke grafik Progres. Satu titik per hari.
      await s.saveWeight(w);
    }
    await s.refresh();
    if (!mounted) return;
    setState(() => _edit = false);
    toast(context, 'Kondisi badan disimpan.');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), masuk = widget.phase == 'in';
    final saved = widget.visit['condition']?[widget.phase] as Map?;
    final title = masuk ? 'Kondisi sebelum latihan' : 'Kondisi setelah latihan';
    if (!s.consent('health')) {
      return Panel(
        title: title,
        children: [
          const Muted(
            'Kondisi badan dan berat hanya dicatat setelah Anda mengizinkan. Izinnya bisa dicabut di Profil.',
          ),
          BusyButton('Izinkan pencatatan', () => s.setConsent('health', true), outlined: true),
        ],
      );
    }
    if (saved != null && !_edit) {
      return Panel(
        title: title,
        action: TextButton(onPressed: () => _change(saved), child: const Text('Ubah')),
        children: [
          Muted(
            [
              if (saved['energy'] != null) 'Energi ${saved['energy']} dari 5',
              if (saved['sleepHours'] != null) 'tidur ${saved['sleepHours']} jam',
              if (saved['weightKg'] != null) '${ang(saved['weightKg'], 1)} kg',
              if (saved['pain'] != null) 'nyeri: ${saved['pain']}',
            ].join(', '),
          ),
        ],
      );
    }
    return Panel(
      title: title,
      children: [
        const Muted('Energi, 1 lemas sampai 5 segar'),
        Choice({for (var i = 1; i <= 5; i++) i: '$i'}, _energy, (v) => setState(() => _energy = v)),
        if (masuk) ...[
          const Muted('Lama tidur semalam'),
          Choice({for (var i = 4; i <= 9; i++) i: '$i jam'}, _sleep, (v) => setState(() => _sleep = v)),
        ],
        TextField(
          controller: _weight,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Berat badan (kg)'),
        ),
        TextField(
          controller: _pain,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Nyeri atau cedera', counterText: ''),
        ),
        BusyButton('Simpan', _save),
      ],
    );
  }
}
