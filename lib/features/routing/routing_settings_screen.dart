import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/strings.dart';
import '../../core/models/app_settings.dart';
import '../../widgets/focusable_card.dart';

/// 路由与分流规则设置页：
/// - 实时展示 3 种路由模式（规则分流 / 全局代理 / 全局直连）实际生效的分流策略摘要；
/// - 与主控制器配置双向同步（外部恢复备份或主页切换模式时自动刷新状态）；
/// - 仅在「规则分流」模式下启用大陆域名直连与自定义直连/代理/拦截规则，避免误解。
class RoutingSettingsScreen extends StatefulWidget {
  const RoutingSettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<RoutingSettingsScreen> createState() => _RoutingSettingsScreenState();
}

class _RoutingSettingsScreenState extends State<RoutingSettingsScreen> {
  late final TextEditingController _directCtrl;
  late final TextEditingController _proxyCtrl;
  late final TextEditingController _blockCtrl;
  String _lastDirectSig = '';
  String _lastProxySig = '';
  String _lastBlockSig = '';

  @override
  void initState() {
    super.initState();
    _directCtrl = TextEditingController();
    _proxyCtrl = TextEditingController();
    _blockCtrl = TextEditingController();
    _syncControllersFromSettings();
    widget.controller.addListener(_syncControllersFromSettings);
  }

  void _syncControllersFromSettings() {
    final s = widget.controller.settings;
    final d = s.directDomains.join('\n');
    final p = s.proxyDomains.join('\n');
    final b = s.blockDomains.join('\n');
    if (d != _lastDirectSig) {
      _lastDirectSig = d;
      if (_directCtrl.text != d) _directCtrl.text = d;
    }
    if (p != _lastProxySig) {
      _lastProxySig = p;
      if (_proxyCtrl.text != p) _proxyCtrl.text = p;
    }
    if (b != _lastBlockSig) {
      _lastBlockSig = b;
      if (_blockCtrl.text != b) _blockCtrl.text = b;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncControllersFromSettings);
    _directCtrl.dispose();
    _proxyCtrl.dispose();
    _blockCtrl.dispose();
    super.dispose();
  }

