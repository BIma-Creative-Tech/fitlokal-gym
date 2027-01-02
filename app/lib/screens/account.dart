import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../main.dart' show appName;
import 'code.dart';
import 'register.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.demo = false});
  final bool demo;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _gym = TextEditingController(), _user = TextEditingController(), _pass = TextEditingController();
  String? _error;
  bool _show = false;
  @override
  void dispose() {
    for (final c in [_gym, _user, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Versi contoh: masuk sebagai peran lain dengan data tiruan.
  Future<void> _as(String role) async {
    try {
      await AppState.of(context).login('contoh', role, 'contoh');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _go() async {
    final s = AppState.of(context), gym = s.gym.isEmpty ? _gym.text : s.gym;
    if (!widget.demo && [gym, _user.text, _pass.text].any((x) => x.trim().isEmpty)) {
      return setState(() => _error = 'Isi semua kolom dulu.');
    }
    setState(() => _error = null);
    try {
      await s.login(gym, _user.text, _pass.text);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Text(appName, style: context.text.displaySmall),
                  Text('Masuk dengan nomor WhatsApp atau username.', style: context.text.bodyLarge),
                  if (s.notice != null && _error == null) Note(s.notice!),
                  if (s.gym.isEmpty && !widget.demo)
                    TextField(
                      controller: _gym,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Kode gym'),
                    ),
                  if (!widget.demo) ...[
                    TextField(
                      controller: _user,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: 'Nomor WhatsApp atau username'),
                    ),
                    TextField(
                      controller: _pass,
                      obscureText: !_show,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _go(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          tooltip: _show ? 'Sembunyikan password' : 'Tampilkan password',
                          icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                          onPressed: () => setState(() => _show = !_show),
                        ),
                      ),
                    ),
                  ],
                  if (_error != null) Note(_error!, mood: Mood.bad),
                  BusyButton(widget.demo ? 'Coba dengan data contoh' : 'Masuk', _go),
                  if (widget.demo)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Muted('Atau coba sebagai'),
                        for (final e in const {'coach': 'Coach', 'admin': 'Admin', 'pemilik': 'Pemilik'}.entries)
                          ActionChip(label: Text(e.value), onPressed: () => _as(e.key)),
                      ],
                    ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => CodeScreen(demo: widget.demo, gym: _gym.text, phone: _user.text),
                      ),
                    ),
                    child: const Text('Login pertama atau lupa password'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => RegisterScreen(demo: widget.demo)),
                    ),
                    child: const Text('Daftar member baru'),
                  ),
                  if (widget.demo) const Muted('Ini versi contoh tanpa server. Catatan hilang saat aplikasi ditutup.'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordForm extends StatefulWidget {
  const PasswordForm({super.key, this.first = false});

  /// Login pertama memakai password sementara.
  final bool first;
  @override
  State<PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<PasswordForm> {
  final _old = TextEditingController(), _new = TextEditingController(), _again = TextEditingController();
  String? _error;
  @override
  void dispose() {
    for (final c in [_old, _new, _again]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    final e = _new.text.length < 10
        ? 'Password baru minimal 10 karakter.'
        : _new.text != _again.text
        ? 'Ulangi password baru dengan isian yang sama.'
        : null;
    setState(() => _error = e);
    if (e != null) return;
    final s = AppState.of(context);
    try {
      await s.changePassword(_old.text, _new.text);
      if (!mounted || widget.first) return;
      Navigator.pop(context);
      toast(context, 'Password sudah diganti.');
    } on ApiError catch (x) {
      if (mounted) setState(() => _error = x.message);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: widget.first ? const EdgeInsets.all(20) : EdgeInsets.zero,
    child: SheetBody('Ganti password', [
      if (widget.first) const Text('Password sementara hanya untuk login pertama. Buat password Anda sendiri.'),
      for (final (c, l) in [
        (_old, widget.first ? 'Password sementara' : 'Password sekarang'),
        (_new, 'Password baru, minimal 10 karakter'),
        (_again, 'Ulangi password baru'),
      ])
        TextField(
          controller: c,
          obscureText: true,
          decoration: InputDecoration(labelText: l),
        ),
      if (_error != null) Note(_error!, mood: Mood.bad),
      BusyButton('Simpan', _go),
      if (widget.first) BusyButton('Keluar', AppState.of(context).logout, outlined: true),
    ]),
  );
}
