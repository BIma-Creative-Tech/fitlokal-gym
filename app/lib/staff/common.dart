import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';

/// Memuat data dari server. Saat dimuat ulang, isi lama tetap tampil. Pesan gagal selalu punya tombol coba lagi.
class Loaded extends StatefulWidget {
  const Loaded(this.load, this.builder, {super.key}) : box = false;

  /// Untuk lembar bawah, yang tingginya mengikuti isi.
  const Loaded.box(this.load, this.builder, {super.key}) : box = true;
  final bool box;
  final Future<dynamic> Function(AppState s) load;
  final Widget Function(BuildContext context, dynamic data, Future<void> Function() reload) builder;
  @override
  State<Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<Loaded> {
  dynamic _data;
  bool _ready = false;
  String? _error;
  int _n = 0;
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final n = ++_n;
    try {
      final d = await widget.load(AppState.read(context));
      if (!mounted || n != _n) return;
      setState(() {
        _data = d;
        _ready = true;
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted && n == _n) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      if (widget.box) {
        return _error == null
            ? const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()))
            : SheetBody('Belum bisa dimuat', [
                Note(_error!, mood: Mood.bad),
                BusyButton('Coba lagi', _go, outlined: true),
              ]);
      }
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : PageList(
              onRefresh: _go,
              children: [
                Note(_error!, mood: Mood.bad),
                BusyButton('Coba lagi', _go, outlined: true),
              ],
            );
    }
    final w = widget.builder(context, _data, _go);
    if (_error == null) return w;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Note('${_error!} Data di bawah bisa jadi sudah lama.'),
        ),
        Expanded(child: w),
      ],
    );
  }
}

/// Satu kolom isian. `show` menyembunyikan kolom yang tidak berlaku, dan isinya tidak ikut dikirim.
class Field {
  const Field.text(
    this.key,
    this.label, {
    this.value,
    this.help,
    this.type,
    this.required = false,
    this.caps = TextCapitalization.none,
    this.min = 0,
    this.show,
  }) : options = null,
       kind = 'text';
  const Field.count(this.key, this.label, {this.value, this.help, this.required = false, this.show})
    : min = 0,
      options = null,
      kind = 'count',
      type = TextInputType.number,
      caps = TextCapitalization.none;
  const Field.decimal(this.key, this.label, {this.value, this.help, this.required = false, this.show})
    : min = 0,
      options = null,
      kind = 'decimal',
      type = const TextInputType.numberWithOptions(decimal: true),
      caps = TextCapitalization.none;

  /// Diketik tanggal-bulan-tahun, lebih cepat daripada kalender untuk tanggal lahir.
  const Field.date(this.key, this.label, {this.value, this.help, this.required = false, this.show})
    : min = 0,
      options = null,
      kind = 'date',
      type = TextInputType.datetime,
      caps = TextCapitalization.none;

  /// Diketik 18.30 atau 18:30, dikirim sebagai 18:30.
  const Field.time(this.key, this.label, {this.value, this.help, this.required = false, this.show})
    : min = 0,
      options = null,
      kind = 'time',
      type = TextInputType.datetime,
      caps = TextCapitalization.none;
  const Field.pick(this.key, this.label, Map<String?, String> this.options, {this.value, this.show})
    : min = 0,
      kind = 'pick',
      type = null,
      caps = TextCapitalization.none,
      required = false,
      help = null;
  const Field.check(this.key, this.label, {this.value = false, this.help, this.show})
    : min = 0,
      options = null,
      kind = 'check',
      type = null,
      caps = TextCapitalization.none,
      required = false;
  final String key, label, kind;
  final Object? value;
  final String? help;
  final TextInputType? type;
  final TextCapitalization caps;
  final bool required;

  /// Jumlah huruf minimal. Hanya untuk teks.
  final int min;
  final Map<String?, String>? options;
  final bool Function(Map<String, dynamic> v)? show;
}

/// Tanggal dari 12-05-1998, 12/5/1998, atau 12 5 1998. Null bila tanggalnya tidak ada.
String? parseDate(String s) {
  final m = RegExp(r'^\s*(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4})\s*$').firstMatch(s);
  if (m == null) return null;
  final d = DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  return d.month == int.parse(m[2]!) && d.day == int.parse(m[1]!) ? isoDay(d) : null;
}

