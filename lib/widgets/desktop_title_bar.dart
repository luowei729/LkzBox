import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// 桌面端（Windows / Linux / macOS）自定义暗夜沉浸无边框标题栏：
/// 彻底替代 Windows 默认刺眼的白色原生标题栏，与 LkzBox 暗夜蓝灰主题无缝融合。
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({super.key});

  /// 仅在真实桌面操作系统上渲染自定义标题栏（移动端与 Web 不渲染）。
  static bool get shouldShow {
    try {
      return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    } catch (_) {
      return false;
    }
  }

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar> {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    _syncMaximized();
  }

  Future<void> _syncMaximized() async {
    try {
      final max = await windowManager.isMaximized();
      if (mounted) setState(() => _isMaximized = max);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!DesktopTitleBar.shouldShow) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final isMac = Platform.isMacOS;

    return Container(
      height: 38,
      color: scheme.surface,
      child: Row(
        children: [
          // macOS 左侧留出红绿灯按钮区域
          if (isMac) const SizedBox(width: 72) else const SizedBox(width: 14),
          Icon(Icons.flight_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Text(
            'LkzBox',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface.withValues(alpha: 0.9),
            ),
          ),
          // 中间拖动区域（支持拖拽移动与双击最大化）
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: _toggleMaximize,
              child: const DragToMoveArea(child: SizedBox.expand()),
            ),
          ),
          // Windows / Linux 右侧窗口控制按钮
          if (!isMac) ...[
            _WindowBtn(
              icon: Icons.remove_rounded,
              tooltip: '最小化',
              onTap: () => windowManager.minimize(),
            ),
            _WindowBtn(
              icon: _isMaximized
                  ? Icons.filter_none_rounded
                  : Icons.crop_square_rounded,
              iconSize: _isMaximized ? 13 : 15,
              tooltip: _isMaximized ? '还原' : '最大化',
              onTap: _toggleMaximize,
            ),
            _WindowBtn(
              icon: Icons.close_rounded,
              tooltip: '最小化到托盘',
              isClose: true,
              // 统一走 windowManager.close() -> onWindowClose()，确保隐藏同时校验托盘存活
              onTap: () => windowManager.close(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleMaximize() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
      await _syncMaximized();
    } catch (_) {}
  }
}

class _WindowBtn extends StatefulWidget {
  const _WindowBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isClose = false,
    this.iconSize = 16,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isClose;
  final double iconSize;

  @override
  State<_WindowBtn> createState() => _WindowBtnState();
}

class _WindowBtnState extends State<_WindowBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = _hovered
        ? (widget.isClose
            ? const Color(0xFFC42B1C)
            : scheme.onSurface.withValues(alpha: 0.08))
        : Colors.transparent;
    final fg = _hovered && widget.isClose
        ? Colors.white
        : scheme.onSurfaceVariant;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 44,
            height: 38,
            color: bg,
            alignment: Alignment.center,
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}
