import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

/// Janela no Windows/Linux:
///  - fechar (X) esconde a janela e a Gaia continua ouvindo (ícone na bandeja);
///  - ao ouvir "Hey Gaia" com a janela escondida/minimizada, aparece uma
///    janela pequena, sem bordas e sempre no topo, que some depois.
class DesktopWindow with WindowListener, TrayListener {
  DesktopWindow._();
  static final instance = DesktopWindow._();

  static bool get supported => Platform.isWindows || Platform.isLinux;

  static const normalSize = Size(480, 900);
  static const compactSize = Size(400, 460);

  /// true = a interface deve mostrar só a tela do assistente.
  final compact = ValueNotifier<bool>(false);

  bool keepRunningOnClose = true;
  VoidCallback? onQuit;

  Size? _savedSize;
  Offset? _savedPos;
  bool _wasHidden = false;
  bool _wasMinimized = false;

  Future<void> init() async {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: normalSize,
      minimumSize: Size(360, 560),
      center: true,
      title: 'Gaia',
      backgroundColor: Color(0xFF070B14),
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    await _initTray();
  }

  Future<void> _initTray() async {
    try {
      await trayManager.setIcon(
          Platform.isWindows ? 'assets/icon/gaia.ico' : 'assets/icon/gaia.png');
      await trayManager.setToolTip('Gaia - diga "Hey Gaia"');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'Abrir Gaia'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Sair'),
      ]));
      trayManager.addListener(this);
    } catch (_) {
      // Linux sem suporte a bandeja (libayatana-appindicator): segue sem ícone.
    }
  }

  Future<void> showMain() async {
    if (compact.value) await leaveCompact(restoreHidden: false);
    await windowManager.show();
    await windowManager.restore();
    await windowManager.focus();
  }

  /// A janela principal está visível e na frente?
  Future<bool> isForeground() async =>
      await windowManager.isVisible() &&
      !await windowManager.isMinimized() &&
      await windowManager.isFocused();

  Future<void> enterCompact() async {
    if (compact.value) return;
    _wasHidden = !await windowManager.isVisible();
    _wasMinimized = await windowManager.isMinimized();
    _savedSize = await windowManager.getSize();
    _savedPos = await windowManager.getPosition();
    compact.value = true;
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    await windowManager.setResizable(false);
    await windowManager.setMinimumSize(compactSize);
    await windowManager.setSize(compactSize);
    await windowManager.center();
    await windowManager.setAlwaysOnTop(true);
    if (_wasMinimized) await windowManager.restore();
    await windowManager.show();
  }

  Future<void> leaveCompact({bool restoreHidden = true}) async {
    if (!compact.value) return;
    await windowManager.setAlwaysOnTop(false);
    if (restoreHidden && _wasHidden) await windowManager.hide();
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    await windowManager.setMinimumSize(const Size(360, 560));
    if (_savedSize != null) await windowManager.setSize(_savedSize!);
    if (_savedPos != null) await windowManager.setPosition(_savedPos!);
    compact.value = false;
    if (restoreHidden && !_wasHidden && _wasMinimized) await windowManager.minimize();
  }

  Future<void> quit() async {
    onQuit?.call();
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  // ---- eventos ----

  @override
  void onWindowClose() async {
    if (keepRunningOnClose) {
      await windowManager.hide();
    } else {
      await quit();
    }
  }

  @override
  void onTrayIconMouseDown() => showMain();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') showMain();
    if (menuItem.key == 'quit') quit();
  }
}