/// 18:30 dari 18.30, 18:30, atau 7. Null bila jamnya tidak ada.
String? parseTime(String s) {
  final m = RegExp(r'^\s*(\d{1,2})(?:[.: ](\d{2}))?\s*$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m[1]!), n = int.parse(m[2] ?? '0');
  return h < 24 && n < 60 ? '${'$h'.padLeft(2, '0')}:${'$n'.padLeft(2, '0')}' : null;
}

/// Isian yang ditolak di ponsel, sebelum dikirim ke server.
class FormError extends ApiError {
  FormError(String message) : super('form', message);
}

/// Menjalankan pekerjaan di luar tombol. Pesan gagalnya tampil di bawah layar.
Future<void> guard(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
  } on ApiError catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

String _dateText(Object? iso) => iso == null ? '' : '$iso'.split('-').reversed.join('-');

/// Formulir di lembar bawah. Nilai kosong dikirim sebagai null. Pesan gagal tampil di dalam lembar, dan isian tidak hilang.
class FormSheet extends StatefulWidget {
  const FormSheet(this.title, this.fields, this.onSubmit, {super.key, this.yes = 'Simpan', this.top = const []});
  final String title, yes;
  final List<Field> fields;
  final List<Widget> top;

  /// Lembar tertutup sendiri bila berhasil. Hasilnya diteruskan ke pemanggil.
  final Future<Object?> Function(Map<String, dynamic> v) onSubmit;
  @override
  State<FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<FormSheet> {
  late final _v = {for (final f in widget.fields) f.key: f.value};
  late final _c = {
    for (final f in widget.fields)
      if (f.kind != 'pick' && f.kind != 'check')
        f.key: TextEditingController(
          text: switch (f.kind) {
            'date' => _dateText(f.value),
            'time' => '${f.value ?? ''}'.replaceAll(':', '.'),
            'count' => f.value == null ? '' : ang(f.value as num),
            'decimal' => f.value == null ? '' : kgText(f.value as num),
            _ => '${f.value ?? ''}',
          },
        ),
  };
  String? _error;
  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool _shown(Field f) => f.show?.call(_v) ?? true;

  Future<void> _go() async {
    final out = <String, dynamic>{};
    for (final f in widget.fields.where(_shown)) {
      if (!_c.containsKey(f.key)) {
        out[f.key] = _v[f.key];
        continue;
      }
      final t = _c[f.key]!.text.trim();
      if (t.isEmpty) {
        if (f.required) return setState(() => _error = 'Isi ${f.label.toLowerCase()} dulu.');
        out[f.key] = null;
        continue;
      }
      final x = switch (f.kind) {
        'count' => parseCount(t)?.round(),
        'decimal' => parseNum(t),
        'date' => parseDate(t),
        'time' => parseTime(t),
        _ => t,
      };
      if (x is String && x.length < f.min) {
        return setState(() => _error = '${f.label} minimal ${f.min} huruf.');
      }
      if (x == null || x is num && x < 0) return setState(() => _error = '${f.label} belum benar.');
      out[f.key] = x;
    }
    setState(() => _error = null);
    final nav = Navigator.of(context);
    try {
      final r = await widget.onSubmit(out);
      if (mounted) nav.pop(r ?? true);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => SheetBody(widget.title, [
    ...widget.top,
    for (final f in widget.fields.where(_shown))
      switch (f.kind) {
        'pick' => Pick<String?>(f.label, f.options!, _v[f.key] as String?, (v) => setState(() => _v[f.key] = v)),
        'check' => CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(f.label),
          subtitle: f.help == null ? null : Text(f.help!, style: context.text.bodySmall),
          value: _v[f.key] == true,
          onChanged: (v) => setState(() => _v[f.key] = v),
        ),
        _ => TextField(
          key: ValueKey(f.key),
          controller: _c[f.key],
          keyboardType: f.type,
          textCapitalization: f.caps,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: f.label,
            helperText:
                f.help ??
                switch (f.kind) {
                  'date' => 'Contoh 12-05-1998',
                  'time' => 'Contoh 18.30',
                  _ => null,
                },
            helperMaxLines: 3,
          ),
        ),
      },
    if (_error != null) Note(_error!, mood: Mood.bad),
    BusyButton(widget.yes, _go),
  ]);
}

const methods = {'cash': 'Tunai', 'transfer': 'Transfer', 'edc': 'EDC', 'qris': 'QRIS'};

/// Rp1,2 jt. Dipakai di tempat sempit, angka lengkapnya selalu ada di tempat lain.
String rpShort(num x) {
  String n(num v) => ang(v, 1).replaceFirst(RegExp(r',0$'), '');
  return x.abs() >= 1e9
      ? 'Rp${n(x / 1e9)} M'
      : x.abs() >= 1e6
      ? 'Rp${n(x / 1e6)} jt'
      : x.abs() >= 1e4
      ? 'Rp${ang(x / 1e3)} rb'
      : rp(x);
}

/// Baris dengan pil di bawah judul, supaya nama panjang dan huruf besar tetap muat.
class PersonLine extends StatelessWidget {
  const PersonLine(this.name, this.sub, {super.key, this.pills = const [], this.onTap, this.trailing});
  final String name, sub;
  final List<Widget> pills;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        spacing: 12,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: context.tone.soft,
            child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(), style: context.text.titleSmall),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(name, style: context.text.titleSmall),
                if (sub.isNotEmpty) Text(sub, style: context.text.bodySmall),
                if (pills.isNotEmpty) Wrap(spacing: 6, runSpacing: 4, children: pills),
              ],
            ),
          ),
          ?trailing,
          if (onTap != null) Icon(Icons.chevron_right, size: 20, color: context.tone.muted),
        ],
      ),
    ),
  );
}

String hariLagi(String? until) {
  if (until == null) return 'Belum pernah aktif';
  final n = daysBetween(now(), DateTime.parse(until));
  return switch (n) {
    0 => 'Habis hari ini',
    < 0 => 'Habis ${-n} hari lalu',
    _ => '$n hari lagi',
  };
}

Future<void> openWhatsApp(BuildContext context, String phone, String text) async {
  final ok = await AppState.read(context)
      .openLink('https://wa.me/${phone.replaceAll(RegExp(r'\D'), '')}?text=${Uri.encodeComponent(text)}');
  if (!ok && context.mounted) toast(context, 'WhatsApp tidak bisa dibuka di ponsel ini.');
}
