import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Membuat password sendiri dengan kode dari WhatsApp, untuk login pertama dan lupa password.
class CodeScreen extends StatefulWidget {
  const CodeScreen({super.key, this.demo = false, this.gym = '', this.phone = ''});
  final bool demo;
  final String gym, phone;
  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  late final AppState _s = AppState.read(context);
  late final _gym = TextEditingController(text: widget.demo ? 'contoh' : (_s.gym.isEmpty ? widget.gym : _s.gym));
  late final _phone = TextEditingController(
    text: RegExp(r'^[+0-9][0-9 -]{7,}$').hasMatch(widget.phone) ? widget.phone : '',
  );
  final _code = TextEditingController(), _pass = TextEditingController();
  String? _ticket, _error;
  bool _show = false;
  int _wait = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_gym, _phone, _code, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _try(Future<void> Function() f) async {
    setState(() => _error = null);
    try {
      await f();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _send() => _try(() async {
    if (_gym.text.trim().isEmpty || _phone.text.replaceAll(RegExp(r'\D'), '').length < 8) {
      throw ApiError('invalid', 'Isi nomor WhatsApp yang terdaftar di gym.');
    }
    final t = await _s.requestCode(_gym.text, _phone.text);
    if (!mounted) return;
    _code.clear();
    setState(() {
      _ticket = t;
      _wait = 60;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (x) {
      setState(() => _wait--);
      if (_wait <= 0) x.cancel();
    });
  });

  Future<void> _save() => _try(() async {
    if (_code.text.length != 6) throw ApiError('invalid', 'Kode terdiri dari 6 angka.');
    if (_pass.text.length < 10) throw ApiError('invalid', 'Password minimal 10 karakter.');
    final nav = Navigator.of(context), bar = ScaffoldMessenger.of(context);
    final name = await _s.loginWithCode(_gym.text, _ticket!, _code.text, _pass.text);
    TextInput.finishAutofillContext();
    if (nav.mounted) nav.popUntil((r) => r.isFirst);
    bar.showSnackBar(SnackBar(content: Text('Password tersimpan. Username Anda $name.')));
  });

  @override
  Widget build(BuildContext context) {
    final sent = _ticket != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Buat password')),
      body: AutofillGroup(
        child: PageList(
          children: [
            Text(
              sent
                  ? 'Bila ${_phone.text.trim()} terdaftar sebagai member, kode 6 angka dikirim ke WhatsApp nomor itu.'
                  : 'Masukkan nomor WhatsApp yang Anda daftarkan di gym. Kami kirim kode ke nomor itu.',
              style: context.text.bodyLarge,
            ),
            if (!sent) ...[
              if (_s.gym.isEmpty && !widget.demo)
                TextField(
                  controller: _gym,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Kode gym'),
                ),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: const InputDecoration(labelText: 'Nomor WhatsApp'),
              ),
              if (_error != null) Note(_error!, mood: Mood.bad),
              BusyButton('Kirim kode', _send),
            ] else ...[
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(labelText: 'Kode dari WhatsApp'),
              ),
              TextField(
                controller: _pass,
                obscureText: !_show,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: 'Password baru',
                  helperText: 'Minimal 10 karakter',
                  suffixIcon: IconButton(
                    tooltip: _show ? 'Sembunyikan password' : 'Tampilkan password',
                    icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ),
              ),
              if (_error != null) Note(_error!, mood: Mood.bad),
              BusyButton('Simpan dan masuk', _save),
              BusyButton(
                _wait > 0 ? 'Kirim ulang dalam $_wait detik' : 'Kirim ulang kode',
                _wait > 0 ? null : _send,
                outlined: true,
              ),
              TextButton(onPressed: () => setState(() => _ticket = null), child: const Text('Ganti nomor')),
              const Muted(
                'Kode berlaku 10 menit, paling banyak 5 kode dalam 24 jam. Jangan berikan kode ini ke siapa pun, termasuk staf gym. Bila kode tidak masuk, hubungi admin.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
