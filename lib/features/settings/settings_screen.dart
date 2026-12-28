import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../app/strings.dart';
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
                  _SectionHeader(LkzStrings.t(context, '订阅管理', '訂閱管理', 'Subscriptions')),
                  _SettingNavCard(
                    icon: Icons.refresh_rounded,
                    title: LkzStrings.t(context, '订阅管理', '訂閱管理', 'Subscriptions'),
                    subtitle: LkzStrings.t(
                      context,
                      '添加、更新和管理订阅（共 ${controller.nodes.length} 个节点）',
                      '新增、更新與管理訂閱（共 ${controller.nodes.length} 個節點）',
                      'Manage subscriptions (${controller.nodes.length} nodes)',
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              SubscriptionScreen(controller: controller),
                        ),
                      );
                    },
                  ),

                  _SectionHeader(LkzStrings.t(context, '路由', '路由', 'Routing')),
                  _SettingNavCard(
                    icon: Icons.alt_route_rounded,
                    title: LkzStrings.t(context, '路由', '路由', 'Routing'),
                    subtitle: LkzStrings.t(
                      context,
                      '当前模式 · ${s.routingMode.fullLabel}',
                      '目前模式 · ${s.routingMode.fullLabel}',
                      'Mode · ${s.routingMode.value.toUpperCase()}',
                    ),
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
                    _SectionHeader(LkzStrings.t(context, '分应用代理', '分應用代理', 'Per-App Proxy')),
                    _SettingNavCard(
                      icon: Icons.apps_rounded,
                      title: LkzStrings.t(context, '分应用代理', '分應用代理', 'Per-App Proxy'),
                      subtitle: s.perAppProxyEnabled
                          ? LkzStrings.t(
                              context,
                              '已启用 · 已选 ${s.perAppPackages.length} 个应用',
                              '已啟用 · 已選 ${s.perAppPackages.length} 個應用',
                              'Enabled · ${s.perAppPackages.length} apps selected',
                            )
                          : LkzStrings.t(
                              context,
                              '未启用（点击配置应用列表）',
                              '未啟用（點擊設定應用清單）',
                              'Disabled (tap to configure)',
                            ),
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

                  _SectionHeader(LkzStrings.t(context, '外观', '外觀', 'Appearance')),
                  if (controller.supportsDynamicColor) ...[
                    _SettingSwitchCard(
                      icon: Icons.palette_outlined,
                      title: LkzStrings.t(context, '动态配色', '動態配色', 'Dynamic Color'),
                      subtitle: LkzStrings.t(
                        context,
                        '使用系统动态取色 (Material You)',
                        '使用系統動態取色 (Material You)',
                        'Use system Material You palette',
                      ),
                      value: s.dynamicColor,
                      onChanged: (v) => controller
                          .updateSettings(s.copyWith(dynamicColor: v)),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _SettingNavCard(
                    icon: Icons.dark_mode_outlined,
                    title: LkzStrings.t(context, '主题', '主題', 'Theme'),
                    subtitle: s.themeMode == AppThemePreference.dark
                        ? LkzStrings.t(context, '深色', '深色', 'Dark')
                        : (s.themeMode == AppThemePreference.light
                            ? LkzStrings.t(context, '浅色', '淺色', 'Light')
                            : LkzStrings.t(context, '跟随系统', '跟隨系統', 'System')),
                    onTap: () => _showThemeDialog(context, s),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.translate_rounded,
                    title: LkzStrings.t(context, '语言', '語言', 'Language'),
                    subtitle: s.localeCode == 'system'
                        ? LkzStrings.t(context, '跟随系统', '跟隨系統', 'System')
                        : (s.localeCode == 'zh_CN'
                            ? '简体中文'
                            : (s.localeCode == 'zh_TW' ? '繁體中文' : 'English')),
                    onTap: () => _showLanguageDialog(context, s),
                  ),

                  _SectionHeader(LkzStrings.t(context, 'DNS 设置', 'DNS 設定', 'DNS')),
                  _SettingNavCard(
                    icon: Icons.dns_outlined,
                    title: LkzStrings.t(context, 'DNS 服务器', 'DNS 伺服器', 'DNS Servers'),
                    subtitle: '${LkzStrings.t(context, "远程", "遠端", "Remote")} ${s.remoteDns}',
                    onTap: () => _showDnsDialog(context, s),
                  ),

                  _SectionHeader(LkzStrings.t(context, '入站设置', '入站設定', 'Inbounds')),
                  _SettingSwitchCard(
                    icon: Icons.login_rounded,
                    title: LkzStrings.t(context, 'SOCKS5 入站', 'SOCKS5 入站', 'SOCKS5 Inbound'),
                    subtitle: LkzStrings.t(
                      context,
                      '端口 ${s.socksInboundPort}（点击文字区域可修改端口）',
                      '連接埠 ${s.socksInboundPort}（點擊文字區域可修改）',
                      'Port ${s.socksInboundPort} (tap text to edit)',
                    ),
                    value: s.socksInboundEnabled,
                    onTapBody: () => _showPortDialog(
                      context,
                      title: LkzStrings.t(context, '修改 SOCKS5 入站端口', '修改 SOCKS5 連接埠', 'Edit SOCKS5 Port'),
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
                    title: LkzStrings.t(context, 'HTTP 入站', 'HTTP 入站', 'HTTP Inbound'),
                    subtitle: PlatformCapabilities.isDesktop
                        ? LkzStrings.t(
                            context,
                            '端口 ${s.httpInboundPort}（纯 TUN 可关闭；开系统代理时自动启用）',
                            '連接埠 ${s.httpInboundPort}（純 TUN 可關閉；系統代理會自動啟用）',
                            'Port ${s.httpInboundPort} (optional in TUN; auto for System Proxy)',
                          )
                        : LkzStrings.t(
                            context,
                            '端口 ${s.httpInboundPort}（点击文字区域可修改端口）',
                            '連接埠 ${s.httpInboundPort}（點擊文字區域可修改）',
                            'Port ${s.httpInboundPort} (tap text to edit)',
                          ),
                    value: s.httpInboundEnabled,
                    onTapBody: () => _showPortDialog(
                      context,
                      title: LkzStrings.t(context, '修改 HTTP 入站端口', '修改 HTTP 連接埠', 'Edit HTTP Port'),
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
                    title: LkzStrings.t(context, '允许局域网连接', '允許區網連線', 'Allow LAN'),
                    subtitle: s.allowLan
                        ? LkzStrings.t(context, '监听 0.0.0.0', '監聽 0.0.0.0', 'Listening on 0.0.0.0')
                        : LkzStrings.t(context, '仅监听 127.0.0.1', '僅監聽 127.0.0.1', 'Localhost 127.0.0.1 only'),
                    value: s.allowLan,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(allowLan: v)),
                  ),
                  if (PlatformCapabilities.isDesktop) ...[
                    const SizedBox(height: 10),
                    _SettingNavCard(
                      icon: Icons.terminal_rounded,
                      title: LkzStrings.t(context, '复制终端代理环境变量', '複製終端代理環境變數', 'Copy Terminal Proxy Env'),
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
                            SnackBar(
                              content: Text(
                                LkzStrings.t(context, '已复制终端代理命令', '已複製終端代理指令', 'Copied terminal proxy env'),
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],

                  _SectionHeader(LkzStrings.t(context, '连接设置', '連線設定', 'Connection')),
                  _SettingSwitchCard(
                    icon: Icons.power_settings_new_rounded,
                    title: PlatformCapabilities.isDesktop
                        ? LkzStrings.t(context, '开机自启动', '開機自動啟動', 'Launch at Login')
                        : LkzStrings.t(context, '自动连接', '自動連線', 'Auto Connect'),
                    subtitle: PlatformCapabilities.isDesktop
                        ? LkzStrings.t(context, '登录桌面后自动启动 LkzBox', '登入桌面後自動啟動 LkzBox', 'Start LkzBox automatically on login')
                        : LkzStrings.t(context, '开机后自动连接', '開機後自動連線', 'Connect automatically on startup'),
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
                    title: LkzStrings.t(context, 'IPv6 支持', 'IPv6 支援', 'IPv6 Support'),
                    subtitle: LkzStrings.t(context, '启用 IPv6 网络支持', '啟用 IPv6 網路支援', 'Enable IPv6 routing & DNS'),
                    value: s.ipv6Enabled,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(ipv6Enabled: v)),
                  ),
                  const SizedBox(height: 10),
                  _SettingSwitchCard(
                    icon: Icons.sync_rounded,
                    title: LkzStrings.t(context, '断线自动重连', '斷線自動重連', 'Auto Reconnect'),
                    subtitle: LkzStrings.t(context, 'VPN 意外断开时自动重新连接', 'VPN 意外斷開時自動重新連線', 'Reconnect automatically on unexpected drop'),
                    value: s.autoReconnect,
                    onChanged: (v) =>
                        controller.updateSettings(s.copyWith(autoReconnect: v)),
                  ),

                  _SectionHeader(LkzStrings.t(context, '关于', '關於', 'About')),
                  _SettingNavCard(
                    icon: Icons.description_outlined,
                    title: LkzStrings.t(context, '运行日志', '執行日誌', 'Runtime Logs'),
                    subtitle: LkzStrings.t(
                      context,
                      '查看与筛选运行日志（当前级别 ${s.logLevel.toUpperCase()}）',
                      '檢視與篩選執行日誌（目前級別 ${s.logLevel.toUpperCase()}）',
                      'Inspect & filter logs (level: ${s.logLevel.toUpperCase()})',
                    ),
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
                    title: LkzStrings.t(context, '备份与恢复', '備份與還原', 'Backup & Restore'),
                    subtitle: LkzStrings.t(context, '导出或合并恢复订阅、节点与设置', '匯出或合併還原訂閱、節點與設定', 'Export or merge-restore profiles & settings'),
                    onTap: () => _showBackupDialog(context),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.cloud_sync_outlined,
                    title: LkzStrings.t(context, '更新加速镜像', '更新加速鏡像', 'Update Mirror'),
                    subtitle: s.updateMirrorPrefix.isEmpty
                        ? LkzStrings.t(context, '直连 GitHub（可配置国内镜像前缀）', '直連 GitHub（可設定鏡像前綴）', 'Direct GitHub (optional mirror prefix)')
                        : s.updateMirrorPrefix,
                    onTap: () => _showMirrorDialog(context, s),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.info_outline_rounded,
                    title: LkzStrings.t(context, '版本与更新', '版本與更新', 'Version & Updates'),
                    subtitle: release != null
                        ? LkzStrings.t(
                            context,
                            '发现新版本 v${release.version}（当前 ${UpdateService.currentVersion}）',
                            '發現新版本 v${release.version}（目前 ${UpdateService.currentVersion}）',
                            'Update v${release.version} available (current ${UpdateService.currentVersion})',
                          )
                        : '${UpdateService.currentVersion} (FlowTLS sing-box ${UpdateService.coreVersion})',
                    trailingBadge: release != null ? 'NEW' : null,
                    onTap: () => _handleCheckUpdate(context),
                  ),
                  const SizedBox(height: 10),
                  _SettingNavCard(
                    icon: Icons.article_outlined,
                    title: LkzStrings.t(context, '开源许可', '開源授權', 'Open Source License'),
                    subtitle: LkzStrings.t(
                      context,
                      'LkzBox 全平台客户端 · GNU GPL-3.0-or-later',
                      'LkzBox 全平台用戶端 · GNU GPL-3.0-or-later',
                      'LkzBox Cross-Platform Client · GNU GPL-3.0-or-later',
                    ),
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
        title: Text(LkzStrings.t(context, '关于与开源许可', '關於與開源授權', 'About & License')),
        content: Text(
          LkzStrings.t(
            context,
            'LkzBox 全平台客户端\n'
            '仓库：https://github.com/luowei729/LkzBox\n'
            '核心：FlowTLS sing-box (${UpdateService.coreVersion})\n'
            '协议：GNU GPL-3.0-or-later\n\n'
            '支持 Windows / macOS / Linux / Android / Android TV / HarmonyOS 7。',
            'LkzBox 全平台用戶端\n'
            '倉庫：https://github.com/luowei729/LkzBox\n'
            '核心：FlowTLS sing-box (${UpdateService.coreVersion})\n'
            '授權：GNU GPL-3.0-or-later\n\n'
            '支援 Windows / macOS / Linux / Android / Android TV / HarmonyOS 7。',
            'LkzBox Cross-Platform Client\n'
            'Repo: https://github.com/luowei729/LkzBox\n'
            'Core: FlowTLS sing-box (${UpdateService.coreVersion})\n'
            'License: GNU GPL-3.0-or-later\n\n'
            'Supports Windows / macOS / Linux / Android / Android TV / HarmonyOS 7.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(LkzStrings.t(context, '确定', '確定', 'OK')),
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
