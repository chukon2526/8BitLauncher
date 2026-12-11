import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'data.dart';
import 'shell.dart';
import 'ui/home.dart';
import 'ui/theme.dart';
import 'win.dart';

const _instancePort = 47811;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final trayOnly = args.contains('--tray');

  // one copy only: a second start just brings the first one up
  ServerSocket? server;
  try {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _instancePort);
  } catch (_) {
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, _instancePort, timeout: const Duration(seconds: 2));
      s.write('show');
      await s.flush();
      await s.close();
    } catch (_) {}
    exit(0);
  }
  server.listen((c) {
    showMain();
    c.destroy();
  });

  await Store.init();
  Store.log('start $args');
  Sfx.init();
  Sfx.mute = Store.cfg.mute;

  await windowManager.ensureInitialized();
  const opts = WindowOptions(
    size: Size(1440, 880),
    minimumSize: Size(640, 400),
    center: true,
    backgroundColor: C.bg,
    titleBarStyle: TitleBarStyle.hidden,
    title: '8BitLauncher',
  );
  windowManager.waitUntilReadyToShow(opts, () async {
    await windowManager.setPreventClose(true);
    if (trayOnly) {
      await windowManager.hide();
      return;
    }
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
    if (Store.cfg.fullscreen) await windowManager.setFullScreen(true);
  });

  await _tray();
  runApp(const LauncherApp());
}

class _Tray with TrayListener {
  @override
  void onTrayIconMouseDown() => showMain();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show') showMain();
    if (menuItem.key == 'quit') quitApp();
  }
}

Future<void> _tray() async {
  try {
    await trayManager.setIcon('assets/app_icon.ico');
    await trayManager.setToolTip('8BitLauncher – bấm để mở');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: 'Mở launcher'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Tắt hẳn 8BitLauncher'),
    ]));
    trayManager.addListener(_Tray());
  } catch (e) {
    Store.log('tray: $e');
  }
}

class LauncherApp extends StatelessWidget {
  const LauncherApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '8BitLauncher',
      navigatorKey: navKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: C.bg,
        fontFamily: 'VT323',
        colorScheme: const ColorScheme.dark(primary: C.amber, secondary: C.brand, surface: C.panel),
        textSelectionTheme: const TextSelectionThemeData(cursorColor: C.amber, selectionColor: Color(0x66FF8A1E), selectionHandleColor: C.amber),
        scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStateProperty.all(C.faint)),
      ),
      builder: (context, child) => _Scaled(child: child ?? const SizedBox()),
      home: const Home(),
    );
  }
}

/// The whole UI is laid out for a 1920x1080 screen and scaled to the window,
/// so a smaller (or bigger) window shrinks (or grows) everything together.
class _Scaled extends StatelessWidget {
  final Widget child;
  const _Scaled({required this.child});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, box) {
      if (!box.hasBoundedWidth || !box.hasBoundedHeight || box.maxWidth <= 0 || box.maxHeight <= 0) return child;
      final s = math.min(box.maxWidth / 1920, box.maxHeight / 1080).clamp(.4, 2.5).toDouble();
      final vw = box.maxWidth / s, vh = box.maxHeight / s;
      final mq = MediaQuery.of(ctx);
      return FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: vw,
          height: vh,
          child: MediaQuery(data: mq.copyWith(size: Size(vw, vh), devicePixelRatio: mq.devicePixelRatio * s), child: child),
        ),
      );
    });
  }
}
