import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'agent/gaia_agent.dart';
import 'assistant/assistant_state.dart';
import 'config.dart';
import 'platform/android_background.dart';
import 'platform/desktop_window.dart';
import 'voice/voice_engine.dart';

export 'agent/gaia_agent.dart' show ChatMessage, Sender, Presentation;

/// O que a interface usa. Duas formas de funcionar:
///  - Desktop: o agente (voz + comandos) roda aqui mesmo, no app.
///  - Android: o agente roda no serviço em segundo plano (sobrevive ao app
///    ser fechado); aqui só recebemos o estado e mandamos comandos.
class GaiaCore extends ChangeNotifier implements AgentHost {
  AppConfig? config;

  VoiceState voiceState = VoiceState.stopped;
  String voiceDetail = '';
  List<ChatMessage> messages = [];
  AssistantState assistant = AssistantState.hidden;
  Presentation presentation = Presentation.none;
  bool _configured = false;

  GaiaAgent? _agent; // só no desktop
  bool get _android => Platform.isAndroid;
  bool get configured => _agent?.configured ?? _configured;

  /// Nome do assistente ("Gaia", "José"...).
  String get name {
    final n = config?.assistantName.trim() ?? '';
    return n.isEmpty ? 'Gaia' : n;
  }

  Future<void> init() async {
    config = await AppConfig.load();
    _configured = config!.haToken.isNotEmpty;
    notifyListeners();
    if (_android) {
      await _initAndroid();
    } else {
      DesktopWindow.instance.keepRunningOnClose = config!.backgroundMode;
      DesktopWindow.instance.onQuit = () => _agent?.dispose();
      _agent = GaiaAgent(this);
      await _agent!.init();
    }
  }

  // ------------------------------------------------------------- Android

  Future<void> _initAndroid() async {
    AndroidService.listen(_onServiceData);
    WakelockPlus.enable().catchError((_) {});
    if (!_configured) {
      messages = [ChatMessage(Sender.system, 'Configure a URL e o token do Home Assistant (ícone ⚙).')];
      notifyListeners();
      return;
    }
    await _ensureServiceRunning();
  }

  Future<void> _ensureServiceRunning() async {
    if (await AndroidService.running) {
      AndroidService.send(ServiceCmd.hello);
      return;
    }
    // O microfone precisa ser liberado com o app aberto, antes do serviço.
    final rec = AudioRecorder();
    final micOk = await rec.hasPermission();
    rec.dispose();
    if (!micOk) {
      _localMessage('Sem permissão de microfone.', ok: false);
      return;
    }
    final err = await AndroidService.start(config!);
    if (err != null) _localMessage('Não consegui iniciar o serviço de escuta: $err', ok: false);
  }

  void _onServiceData(Object data) {
    if (data is! Map || data['type'] != 'snapshot') return;
    voiceState = VoiceState.values.firstWhere((v) => v.name == data['voiceState'],
        orElse: () => VoiceState.stopped);
    voiceDetail = (data['voiceDetail'] as String?) ?? '';
    assistant = AssistantState.fromMap((data['assistant'] as Map?) ?? const {});
    presentation = Presentation.values.firstWhere((p) => p.name == data['presentation'],
        orElse: () => Presentation.none);
    _configured = (data['configured'] as bool?) ?? _configured;
    messages = ((data['messages'] as List?) ?? const [])
        .whereType<Map>()
        .map(ChatMessage.fromMap)
        .toList();
    notifyListeners();
  }

  void _localMessage(String text, {bool ok = true}) {
    messages = [ChatMessage(Sender.system, text, ok: ok), ...messages];
    notifyListeners();
  }

  // ------------------------------------------------------------- ações da UI

  Future<void> reloadConfig() async {
    config = await AppConfig.load();
    _configured = config!.haToken.isNotEmpty;
    if (_android) {
      if (await AndroidService.running) {
        // Atualiza o serviço em execução (não reinicia: reiniciar o serviço
        // de microfone pelo app era o que deixava a escuta morta).
        await AndroidService.update(config!);
      } else {
        await _ensureServiceRunning();
      }
    } else {
      DesktopWindow.instance.keepRunningOnClose = config!.backgroundMode;
      await _agent?.reloadConfig();
    }
    notifyListeners();
  }

  Future<void> refreshEntities() async =>
      _android ? AndroidService.send(ServiceCmd.refresh) : await _agent?.refreshEntities();

  Future<void> toggleListening() async {
    if (_android) {
      if (!await AndroidService.running) {
        await _ensureServiceRunning();
      } else {
        AndroidService.send(ServiceCmd.toggle);
      }
    } else {
      await _agent?.toggleListening();
    }
  }

  Future<void> runCommand(String text) async =>
      _android ? AndroidService.send(ServiceCmd.run, {'text': text}) : await _agent?.runCommand(text);

  void dismissAssistant() =>
      _android ? AndroidService.send(ServiceCmd.dismiss) : _agent?.dismissAssistant();

  // ------------------------------------------- AgentHost (desktop)

  @override
  Future<Presentation> present(AssistantState s) async {
    if (await DesktopWindow.instance.isForeground()) return Presentation.inApp;
    await DesktopWindow.instance.enterCompact();
    return Presentation.compactWindow;
  }

  @override
  void update(Presentation p, AssistantState s) {}

  @override
  Future<void> dismiss(Presentation p) async {
    if (p == Presentation.compactWindow) await DesktopWindow.instance.leaveCompact();
  }

  @override
  void changed() {
    final a = _agent;
    if (a == null) return;
    voiceState = a.voiceState;
    voiceDetail = a.voiceDetail;
    messages = List.of(a.messages);
    assistant = a.assistant;
    presentation = a.presentation;
    notifyListeners();
  }

  @override
  void dispose() {
    _agent?.dispose();
    super.dispose();
  }
}
