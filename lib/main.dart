import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app_controller.dart';
import 'app/strings.dart';
import 'app/theme.dart';
import 'core/models/app_settings.dart';
import 'core/system/desktop_tray_service.dart';
import 'features/home/home_screen.dart';
import 'features/settings/settings_screen.dart';
import 'widgets/desktop_title_bar.dart';

/// 桌面端单实例守护：绑定 127.0.0.1:19098；若已被占用则通知已有实例唤出主窗口并直接退出，
/// 彻底防止 Windows / macOS / Linux 重复启动多个 LkzBox 窗口。
Future<bool> _acquireDesktopSingleInstance() async {
  const lockPort = 19098;
  try {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, lockPort);
    server.listen((client) async {
      try {
        await client.drain<void>();
      } catch (_) {}
      client.destroy();
      await DesktopTrayService.showAndFocusWindow();
    });
    return true;
  } catch (_) {
    // 已有实例运行：发送唤醒连接并退出当前重复进程
    try {
      final sock = await Socket.connect(
        InternetAddress.loopbackIPv4,
        lockPort,
        timeout: const Duration(milliseconds: 500),
      );
      sock.write('SHOW');
      await sock.flush();
      sock.destroy();
    } catch (_) {}
    return false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 0) 桌面端单实例检测：若已有 LkzBox 在运行，唤醒旧窗口后立刻退出，禁止重复多开
  if (_isDesktopOS) {
    final acquired = await _acquireDesktopSingleInstance();
    if (!acquired) {
      exit(0);
    }
  }

  // 1) Android / iOS / 鸿蒙开启 Edge-to-Edge 全透明沉浸（彻底消除底部手势条黑边）
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // 2) Windows / macOS / Linux 桌面端启用暗夜无边框沉浸窗口（彻底消除白色系统标题栏）
  if (_isDesktopOS) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(940, 740),
      minimumSize: Size(420, 660),
      center: true,
      backgroundColor: LkzTheme.darkBackground,
      titleBarStyle: TitleBarStyle.hidden,
      title: 'LkzBox',
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.setPreventClose(true);
      await windowManager.show();
      await windowManager.focus();
    });
  }

  runApp(const LkzBoxApp());
}

bool get _isDesktopOS {
  try {
    return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  } catch (_) {
    return false;
  }
}

/// LkzBox 全平台客户端主入口。
class LkzBoxApp extends StatefulWidget {
  const LkzBoxApp({super.key, this.controller});

  final AppController? controller;

  @override
  State<LkzBoxApp> createState() => _LkzBoxAppState();
}

class _LkzBoxAppState extends State<LkzBoxApp>
    with WindowListener, WidgetsBindingObserver {
  late final AppController _controller;
  late final bool _ownsController;
  DesktopTrayService? _trayService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppController();
    _controller.init();
    if (_ownsController && DesktopTrayService.isSupported) {
      windowManager.addListener(this);
      _trayService = DesktopTrayService(_controller)..init();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android / 鸿蒙从后台切回前台时强制触发一帧重绘，配合 TextureView 彻底杜绝恢复黑屏
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  @override
  void onWindowClose() async {
    // 拦截系统关闭（Alt+F4 / 任务栏右键关闭）：统一安全隐藏至托盘，不销毁主窗口与托盘图标
    await DesktopTrayService.hideToTray();
    await _trayService?.ensureTrayAlive();
  }

  @override
  void onWindowRestore() {
    // Windows 最小化恢复时强制触发重绘并校验托盘存活，彻底消除白屏
    WidgetsBinding.instance.scheduleFrame();
    _trayService?.ensureTrayAlive();
  }

  @override
  void onWindowFocus() {
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController && DesktopTrayService.isSupported) {
      windowManager.removeListener(this);
    }
    _trayService?.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  ThemeMode _resolveThemeMode(AppThemePreference pref) {
    switch (pref) {
      case AppThemePreference.dark:
        return ThemeMode.dark;
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.system:
        return ThemeMode.system;
    }
  }

  Locale? _resolveLocale(String code) {
    switch (code) {
      case 'zh_CN':
        return const Locale('zh', 'CN');
      case 'zh_TW':
        return const Locale('zh', 'TW');
      case 'en':
        return const Locale('en');
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final mode = _resolveThemeMode(_controller.settings.themeMode);
        final seed = _controller.settings.dynamicColor
            ? _controller.dynamicSeedColor
            : null;
        return MaterialApp(
          title: 'LkzBox',
          debugShowCheckedModeBanner: false,
          theme: LkzTheme.lightTheme(dynamicSeed: seed),
          darkTheme: LkzTheme.darkTheme(dynamicSeed: seed),
          themeMode: mode,
          locale: _resolveLocale(_controller.settings.localeCode),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('zh', 'CN'),
            Locale('zh', 'TW'),
            Locale('en'),
          ],
          home: _MainShell(controller: _controller),
        );
      },
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.controller});

  final AppController controller;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  static const _coreChannel = MethodChannel('com.lkzbox/core');
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pages = [
      HomeScreen(controller: widget.controller),
      SettingsScreen(controller: widget.controller),
    ];

    final isMobile = !_isDesktopOS;
    return PopScope(
      // 移动端根页面拦截系统返回/左划退出：非主页先切回主页，主页则平滑退入后台保活，
      // 避免销毁 MainActivity/FlutterEngine 导致再次打开黑屏。
      canPop: !isMobile,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !isMobile) return;
        if (_selectedIndex != 0) {
          setState(() => _selectedIndex = 0);
          return;
        }
        try {
          await _coreChannel.invokeMethod('moveToBackground');
        } catch (_) {}
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 680;
          if (isWide) {
            return Scaffold(
              body: Column(
                children: [
                  const DesktopTitleBar(),
                  Expanded(
                    child: Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _selectedIndex,
                          onDestinationSelected: (i) =>
                              setState(() => _selectedIndex = i),
                          labelType: NavigationRailLabelType.all,
                          backgroundColor: scheme.surfaceContainerLow,
                          indicatorColor: scheme.secondaryContainer,
                          leading: const SizedBox(height: 8),
                          destinations: [
                            NavigationRailDestination(
                              icon: const Icon(Icons.home_outlined),
                              selectedIcon: const Icon(Icons.home_rounded),
                              label: Text(LkzStrings.t(context, '主页', '主頁', 'Home')),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.settings_outlined),
                              selectedIcon: const Icon(Icons.settings_rounded),
                              label: Text(LkzStrings.t(context, '设置', '設定', 'Settings')),
                            ),
                          ],
                        ),
                        Expanded(
                          child: IndexedStack(
                            index: _selectedIndex,
                            children: pages,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          return Scaffold(
            body: Column(
              children: [
                const DesktopTitleBar(),
                Expanded(
                  child: IndexedStack(index: _selectedIndex, children: pages),
                ),
              ],
            ),
            // NavigationBar 自带 SafeArea 底部延伸，与透明 systemNavigationBar 融为一体，实现完全沉浸
            bottomNavigationBar: NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home_rounded),
                  label: LkzStrings.t(context, '主页', '主頁', 'Home'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings_rounded),
                  label: LkzStrings.t(context, '设置', '設定', 'Settings'),
                ),
              ],
            ),
          );
        },
      ),
    ),
    );
  }
}
