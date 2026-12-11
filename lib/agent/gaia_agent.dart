import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';

import '../assistant/assistant_state.dart';
import '../config.dart';
import '../nlu/command_processor.dart';
import '../voice/voice_engine.dart';

enum Sender { user, gaia, system }

class ChatMessage {
  ChatMessage(this.sender, this.text, {this.ok = true, DateTime? time, this.details = const []})
      : time = time ?? DateTime.now();
  final Sender sender;
  final String text;
  final bool ok;
  final DateTime time;
  final List<String> details;

  Map<String, dynamic> toMap() => {
        's': sender.name,
        't': text,
        'ok': ok,
        'time': time.millisecondsSinceEpoch,
        'd': details,
      };

  static ChatMessage fromMap(Map m) => ChatMessage(
        Sender.values.firstWhere((s) => s.name == m['s'], orElse: () => Sender.system),
        (m['t'] as String?) ?? '',
        ok: (m['ok'] as bool?) ?? true,
        time: DateTime.fromMillisecondsSinceEpoch((m['time'] as int?) ?? 0),
        details: ((m['d'] as List?) ?? const []).cast<String>(),
      );
}

/// Onde a tela do assistente está sendo mostrada.
enum Presentation { none, inApp, compactWindow, systemOverlay }

/// O que muda de plataforma para plataforma: onde/como mostrar o assistente.
abstract class AgentHost {
  /// Decide e abre a tela do assistente.
  Future<Presentation> present(AssistantState s);

  /// Atualiza a tela aberta.
  void update(Presentation p, AssistantState s);

  /// Fecha a tela.
  Future<void> dismiss(Presentation p);

  /// Algo mudou (estado de voz, mensagens, assistente).
  void changed();
}

/// O assistente em si: escuta, entende, executa, responde e controla a tela
/// do assistente. Não depende de widgets, então roda tanto no app (desktop)
/// quanto dentro do serviço em segundo plano do Android.
class GaiaAgent {
  GaiaAgent(this.host);

  final AgentHost host;
  AppConfig? config;
  CommandProcessor? processor;
  VoiceEngine? _voice;

  VoiceState voiceState = VoiceState.stopped;
  String voiceDetail = '';
  final messages = <ChatMessage>[];

  AssistantState assistant = AssistantState.hidden;
  Presentation presentation = Presentation.none;

  final _tts = FlutterTts();
  bool _ttsReady = false;
  int _session = 0; // invalida timers de sessões antigas do assistente
  Timer? _dismissTimer;

  bool get configured => (config?.haToken ?? '').isNotEmpty;
  int get entityCount => processor?.entityCount ?? 0;

  Future<void> init() async {
    config = await AppConfig.load();
    processor = CommandProcessor(config!);
    host.changed();
    if (!configured) {
      _system('Configure a URL e o token do Home Assistant (ícone ⚙).');
      return;
    }
    await refreshEntities();
    await startVoice();
  }

  Future<void> reloadConfig() async {
    await _voice?.dispose();
    _voice = null;
    voiceState = VoiceState.stopped;
    config = await AppConfig.load();
    processor = CommandProcessor(config!);
    _ttsReady = false;
    host.changed();
    if (!configured) return;
    await refreshEntities();
    await startVoice();
  }

  Future<void> refreshEntities() async {
    try {
      await processor!.refresh();
      _voice?.updateCommandWords(_commandWords);
      _system('Home Assistant conectado: ${processor!.entityCount} dispositivos.');
    } catch (e) {
      _system('Não consegui conectar no Home Assistant: $e', ok: false);
    }
  }

  Future<void> startVoice() async {
    final c = config!;
    await _voice?.dispose();
    _voice = VoiceEngine(
      wakePhrases: c.wakePhraseList,
      sensitivity: c.sensitivity,
      onWarning: (w) => _system(w, ok: false),
      modelAsset: c.voskAsset,
      modelUrl: c.voskUrl,
      onState: _onVoiceState,
      onPartial: (p) {
        if (assistant.phase == AssistantPhase.listening) {
          _setAssistant(assistant.copyWith(transcript: p));
        }
      },
      onCommand: (text) => runCommand(text, fromVoice: true),
      commandWords: _commandWords,
    );
    await _voice!.start();
  }

  /// Palavras dos comandos da casa para o reconhecedor (vazio = livre).
  Set<String> get _commandWords => (config?.focusedCommands ?? false) && processor != null
      ? processor!.vocabulary
      : const {};

  Future<void> stopVoice() async {
    await _voice?.stop();
  }

