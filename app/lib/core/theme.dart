import 'package:material_ui/material_ui.dart';

/// Warna di luar ColorScheme. Semua pasangan teks dan latar sudah dipilih untuk mode terang dan gelap.
class Tone extends ThemeExtension<Tone> {
  const Tone({
    required this.hero,
    required this.heroEnd,
    required this.accent,
    required this.muted,
    required this.line,
    required this.soft,
    required this.good,
    required this.goodBg,
    required this.warn,
    required this.warnBg,
    required this.bad,
    required this.badBg,
    required this.blue,
    required this.orange,
    required this.green,
  });
  final Color hero, heroEnd, accent, muted, line, soft, good, goodBg, warn, warnBg, bad, badBg, blue, orange, green;

  static const light = Tone(
    hero: Color(0xff1f3a61),
    heroEnd: Color(0xff2f5f93),
    accent: Color(0xffe38703),
    muted: Color(0xff566370),
    line: Color(0xffdce2e8),
    soft: Color(0xffe6eef7),
    good: Color(0xff14693f),
    goodBg: Color(0xffe0f2e8),
    warn: Color(0xff8a4d00),
    warnBg: Color(0xfffdf0d9),
    bad: Color(0xffb3261e),
    badBg: Color(0xfffbe6e4),
    blue: Color(0xff2f6db5),
    orange: Color(0xffe38703),
    green: Color(0xff078f76),
  );
  static const dark = Tone(
    hero: Color(0xff1b3357),
    heroEnd: Color(0xff28517f),
    accent: Color(0xffe38703),
    muted: Color(0xffa5b2bf),
    line: Color(0xff2f3a46),
    soft: Color(0xff22324a),
    good: Color(0xff6bce9c),
    goodBg: Color(0xff17362a),
    warn: Color(0xfff0bb68),
    warnBg: Color(0xff3d2d12),
    bad: Color(0xfff59a92),
    badBg: Color(0xff43211f),
    blue: Color(0xff4b94d6),
    orange: Color(0xffd07c08),
    green: Color(0xff1f9c8c),
  );
  @override
  Tone copyWith() => this;
  @override
  Tone lerp(Tone? other, double t) => t < .5 ? this : other ?? this;
}

extension ToneOf on BuildContext {
  Tone get tone => Theme.of(this).extension<Tone>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

ThemeData gymTheme(Brightness b) {
  final d = b == Brightness.dark, t = d ? Tone.dark : Tone.light;
  final ink = d ? const Color(0xffedf1f5) : const Color(0xff14202d), card = d ? const Color(0xff1b242e) : Colors.white;
  final brand = d ? const Color(0xff9cc4e8) : const Color(0xff2b4b79);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xff2b4b79), brightness: b).copyWith(
    primary: brand,
    onPrimary: d ? const Color(0xff0f2136) : Colors.white,
    surface: d ? const Color(0xff111820) : const Color(0xfff2f5f8),
    onSurface: ink,
    onSurfaceVariant: t.muted,
    surfaceContainer: card,
    surfaceContainerLow: card,
    surfaceContainerHigh: card,
    error: t.bad,
    outline: t.line,
    outlineVariant: t.line,
  );
  TextStyle disp(double s) =>
      TextStyle(fontFamily: 'BarlowCondensed', fontWeight: FontWeight.w700, fontSize: s, height: 1.1, color: ink);
  TextStyle body(double s, FontWeight w) => TextStyle(fontSize: s, fontWeight: w, height: 1.4, color: ink);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: scheme.surface,
    extensions: [t],
    textTheme: TextTheme(
      displaySmall: disp(36),
      headlineMedium: disp(28),
      headlineSmall: disp(23),
      titleLarge: disp(21),
      titleMedium: body(16, FontWeight.w600),
      titleSmall: body(15, FontWeight.w600),
      bodyLarge: body(16, FontWeight.w400),
      bodyMedium: body(15, FontWeight.w400),
      bodySmall: body(13.5, FontWeight.w400).copyWith(color: t.muted),
      labelLarge: body(15.5, FontWeight.w700),
      labelMedium: body(13, FontWeight.w600),
      labelSmall: body(12.5, FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: disp(24),
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48), shape: shape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        foregroundColor: ink,
        side: BorderSide(color: t.line, width: 1.5),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: t.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: t.line),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: scheme.surface, showDragHandle: true),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
  );
}