  List<String> _parseLines(String raw) {
    return raw
        .split(RegExp(r'[\r\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _saveCustomRules() async {
    final s = widget.controller.settings;
    final direct = _parseLines(_directCtrl.text);
    final proxy = _parseLines(_proxyCtrl.text);
    final block = _parseLines(_blockCtrl.text);
    await widget.controller.updateSettings(
      s.copyWith(
        directDomains: direct,
        proxyDomains: proxy,
        blockDomains: block,
      ),
    );
    if (mounted) {
      final msg = widget.controller.isConnected
          ? LkzStrings.t(
              context,
              '路由规则已保存并自动热重载核心',
              '路由規則已儲存並自動熱重載核心',
              'Routing rules saved and core reloaded',
            )
          : LkzStrings.t(
              context,
              '路由规则已保存，连接后生效',
              '路由規則已儲存，連線後生效',
              'Routing rules saved',
            );
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  String _modeSummary(BuildContext context, AppSettings s) {
    switch (s.routingMode) {
      case RoutingMode.rule:
        final cnPart = s.bypassChinaMainland
            ? LkzStrings.t(context, '内置大陆/局域网直连', '內建大陸/區網直連', 'CN & LAN direct')
            : LkzStrings.t(context, '仅局域网直连', '僅區網直連', 'LAN direct only');
        return LkzStrings.t(
          context,
          '当前生效：$cnPart + 自定义规则（直连 ${s.directDomains.length} / 代理 ${s.proxyDomains.length} / 拦截 ${s.blockDomains.length}），其余流量走代理节点。',
          '目前生效：$cnPart + 自訂規則（直連 ${s.directDomains.length} / 代理 ${s.proxyDomains.length} / 攔截 ${s.blockDomains.length}），其餘流量走代理節點。',
          'Active: $cnPart + custom rules (Direct ${s.directDomains.length} / Proxy ${s.proxyDomains.length} / Block ${s.blockDomains.length}); others via proxy.',
        );
      case RoutingMode.global:
        return LkzStrings.t(
          context,
          '当前生效：除局域网私有 IP 外，全部流量强制走代理节点（不启用大陆直连与自定义分流规则）。',
          '目前生效：除區網私有 IP 外，全部流量強制走代理節點（不啟用大陸直連與自訂分流規則）。',
          'Active: All non-LAN traffic forced through proxy (CN bypass & custom rules disabled).',
        );
      case RoutingMode.direct:
        return LkzStrings.t(
          context,
          '当前生效：全部流量直连本地网络，不经过代理节点（不启用自定义分流规则）。',
          '目前生效：全部流量直連本地網路，不經過代理節點（不啟用自訂分流規則）。',
          'Active: All traffic routed directly without proxy.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(LkzStrings.t(context, '路由与分流规则', '路由與分流規則', 'Routing Rules')),
        actions: [
          FilledButton(
            onPressed: _saveCustomRules,
            child: Text(LkzStrings.t(context, '保存规则', '儲存規則', 'Save')),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final s = widget.controller.settings;
            final isRuleMode = s.routingMode == RoutingMode.rule;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Text(
                  LkzStrings.t(context, '路由模式', '路由模式', 'Routing Mode'),
                  style: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<RoutingMode>(
                  segments: [
                    ButtonSegment(
                      value: RoutingMode.rule,
                      label: Text(LkzStrings.t(context, '规则分流', '規則分流', 'Rule')),
                    ),
                    ButtonSegment(
                      value: RoutingMode.global,
                      label: Text(LkzStrings.t(context, '全局代理', '全域代理', 'Global')),
                    ),
                    ButtonSegment(
                      value: RoutingMode.direct,
                      label: Text(LkzStrings.t(context, '全局直连', '全域直連', 'Direct')),
                    ),
                  ],
                  selected: {s.routingMode},
                  onSelectionChanged: (set) {
                    widget.controller
                        .updateSettings(s.copyWith(routingMode: set.first));
                  },
                ),
                const SizedBox(height: 12),
                // ── 当前模式实际生效策略摘要卡 ──
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: scheme.outline.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _modeSummary(context, s),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Opacity(
                  opacity: isRuleMode ? 1.0 : 0.45,
                  child: IgnorePointer(
                    ignoring: !isRuleMode,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FocusableCard(
                          onTap: () => widget.controller.updateSettings(
                            s.copyWith(
                                bypassChinaMainland: !s.bypassChinaMainland),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          child: Row(
                            children: [
                              Icon(Icons.public_off_rounded,
                                  color: scheme.onSurfaceVariant),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      LkzStrings.t(
                                        context,
                                        '绕过中国大陆域名 (.cn 等)',
                                        '繞過中國大陸網域 (.cn 等)',
                                        'Bypass China Mainland Domains',
                                      ),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      LkzStrings.t(
                                        context,
                                        '规则分流模式下自动直连常见国内域名、鸿蒙/系统服务与局域网 IP',
                                        '規則分流模式下自動直連常見國內網域、系統服務與區網 IP',
                                        'Direct common CN domains and private LAN IPs in Rule mode',
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: s.bypassChinaMainland,
                                onChanged: (v) => widget.controller
                                    .updateSettings(
                                        s.copyWith(bypassChinaMainland: v)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          LkzStrings.t(
                            context,
                            '自定义直连域名后缀（每行一条，如 qq.com）',
                            '自訂直連網域後綴（每行一條，如 qq.com）',
                            'Custom Direct Domain Suffixes (one per line)',
                          ),
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _directCtrl,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            hintText: 'example.cn\nmy-nas.local',
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          LkzStrings.t(
                            context,
                            '自定义代理域名后缀（每行一条）',
                            '自訂代理網域後綴（每行一條）',
                            'Custom Proxy Domain Suffixes (one per line)',
                          ),
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _proxyCtrl,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            hintText: 'github.com\ngoogle.com',
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          LkzStrings.t(
                            context,
                            '自定义拦截域名后缀（广告/追踪屏蔽，每行一条）',
                            '自訂攔截網域後綴（廣告/追蹤屏蔽，每行一條）',
                            'Custom Block Domain Suffixes (one per line)',
                          ),
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _blockCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            hintText: 'ads.example.com',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
