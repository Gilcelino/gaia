import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'gaia_theme.dart';

/// Anel neon com luzes suaves:
///  - as cores giram devagar em volta do anel;
///  - o brilho "respira" (cresce e diminui lentamente);
///  - um feixe de luz branca percorre o anel;
///  - quando [active] (ouvindo), tudo acelera de forma gradual, sem trancos.
class GlowRing extends StatefulWidget {
  const GlowRing({super.key, required this.size, this.active = false, this.child});

  final double size;
  final bool active;
  final Widget? child;

  @override
  State<GlowRing> createState() => _GlowRingState();
}

class _GlowRingState extends State<GlowRing> with TickerProviderStateMixin {
  // Relógio contínuo: as fases avançam com velocidade variável, então mudar
  // de "parado" para "ouvindo" nunca causa salto na animação.
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: const Duration(hours: 1))..repeat();
  late final AnimationController _energy = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900), value: widget.active ? 1 : 0);

  double _colorPhase = 0, _breathPhase = 0, _cometPhase = 0;
  Duration _last = Duration.zero;

  @override
  void didUpdateWidget(GlowRing old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _energy.forward() : _energy.reverse();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _energy.dispose();
    super.dispose();
  }

  void _advance() {
    final now = _clock.lastElapsedDuration ?? Duration.zero;
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt <= 0 || dt > 0.5) return;
    final e = Curves.easeInOut.transform(_energy.value);
    _colorPhase += dt * (0.35 + 1.2 * e); // rad/s: volta lenta → mais rápida
    _breathPhase += dt * (1.4 + 3.0 * e); // respiração ~4,5 s → ~1,4 s
    _cometPhase += dt * (0.9 + 2.2 * e);
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_clock, _energy]),
          builder: (_, child) {
            _advance();
            final e = Curves.easeInOut.transform(_energy.value);
            final breath = 0.5 + 0.5 * math.sin(_breathPhase); // 0..1 suave
            return CustomPaint(
              painter: _RingPainter(
                colorAngle: _colorPhase,
                cometAngle: _cometPhase,
                glow: 0.55 + 0.25 * breath + 0.25 * e,
                spread: 0.85 + 0.15 * breath + 0.35 * e * breath,
              ),
              child: child,
            );
          },
          child: Center(child: widget.child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.colorAngle,
    required this.cometAngle,
    required this.glow,
    required this.spread,
  });

  final double colorAngle; // rotação das cores
  final double cometAngle; // posição do feixe de luz
  final double glow; // intensidade do brilho (0..1+)
  final double spread; // quanto o halo se espalha

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final w = size.width;
    final r = w * 0.36;
    final rect = Rect.fromCircle(center: c, radius: r);
    final colors = SweepGradient(colors: GaiaColors.ring, transform: GradientRotation(colorAngle))
        .createShader(rect);

    // Halo colorido bem difuso atrás de tudo.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.16 * spread
        ..shader = colors
        ..color = Colors.white.withValues(alpha: (0.22 * glow).clamp(0, 1))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.09 * spread),
    );

    // Interior escuro com leve reflexo azul.
    canvas.drawCircle(
      c,
      r - w * 0.012,
      Paint()
        ..shader = RadialGradient(colors: [
          GaiaColors.blue.withValues(alpha: 0.08 + 0.06 * glow),
          const Color(0xFF05070D).withValues(alpha: 0.9),
        ]).createShader(rect),
    );

    // Brilho médio + traço principal.
    for (final (stroke, blur, alpha) in [
      (w * 0.05, w * 0.03 * spread, 0.65 * glow),
      (w * 0.022, 0.0, 1.0),
    ]) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..shader = colors
        ..color = Colors.white.withValues(alpha: alpha.clamp(0, 1));
      if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawCircle(c, r, p);
    }

    // Feixe de luz branca percorrendo o anel (cauda suave).
    final comet = SweepGradient(
      colors: [
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0.85),
        Colors.white.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.78, 0.97, 1.0],
      transform: GradientRotation(cometAngle),
    ).createShader(rect);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.03
        ..shader = comet
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.012),
    );

    // Filete branco fino no centro do traço.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.005
        ..color = Colors.white.withValues(alpha: 0.35 + 0.25 * glow.clamp(0, 1)),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}
/// Ondas de som saindo dos lados do anel (tela principal).
class SideWaves extends StatefulWidget {
  const SideWaves({super.key, required this.height, required this.ringRadius});
  final double height;
  final double ringRadius;

  @override
  State<SideWaves> createState() => _SideWavesState();
}

class _SideWavesState extends State<SideWaves> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) =>
              CustomPaint(painter: _WavesPainter(phase: _c.value * math.pi * 2, ringR: widget.ringRadius)),
        ),
      );
}

class _WavesPainter extends CustomPainter {
  _WavesPainter({required this.phase, required this.ringR});
  final double phase;
  final double ringR;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final amp = size.height * 0.22;
    for (var k = 0; k < 4; k++) {
      final path = Path();
      final freq = 0.018 + k * 0.004;
      final ph = phase * (k.isEven ? 1 : -1) + k * 1.3;
      for (double x = 0; x <= size.width; x += 2) {
        final d = (x - cx).abs();
        // Envelope: maior perto da borda do anel, some longe e dentro dele.
        final e = math.exp(-math.pow((d - ringR * 1.35) / (ringR * 0.55), 2));
        final y = cy + amp * e * math.sin(x * freq + ph) * (1 - k * 0.18);
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(colors: [
          Colors.transparent,
          GaiaColors.blue.withValues(alpha: 0.7 - k * 0.12),
          GaiaColors.cyan.withValues(alpha: 0.2),
          GaiaColors.blue.withValues(alpha: 0.7 - k * 0.12),
          Colors.transparent,
        ], stops: const [0.05, 0.3, 0.5, 0.7, 0.95]).createShader(Offset.zero & size)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) => old.phase != phase;
}

/// Barras de áudio animadas (rodapé da tela do assistente).
class VoiceBars extends StatefulWidget {
  const VoiceBars({super.key, this.active = true, this.width = 220, this.height = 48});
  final bool active;
  final double width;
  final double height;

  @override
  State<VoiceBars> createState() => _VoiceBarsState();
}

class _VoiceBarsState extends State<VoiceBars> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            painter: _BarsPainter(t: _c.value, active: widget.active),
          ),
        ),
      );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({required this.t, required this.active});
  final double t;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 29;
    final gap = size.width / n;
    final mid = n ~/ 2;
    for (var i = 0; i < n; i++) {
      final dist = (i - mid).abs() / mid;
      final env = math.pow(1 - dist, 1.6).toDouble();
      final wobble = active
          ? 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 2 * 2 + i * 0.9) * math.cos(t * math.pi * 2 + i * 0.37))
          : 0.12;
      final h = math.max(3.0, size.height * env * wobble);
      final x = i * gap + gap / 2;
      final p = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = gap * 0.45
        ..color = Color.lerp(GaiaColors.cyan, GaiaColors.blue, dist)!.withValues(alpha: 0.4 + 0.6 * env);
      canvas.drawLine(Offset(x, size.height / 2 - h / 2), Offset(x, size.height / 2 + h / 2), p);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.t != t || old.active != active;
}
