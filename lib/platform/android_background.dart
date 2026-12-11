import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../agent/gaia_agent.dart';
import '../assistant/assistant_state.dart';
import '../config.dart';

// ============================================================================
// Android: a Gaia vive DENTRO do serviço em primeiro plano. O serviço tem seu
// próprio motor Flutter e continua rodando mesmo com o app fechado (arrastado
// para fora da lista de recentes). O app, quando aberto, só mostra o estado e
// envia comandos para o serviço.
// ============================================================================

/// Ponto de entrada do serviço (roda no motor Flutter do serviço).
@pragma('vm:entry-point')
void gaiaServiceCallback() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  FlutterForegroundTask.setTaskHandler(GaiaTaskHandler());
}

/// Mensagens do app para o serviço.
class ServiceCmd {
  static const hello = 'hello'; // app abriu: manda o estado atual
  static const run = 'run'; // comando digitado
  static const reload = 'reload'; // configurações mudaram
  static const refresh = 'refresh'; // recarregar dispositivos do HA
  static const toggle = 'toggle'; // pausar/retomar escuta
  static const dismiss = 'dismiss'; // fechar tela do assistente
}

class GaiaTaskHandler extends TaskHandler implements AgentHost {
  GaiaAgent? _agent;
  Timer? _debounce;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    _agent = GaiaAgent(this);
    await _agent!.init();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await AndroidOverlay.close();
    await _agent?.dispose();
  }

  @override
  void onReceiveData(Object data) {
    final a = _agent;
    if (a == null || data is! Map) return;
    switch (data['cmd']) {
      case ServiceCmd.hello:
        _sendSnapshot();
      case ServiceCmd.run:
        a.runCommand((data['text'] as String?) ?? '');
      case ServiceCmd.reload:
        a.reloadConfig();
      case ServiceCmd.refresh:
        a.refreshEntities();
      case ServiceCmd.toggle:
        a.toggleListening();
      case ServiceCmd.dismiss:
        a.dismissAssistant();
    }
  }

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();

  // ---- AgentHost ----

  @override
  Future<Presentation> present(AssistantState s) async {
    if (await FlutterForegroundTask.isAppOnForeground) return Presentation.inApp;
    AndroidOverlay.title = _agent?.config?.assistantName ?? 'Gaia';
    if (await AndroidOverlay.show(s)) return Presentation.systemOverlay;
    return Presentation.none; // sem permissão de sobreposição: só executa e fala
  }

  @override
  void update(Presentation p, AssistantState s) {
    if (p == Presentation.systemOverlay) AndroidOverlay.update(s);
  }

  @override
  Future<void> dismiss(Presentation p) async {
    if (p == Presentation.systemOverlay) await AndroidOverlay.close();
  }

  @override
  void changed() {
    // Junta rajadas de mudanças (ex.: texto parcial) numa única mensagem.
    _debounce ??= Timer(const Duration(milliseconds: 60), () {
      _debounce = null;
      _sendSnapshot();
    });
  }

  void _sendSnapshot() {
    final a = _agent;
    if (a != null) FlutterForegroundTask.sendDataToMain(a.snapshot());
  }
}

/// Controle do serviço a partir do app.
class AndroidService {
  static ForegroundTaskOptions _options(AppConfig c) => ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowWifiLock: true,
        // Continua rodando quando o app é fechado (removido dos recentes).
        stopWithTask: !c.backgroundMode,
        allowAutoRestart: false,
      );

  static String _title(AppConfig c) => '${c.assistantName} está ouvindo';
  static String _text(AppConfig c) => 'Diga "${c.mainPhrase}" para dar um comando';

  /// Aplica novas configurações no serviço já rodando (sem reiniciá-lo).
  static Future<void> update(AppConfig c) async {
    await FlutterForegroundTask.updateService(
      foregroundTaskOptions: _options(c),
      notificationTitle: _title(c),
      notificationText: _text(c),
    );
    send(ServiceCmd.reload);
  }

  static Future<void> _init(AppConfig c) async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'gaia_listening',
        channelName: 'Gaia ouvindo',
        channelDescription: 'Mantém a Gaia ouvindo "Hey Gaia" em segundo plano.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: _options(c),
    );
  }

  /// Inicia o serviço. Deve ser chamado com o app visível e com o microfone
  /// já liberado (regra do Android 14+ para serviço com microfone).
  static Future<String?> start(AppConfig c) async {
    await _init(c);
    final perm = await FlutterForegroundTask.checkNotificationPermission();
    if (perm != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    if (await FlutterForegroundTask.isRunningService) return null;
    final r = await FlutterForegroundTask.startService(
      serviceId: 4242,
      serviceTypes: [ForegroundServiceTypes.microphone],
      notificationTitle: _title(c),
      notificationText: _text(c),
      callback: gaiaServiceCallback,
    );
    return r is ServiceRequestFailure ? '${r.error}' : null;
  }

  static Future<bool> get running => FlutterForegroundTask.isRunningService;

  static Future<void> stop() => FlutterForegroundTask.stopService();

  static void send(String cmd, [Map<String, Object?> extra = const {}]) =>
      FlutterForegroundTask.sendDataToTask({'cmd': cmd, ...extra});

  static void listen(void Function(Object data) onData) {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback(onData);
  }

  static Future<bool> get hasOverlayPermission => FlutterOverlayWindow.isPermissionGranted();
  static Future<void> requestOverlayPermission() => FlutterOverlayWindow.requestPermission();
  static Future<bool> get ignoringBatteryOptimizations =>
      FlutterForegroundTask.isIgnoringBatteryOptimizations;
  static Future<void> requestIgnoreBatteryOptimization() =>
      FlutterForegroundTask.requestIgnoreBatteryOptimization();
}

/// Sobreposição estilo "Ok Google" (aberta pelo serviço, sem precisar do app).
class AndroidOverlay {
  static bool _open = false;
  static String title = 'Gaia';
  static AssistantState _last = AssistantState.hidden;

  static Future<bool> show(AssistantState s) async {
    if (!await FlutterOverlayWindow.isPermissionGranted()) return false;
    _last = s;
    if (!_open) {
      await FlutterOverlayWindow.showOverlay(
        height: WindowSize.fullCover,
        width: WindowSize.matchParent,
        alignment: OverlayAlignment.center,
        flag: OverlayFlag.defaultFlag,
        overlayTitle: title,
        overlayContent: 'Ouvindo comando',
        enableDrag: false,
      );
      _open = true;
      // O motor da sobreposição leva um instante para começar a ouvir.
      for (final ms in [150, 400, 900, 1600]) {
        Future.delayed(Duration(milliseconds: ms), () => update());
      }
    }
    await update();
    return true;
  }

  static Future<void> update([AssistantState? s]) async {
    if (s != null) _last = s;
    if (_open) await FlutterOverlayWindow.shareData(_last.toMap());
  }

  static Future<void> close() async {
    if (!_open) return;
    _open = false;
    await FlutterOverlayWindow.closeOverlay();
  }
}

/// Mantém o app vivo ao apertar "voltar" (minimiza em vez de fechar).
Widget withAndroidBackground(Widget child) => WithForegroundTask(child: child);
