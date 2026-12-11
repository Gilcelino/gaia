import 'package:flutter/material.dart';

import '../assistant/assistant_state.dart';
import 'gaia_theme.dart';
import 'glow_ring.dart';

/// Tela estilo "Ok Google": fundo escurecido, anel no centro, texto falado,
/// resposta e barras de voz. Usada dentro do app, na janela compacta do
/// desktop e na sobreposição do Android.
class AssistantView extends StatelessWidget {
  const AssistantView({super.key, required this.state, this.onDismiss, this.compact = false});

  final AssistantState state;
  final VoidCallback? onDismiss;

  /// Janela pequena do desktop: sem fundo de tela cheia.
  final bool compact;

  String get _ringLabel => switch (state.phase) {
        AssistantPhase.listening => 'Ouvindo...',
        AssistantPhase.processing => 'Executando...',
        AssistantPhase.result => state.ok ? 'Pronto' : 'Ops',
        AssistantPhase.hidden => '',
      };

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final ringSize = (size.shortestSide * (compact ? 0.62 : 0.72)).clamp(180.0, 340.0);
    final listening = state.phase == AssistantPhase.listening;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onDismiss,
      child: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 1.1,
            colors: [
              const Color(0xFF0A1222).withValues(alpha: compact ? 1 : 0.88),
              const Color(0xFF020409).withValues(alpha: compact ? 1 : 0.94),
            ],
          ),
          borderRadius: compact ? BorderRadius.circular(24) : null,
        ),
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(flex: 3),
              GlowRing(
                size: ringSize,
                active: listening || state.phase == AssistantPhase.processing,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: state.phase == AssistantPhase.result
                      ? Icon(
                          state.ok ? Icons.check_rounded : Icons.close_rounded,
                          key: ValueKey(state.ok),
                          size: ringSize * 0.22,
                          color: state.ok ? GaiaColors.ok : GaiaColors.error,
                        )
                      : Text(
                          _ringLabel,
                          key: ValueKey(_ringLabel),
                          style: TextStyle(
                            fontSize: ringSize * 0.085,
                            fontWeight: FontWeight.w300,
                            color: GaiaColors.text.withValues(alpha: 0.85),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Column(
                    key: ValueKey('${state.phase}${state.transcript}${state.reply}'),
                    children: [
                      if (state.transcript.isNotEmpty)
                        Text(
                          '"${state.transcript}"',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 17, fontStyle: FontStyle.italic, color: GaiaColors.textDim),
                        ),
                      if (state.phase == AssistantPhase.result && state.reply.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          state.reply,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 20, color: GaiaColors.text, height: 1.3),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Spacer(flex: 2),
              AnimatedOpacity(
                opacity: listening ? 1 : 0.25,
                duration: const Duration(milliseconds: 400),
                child: VoiceBars(active: listening, width: compact ? 180 : 240),
              ),
              SizedBox(height: compact ? 20 : 36),
            ],
          ),
        ),
      ),
    );
  }
}
