import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/util.dart';
import '../core/widgets.dart';
import '../nutrition/logic.dart';
import '../training/logic.dart' show bmi;
import '../training/models.dart';
import 'training.dart' show goals;

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});
  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  /// Berapa hari ke belakang dari hari ini, supaya pilihan "hari ini" ikut berganti saat lewat tengah malam.
  int _back = 0;
  String _chart = 'kcal';
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context);
    if (!s.consent('health')) {
      return PageList(
        children: [
          Panel(
            title: 'Catatan makan',
            children: [
              const Muted(
                'Catatan makan, air minum, dan target kalori termasuk data kesehatan, jadi baru disimpan setelah Anda mengizinkan. Izinnya bisa dicabut di Profil.',
              ),
              BusyButton('Izinkan pencatatan', () => s.setConsent('health', true)),
            ],
          ),
        ],
      );
    }
    final today = dayOf(now()), day = DateTime(today.year, today.month, today.day - _back);
    final l = s.entriesOn(day), sum = totalOf(l), t = s.prefs.target, glasses = s.waterOn(day);
    return PageList(
      onRefresh: s.refresh,
      children: [
        _Week(today, _back, (b) => setState(() => _back = b)),
        if (t == null)
          Panel(
            title: 'Target harian',
            children: [
              const Muted('Target kalori dan gizi dihitung dari tinggi, berat, dan tujuan Anda.'),
              FilledButton(
                onPressed: () => sheet(context, (_) => const TargetSheet()),
                child: const Text('Atur target'),
              ),
              if (l.isNotEmpty) Text('Sudah dicatat: ${ang(sum.kcal)} kkal, protein ${ang(sum.protein)} g'),
            ],
          )
        else
          Panel(
            title: _back == 0 ? 'Hari ini' : tgl(day, year: true),
            action: TextButton(
              onPressed: () => sheet(context, (_) => const TargetSheet()),
              child: const Text('Ubah target'),
            ),
            children: [MacroSummary(sum, t.macro), Muted(_advice(sum, t.macro))],
          ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => startScan(context, day),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Scan'),
              ),
            ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => sheet(context, (_) => FoodSheet(day, mealAt(now()))),
                icon: const Icon(Icons.search),
                label: const Text('Cari'),
              ),
            ),
          ],
        ),
        for (final m in meals)
          Panel(
            title: m,
            action: IconButton(
              tooltip: 'Tambah $m',
              icon: const Icon(Icons.add),
              onPressed: () => sheet(context, (_) => FoodSheet(day, m)),
            ),
            children: [
              Lines([
                for (final x in l.where((x) => x.meal == m))
                  Line(
                    x.name,
                    '${x.qty == 1 ? '' : '${kgText(x.qty)} × '}${x.serving ?? '1 porsi'} · protein ${ang(x.total.protein)} g',
                    trailing: Text('${ang(x.total.kcal)} kkal', style: context.text.labelMedium),
                    onTap: () => sheet(context, (_) => EntrySheet(x, saved: true)),
                  ),
              ], empty: 'Belum dicatat.'),
            ],
          ),
        Panel(
          title: 'Air minum',
          action: Text('$glasses dari 8 gelas', style: context.text.bodySmall),
          children: [_Water(glasses, (n) => s.setWater(day, n))],
        ),
        _history(s, today, t),
        const Muted('Nilai gizi adalah perkiraan, bukan saran medis.', center: true),
      ],
    );
  }

  String _advice(Macro x, Macro t) {
    final left = t.protein - x.protein;
    return [
      x.kcal > t.kcal * 1.05 ? 'Kalori lewat ${ang(x.kcal - t.kcal)} dari target.' : null,
      left > 5
          ? 'Protein kurang ${ang(left)} g, setara ${max(1, (left / 31).round())} potong dada ayam (100 g).'
          : 'Kebutuhan protein terpenuhi.',
    ].nonNulls.join(' ');
  }

  Widget _history(AppState s, DateTime today, Target? t) {
    final days = [for (var i = 13; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
    final logged = [
      for (final d in days)
        if (s.entriesOn(d).isNotEmpty) totalOf(s.entriesOn(d)),
    ];
    final kcal = _chart == 'kcal', unit = kcal ? 'kkal' : 'g';
    return Panel(
      title: '14 hari terakhir',
      children: [
        Segments(const {'kcal': 'Kalori', 'protein': 'Protein'}, _chart, (v) => setState(() => _chart = v)),
        if (logged.isEmpty)
          const Muted('Grafik muncul setelah ada makanan yang dicatat.')
        else ...[
          Chart(
            [
              for (final d in days)
                () {
                  final l = s.entriesOn(d), x = totalOf(l), v = kcal ? x.kcal : x.protein;
                  return ChartPoint(
                    tgl(d),
                    v,
                    '${hari[d.weekday - 1]}, ${tgl(d)}: ${l.isEmpty ? 'belum dicatat' : '${ang(v)} $unit'}',
                  );
                }(),
            ],
            bars: true,
            format: (v) => '${ang(v)} $unit',
          ),
          Muted(
            '${t == null ? '' : 'Protein tercapai ${logged.where((x) => x.protein >= t.macro.protein * .9).length} dari ${logged.length} hari yang dicatat. '}Rata-rata ${ang(logged.fold(0.0, (a, x) => a + x.kcal) / logged.length)} kkal per hari.',
          ),
        ],
      ],
    );
  }
}

class _Week extends StatelessWidget {
  const _Week(this.today, this.back, this.onPick);
  final DateTime today;
  final int back;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), c = Theme.of(context).colorScheme;
    return Row(
      spacing: 6,
      children: [
        for (var i = 6; i >= 0; i--)
          Expanded(
            child: () {
              final d = DateTime(today.year, today.month, today.day - i), on = i == back;
              final has = s.entriesOn(d).isNotEmpty, ink = on ? c.onPrimary : c.onSurface;
              return Semantics(
                button: true,
                selected: on,
                label: '${tgl(d)}${has ? ', ada catatan' : ''}',
                excludeSemantics: true,
                child: Material(
                  color: on ? c.primary : c.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onPick(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          FittedBox(
                            child: Text(hari[d.weekday - 1], style: context.text.labelSmall?.copyWith(color: ink)),
                          ),
                          Text('${d.day}', style: context.text.titleLarge?.copyWith(color: ink)),
                          Icon(Icons.circle, size: 6, color: has ? context.tone.orange : Colors.transparent),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ),
      ],
    );
  }
}

/// Cincin kalori dengan tiga batang gizi. Dipakai di Nutrisi dan Beranda.
class MacroSummary extends StatelessWidget {
  const MacroSummary(this.sum, this.target, {super.key});
  final Macro sum, target;
  @override
  Widget build(BuildContext context) {
    final over = sum.kcal > target.kcal * 1.05, left = target.kcal - sum.kcal;
    return Row(
      spacing: 18,
      children: [
        Semantics(
          label: '${ang(sum.kcal)} dari ${ang(target.kcal)} kalori',
          excludeSemantics: true,
          child: SizedBox.square(
            dimension: 124,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: (sum.kcal / target.kcal).clamp(0, 1),
                  strokeWidth: 11,
                  strokeCap: StrokeCap.round,
                  color: over ? context.tone.bad : context.tone.blue,
                  backgroundColor: context.tone.line,
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(ang(left.abs()), style: context.text.headlineMedium),
                        Text(left < 0 ? 'kkal lebih' : 'kkal tersisa', style: context.text.bodySmall),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              for (final (l, v, t, c) in [
                ('Protein', sum.protein, target.protein, context.tone.blue),
                ('Karbohidrat', sum.carbs, target.carbs, context.tone.orange),
                ('Lemak', sum.fat, target.fat, context.tone.green),
              ])
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(l, style: context.text.labelMedium),
                        Text('${ang(v)} dari ${ang(t)} g', style: context.text.bodySmall),
                      ],
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: t <= 0 ? 0 : (v / t).clamp(0, 1),
                        minHeight: 7,
                        color: c,
                        backgroundColor: context.tone.line,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Water extends StatelessWidget {
  const _Water(this.n, this.onPick);
  final int n;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 1; i <= 8; i++)
        Expanded(
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Gelas $i',
            isSelected: i <= n,
            // Ketuk gelas terakhir sekali lagi untuk menguranginya.
            onPressed: () => onPick(i == n ? i - 1 : i),
            icon: Icon(
              i <= n ? Icons.water_drop : Icons.water_drop_outlined,
              color: i <= n ? context.tone.blue : context.tone.muted,
            ),
          ),
        ),
    ],
  );
}

/// Mencari dari daftar, memakai lagi yang sering dimakan, atau membuat makanan sendiri.
class FoodSheet extends StatefulWidget {
  const FoodSheet(this.day, this.meal, {super.key});
  final DateTime day;
  final String meal;
  @override
  State<FoodSheet> createState() => _FoodSheetState();
}

class _FoodSheetState extends State<FoodSheet> {
  String _q = '';
  Entry _entry(Food f) => Entry(
    id: uuid(),
    on: widget.day,
    meal: widget.meal,
    name: f.name,
    serving: f.serving,
    qty: 1,
    per: f.per,
    source: f.own ? 'sendiri' : 'daftar',
  );
  Future<void> _open(Widget child) async {
    final ok = await sheet<bool>(context, (_) => child);
    if (ok == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.of(context), q = _q.trim(), hits = searchFoods([...s.ownFoods, ...s.foods], q);
    final recent = q.isEmpty ? s.recentFoods : const <Entry>[];
    String sub(Macro m, String? serving) =>
        '${serving ?? '1 porsi'} · ${ang(m.kcal)} kkal · protein ${ang(m.protein)} g';
    return SheetBody('Tambah ${widget.meal.toLowerCase()}', [
      TextField(
        onChanged: (v) => setState(() => _q = v),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(hintText: 'Nasi, ayam, telur', prefixIcon: Icon(Icons.search)),
      ),
      if (recent.isNotEmpty)
        Panel(
          title: 'Sering dicatat',
          children: [
            Lines([
              for (final x in recent)
                Line(
                  x.name,
                  sub(x.per, x.serving),
                  onTap: () => _open(EntrySheet(x.copyWith(id: uuid(), on: widget.day, meal: widget.meal))),
                ),
            ]),
          ],
        ),
      Panel(
        title: q.isEmpty ? 'Daftar makanan' : '${hits.length} makanan',
        children: [
          Lines(
            [
              for (final f in hits.take(40))
                Line(f.name, sub(f.per, f.serving), onTap: () => _open(EntrySheet(_entry(f)))),
            ],
            empty: s.foods.isEmpty
                ? 'Daftar makanan belum terunduh. Sambungkan internet, atau isi sendiri.'
                : 'Tidak ditemukan. Coba kata lain, scan, atau isi sendiri.',
          ),
          if (hits.length > 40) const Muted('Ketik nama makanan untuk mempersempit daftar.'),
        ],
      ),
      OutlinedButton.icon(
        onPressed: () => _open(OwnFoodSheet(widget.day, widget.meal, q)),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Isi sendiri'),
      ),
    ]);
  }
}

class EntrySheet extends StatefulWidget {
  const EntrySheet(this.entry, {super.key, this.saved = false});
  final Entry entry;

  /// Sudah ada di catatan, jadi bisa dihapus.
  final bool saved;
  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late double _qty = widget.entry.qty;
  late String _meal = widget.entry.meal;
  @override
  Widget build(BuildContext context) {
    final x = widget.entry.copyWith(qty: _qty, meal: _meal), t = x.total, s = AppState.of(context);
    return SheetBody(x.name, [
      StatRow([(ang(t.kcal), 'kkal'), ('${ang(t.protein)} g', 'protein')]),
      StatRow([('${ang(t.carbs)} g', 'karbohidrat'), ('${ang(t.fat)} g', 'lemak')]),
      Line('Jumlah', x.serving ?? '1 porsi', trailing: Stepper2(_qty, (v) => setState(() => _qty = v))),
      Pick('Waktu makan', {for (final m in meals) m: m}, _meal, (v) => setState(() => _meal = v)),
      BusyButton('Simpan', () async {
        await s.saveEntry(x);
        if (context.mounted) Navigator.pop(context, true);
      }),
      if (widget.saved)
        BusyButton('Hapus', () async {
          await s.remove('food', x.id);
          if (context.mounted) Navigator.pop(context);
        }, outlined: true),
    ]);
  }
}

/// Jumlah porsi, naik turun setengah.
class Stepper2 extends StatelessWidget {
  const Stepper2(this.value, this.onChanged, {super.key, this.low = .5});
  final double value, low;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.outlined(
        tooltip: 'Kurangi porsi',
        onPressed: value - .5 < low ? null : () => onChanged(value - .5),
        icon: const Icon(Icons.remove),
      ),
      SizedBox(
        width: 44,
        child: Text(kgText(value), textAlign: TextAlign.center, style: context.text.titleMedium),
      ),
      IconButton.outlined(
        tooltip: 'Tambah porsi',
        onPressed: value >= 20 ? null : () => onChanged(value + .5),
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

class OwnFoodSheet extends StatefulWidget {
  const OwnFoodSheet(this.day, this.meal, this.name, {super.key});
  final DateTime day;
  final String meal, name;
  @override
  State<OwnFoodSheet> createState() => _OwnFoodSheetState();
}

class _OwnFoodSheetState extends State<OwnFoodSheet> {
  static const _fields = {
    'kcal': ('Kalori (kkal)', 5000),
    'protein': ('Protein (g), boleh kosong', 500),
    'carbs': ('Karbohidrat (g), boleh kosong', 1000),
    'fat': ('Lemak (g), boleh kosong', 500),
  };
  late final _name = TextEditingController(text: widget.name);
  final _c = {for (final k in _fields.keys) k: TextEditingController()};
  String? _error;
  @override
  void dispose() {
    for (final c in [_name, ..._c.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    if (n.isEmpty) return setState(() => _error = 'Isi nama makanan.');
    final v = <String, double>{};
    for (final MapEntry(:key, value: (label, hi)) in _fields.entries) {
      final t = _c[key]!.text.trim(), x = t.isEmpty && key != 'kcal' ? 0.0 : (key == 'kcal' ? parseCount : parseNum)(t);
      if (x == null || x < 0 || x > hi) {
        return setState(() => _error = '${label.split(' (').first} harus antara 0 dan ${ang(hi)}.');
      }
      v[key] = x;
    }
    await AppState.of(context).saveEntry(
      Entry(id: uuid(), on: widget.day, meal: widget.meal, name: n, qty: 1, per: Macro.fromJson(v), source: 'sendiri'),
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => SheetBody('Isi sendiri', [
    const Muted('Lihat label kemasan untuk satu porsi. Makanan ini muncul lagi di "Sering dicatat".'),
    TextField(
      controller: _name,
      maxLength: 80,
      decoration: const InputDecoration(labelText: 'Nama makanan', counterText: ''),
    ),
    for (final e in _fields.entries)
      TextField(
        controller: _c[e.key],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: e.value.$1),
      ),
    if (_error != null) Note(_error!, mood: Mood.bad),
    BusyButton('Simpan', _save),
  ]);
}

// ---- scan
Future<void> startScan(BuildContext context, DateTime day) async {
  final s = AppState.of(context);
  if (!s.consent('scan_ai')) {
    final ok = await sheet<bool>(
      context,
      (c) => SheetBody('Izinkan scan makanan', [
        const Text('Foto makanan dikirim ke layanan AI untuk menilai kalori dan gizinya.'),
        const Muted(
          'Foto tidak disimpan di server gym, dan lokasi di dalam foto dihapus sebelum dikirim. Pastikan tidak ada wajah orang di foto. Izinnya bisa dicabut di Profil.',
        ),
        BusyButton('Izinkan', () async {
          await s.setConsent('scan_ai', true);
          if (c.mounted) Navigator.pop(c, true);
        }),
      ]),
    );
    if (ok != true || !context.mounted) return;
  }
  final camera = await sheet<bool>(
    context,
    (c) => SheetBody('Scan makanan', [
      const Muted('Foto dari atas dengan cahaya cukup. Sendok di samping piring membantu menilai ukuran porsi.'),
      FilledButton.icon(
        onPressed: () => Navigator.pop(c, true),
        icon: const Icon(Icons.photo_camera_outlined),
        label: const Text('Ambil foto'),
      ),
      OutlinedButton.icon(
        onPressed: () => Navigator.pop(c, false),
        icon: const Icon(Icons.photo_library_outlined),
        label: const Text('Pilih dari galeri'),
      ),
    ]),
  );
  if (camera == null || !context.mounted) return;
  final Uint8List? photo;
  try {
    photo = await s.pickPhoto(camera);
  } catch (_) {
    if (context.mounted) toast(context, 'Foto tidak bisa dibuka. Cek izin kamera di pengaturan ponsel.');
    return;
  }
  if (photo == null || !context.mounted) return;
  final clean = await cleanPhoto(photo);
  if (!context.mounted) return;
  if (clean == null) return toast(context, 'Foto ini tidak bisa dibaca. Coba foto lain.');
  final n = await sheet<int>(context, (_) => ScanSheet(clean, day));
  if (n != null && context.mounted) toast(context, '$n makanan dicatat.');
}

/// Foto tanpa data tersembunyi. Selain JPEG, gambarnya dibuat ulang dari pikselnya. Null bila tidak bisa dibaca.
Future<Uint8List?> cleanPhoto(Uint8List b) async {
  final jpeg = stripJpeg(b);
  if (jpeg != null) return jpeg;
  try {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(b),
      getTargetSize: (w, h) {
        final k = min(1.0, 640 / max(w, h)); // PNG jauh lebih besar dari JPEG
        return ui.TargetImageSize(width: max(1, (w * k).round()), height: max(1, (h * k).round()));
      },
    );
    final image = (await codec.getNextFrame()).image;
    final d = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return d?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

class ScanSheet extends StatefulWidget {
  const ScanSheet(this.photo, this.day, {super.key});
  final Uint8List photo;
  final DateTime day;
  @override
  State<ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<ScanSheet> {
  List<Entry>? _items;
  final _sure = <String, double>{};
  String? _error, _quota;
  String _meal = mealAt(now());
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final r = await AppState.of(context).api.call('POST', '/my/food-scan', {'image': base64Encode(widget.photo)});
      if (!mounted) return;
      final l = <Entry>[];
      for (final x in r['items']) {
        final e = Entry(
          id: uuid(),
          on: widget.day,
          meal: _meal,
          name: x['name'],
          serving: '${ang(x['grams'])} g',
          qty: 1,
          per: Macro.fromJson(x),
          source: 'scan',
        );
        l.add(e);
        _sure[e.id] = (x['confidence'] as num).toDouble();
      }
      setState(() {
        _items = l;
        _quota = 'Scan ke-${r['scan']['used']} dari ${r['scan']['limit']} hari ini.';
        if (l.isEmpty) _error = 'Tidak ada makanan yang dikenali. Coba foto lebih dekat dan terang.';
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    final s = AppState.of(context), l = _items!;
    for (final x in l) {
      await s.saveEntry(x.copyWith(meal: _meal));
    }
    if (mounted) Navigator.pop(context, l.length);
  }

  @override
  Widget build(BuildContext context) {
    final l = _items, t = totalOf(l ?? const []);
    return SheetBody('Hasil scan', [
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.memory(
          widget.photo,
          height: 170,
          width: double.infinity,
          fit: BoxFit.cover,
          cacheHeight: 600,
          semanticLabel: 'Foto makanan',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
      if (_error != null) ...[
        Note(_error!),
        if (l == null) BusyButton('Coba lagi', _run, outlined: true),
      ] else if (l == null) ...[
        const LinearProgressIndicator(),
        const Muted('Menilai makanan di foto, biasanya kurang dari satu menit.'),
      ],
      if (l != null && l.isNotEmpty) ...[
        StatRow([(ang(t.kcal), 'kkal'), ('${ang(t.protein)} g', 'protein')]),
        Panel(
          children: [
            Lines([
              for (final (i, x) in l.indexed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Line(
                      x.name,
                      '${x.serving} · ${ang(x.total.kcal)} kkal · protein ${ang(x.total.protein)} g',
                      trailing: IconButton(
                        tooltip: 'Hapus ${x.name}',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => l.removeAt(i)),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _sure[x.id]! < .7 ? const Pill('Kurang yakin', Mood.warn) : const SizedBox(),
                        Stepper2(x.qty, (v) => setState(() => l[i] = x.copyWith(qty: v))),
                      ],
                    ),
                  ],
                ),
            ]),
          ],
        ),
        Pick('Waktu makan', {for (final m in meals) m: m}, _meal, (v) => setState(() => _meal = v)),
        const Muted('Porsi dan gizinya perkiraan. Sesuaikan dulu sebelum disimpan.'),
        BusyButton('Simpan ${l.length} makanan', _save),
      ],
      if (_quota != null) Muted(_quota!, center: true),
    ]);
  }
}

// ---- target
class TargetSheet extends StatefulWidget {
  const TargetSheet({super.key});
  @override
  State<TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<TargetSheet> {
  late final AppState _s = AppState.read(context);
  late final Measure? _last = _s.measures.where((m) => m.values['weight'] != null).lastOrNull;
  late final Target? _old = _s.prefs.target;
  late bool _auto = !(_old?.manual ?? false);
  late String _goal = _s.prefs.goal;
  late String? _sex = _s.member['sex'];
  late int _days = switch (_s.routines.expand((r) => r.days).toSet().length) {
    < 2 => 3, // jadwal belum lengkap, pakai angka umum
    final n => n,
  };
  late final _kg = TextEditingController(text: _last == null ? '' : kgText(_last.values['weight']!)),
      _cm = TextEditingController(text: _s.prefs.heightCm == null ? '' : kgText(_s.prefs.heightCm!)),
      _age = TextEditingController(text: '${ageOn(_s.member['born'], now()) ?? ''}'),
      _kcal = TextEditingController(text: _old == null ? '' : '${_old.macro.kcal.round()}'),
      _protein = TextEditingController(text: _old == null ? '' : '${_old.macro.protein.round()}');
  @override
  void dispose() {
    for (final c in [_kg, _cm, _age, _kcal, _protein]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c, double lo, double hi) {
    final x = (c == _kcal ? parseCount : parseNum)(c.text);
    return x == null || x < lo || x > hi ? null : x;
  }

  @override
  Widget build(BuildContext context) {
    final kg = _num(_kg, 20, 350), cm = _num(_cm, 100, 250), age = _num(_age, 10, 100);
    final kcal = _num(_kcal, 1200, 8000), protein = _num(_protein, 20, 500);
    final r = kg == null || cm == null || age == null || _sex == null
        ? null
        : calcTarget(sex: _sex!, age: age.floor(), kg: kg, cm: cm, goal: _goal, days: _days);
    final tooMuch = kcal != null && protein != null && protein * 4 > kcal * .6;
    final Target? t = _auto
        ? r?.target
        : (kcal == null || protein == null || tooMuch ? null : manualTarget(kcal, protein));
    Widget field(String label, TextEditingController c) => TextField(
      controller: c,
      onChanged: (_) => setState(() {}),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
    );
    return SheetBody('Target harian', [
      Segments(const {true: 'Hitung otomatis', false: 'Isi sendiri'}, _auto, (v) => setState(() => _auto = v)),
      if (_auto) ...[
        Pick('Tujuan', goals, _goal, (v) => setState(() => _goal = v)),
        Choice(const {'P': 'Perempuan', 'L': 'Laki-laki'}, _sex, (v) => setState(() => _sex = v)),
        if (ageOn(_s.member['born'], now()) case final n?)
          Muted('Umur $n tahun, dari data member.')
        else
          field('Umur (tahun)', _age),
        field('Berat badan (kg)', _kg),
        field('Tinggi badan (cm)', _cm),
        const Muted('Hari latihan per minggu'),
        Choice({for (var i = 1; i <= 7; i++) i: '$i'}, _days, (v) => setState(() => _days = v)),
      ] else ...[
        field('Kalori (kkal), minimal 1.200', _kcal),
        field('Protein (g), minimal 20', _protein),
        const Muted('Karbohidrat dan lemak dihitung dari sisa kalorinya.'),
        if (tooMuch) const Note('Protein terlalu besar untuk jumlah kalori ini.'),
      ],
      if (t != null)
        Panel(
          title: '${ang(t.macro.kcal)} kkal per hari',
          children: [
            StatRow([
              ('${ang(t.macro.protein)} g', 'protein'),
              ('${ang(t.macro.carbs)} g', 'karbo'),
              ('${ang(t.macro.fat)} g', 'lemak'),
            ]),
          ],
        ),
      if (_auto && (r?.noDeficit ?? false))
        Note(
          bmi(kg!, cm!) < 18.5
              ? 'Berat badan Anda sudah di bawah normal, jadi target kalorinya tidak dikurangi.'
              : 'Untuk usia di bawah 18 tahun, target kalori tidak dikurangi.',
        ),
      const Muted(
        'Angka ini perkiraan. Bila sedang hamil, menyusui, atau punya penyakit tertentu, tanyakan dulu ke dokter atau ahli gizi.',
      ),
      if (t != null)
        BusyButton('Pakai target ini', () async {
          await _s.setPrefs({
            'nutrition': t.toJson(),
            if (_auto) ...{'goal': _goal, 'heightCm': cm},
          });
          // Berat yang diketik ikut tercatat di Progres.
          if (_auto && kg != _last?.values['weight']) await _s.saveWeight(kg!);
          if (context.mounted) Navigator.pop(context);
        })
      else
        const Muted('Lengkapi isian di atas untuk melihat target Anda.'),
    ]);
  }
}
