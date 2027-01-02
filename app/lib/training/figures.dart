import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Peraga gerakan: orang garis yang bergerak di antara dua posisi. Diam bila pengguna mematikan animasi.
class MoveFigure extends StatefulWidget {
  const MoveFigure(this.pattern, {super.key, this.size = 52, this.animate = false});
  final String pattern;
  final double size;
  final bool animate;
  @override
  State<MoveFigure> createState() => _MoveFigureState();
}

class _MoveFigureState extends State<MoveFigure> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animate && !MediaQuery.disableAnimationsOf(context)) {
      _c.repeat(reverse: true);
    } else {
      _c.value = 1; // posisi akhir lebih mudah dikenali daripada posisi berdiri
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppState.of(context).library.poses[widget.pattern];
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(color: context.tone.soft, borderRadius: BorderRadius.circular(12)),
      child: p == null
          ? Icon(Icons.directions_run, color: Theme.of(context).colorScheme.primary)
          : CustomPaint(
              painter: _FigurePainter(p, widget.pattern, _c, Theme.of(context).colorScheme.primary, context.tone),
            ),
    );
  }
}

class _FigurePainter extends CustomPainter {
  _FigurePainter(this.p, this.pattern, this.a, this.ink, this.t) : super(repaint: a);
  final List<List<List<double>>> p;
  final String pattern;
  final Animation<double> a;
  final Color ink;
  final Tone t;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 120, k = Curves.easeInOut.transform(a.value);
    Offset at(int i) =>
        Offset(p[0][i][0] + (p[1][i][0] - p[0][i][0]) * k, p[0][i][1] + (p[1][i][1] - p[0][i][1]) * k) * s;
    Paint pen(double w, [Color? c]) => Paint()
      ..color = c ?? ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(List<int> l, Paint q) => canvas.drawPath(Path()..addPolygon([for (final i in l) at(i)], false), q);
    canvas.drawLine(Offset(6, 113) * s, Offset(114, 113) * s, pen(2, t.line));
    if (p[0].length > 7) line([4, 7, 8], pen(6, ink.withValues(alpha: .45)));
    line([1, 4], pen(9));
    line([4, 5, 6], pen(7));
    line([1, 2, 3], pen(6));
    canvas.drawCircle(at(0), 8 * s, Paint()..color = ink);
    if (!const ['pushup', 'plank', 'crunch', 'legpress'].contains(pattern)) {
      canvas.drawCircle(at(3), 6 * s, Paint()..color = t.orange);
    }
  }

  @override
  bool shouldRepaint(_FigurePainter o) => o.p != p || o.ink != ink;
}

Mood recoveryMood(int p) => p < 50
    ? Mood.bad
    : p < 80
    ? Mood.warn
    : Mood.good;
String recoveryText(int p) => p < 50
    ? 'Masih lelah'
    : p < 80
    ? 'Sebagian pulih'
    : 'Siap dilatih';

/// Peta badan depan dan belakang. Ketuk satu otot untuk melihat detailnya.
class BodyMap extends StatelessWidget {
  const BodyMap(this.recovery, {super.key, required this.onTap});
  final Map<String, int> recovery;
  final ValueChanged<String> onTap;
  // Elips tiap otot pada kanvas 240 × 226: pusat x, pusat y, jari-jari x, jari-jari y.
  static const areas = {
    'Bahu': [
      [42.0, 46.0, 8.0, 7.0],
      [78.0, 46.0, 8.0, 7.0],
      [162.0, 46.0, 8.0, 7.0],
      [198.0, 46.0, 8.0, 7.0],
    ],
    'Dada': [
      [51.0, 58.0, 8.5, 7.0],
      [69.0, 58.0, 8.5, 7.0],
    ],
    'Bisep': [
      [37.0, 66.0, 4.5, 10.0],
      [83.0, 66.0, 4.5, 10.0],
    ],
    'Perut': [
      [60.0, 82.0, 10.0, 14.0],
    ],
    'Paha depan': [
      [51.0, 130.0, 7.0, 22.0],
      [69.0, 130.0, 7.0, 22.0],
    ],
    'Punggung': [
      [171.0, 62.0, 8.5, 14.0],
      [189.0, 62.0, 8.5, 14.0],
    ],
    'Trisep': [
      [157.0, 66.0, 4.5, 10.0],
      [203.0, 66.0, 4.5, 10.0],
    ],
    'Punggung bawah': [
      [180.0, 87.0, 9.0, 7.0],
    ],
    'Glute': [
      [171.0, 105.0, 8.0, 8.0],
      [189.0, 105.0, 8.0, 8.0],
    ],
    'Paha belakang': [
      [171.0, 136.0, 7.0, 18.0],
      [189.0, 136.0, 7.0, 18.0],
    ],
    'Betis': [
      [172.0, 178.0, 5.5, 14.0],
      [188.0, 178.0, 5.5, 14.0],
    ],
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        AspectRatio(
          aspectRatio: 240 / 210,
          child: LayoutBuilder(
            builder: (_, b) => GestureDetector(
              onTapUp: (d) {
                final k = b.maxWidth / 240, o = d.localPosition / k;
                String? best;
                var near = 14.0;
                for (final e in areas.entries) {
                  for (final a in e.value) {
                    final dx = (o.dx - a[0]).abs() - a[2], dy = (o.dy - a[1]).abs() - a[3];
                    final dist = Offset(dx < 0 ? 0 : dx, dy < 0 ? 0 : dy).distance;
                    if (dist < near) {
                      near = dist;
                      best = e.key;
                    }
                  }
                }
                if (best != null) onTap(best);
              },
              child: Semantics(
                label: 'Peta pemulihan otot. ${recovery.entries.map((e) => '${e.key} ${e.value} persen').join(', ')}',
                child: CustomPaint(painter: _BodyPainter(recovery, t), size: Size.infinite),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 14,
          children: [
            for (final (c, l) in [(t.green, 'Siap'), (t.orange, 'Sebagian'), (t.bad, 'Lelah')])
              Row(
                spacing: 6,
                children: [
                  CircleAvatar(radius: 6, backgroundColor: c),
                  Text(l, style: context.text.bodySmall),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter(this.r, this.t);
  final Map<String, int> r;
  final Tone t;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 240);
    Paint pen(double w) => Paint()
      ..color = t.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final x in [60.0, 180.0]) {
      canvas.drawCircle(Offset(x, 17), 11, Paint()..color = t.line);
      final body = Path()
        ..addPolygon([Offset(x - 15, 44), Offset(x + 15, 44), Offset(x + 11, 100), Offset(x - 11, 100)], true);
      canvas
        ..drawPath(body, Paint()..color = t.line)
        ..drawPath(body, pen(12));
      for (final s in [-1, 1]) {
        canvas
          ..drawPath(
            Path()..addPolygon([Offset(x + 19 * s, 46), Offset(x + 24 * s, 72), Offset(x + 28 * s, 98)], false),
            pen(11),
          )
          ..drawPath(
            Path()..addPolygon([Offset(x + 9 * s, 106), Offset(x + 9 * s, 150), Offset(x + 8 * s, 200)], false),
            pen(17),
          );
      }
    }
    for (final e in BodyMap.areas.entries) {
      final p = r[e.key] ?? 100;
      final c = p < 50
          ? t.bad
          : p < 80
          ? t.orange
          : t.green;
      for (final a in e.value) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(a[0], a[1]), width: a[2] * 2, height: a[3] * 2),
          Paint()..color = c,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BodyPainter o) => o.r != r || o.t != t;
}
