import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'data.dart';

final navKey = GlobalKey<NavigatorState>();
int modalOpen = 0;

Future<void> showMain() async {
  if (await windowManager.isMinimized()) await windowManager.restore();
  await windowManager.show();
  await windowManager.focus();
}

Future<void> toggleFullscreen() async {
  final f = await windowManager.isFullScreen();
  await windowManager.setFullScreen(!f);
}

Future<void> toggleMaximize() async {
  if (await windowManager.isFullScreen()) {
    await windowManager.setFullScreen(false);
    return;
  }
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  } else {
    await windowManager.maximize();
  }
}

Future<void> quitApp() async {
  Store.saveState();
  try {
    await trayManager.destroy();
  } catch (_) {}
  try {
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  } catch (_) {}
  exit(0);
}