  Future<void> toggleListening() async {
    if (voiceState == VoiceState.stopped || voiceState == VoiceState.error) {
      await startVoice();
    } else {
      await stopVoice();
    }
  }

  Future<void> dispose() async {
    _dismissTimer?.cancel();
    await _voice?.dispose();
    _voice = null;
  }

  // ------------------------------------------------------------- voz → UI

  void _onVoiceState(VoiceState s, [String? detail]) {
    final prev = voiceState;
    voiceState = s;
    voiceDetail = detail ?? '';
    host.changed();
    if (s == VoiceState.listening && prev != VoiceState.listening) {
      _openAssistant();
    } else if (s == VoiceState.waitingWake &&
        detail == 'tempo esgotado' &&
        assistant.phase == AssistantPhase.listening) {
      _finish(
          const AssistantState(
              phase: AssistantPhase.result, reply: 'Não ouvi nenhum comando.', ok: false),
          seconds: 1.5);
    }
  }

  Future<void> _openAssistant() async {
    _dismissTimer?.cancel();
    _session++;
    const s = AssistantState(phase: AssistantPhase.listening);
    assistant = s;
    if (presentation == Presentation.none) {
      presentation = await host.present(s);
    }
    _setAssistant(assistant);
  }

  void _setAssistant(AssistantState s) {
    assistant = s;
    host.update(presentation, s);
    host.changed();
  }

  /// Executa um comando (falado ou digitado) e responde.
  Future<void> runCommand(String text, {bool fromVoice = false}) async {
    text = text.trim();
    if (text.isEmpty || processor == null) return;
    final session = _session;
    messages.insert(0, ChatMessage(Sender.user, text));
    if (fromVoice) {
      _setAssistant(AssistantState(phase: AssistantPhase.processing, transcript: text));
    } else {
      host.changed();
    }

    final report = await processor!.execute(text);
    messages.insert(0, ChatMessage(Sender.gaia, report.reply, ok: report.ok, details: report.details));
    if (messages.length > 60) messages.removeRange(60, messages.length);
    host.changed();

    if (fromVoice && session == _session) {
      _setAssistant(AssistantState(
          phase: AssistantPhase.result, transcript: text, reply: report.reply, ok: report.ok));
      await _speak(report.reply);
      if (session == _session) {
        _dismissTimer?.cancel();
        _dismissTimer = Timer(Duration(seconds: config!.overlaySeconds), () => _dismiss(session));
      }
    } else if (!fromVoice) {
      await _speak(report.reply);
    }
  }

  void _finish(AssistantState s, {double seconds = 2}) {
    final session = _session;
    _setAssistant(s);
    _dismissTimer?.cancel();
    _dismissTimer = Timer(Duration(milliseconds: (seconds * 1000).round()), () => _dismiss(session));
  }

  /// Fecha a tela do assistente e volta a esperar o "Hey Gaia".
  Future<void> _dismiss(int session) async {
    if (session != _session) return;
    _dismissTimer?.cancel();
    final p = presentation;
    presentation = Presentation.none;
    assistant = AssistantState.hidden;
    host.changed();
    await host.dismiss(p);
  }

  void dismissAssistant() => _dismiss(_session);

  // ------------------------------------------------------------------ fala

  Future<void> _speak(String text) async {
    final c = config;
    if (c == null || !c.speakReplies || text.isEmpty) return;
    if (!(Platform.isAndroid || Platform.isWindows)) return; // Linux: só texto
    try {
      if (!_ttsReady) {
        await _tts.setLanguage('pt-BR');
        await _tts.awaitSpeakCompletion(true);
        _ttsReady = true;
      }
      _voice?.muted = true;
      await _tts.speak(text).timeout(const Duration(seconds: 20), onTimeout: () => null);
    } catch (_) {
      // Sem voz em português instalada: segue só com texto.
    } finally {
      await Future.delayed(const Duration(milliseconds: 250)); // eco do alto-falante
      _voice?.muted = false;
    }
  }

  void _system(String text, {bool ok = true}) {
    messages.insert(0, ChatMessage(Sender.system, text, ok: ok));
    host.changed();
  }

  // ------------------------------------------- serialização (Android)

  Map<String, dynamic> snapshot() => {
        'type': 'snapshot',
        'voiceState': voiceState.name,
        'voiceDetail': voiceDetail,
        'assistant': assistant.toMap(),
        'presentation': presentation.name,
        'configured': configured,
        'name': config?.assistantName ?? 'Gaia',
        'messages': messages.take(30).map((m) => m.toMap()).toList(),
      };
}
