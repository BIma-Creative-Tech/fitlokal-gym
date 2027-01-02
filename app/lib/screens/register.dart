import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../nutrition/logic.dart' show ageOn;

const _months = [
  ...['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni'],
  ...['Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'],
];

class PrivacyNotice extends StatelessWidget {
  const PrivacyNotice({super.key});
  @override
  Widget build(BuildContext context) => const Lines([
    Line('Yang disimpan', 'Identitas, kontak, pembayaran, kunjungan, dan catatan yang Anda isi sendiri'),
    Line(
      'Dipakai untuk',
      'Menjalankan membership, mencatat progres, serta mengirim kode login, tagihan, dan jadwal lewat WhatsApp atau aplikasi',
    ),
    Line('Yang bisa melihat', 'Petugas gym sesuai tugasnya, dan trainer bila Anda mengizinkan'),
    Line('Kondisi badan', 'Hanya disimpan setelah Anda mengizinkannya secara terpisah'),
    Line(
      'Foto perkembangan',
      'Hanya setelah Anda mengizinkan. Disimpan terenkripsi, tanpa menu untuk staf gym. Bila gym membuat ulang password Anda, foto terkunci sampai Anda memasukkan PIN foto. PIN tersimpan teracak dan tetap ada walaupun izin foto dicabut',
    ),
    Line(
      'Health Connect',
      'Hanya setelah Anda menyambungkannya. Aplikasi membaca langkah, detak jantung, berat badan, dan latihan 30 hari terakhir saat dibuka. Langkah, detak jantung, dan latihan hanya disimpan di ponsel. Berat badan masuk ke catatan ukuran badan bila Anda mengizinkan data kondisi badan. Tidak ada yang ditulis ke Health Connect, dan izinnya dicabut saat Anda keluar',
    ),
    Line('Hak Anda', 'Melihat, memperbaiki, mencabut izin, dan meminta data dihapus lewat admin gym'),
  ]);
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.demo = false});
  final bool demo;
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  late final AppState _s = AppState.read(context);
  late final _gym = TextEditingController(text: widget.demo ? 'contoh' : _s.gym);
  final _name = TextEditingController(), _phone = TextEditingController(), _email = TextEditingController();
  final _guardian = TextEditingController(), _code = TextEditingController();
  Map<String, dynamic>? _info;
  String? _branch, _sex, _error;
  int? _day, _month, _year;
  bool _privacy = false, _promo = false, _sent = false;

  @override
  void initState() {
    super.initState();
    if (_gym.text.isNotEmpty) _find().catchError((Object e) => mounted ? setState(() => _error = '$e') : null);
  }

  @override
  void dispose() {
    for (final c in [_gym, _name, _phone, _email, _guardian, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _find() async {
    final r = await _s.api.call('GET', '/gyms/${Uri.encodeComponent(_gym.text.trim().toLowerCase())}/branches');
    if (!mounted) return;
    setState(() {
      _info = r;
      _error = null;
      final l = r['branches'] as List;
      _branch = l.length == 1 ? l.first['id'] : null;
    });
  }

  /// Null bila belum lengkap atau tanggalnya tidak ada, misalnya 31 Februari.
  DateTime? get _born {
    if (_day == null || _month == null || _year == null) return null;
    final d = DateTime(_year!, _month!, _day!);
    return d.month == _month ? d : null;
  }

  int? get _age => _born == null ? null : ageOn(isoDay(_born!), now());

  Future<void> _send() async {
    final email = _email.text.trim(), minor = (_age ?? 99) < 18;
    final e = _name.text.trim().length < 2
        ? 'Isi nama lengkap.'
        : _phone.text.replaceAll(RegExp(r'\D'), '').length < 9
        ? 'Nomor WhatsApp belum benar.'
        : !RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)
        ? 'Email belum benar.'
        : _born == null
        ? 'Tanggal lahir belum benar.'
        : minor && _guardian.text.trim().length < 2
        ? 'Isi nama orang tua atau wali yang menyetujui.'
        : _branch == null
        ? 'Pilih cabang terdekat.'
        : !_privacy
        ? 'Setujui pemberitahuan privasi untuk mendaftar.'
        : null;
    setState(() => _error = e);
    if (e != null) return;
    try {
      await _s.api.call('POST', '/register', {
        'gym': _gym.text.trim().toLowerCase(),
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': email,
        'born': isoDay(_born!),
        'sex': ?_sex,
        if (minor) 'guardianName': _guardian.text.trim(),
        'branchId': _branch,
        if (_code.text.trim().isNotEmpty) 'referralCode': _code.text.trim(),
        'privacyAccepted': true,
        'consents': {'promo': _promo},
      });
      if (mounted) setState(() => _sent = true);
    } catch (x) {
      if (mounted) setState(() => _error = '$x');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Daftar member')),
    body: PageList(
      children: _sent
          ? _done()
          : _info == null
          ? _findGym()
          : _form(),
    ),
  );

  List<Widget> _done() => [
    Icon(Icons.check_circle, size: 64, color: context.tone.good),
    Text('Pendaftaran terkirim', style: context.text.headlineMedium, textAlign: TextAlign.center),
    const Text(
      'Admin akan menghubungi Anda lewat WhatsApp untuk melengkapi data dan pembayaran. Setelah lunas, Anda menerima petunjuk login dan membuat password sendiri.',
      textAlign: TextAlign.center,
    ),
    FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali ke login')),
  ];

  List<Widget> _findGym() => [
    if (_s.gym.isEmpty && !widget.demo) ...[
      const Text('Masukkan kode gym. Kodenya ada di meja depan atau dari teman yang mengajak Anda.'),
      TextField(
        controller: _gym,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'Kode gym'),
      ),
    ],
    if (_error != null) Note(_error!, mood: Mood.bad),
    BusyButton(_s.gym.isEmpty ? 'Lanjut' : 'Muat cabang', _find),
  ];

  Widget _text(
    String label,
    TextEditingController c, {
    TextInputType? type,
    String? autofill,
    TextCapitalization caps = TextCapitalization.none,
    String? help,
  }) => TextField(
    controller: c,
    keyboardType: type,
    textCapitalization: caps,
    autofillHints: autofill == null ? null : [autofill],
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(labelText: label, helperText: help),
  );

  List<Widget> _form() {
    final y = now().year, wide = MediaQuery.textScalerOf(context).scale(10) <= 11;
    return [
      Text('${_info!['name']}', style: context.text.headlineMedium),
      const Text('Admin akan menghubungi Anda untuk melengkapi data dan pembayaran.'),
      _text('Nama lengkap', _name, autofill: AutofillHints.name, caps: TextCapitalization.words),
      _text('Nomor WhatsApp', _phone, type: TextInputType.phone, autofill: AutofillHints.telephoneNumber),
      _text('Email', _email, type: TextInputType.emailAddress, autofill: AutofillHints.email),
      const Muted('Tanggal lahir'),
      // Dengan huruf besar, tiga kolom berdampingan tidak cukup lebar.
      Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          for (final w in [
            _drop('Tgl', {for (var i = 1; i <= 31; i++) i: '$i'}, _day, (v) => _day = v),
            _drop('Bulan', {for (var i = 1; i <= 12; i++) i: _months[i - 1]}, _month, (v) => _month = v),
            _drop('Tahun', {for (var i = y - 10; i >= y - 100; i--) i: '$i'}, _year, (v) => _year = v),
          ])
            wide ? Expanded(child: w) : w,
        ],
      ),
      if ((_age ?? 99) < 18) ...[
        const Note('Umur di bawah 18 tahun perlu persetujuan orang tua atau wali.'),
        _text('Nama orang tua atau wali', _guardian, caps: TextCapitalization.words),
      ],
      const Muted('Jenis kelamin, boleh kosong'),
      Choice(const {'P': 'Perempuan', 'L': 'Laki-laki'}, _sex, (v) => setState(() => _sex = v)),
      _drop('Cabang terdekat', {for (final b in _info!['branches']) b['id'] as String: '${b['name']}'}, _branch, (v) {
        _branch = v;
      }),
      _text('Kode ajakan teman', _code, caps: TextCapitalization.characters, help: 'Boleh kosong'),
      const Panel(title: 'Pemberitahuan privasi', children: [PrivacyNotice()]),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Saya sudah membaca dan menyetujui pemberitahuan privasi'),
        value: _privacy,
        onChanged: (v) => setState(() => _privacy = v!),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Kirimi saya promosi, boleh tidak dicentang'),
        value: _promo,
        onChanged: (v) => setState(() => _promo = v!),
      ),
      if (_error != null) Note(_error!, mood: Mood.bad),
      BusyButton('Kirim pendaftaran', _send),
    ];
  }

  Widget _drop<T>(String label, Map<T, String> options, T? value, void Function(T) set) => DropdownButtonFormField<T>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in options.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => set(v as T)),
  );
}
