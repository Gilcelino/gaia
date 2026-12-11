enum AssistantPhase { hidden, listening, processing, result }

/// Estado da tela do assistente. Também trafega entre o app e a
/// sobreposição do Android (outro motor Flutter), por isso vira Map.
class AssistantState {
  const AssistantState({
    this.phase = AssistantPhase.hidden,
    this.transcript = '',
    this.reply = '',
    this.ok = true,
  });

  final AssistantPhase phase;
  final String transcript; // o que a pessoa falou
  final String reply; // o que a Gaia respondeu
  final bool ok;

  static const hidden = AssistantState();

  AssistantState copyWith({AssistantPhase? phase, String? transcript, String? reply, bool? ok}) =>
      AssistantState(
        phase: phase ?? this.phase,
        transcript: transcript ?? this.transcript,
        reply: reply ?? this.reply,
        ok: ok ?? this.ok,
      );

  Map<String, dynamic> toMap() =>
      {'phase': phase.name, 'transcript': transcript, 'reply': reply, 'ok': ok};

  static AssistantState fromMap(Map m) => AssistantState(
        phase: AssistantPhase.values.firstWhere((p) => p.name == m['phase'],
            orElse: () => AssistantPhase.hidden),
        transcript: (m['transcript'] as String?) ?? '',
        reply: (m['reply'] as String?) ?? '',
        ok: (m['ok'] as bool?) ?? true,
      );
}
