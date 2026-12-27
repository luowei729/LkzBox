import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../app/app_controller.dart';
import '../models/app_settings.dart';

/// 桌面端系统托盘服务（Windows / macOS / Linux）：
/// - 托盘飞机图标按 4 色状态实时切换：
///   - 均关闭：白色飞机 (tray_white)
///   - 仅系统代理：绿色飞机 (tray_green)
///   - 仅虚拟网卡 TUN：黄色飞机 (tray_yellow)
///   - 系统代理 + TUN 同时开启：红色飞机 (tray_red)
/// - 右键菜单提供：显示窗口 / 系统代理 / 虚拟网卡 / 路由模式 / 重启核心 / 退出。
class DesktopTrayService with TrayListener {
  DesktopTrayService(this.controller);

  final AppController controller;
  bool _initialized = false;
  String? _lastIconPath;
  String? _lastStateSignature;

  static bool get isSupported {
    try {
      return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    } catch (_) {
      return false;
    }
  }

  Future<void> init() async {
    if (!isSupported || _initialized) return;
    _initialized = true;
    trayManager.addListener(this);
    controller.addListener(_onStateChanged);
    await _syncTray();
  }

  void _onStateChanged() {
    _syncTray();
  }

  String _resolveIconPath() {
    final ext = Platform.isWindows ? 'ico' : 'png';
    final sysProxy = controller.isConnected && controller.settings.systemProxyEnabled;
    final tun = controller.isConnected && controller.settings.tunModeEnabled;

    if (sysProxy && tun) {
      return 'assets/icons/tray_red.$ext';
    }
    if (sysProxy) {
      return 'assets/icons/tray_green.$ext';
    }
    if (tun) {
      return 'assets/icons/tray_yellow.$ext';
    }
    return 'assets/icons/tray_white.$ext';
  }

  Future<void> _syncTray() async {
    if (!_initialized) return;
    final iconPath = _resolveIconPath();
    final nodeName = controller.selectedNode?.name ?? '未选择节点';
    final status = controller.isConnected ? '已连接' : '未连接';
    final s = controller.settings;
    final signature =
        '$iconPath|$status|$nodeName|${s.systemProxyEnabled}|${s.tunModeEnabled}|${s.routingMode.value}';
    // 去重节流：仅在连接状态/开关/节点/路由变化时刷新托盘，避免日志与网速轮询引发高频重绘
    if (signature == _lastStateSignature) return;
    _lastStateSignature = signature;

    try {
      if (iconPath != _lastIconPath) {
        _lastIconPath = iconPath;
        await trayManager.setIcon(iconPath);
      }
      if (!Platform.isLinux) {
        await trayManager.setToolTip('LkzBox · $status ($nodeName)');
      }
      final menu = Menu(
        items: [
          MenuItem(key: 'show_window', label: '显示 LkzBox 主窗口'),
          MenuItem.separator(),
          MenuItem.checkbox(
            key: 'toggle_system_proxy',
            label: '系统代理',
            checked: s.systemProxyEnabled,
          ),
          MenuItem.checkbox(
            key: 'toggle_tun',
            label: '虚拟网卡 (TUN)',
            checked: s.tunModeEnabled,
          ),
          MenuItem.separator(),
          MenuItem.submenu(
            label: '路由模式 (${s.routingMode.shortLabel})',
            submenu: Menu(
              items: [
                MenuItem.checkbox(
                  key: 'mode_rule',
                  label: '规则分流',
                  checked: s.routingMode == RoutingMode.rule,
                ),
                MenuItem.checkbox(
                  key: 'mode_global',
                  label: '全局代理',
                  checked: s.routingMode == RoutingMode.global,
                ),
                MenuItem.checkbox(
                  key: 'mode_direct',
                  label: '全局直连',
                  checked: s.routingMode == RoutingMode.direct,
                ),
              ],
            ),
          ),
          MenuItem.separator(),
          MenuItem(key: 'restart_core', label: '重启核心'),
          MenuItem(key: 'quit_app', label: '退出 LkzBox'),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (_) {}
  }

  /// 统一安全唤醒主窗口：先从最小化恢复 -> 恢复任务栏 -> 显示 -> 聚焦 -> 强制触发重绘，
  /// 彻底解决 Windows 隐藏/最小化后再次打开出现纯白屏与托盘消失的问题。
  static Future<void> showAndFocusWindow() async {
    try {
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.setSkipTaskbar(false);
      await windowManager.show();
      await windowManager.focus();
      WidgetsBinding.instance.scheduleFrame();
    } catch (_) {}
  }

  /// 统一安全隐藏到系统托盘（不销毁 Flutter 引擎与托盘句柄）。
  static Future<void> hideToTray() async {
    try {
      await windowManager.setSkipTaskbar(true);
      await windowManager.hide();
    } catch (_) {}
  }

  /// 强制重新同步一次托盘图标（防止窗口隐藏/恢复或系统事件导致右下托盘图标消失）。
  Future<void> ensureTrayAlive() async {
    _lastIconPath = null;
    _lastStateSignature = null;
    await _syncTray();
  }

  @override
  void onTrayIconMouseDown() async {
    // 左键单击托盘图标安全恢复并聚焦主窗口
    await showAndFocusWindow();
    await ensureTrayAlive();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show_window':
        await showAndFocusWindow();
        await ensureTrayAlive();
        break;
      case 'toggle_system_proxy':
        await controller
            .setSystemProxyEnabled(!controller.settings.systemProxyEnabled);
        break;
      case 'toggle_tun':
        await controller.setTunModeEnabled(!controller.settings.tunModeEnabled);
        break;
      case 'mode_rule':
        await controller.updateSettings(
          controller.settings.copyWith(routingMode: RoutingMode.rule),
        );
        break;
      case 'mode_global':
        await controller.updateSettings(
          controller.settings.copyWith(routingMode: RoutingMode.global),
        );
        break;
      case 'mode_direct':
        await controller.updateSettings(
          controller.settings.copyWith(routingMode: RoutingMode.direct),
        );
        break;
      case 'restart_core':
        await controller.restartCore();
        break;
      case 'quit_app':
        await controller.shutdownForExit();
        await dispose();
        await windowManager.destroy();
        exit(0);
    }
  }

  Future<void> dispose() async {
    if (!_initialized) return;
    _initialized = false;
    controller.removeListener(_onStateChanged);
    trayManager.removeListener(this);
    try {
      await trayManager.destroy();
    } catch (_) {}
  }
}
