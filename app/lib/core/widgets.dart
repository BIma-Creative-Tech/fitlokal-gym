import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'theme.dart';

class Panel extends StatelessWidget {
  const Panel({super.key, this.title, this.action, this.color, this.onTap, required this.children});
  final String? title;
  final Widget? action;
  final Color? color;
  final VoidCallback? onTap;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Theme.of(context).colorScheme.surfaceContainer,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (title != null)
              Row(
                spacing: 8,
                children: [
                  Expanded(child: Text(title!, style: context.text.titleMedium)),
                  ?action,
                ],
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// Halaman gulir dengan jarak tetap antar bagian.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) {
    final l = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      itemCount: children.length,
      itemBuilder: (_, i) => children[i],
      separatorBuilder: (_, _) => const SizedBox(height: 14),
    );
    return onRefresh == null ? l : RefreshIndicator(onRefresh: onRefresh!, child: l);
  }
}

class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: LinearGradient(
        colors: [context.tone.hero, context.tone.heroEnd],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: children),
      ),
    ),
  );
}

/// Angka besar dengan keterangan di bawahnya.
class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key, this.onDark = false});
  final String value, label;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: context.text.headlineSmall?.copyWith(color: onDark ? Colors.white : null)),
      Text(label, style: context.text.bodySmall?.copyWith(color: onDark ? const Color(0xffcfdcec) : null)),
    ],
  );
}

class StatRow extends StatelessWidget {
  const StatRow(this.items, {super.key, this.onDark = false});
  final List<(String, String)> items;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: [for (final (v, l) in items) Expanded(child: Stat(v, l, onDark: onDark))],
  );
}

enum Mood { plain, good, warn, bad }

class Pill extends StatelessWidget {
  const Pill(this.label, [this.mood = Mood.plain, Key? key]) : super(key: key);
  final String label;
  final Mood mood;
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final (fg, bg) = switch (mood) {
      Mood.good => (t.good, t.goodBg),
      Mood.warn => (t.warn, t.warnBg),
      Mood.bad => (t.bad, t.badBg),
      Mood.plain => (Theme.of(context).colorScheme.primary, t.soft),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(label, style: context.text.labelSmall?.copyWith(color: fg)),
      ),
    );
  }
}

class Line extends StatelessWidget {
  const Line(this.title, this.sub, {super.key, this.trailing, this.leading, this.onTap});
  final String title, sub;
  final Widget? trailing, leading;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        spacing: 12,
        children: [
          ?leading,
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall),
                if (sub.isNotEmpty) Text(sub, style: context.text.bodySmall),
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

/// Daftar baris dengan garis pemisah.
class Lines extends StatelessWidget {
  const Lines(this.children, {super.key, this.empty = 'Belum ada data.'});
  final List<Widget> children;
  final String empty;
  @override
  Widget build(BuildContext context) => children.isEmpty
      ? Muted(empty)
      : Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider()),
              children[i],
            ],
          ],
        );
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.center = false});
  final String text;
  final bool center;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: context.text.bodySmall, textAlign: center ? TextAlign.center : null);
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.mood = Mood.warn});
  final String text;
  final Mood mood;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: mood == Mood.bad ? context.tone.badBg : context.tone.warnBg,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        text,
        style: context.text.bodyMedium?.copyWith(color: mood == Mood.bad ? context.tone.bad : context.tone.warn),
      ),
    ),
  );
}

class Choice<T> extends StatelessWidget {
  const Choice(this.options, this.value, this.onChanged, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final e in options.entries)
        ChoiceChip(
          label: Text(e.value),
          selected: e.key == value,
          onSelected: (_) => onChanged(e.key),
          showCheckmark: false,
          selectedColor: Theme.of(context).colorScheme.primary,
          labelStyle: context.text.labelMedium?.copyWith(
            color: e.key == value ? Theme.of(context).colorScheme.onPrimary : null,
          ),
        ),
    ],
  );
}

class Segments<T extends Object> extends StatelessWidget {
  const Segments(this.options, this.value, this.onChanged, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<T>(
      showSelectedIcon: false,
      segments: [
        for (final e in options.entries)
          ButtonSegment(
            value: e.key,
            label: FittedBox(child: Text(e.value)),
          ),
      ],
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    ),
  );
}

class Pick<T> extends StatelessWidget {
  const Pick(this.label, this.options, this.value, this.onChanged, {super.key});
  final String label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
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
    onChanged: (v) => onChanged(v as T),
  );
}

void toast(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

Future<T?> sheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (c) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
    child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), child: builder(c)),
  ),
);

class SheetBody extends StatelessWidget {
  const SheetBody(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: 14,
    children: [
      Text(title, style: context.text.headlineMedium),
      ...children,
    ],
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  required String yes,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title, style: c.text.headlineSmall),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: c.tone.bad, foregroundColor: Colors.white) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

/// Tombol yang terkunci selama bekerja dan menampilkan pesan bila gagal.
class BusyButton extends StatefulWidget {
  const BusyButton(this.label, this.onPressed, {super.key, this.outlined = false});
  final String label;
  final Future<void> Function()? onPressed;
  final bool outlined;
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;
  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _busy || widget.onPressed == null ? null : _go;
    final child = _busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
        : Text(widget.label);
    return widget.outlined ? OutlinedButton(onPressed: on, child: child) : FilledButton(onPressed: on, child: child);
  }
}

