import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/photos.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../nutrition/logic.dart' show ageOn;
import 'nutrition.dart' show cleanPhoto;

class PhotoPanel extends StatelessWidget {
  const PhotoPanel({super.key});
  @override
  Widget build(BuildContext context) => Panel(
    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PhotoScreen())),
    children: const [Line('Foto perkembangan', 'Hanya terlihat oleh Anda', trailing: Icon(Icons.chevron_right))],
  );
}

class PhotoScreen extends StatefulWidget {
  const PhotoScreen({super.key});
  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late final AppState _s = AppState.read(context);
  late final PhotoStore _p = _s.photoStore!;
  late final int? _age = ageOn(_s.member['born'], now());
  final _bytes = <String, Future<Uint8List?>>{};
  List<Shot>? _all;
  String _pose = 'depan';
  bool _newPin = false;
  String? _a, _b;

  @override
  void initState() {
    super.initState();
    _s.hideScreen(true);
    _p.addListener(_load);
    _load();
    if (_s.consent('photo')) _p.sync();
  }

  @override
  void dispose() {
    _p.removeListener(_load);
    _s.hideScreen(false);
    super.dispose();
  }

  Future<void> _load() async {
    final l = await _p.list();
    if (mounted) setState(() => _all = l);
  }

  Widget _image(Shot s, {double? height, BoxFit fit = BoxFit.cover}) => FutureBuilder(
    future: _bytes[s.file] ??= _p.box.read(s),
    builder: (_, r) => r.data == null
        ? SizedBox(
            height: height,
            child: ColoredBox(color: context.tone.line),
          )
        : Image.memory(
            r.data!,
            height: height,
            width: double.infinity,
            fit: fit,
            gaplessPlayback: true,
            semanticLabel: 'Foto ${poses[s.pose]!.toLowerCase()}, ${tgl(s.on, year: true)}',
            errorBuilder: (_, _, _) => SizedBox(height: height, child: const Icon(Icons.broken_image_outlined)),
          ),
  );

  Future<void> _add(bool camera) async {
    final Uint8List? raw;
    try {
      raw = await _s.pickPhoto(camera);
    } catch (_) {
      if (mounted) toast(context, 'Kamera atau galeri tidak bisa dibuka. Cek izinnya di pengaturan ponsel.');
      return;
    }
    if (raw == null || !mounted) return;
    final photo = await cleanPhoto(raw); // tanpa lokasi dan data tersembunyi lain
    if (!mounted) return;
    if (photo == null || photo.length > 700000) {
      return toast(context, photo == null ? 'Foto ini tidak bisa dibaca. Coba foto lain.' : 'Foto ini terlalu besar.');
    }
    var on = dayOf(now());
    if (!camera) {
      final d = await showDatePicker(
        context: context,
        firstDate: DateTime(on.year - 10),
        lastDate: on,
        initialDate: on,
        helpText: 'Kapan foto ini diambil?',
        cancelText: 'Batal',
        confirmText: 'Simpan',
      );
      if (d == null) return;
      on = d;
    }
    try {
      await _p.add(on, _pose, photo);
    } catch (_) {
      if (mounted) toast(context, 'Foto belum tersimpan. Cek sisa penyimpanan ponsel.');
    }
  }

