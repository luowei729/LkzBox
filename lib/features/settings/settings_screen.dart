import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../core/config/config_generator.dart';
import '../../core/models/app_settings.dart';
import '../../core/system/autostart_service.dart';
import '../../core/updater/update_service.dart';
import '../../widgets/focusable_card.dart';
import '../logs/log_screen.dart';
import '../per_app/per_app_proxy_screen.dart';
import '../routing/routing_settings_screen.dart';
import '../subscriptions/subscription_screen.dart';

/// 设置页：1:1 复刻原 AeroBox 截图分组与独立圆角卡片风格：
/// 订阅管理 / 路由 / 分应用代理(或桌面 TUN) / 外观 / DNS 设置 / 入站设置 / 连接设置 / 关于(含自动更新)
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        final release = controller.availableRelease;

        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  const _SectionHeader('订阅管理'),
                  _SettingNavCard(
                    icon: Icons.refresh_rounded,
                    title: '订阅管理',
                    subtitle: '添加、更新和管理订阅（共 ${controller.nodes.length} 个节点）',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              SubscriptionScreen(controller: controller),
                        ),
                      );
                    },
                  ),

                  const _SectionHeader('路由'),
                  _SettingNavCard(
                    icon: Icons.alt_route_rounded,
                    title: '路由',
                    subtitle: '当前模式 · ${s.routingMode.fullLabel}',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              RoutingSettingsScreen(controller: controller),
                        ),
                      );
                    },
                  ),

                  if (PlatformCapabilities.isMobileOrHarmony) ...[
                    const _SectionHeader('分应用代理'),
                    _SettingNavCard(
                      icon: Icons.apps_rounded,
                      title: '分应用代理',
                      subtitle: s.perAppProxyEnabled
                          ? '已启用 · 已选 ${s.perAppPackages.length} 个应用'
                          : '未启用（点击配置应用列表）',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                PerAppProxyScreen(controller: controller),
                          ),
                        );
                      },
                    ),
                  ],

                  const _SectionHeader('外观'),
                  if (controller.supportsDynamicColor) ...[
                    _SettingSwitchCard(
                      icon: Icons.palette_outlined,
                      title: '动态配色',
                      subtitle: '使用系统动态取色 (Material You)',
                      value: s.dynamicColor,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(dynamicColor: v)),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _SettingNavCard(
                    icon: Icons.dark_mode_outlined,
                    title: '主题',
                    subtitle: s.themeMode.label,
                    onTap: () => _showThemeDialog(context, s),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.translate_rounded,
                    title: '语言',
                    subtitle: s.localeCode == 'system' ? '跟随系统' : s.localeCode,
                    onTap: () => _showLanguageDialog(context, s),
                  ),

                  const _SectionHeader('DNS 设置'),
                  _SettingNavCard(
                    icon: Icons.dns_outlined,
                    title: 'DNS 服务器',
                    subtitle: '远程 ${s.remoteDns}',
                    onTap: () => _showDnsDialog(context, s),
                  ),

                  const _SectionHeader('入站设置'),
                  _SettingSwitchCard(
                    icon: Icons.login_rounded,
                    title: 'SOCKS5 入站',
                    subtitle: '端口 ${s.socksInboundPort}（点击文字区域可修改端口）',
                    value: s.socksInboundEnabled,
                    onTapBody: () => _showPortDialog(
                      context,
                      title: '修改 SOCKS5 入站端口',
                      initialPort: s.socksInboundPort,
                      onSaved: (p) => controller
                          .updateSettings(s.copyWith(socksInboundPort: p)),
                    ),
                    onChanged: (v) => controller
                        .updateSettings(s.copyWith(socksInboundEnabled: v)),
                  ),
                  const SizedBox(height: 10),
                  _SettingSwitchCard(
                    icon: Icons.http_rounded,
                    title: 'HTTP 入站',
                    subtitle: PlatformCapabilities.isDesktop
                        ? '端口 ${s.httpInboundPort}（纯 TUN 可关闭；开系统代理时自动启用）'
                        : '端口 ${s.httpInboundPort}（点击文字区域可修改端口）',
                    value: s.httpInboundEnabled,
                    onTapBody: () => _showPortDialog(
                      context,
                      title: '修改 HTTP 入站端口',
                      initialPort: s.httpInboundPort,
                      onSaved: (p) => controller
                          .updateSettings(s.copyWith(httpInboundPort: p)),
                    ),
                    onChanged: (v) => controller
                        .updateSettings(s.copyWith(httpInboundEnabled: v)),
                  ),
                  const SizedBox(height: 10),
                  _SettingSwitchCard(
                    icon: Icons.wifi_tethering_rounded,
                    title: '允许局域网连接',
                    subtitle: s.allowLan ? '监听 0.0.0.0' : '仅监听 127.0.0.1',
                    value: s.allowLan,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(allowLan: v)),
                  ),
                  if (PlatformCapabilities.isDesktop) ...[
                    const SizedBox(height: 10),
                    _SettingNavCard(
                      icon: Icons.terminal_rounded,
                      title: '复制终端代理环境变量',
                      subtitle:
                          'http://127.0.0.1:${s.httpInboundPort} · socks5://127.0.0.1:${s.socksInboundPort}',
                      onTap: () async {
                        final cmd =
                            'export https_proxy=http://127.0.0.1:${s.httpInboundPort} '
                            'http_proxy=http://127.0.0.1:${s.httpInboundPort} '
                            'all_proxy=socks5://127.0.0.1:${s.socksInboundPort}';
                        await Clipboard.setData(ClipboardData(text: cmd));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制终端代理命令')),
                          );
                        }
                      },
                    ),
                  ],

                  const _SectionHeader('连接设置'),
                  _SettingSwitchCard(
                    icon: Icons.power_settings_new_rounded,
                    title: PlatformCapabilities.isDesktop ? '开机自启动' : '自动连接',
                    subtitle: PlatformCapabilities.isDesktop
                        ? '登录桌面后自动启动 LkzBox'
                        : '开机后自动连接',
                    value: s.autoConnectOnBoot,
                    onChanged: (v) async {
                      await controller
                          .updateSettings(s.copyWith(autoConnectOnBoot: v));
                      if (PlatformCapabilities.isDesktop) {
                        await AutoStartService.setEnabled(v);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  _SettingSwitchCard(
                    icon: Icons.public_rounded,
                    title: 'IPv6 支持',
                    subtitle: '启用 IPv6 网络支持',
                    value: s.ipv6Enabled,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(ipv6Enabled: v)),
                  ),
                  const SizedBox(height: 10),
                  _SettingSwitchCard(
                    icon: Icons.sync_rounded,
                    title: '断线自动重连',
                    subtitle: 'VPN 意外断开时自动重新连接',
                    value: s.autoReconnect,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(autoReconnect: v)),
                  ),

                  const _SectionHeader('关于'),
                  _SettingNavCard(
                    icon: Icons.description_outlined,
                    title: '运行日志',
                    subtitle: '查看 sing-box 运行日志',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => LogScreen(controller: controller),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.backup_outlined,
                    title: '备份与恢复',
                    subtitle: '导出或合并恢复订阅、节点与设置',
                    onTap: () => _showBackupDialog(context),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.cloud_sync_outlined,
                    title: '更新加速镜像',
                    subtitle: s.updateMirrorPrefix.isEmpty
                        ? '直连 GitHub（可配置国内镜像前缀）'
                        : s.updateMirrorPrefix,
                    onTap: () => _showMirrorDialog(context, s),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.info_outline_rounded,
                    title: '版本与更新',
                    subtitle: release != null
                        ? '发现新版本 v${release.version}（当前 ${UpdateService.currentVersion}）'
                        : '${UpdateService.currentVersion} (FlowTLS sing-box ${UpdateService.coreVersion})',
                    trailingBadge: release != null ? 'NEW' : null,
                    onTap: () => _handleCheckUpdate(context),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.article_outlined,
                    title: '开源许可',
                    subtitle: 'LkzBox 全平台客户端 · GNU GPL-3.0-or-later',
                    onTap: () => _showLicenseDialog(context),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleCheckUpdate(BuildContext context) async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('正在向 luowei729/LkzBox 检测更新...')),
    );
    final info = await controller.checkForUpdate();
    if (!context.mounted) return;
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前已是最新版本 LkzBox ${UpdateService.currentVersion}')),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 LkzBox v${info.version}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (info.assetName != null)
                Text('匹配安装包：${info.assetName}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(info.releaseNotes.isEmpty
                  ? '指向 luowei729/LkzBox 仓库的正式发布包。'
                  : info.releaseNotes),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final target = info.downloadUrl ?? info.htmlUrl;
              await launchUrl(
                Uri.parse(target),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('立即下载更新'),
          ),
        ],
      ),
    );
  }

  void _showPortDialog(
    BuildContext context, {
    required String title,
    required int initialPort,
    required ValueChanged<int> onSaved,
  }) {
    final portCtrl = TextEditingController(text: initialPort.toString());
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: portCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '端口号 (1024 - 65535)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final port = int.tryParse(portCtrl.text.trim());
              if (port != null && port >= 1 && port <= 65535) {
                onSaved(port);
                Navigator.pop(ctx);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), portCtrl.dispose);
    });
  }

  void _showThemeDialog(BuildContext context, AppSettings s) {
    showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择主题'),
        children: AppThemePreference.values.map((t) {
          final selected = t == s.themeMode;
          return ListTile(
            title: Text(t.label),
            trailing: selected ? const Icon(Icons.check_rounded) : null,
            onTap: () {
              controller.updateSettings(s.copyWith(themeMode: t));
              Navigator.pop(ctx);
            },
          );
        }).toList(),
      ),
    );
  }

  void _showLanguageDialog(BuildContext context, AppSettings s) {
    const langs = [
      ('system', '跟随系统'),
      ('zh_CN', '简体中文'),
      ('zh_TW', '繁體中文'),
      ('en', 'English'),
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择语言'),
        children: langs.map((item) {
          final selected = item.$1 == s.localeCode;
          return ListTile(
            title: Text(item.$2),
            trailing: selected ? const Icon(Icons.check_rounded) : null,
            onTap: () {
              controller.updateSettings(s.copyWith(localeCode: item.$1));
              Navigator.pop(ctx);
            },
          );
        }).toList(),
      ),
    );
  }

  void _showMirrorDialog(BuildContext context, AppSettings s) {
    final mirrorCtrl = TextEditingController(text: s.updateMirrorPrefix);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('更新加速镜像前缀'),
        content: TextField(
          controller: mirrorCtrl,
          decoration: const InputDecoration(
            labelText: '镜像前缀（留空直连 GitHub）',
            hintText: '例如 https://ghfast.top',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              controller.updateSettings(
                s.copyWith(updateMirrorPrefix: mirrorCtrl.text.trim()),
              );
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), mirrorCtrl.dispose);
    });
  }

  void _showDnsDialog(BuildContext context, AppSettings s) {
    final remoteCtrl = TextEditingController(text: s.remoteDns);
    final directCtrl = TextEditingController(text: s.directDns);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('DNS 服务器设置'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: remoteCtrl,
              decoration: const InputDecoration(labelText: '代理 DNS (DoH/DoT)'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                ActionChip(
                  label: const Text('Cloudflare'),
                  onPressed: () =>
                      remoteCtrl.text = 'https://1.1.1.1/dns-query',
                ),
                ActionChip(
                  label: const Text('Google'),
                  onPressed: () =>
                      remoteCtrl.text = 'https://8.8.8.8/dns-query',
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: directCtrl,
              decoration: const InputDecoration(labelText: '直连 DNS'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                ActionChip(
                  label: const Text('AliDNS'),
                  onPressed: () =>
                      directCtrl.text = 'https://223.5.5.5/dns-query',
                ),
                ActionChip(
                  label: const Text('DNSPod'),
                  onPressed: () =>
                      directCtrl.text = 'https://1.12.12.12/dns-query',
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              controller.updateSettings(s.copyWith(
                remoteDns: remoteCtrl.text.trim(),
                directDns: directCtrl.text.trim(),
              ));
              Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        remoteCtrl.dispose();
        directCtrl.dispose();
      });
    });
  }

  void _showBackupDialog(BuildContext context) {
    final importCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('备份与合并恢复'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('点击「复制备份」导出全部订阅、节点与设置；粘贴备份 JSON 后点击「合并恢复」。'),
            const SizedBox(height: 12),
            TextField(
              controller: importCtrl,
              maxLines: 5,
              decoration: const InputDecoration(hintText: '在此粘贴备份 JSON...'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final json = controller.exportBackupJson();
              await Clipboard.setData(ClipboardData(text: json));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制备份 JSON 到剪贴板')),
                );
              }
            },
            child: const Text('复制备份'),
          ),
          FilledButton(
            onPressed: () async {
              final raw = importCtrl.text;
              try {
                await controller.importBackupJson(raw);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('备份合并恢复成功')),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('恢复失败：$e')),
                  );
                }
              }
            },
            child: const Text('合并恢复'),
          ),
        ],
      ),
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), importCtrl.dispose);
    });
  }

  void _showLicenseDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('关于与开源许可'),
        content: const Text(
          'LkzBox 全平台客户端\n'
          '仓库：https://github.com/luowei729/LkzBox\n'
          '核心：FlowTLS sing-box (${UpdateService.coreVersion})\n'
          '协议：GNU GPL-3.0-or-later\n\n'
          'UI 设计延续 AeroBox Material 3 风格，支持 Windows / macOS / Linux / Android / Android TV / HarmonyOS 7。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _SettingNavCard extends StatelessWidget {
  const _SettingNavCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingBadge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingBadge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FocusableCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: scheme.onSurfaceVariant, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (trailingBadge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                trailingBadge!,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _SettingSwitchCard extends StatelessWidget {
  const _SettingSwitchCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.onTapBody,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onTapBody;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FocusableCard(
      onTap: onTapBody ?? () => onChanged(!value),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: scheme.onSurfaceVariant, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