class ChartPoint {
  ChartPoint(this.label, this.value, this.detail);
  final String label, detail;
  final double value;
}

/// Grafik garis atau batang. Ketuk untuk membaca nilai satu titik; nilai terakhir tampil sejak awal.
class Chart extends StatefulWidget {
  const Chart(this.points, {super.key, this.bars = false, this.height = 150, this.format});
  final List<ChartPoint> points;
  final bool bars;
  final double height;
  final String Function(double)? format;
  @override
  State<Chart> createState() => _ChartState();
}

class _ChartState extends State<Chart> {
  int? _sel;
  @override
  void didUpdateWidget(Chart old) {
    super.didUpdateWidget(old);
    if (old.points.length != widget.points.length) _sel = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.points;
    if (p.isEmpty) return const Muted('Belum ada data.');
    final i = min(_sel ?? p.length - 1, p.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(p[i].detail, style: context.text.titleSmall),
        LayoutBuilder(
          builder: (c, box) {
            void pick(Offset o) => setState(() {
              final n = p.length, w = box.maxWidth;
              _sel = (widget.bars ? (o.dx / w * n).floor() : (n == 1 ? 0 : ((o.dx - 8) / (w - 16) * (n - 1)).round()))
                  .clamp(0, n - 1);
            });
            return Semantics(
              label: 'Grafik. ${p.map((x) => x.detail).join('. ')}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: CustomPaint(
                  size: Size(box.maxWidth, widget.height),
                  painter: _ChartPainter(
                    p,
                    i,
                    widget.bars,
                    context.tone,
                    Theme.of(context).colorScheme.surfaceContainer,
                    context.text.labelSmall!.copyWith(color: context.tone.muted),
                    widget.format ?? (x) => x.round().toString(),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.p, this.sel, this.bars, this.t, this.surface, this.style, this.format);
  final List<ChartPoint> p;
  final int sel;
  final bool bars;
  final Tone t;
  final Color surface;
  final TextStyle style;
  final String Function(double) format;
  void _text(Canvas c, String s, Offset at, double w, {bool end = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: w);
    tp.paint(c, Offset(end ? at.dx - tp.width : at.dx, at.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final v = p.map((x) => x.value), hi = v.reduce(max), lo = bars ? 0.0 : v.reduce(min);
    final pad = bars ? 0.0 : max((hi - lo) * .15, hi * .02), a = bars ? 0.0 : lo - pad, b = hi + pad;
    final h = size.height - 20, top = 24.0, n = p.length, span = b - a == 0 ? 1 : b - a;
    double y(double x) => top + (h - top) * (1 - (x - a) / span);
    final grid = Paint()
      ..color = t.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, h), Offset(size.width, h), grid);
    canvas.drawLine(Offset(0, y(hi)), Offset(size.width, y(hi)), grid);
    _text(canvas, format(hi), Offset(0, y(hi) - 23), size.width);
    if (bars) {
      final w = size.width / n, bw = min(28.0, w - 4);
      for (var i = 0; i < n; i++) {
        if (p[i].value <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(w * i + (w - bw) / 2, y(p[i].value), w * i + (w + bw) / 2, h),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()..color = i == sel ? t.blue : t.blue.withValues(alpha: .45),
        );
      }
    } else {
      Offset at(int i) => Offset(n == 1 ? size.width / 2 : 8 + (size.width - 16) * i / (n - 1), y(p[i].value));
      canvas.drawLine(Offset(at(sel).dx, top), Offset(at(sel).dx, h), grid);
      if (n > 1) {
        canvas.drawPath(
          Path()..addPolygon([for (var i = 0; i < n; i++) at(i)], false),
          Paint()
            ..color = t.blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round,
        );
      }
      for (var i = 0; i < n; i++) {
        if (n > 20 && i != sel) continue;
        canvas.drawCircle(at(i), i == sel ? 7 : 5, Paint()..color = surface);
        canvas.drawCircle(at(i), i == sel ? 5 : 3, Paint()..color = t.blue);
      }
    }
    _text(canvas, p.first.label, Offset(0, h + 4), size.width / 2);
    if (n > 1) _text(canvas, p.last.label, Offset(size.width, h + 4), size.width / 2, end: true);
  }

  @override
  bool shouldRepaint(_ChartPainter o) => o.p != p || o.sel != sel || o.t != t;
}

/// Batang mendatar berlabel, dipakai untuk set per otot.
class HBars extends StatelessWidget {
  const HBars(this.items, {super.key, this.maxValue});
  final List<(String, double, String)> items;
  final double? maxValue;
  @override
  Widget build(BuildContext context) {
    final hi = max(maxValue ?? 0, items.fold(1.0, (a, x) => max(a, x.$2)));
    return Column(
      spacing: 8,
      children: [
        for (final (l, v, s) in items)
          Row(
            spacing: 10,
            children: [
              SizedBox(width: 104, child: Text(l, style: context.text.bodySmall)),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: v / hi,
                    minHeight: 10,
                    color: context.tone.green,
                    backgroundColor: context.tone.line,
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(s, style: context.text.labelSmall, textAlign: TextAlign.end),
              ),
            ],
          ),
      ],
    );
  }
}
