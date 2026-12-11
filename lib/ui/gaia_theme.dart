import 'package:flutter/material.dart';

/// Paleta do design (fundo azul-noite, neon ciano → violeta → rosa → laranja).
class GaiaColors {
  static const bgTop = Color(0xFF070B14);
  static const bgBottom = Color(0xFF0A111E);
  static const card = Color(0xFF0D1626);
  static const cardBorder = Color(0xFF1C3354);
  static const text = Color(0xFFE8EEF8);
  static const textDim = Color(0xFF8B9BB4);
  static const cyan = Color(0xFF3FD0FF);
  static const blue = Color(0xFF2F7BFF);
  static const violet = Color(0xFF8A5CFF);
  static const pink = Color(0xFFE356F5);
  static const orange = Color(0xFFFF8A4C);
  static const ok = Color(0xFF34D399);
  static const error = Color(0xFFFF6B7A);

  static const ring = [cyan, blue, violet, pink, orange, cyan];
  static const title = [cyan, blue, violet, pink];
}

ThemeData gaiaTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorSchemeSeed: GaiaColors.cyan,
  );
  return base.copyWith(
    scaffoldBackgroundColor: GaiaColors.bgTop,
    textTheme: base.textTheme.apply(bodyColor: GaiaColors.text, displayColor: GaiaColors.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: GaiaColors.text,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: GaiaColors.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: GaiaColors.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: GaiaColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: GaiaColors.cyan, width: 1.4),
      ),
    ),
  );
}

/// Fundo com degradê escuro e um leve brilho azul no topo.
class GaiaBackground extends StatelessWidget {
  const GaiaBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [GaiaColors.bgTop, GaiaColors.bgBottom],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.62),
              radius: 0.9,
              colors: [GaiaColors.blue.withValues(alpha: 0.10), Colors.transparent],
            ),
          ),
          child: child,
        ),
      );
}

/// Texto com degradê (usado no "G A I A").
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, required this.style, this.colors = GaiaColors.title});
  final String text;
  final TextStyle style;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => LinearGradient(colors: colors).createShader(r),
        child: Text(text, style: style),
      );
}