  Future<void> _open(Shot s) => showDialog<void>(
    context: context,
    builder: (c) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(tgl(s.on, year: true)),
          actions: [
            IconButton(
              tooltip: 'Hapus foto',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await confirm(
                  c,
                  'Hapus foto ini?',
                  'Foto dihapus dari ponsel dan server, dan tidak bisa dikembalikan.',
                  yes: 'Hapus',
                  danger: true,
                );
                if (!ok) return;
                await _p.remove(s);
                _bytes.remove(s.file);
                if (c.mounted) Navigator.pop(c);
              },
            ),
          ],
        ),
        body: InteractiveViewer(
          child: Center(child: _image(s, fit: BoxFit.contain)),
        ),
      ),
    ),
  );

  /// Berat yang dicatat paling dekat dengan tanggal foto, paling jauh 7 hari.
  double? _weight(Shot s) {
    final l = _s.measures.where((m) => m.values['weight'] != null && daysBetween(m.on, s.on).abs() <= 7).toList()
      ..sort((a, b) => daysBetween(a.on, s.on).abs().compareTo(daysBetween(b.on, s.on).abs()));
    return l.firstOrNull?.values['weight'];
  }

  @override
  Widget build(BuildContext context) {
    AppState.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Foto perkembangan')),
      body: _all == null ? const Center(child: CircularProgressIndicator()) : PageList(children: _body()),
    );
  }

  List<Widget> _body() {
    if (_age == null || _age < 18) {
      return [
        Muted(
          _age == null
              ? 'Tanggal lahir Anda belum tercatat. Minta admin melengkapinya, karena fitur ini untuk usia 18 tahun ke atas.'
              : 'Fitur ini untuk usia 18 tahun ke atas.',
        ),
      ];
    }
    if (!AppState.of(context).consent('photo')) {
      return [
        const Text('Simpan foto dari bulan ke bulan, lalu bandingkan perubahannya.'),
        const Muted(
          'Foto dienkripsi sebelum disimpan di server dan hanya bisa dibuka dari akun Anda. Staf dan trainer tidak punya menu untuk melihatnya. Setelah ini Anda membuat PIN foto. Anda bisa mencabut izin kapan saja di Profil, dan semua foto ikut terhapus.',
        ),
        BusyButton('Izinkan dan mulai', () async {
          await _s.setConsent('photo', true);
          await _p.sync();
        }),
      ];
    }
    if (_p.locked) {
      return [
        PinForm(
          'Foto Anda terkunci',
          'Password atau nomor WhatsApp Anda baru saja diganti. Masukkan PIN foto untuk membukanya. Bila password dibuat oleh gym, ganti juga di Profil supaya hanya Anda yang tahu.',
          'Buka foto',
          _p.unlock,
          key: const ValueKey('buka'),
        ),
        PinRecovery(_p),
      ];
    }
    if (_p.hasPin == false || _newPin) {
      return [
        PinForm(
          _newPin ? 'Ganti PIN foto' : 'Buat PIN foto',
          'PIN ini diminta bila gym membuat ulang password Anda, supaya orang lain tidak bisa membuka foto Anda. Simpan baik-baik, karena gym tidak bisa melihat atau menggantinya.${_p.recovery == null ? ' PIN yang lupa belum bisa dipulihkan, karena nomor WhatsApp Anda belum dibuktikan. Untuk mengaktifkannya, keluar lalu masuk lagi lewat "Login pertama atau lupa password".' : ' Bila lupa, kode pemulihan dikirim ke WhatsApp ${_p.recovery}. Bila itu bukan nomor Anda, hubungi gym dulu.'}',
          'Simpan PIN',
          (pin) async {
            await _p.setPin(pin);
            if (!mounted) return;
            setState(() => _newPin = false);
            toast(context, 'PIN foto tersimpan.');
          },
          twice: true,
          key: const ValueKey('buat'),
        ),
        if (_newPin) TextButton(onPressed: () => setState(() => _newPin = false), child: const Text('Batal')),
      ];
    }
    final l = _all!.where((s) => s.pose == _pose).toList();
    return [
      Segments(
        poses,
        _pose,
        (v) => setState(() {
          _pose = v;
          _a = _b = null;
        }),
      ),
      if (_p.problem case final x?) Note(x),
      if (l.length > 1) _compare(l),
      if (l.isEmpty)
        const Muted(
          'Belum ada foto untuk posisi ini. Ambil dengan jarak dan cahaya yang sama supaya mudah dibandingkan.',
        )
      else
        GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: .75,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final s in l.reversed)
              InkWell(
                onTap: () => _open(s),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(borderRadius: BorderRadius.circular(12), child: _image(s)),
                    if (!_p.isSent(s))
                      const Positioned(
                        right: 6,
                        bottom: 6,
                        child: CircleAvatar(
                          radius: 13,
                          backgroundColor: Colors.black54,
                          child: Icon(
                            Icons.cloud_upload_outlined,
                            size: 16,
                            color: Colors.white,
                            semanticLabel: 'Belum tersimpan di server',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      FilledButton.icon(
        onPressed: () => _add(true),
        icon: const Icon(Icons.photo_camera_outlined),
        label: const Text('Ambil foto'),
      ),
      OutlinedButton(onPressed: () => _add(false), child: const Text('Pilih dari galeri')),
      const Muted(
        'Foto tersimpan terenkripsi di server dan ikut pindah saat Anda ganti ponsel. Bila gym membuat ulang password Anda, foto baru terbuka setelah PIN dimasukkan.',
      ),
      if (_p.hasPin == true)
        TextButton(onPressed: () => setState(() => _newPin = true), child: const Text('Ganti PIN foto')),
    ];
  }

  Widget _compare(List<Shot> l) {
    Shot pick(String? f, Shot other) => l.where((s) => s.file == f).firstOrNull ?? other;
    final a = pick(_a, l.first), b = pick(_b, l.last), wa = _weight(a), wb = _weight(b);
    // Dua foto di tanggal yang sama tetap bisa dibedakan.
    final names = {
      for (final (i, s) in l.indexed)
        s.file:
            tgl(s.on, year: true) +
            (l.where((x) => isoDay(x.on) == isoDay(s.on)).length > 1
                ? ' (${l.take(i + 1).where((x) => isoDay(x.on) == isoDay(s.on)).length})'
                : ''),
    };
    Widget image(Shot s) => Expanded(
      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _image(s, height: 230)),
    );
    Widget choose(String label, Shot s, ValueChanged<String> set) =>
        Pick(label, names, s.file, set, key: ValueKey('$_pose$label${l.length}'));
    final wide = MediaQuery.textScalerOf(context).scale(10) <= 11,
        picks = [
          choose('Sebelum', a, (v) => setState(() => _a = v)),
          choose('Sesudah', b, (v) => setState(() => _b = v)),
        ];
    final days = daysBetween(a.on, b.on);
    return Panel(
      title: 'Bandingkan',
      children: [
        Row(spacing: 10, children: [image(a), image(b)]),
        // Dengan huruf besar, dua tanggal berdampingan tidak cukup lebar.
        if (wide) Row(spacing: 10, children: [for (final p in picks) Expanded(child: p)]) else ...picks,
        Muted(
          [
            days == 0 ? 'Diambil di hari yang sama' : 'Selisih ${days.abs()} hari',
            if (wa != null && wb != null) 'berat ${ang(wa, 1)} kg dan ${ang(wb, 1)} kg',
          ].join(', '),
        ),
      ],
    );
  }
}

/// Lupa PIN: kode WhatsApp ke nomor yang tercatat saat PIN dibuat, lalu PIN baru.
class PinRecovery extends StatefulWidget {
  const PinRecovery(this.store, {super.key});
  final PhotoStore store;
  @override
  State<PinRecovery> createState() => _PinRecoveryState();
}

class _PinRecoveryState extends State<PinRecovery> {
  final _code = TextEditingController();
  String? _sent;

  Future<void> _ask() async {
    String to;
    try {
      to = await widget.store.askCode();
    } on ApiError catch (e) {
      if (!e.offline) rethrow;
      to = _sent ?? 'nomor pemulihan Anda';
      if (mounted) toast(context, 'Koneksi terputus. Bila kodenya tetap masuk, Anda bisa memakainya.');
    }
    if (mounted) setState(() => _sent = to);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sent = _sent;
    if (sent == null) {
      return BusyButton('Lupa PIN, kirim kode ke WhatsApp', _ask, outlined: true);
    }
    final form = PinForm(
      'Buat PIN baru',
      'Kode dikirim ke $sent, nomor yang dibuktikan saat PIN dibuat. Bila nomor itu sudah tidak Anda pakai, foto hanya bisa dihapus dengan mencabut izin foto di Profil.',
      'Simpan PIN baru',
      (pin) async {
        if (_code.text.length != 6) throw ApiError('bad_code', 'Kode harus 6 angka.');
        await widget.store.recover(_code.text, pin);
      },
      twice: true,
      before: TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(labelText: 'Kode dari WhatsApp'),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [form, BusyButton('Kirim ulang kode', _ask, outlined: true)],
    );
  }
}

class PinForm extends StatefulWidget {
  const PinForm(this.title, this.text, this.button, this.send, {this.twice = false, this.before, super.key});
  final Widget? before;

  /// PIN baru diketik dua kali, karena salah ketik baru ketahuan saat fotonya sudah terkunci.
  final bool twice;
  final String title, text, button;
  final Future<void> Function(String pin) send;
  @override
  State<PinForm> createState() => _PinFormState();
}

class _PinFormState extends State<PinForm> {
  final _pin = TextEditingController(), _again = TextEditingController();
  @override
  void dispose() {
    _pin.dispose();
    _again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Panel(
    title: widget.title,
    children: [
      Text(widget.text),
      ?widget.before,
      for (final (c, label) in [(_pin, 'PIN 6 angka'), if (widget.twice) (_again, 'Ulangi PIN')])
        TextField(
          controller: c,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label),
        ),
      BusyButton(widget.button, () async {
        if (_pin.text.length != 6) throw ApiError('bad_pin', 'PIN harus 6 angka.');
        if (widget.twice && _pin.text != _again.text) throw ApiError('bad_pin', 'Kedua PIN tidak sama.');
        await widget.send(_pin.text);
      }),
    ],
  );
}
