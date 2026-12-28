import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/strings.dart';
import '../../core/adapter/core_adapter.dart';
import '../../core/config/config_generator.dart';
import '../../core/models/app_settings.dart';
import '../../widgets/focusable_card.dart';
import '../connections/connections_screen.dart';
import '../node_editor/node_edit_screen.dart';

/// 主页界面：1:1 复刻现有 AeroBox 视觉与交互布局
/// - 顶部大圆形飞机连接按钮 + 状态文字
/// - 第一行双卡：当前节点卡 + 上传/下载实时流量卡
/// - 第二行通栏三段式路由模式胶囊：规则 | 全局 | 直连
/// - 第三行双卡：网络检测（公网 IP）+ 内存占用
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final node = controller.selectedNode;
        final state = controller.connectionState;
        final stats = controller.stats;

        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 680,
                      minHeight: (constraints.maxHeight - 28).clamp(0, double.infinity),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // ── 上方大圆连接按钮区域（桌面端紧凑留白确保默认窗口一屏完整展示不遮挡底部卡片） ──
                        Padding(
                          padding: EdgeInsets.only(
                            top: PlatformCapabilities.isDesktop ? 22 : 96,
                            bottom: PlatformCapabilities.isDesktop ? 16 : 24,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ConnectCircleButton(
                                state: state,
                                onPressed: () async {
                                  final err = await controller.toggleConnection();
                                  if (err != null && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(err)),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _stateLabel(context, state),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: state == CoreConnectionState.connected
                                          ? scheme.primary
                                          : scheme.onSurface,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [

                    // ── 桌面端专属：系统代理 & 虚拟网卡(TUN) 双开关卡片（1:1 复刻参考图） ──
                    if (PlatformCapabilities.isDesktop) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _DesktopModeToggleCard(
                              icon: Icons.shuffle_rounded,
                              title: LkzStrings.t(context, '系统代理', '系統代理', 'System Proxy'),
                              subtitle: '${LkzStrings.t(context, "端口", "連接埠", "Port")} ${controller.settings.httpInboundPort}',
                              enabled: controller.settings.systemProxyEnabled,
                              onChanged: (v) async {
                                final err =
                                    await controller.setSystemProxyEnabled(v);
                                if (err != null && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(err)),
                                  );
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _DesktopModeToggleCard(
                              icon: Icons.show_chart_rounded,
                              title: LkzStrings.t(context, '虚拟网卡', '虛擬網卡', 'Virtual NIC'),
                              subtitle: LkzStrings.t(context, 'TUN 接管', 'TUN 接管', 'TUN Mode'),
                              enabled: controller.settings.tunModeEnabled,
                              onChanged: (v) async {
                                final err =
                                    await controller.setTunModeEnabled(v);
                                if (err != null && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(err)),
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],

                    // ── 行 1：当前节点卡 + 上传/下载流量卡 ──
                    Row(
                      children: [
                        Expanded(
                          child: FocusableCard(
                            onTap: () => _showNodePickerSheet(context),
                            child: SizedBox(
                              height: 62,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    node?.name ?? LkzStrings.t(context, '未选择节点', '未選擇節點', 'No Node Selected'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    node?.protocolBadge ?? LkzStrings.t(context, '点击选择或导入', '點擊選擇或匯入', 'Tap to select or import'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FocusableCard(
                            child: SizedBox(
                              height: 62,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _TrafficColumn(
                                      icon: Icons.arrow_upward_rounded,
                                      label: LkzStrings.t(context, '上传', '上傳', 'Upload'),
                                      value: stats.uploadSpeedBps > 0
                                          ? '${_formatBytes(stats.uploadSpeedBps)}/s'
                                          : _formatBytes(stats.uploadBytes),
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 32,
                                    color: scheme.outline.withValues(alpha: 0.25),
                                  ),
                                  Expanded(
                                    child: _TrafficColumn(
                                      icon: Icons.arrow_downward_rounded,
                                      label: LkzStrings.t(context, '下载', '下載', 'Download'),
                                      value: stats.downloadSpeedBps > 0
                                          ? '${_formatBytes(stats.downloadSpeedBps)}/s'
                                          : _formatBytes(stats.downloadBytes),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // ── 行 2：三段式路由模式胶囊（规则 / 全局 / 直连） ──
                    _RoutingModeBar(
                      current: controller.settings.routingMode,
                      onChanged: (mode) {
                        controller.updateSettings(
                          controller.settings.copyWith(routingMode: mode),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // ── 行 3：网络检测（公网 IP）+ 内存占用 ──
                    Row(
                      children: [
                        Expanded(
                          child: FocusableCard(
                            onTap: controller.detectPublicIp,
                            child: SizedBox(
                              height: 62,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        LkzStrings.t(context, '网络检测', '網路檢測', 'Network Check'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                      if (!controller.checkingIp &&
                                          controller.publicIpLocation.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            controller.publicIpLocation,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.end,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: scheme.primary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    controller.checkingIp
                                        ? LkzStrings.t(context, '检测中...', '檢測中...', 'Checking...')
                                        : (controller.publicIp == '点击检测'
                                            ? LkzStrings.t(context, '点击检测', '點擊檢測', 'Tap to check')
                                            : controller.publicIp),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FocusableCard(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ConnectionsScreen(controller: controller),
                                ),
                              );
                            },
                            child: SizedBox(
                              height: 62,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    LkzStrings.t(context, '内存占用', '記憶體佔用', 'Memory'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    stats.memoryBytes > 0
                                        ? _formatBytes(stats.memoryBytes)
                                        : '0 B',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  ),
);
      },
    );
  }

  void _showNodePickerSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) {
            // 监听 controller 变化，确保在底部弹窗内点击「全部测速」或单节点测速时实时刷新毫秒数
            return ListenableBuilder(
              listenable: controller,
              builder: (_, __) {
                final nodes = controller.nodes;
                final currentId = controller.selectedNode?.id;
                return Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .outline
                        .withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                  child: Row(
                    children: [
                      Text(
                        '${LkzStrings.t(context, "选择节点", "選擇節點", "Select Node")} (${nodes.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: LkzStrings.t(context, '全部测速', '全部測速', 'Test All'),
                        icon: const Icon(Icons.speed_rounded, size: 20),
                        onPressed: () => controller.testNodesLatency(nodes),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  NodeEditScreen(controller: controller),
                            ),
                          );
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(LkzStrings.t(context, '新建', '新增', 'New')),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: nodes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final n = nodes[index];
                      final selected = n.id == currentId;
                      final scheme = Theme.of(context).colorScheme;
                      return FocusableCard(
                        color: selected
                            ? scheme.secondaryContainer
                            : scheme.surfaceContainerLow,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        onTap: () {
                          controller.selectNode(n.id);
                          Navigator.pop(ctx);
                        },
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${n.protocolBadge} · ${n.server}:${n.port}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => controller.testNodeLatency(n),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                child: Text(
                                  n.latencyMs == null
                                      ? '测速'
                                      : (n.latencyMs == 0
                                          ? '测速中...'
                                          : (n.latencyMs! > 0
                                              ? '${n.latencyMs}ms'
                                              : '超时')),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: (n.latencyMs == null ||
                                            n.latencyMs == 0)
                                        ? scheme.onSurfaceVariant
                                        : (n.latencyMs! < 0
                                            ? scheme.error
                                            : scheme.primary),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '编辑节点',
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () {
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => NodeEditScreen(
                                      controller: controller,
                                      initialNode: n,
                                    ),
                                  ),
                                );
                              },
                            ),
                            IconButton(
                              tooltip: '删除节点',
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 20),
                              onPressed: () async {
                                await controller.deleteNode(n.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
              },
            );
          },
        );
      },
    );
  }

  static String _stateLabel(BuildContext context, CoreConnectionState state) {
    switch (state) {
      case CoreConnectionState.connected:
        return LkzStrings.t(context, '已连接', '已連線', 'Connected');
      case CoreConnectionState.connecting:
        return LkzStrings.t(context, '正在连接...', '正在連線...', 'Connecting...');
      case CoreConnectionState.disconnecting:
        return LkzStrings.t(context, '正在断开...', '正在斷開...', 'Disconnecting...');
      case CoreConnectionState.disconnected:
        return LkzStrings.t(context, '未连接', '未連線', 'Disconnected');
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = bytes.toDouble();
    var idx = 0;
    while (v >= 1024 && idx < units.length - 1) {
      v /= 1024;
      idx++;
    }
    return idx == 0 ? '${v.toInt()}${units[idx]}' : '${v.toStringAsFixed(2)} ${units[idx]}';
  }
}

class _ConnectCircleButton extends StatefulWidget {
  const _ConnectCircleButton({
    required this.state,
    required this.onPressed,
  });

  final CoreConnectionState state;
  final VoidCallback onPressed;

  @override
  State<_ConnectCircleButton> createState() => _ConnectCircleButtonState();
}

class _ConnectCircleButtonState extends State<_ConnectCircleButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final connected = widget.state == CoreConnectionState.connected;
    final busy = widget.state == CoreConnectionState.connecting ||
        widget.state == CoreConnectionState.disconnecting;

    final activeColor = scheme.primary;
    final ringColor = connected
        ? activeColor
        : (_focused
            ? scheme.primary.withValues(alpha: 0.8)
            : scheme.outline.withValues(alpha: 0.35));

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 156,
      height: 156,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: connected
            ? activeColor.withValues(alpha: 0.14)
            : scheme.surfaceContainerLow.withValues(alpha: 0.55),
        border: Border.all(
          color: ringColor,
          width: connected || _focused ? 2.5 : 1.5,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : widget.onPressed,
          onFocusChange: (f) => setState(() => _focused = f),
          customBorder: const CircleBorder(),
          child: Center(
            child: busy
                ? SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: activeColor,
                    ),
                  )
                : Icon(
                    Icons.flight_rounded,
                    size: 56,
                    color: connected ? activeColor : scheme.onSurface,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 桌面端首页「系统代理」/「虚拟网卡」双开关卡片：
/// 严格遵循原 AeroBox 低调暗夜蓝灰配色规范，不使用鲜艳彩色高亮。
class _DesktopModeToggleCard extends StatelessWidget {
  const _DesktopModeToggleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: enabled
              ? scheme.outline.withValues(alpha: 0.45)
              : scheme.outline.withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onChanged(!enabled),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: enabled ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Switch(
                    value: enabled,
                    onChanged: onChanged,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrafficColumn extends StatelessWidget {
  const _TrafficColumn({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: scheme.primary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    );
  }
}

class _RoutingModeBar extends StatelessWidget {
  const _RoutingModeBar({
    required this.current,
    required this.onChanged,
  });

  final RoutingMode current;
  final ValueChanged<RoutingMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: RoutingMode.values.map((mode) {
          final selected = mode == current;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Material(
                color: selected
                    ? scheme.secondaryContainer
                    : scheme.surfaceContainerHigh.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(mode),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        mode == RoutingMode.rule
                            ? LkzStrings.t(context, '规则', '規則', 'Rule')
                            : (mode == RoutingMode.global
                                ? LkzStrings.t(context, '全局', '全域', 'Global')
                                : LkzStrings.t(context, '直连', '直連', 'Direct')),
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
