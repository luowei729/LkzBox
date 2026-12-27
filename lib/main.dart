import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app_controller.dart';
import 'app/theme.dart';
import 'core/models/app_settings.dart';
import 'core/system/desktop_tray_service.dart';
import 'features/home/home_screen.dart';
import 'features/settings/settings_screen.dart';
import 'widgets/desktop_title_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
      size: Size(940, 680),
      minimumSize: Size(420, 620),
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

class _LkzBoxAppState extends State<LkzBoxApp> {
  late final AppController _controller;
  late final bool _ownsController;
  DesktopTrayService? _trayService;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppController();
    _controller.init();
    if (_ownsController && DesktopTrayService.isSupported) {
      _trayService = DesktopTrayService(_controller)..init();
    }
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final mode = _resolveThemeMode(_controller.settings.themeMode);
        return MaterialApp(
          title: 'LkzBox',
          debugShowCheckedModeBanner: false,
          theme: LkzTheme.lightTheme(),
          darkTheme: LkzTheme.darkTheme(),
          themeMode: mode,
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
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pages = [
      HomeScreen(controller: widget.controller),
      SettingsScreen(controller: widget.controller),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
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
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Icon(
                              Icons.flight_rounded,
                              size: 26,
                              color: scheme.primary,
                            ),
                          ),
                          destinations: const [
                            NavigationRailDestination(
                              icon: Icon(Icons.home_outlined),
                              selectedIcon: Icon(Icons.home_rounded),
                              label: Text('主页'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.settings_outlined),
                              selectedIcon: Icon(Icons.settings_rounded),
                              label: Text('设置'),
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
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: '主页',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: '设置',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
