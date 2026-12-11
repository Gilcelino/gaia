import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import 'assistant/assistant_state.dart';
import 'gaia_core.dart';
import 'platform/android_background.dart';
import 'platform/desktop_window.dart';
import 'ui/assistant_view.dart';
import 'ui/gaia_theme.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (DesktopWindow.supported) await DesktopWindow.instance.init();
  final core = GaiaCore();
  runApp(GaiaApp(core: core));
  await core.init();
}

class GaiaApp extends StatelessWidget {
  const GaiaApp({super.key, required this.core});
  final GaiaCore core;

  @override
  Widget build(BuildContext context) {
    Widget home = ListenableBuilder(
      listenable: core,
      builder: (_, __) => HomePage(core: core),
    );

    // Desktop: ao ouvir "Hey Gaia" com a janela escondida, a mesma janela vira
    // um painel compacto só com o assistente.
    if (DesktopWindow.supported) {
      final normal = home;
      home = ValueListenableBuilder<bool>(
        valueListenable: DesktopWindow.instance.compact,
        builder: (_, compact, __) => compact
            ? ListenableBuilder(
                listenable: core,
                builder: (_, __) => Scaffold(
                  backgroundColor: GaiaColors.bgTop,
                  body: AssistantView(
                    state: core.assistant.phase == AssistantPhase.hidden
                        ? const AssistantState(phase: AssistantPhase.listening)
                        : core.assistant,
                    compact: true,
                    onDismiss: core.dismissAssistant,
                  ),
                ),
              )
            : normal,
      );
    }
    if (Platform.isAndroid) home = withAndroidBackground(home);

    return MaterialApp(
      title: 'Gaia',
      debugShowCheckedModeBanner: false,
      theme: gaiaTheme(),
      home: home,
    );
  }
}

/// Ponto de entrada da sobreposição do Android (outro motor Flutter, aberto
/// por cima de outros apps quando a Gaia é chamada em segundo plano).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _OverlayApp());
}

class _OverlayApp extends StatefulWidget {
  const _OverlayApp();

  @override
  State<_OverlayApp> createState() => _OverlayAppState();
}

class _OverlayAppState extends State<_OverlayApp> {
  AssistantState _state = const AssistantState(phase: AssistantPhase.listening);

  @override
  void initState() {
    super.initState();
    FlutterOverlayWindow.overlayListener.listen((data) {
      if (data is Map) setState(() => _state = AssistantState.fromMap(data));
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gaiaTheme(),
        home: Material(
          color: Colors.transparent,
          child: AssistantView(
            state: _state,
            onDismiss: () {
              FlutterOverlayWindow.shareData({'cmd': 'close'});
              FlutterOverlayWindow.closeOverlay();
            },
          ),
        ),
      );
}
