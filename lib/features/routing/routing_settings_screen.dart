import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/app_settings.dart';
import '../../widgets/focusable_card.dart';

/// 路由与分流规则设置页（对齐原 AeroBox RoutingSettingsScreen）：
/// 支持切换路由模式、开启大陆域名直连、自定义直连/代理/拦截域名后缀规则。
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

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _directCtrl = TextEditingController(text: s.directDomains.join('\n'));
    _proxyCtrl = TextEditingController(text: s.proxyDomains.join('\n'));
    _blockCtrl = TextEditingController(text: s.blockDomains.join('\n'));
  }

  @override
  void dispose() {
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
    await widget.controller.updateSettings(
      s.copyWith(
        directDomains: _parseLines(_directCtrl.text),
        proxyDomains: _parseLines(_proxyCtrl.text),
        blockDomains: _parseLines(_blockCtrl.text),
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('路由规则已保存，重连后生效')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('路由与分流规则'),
        actions: [
          FilledButton(
            onPressed: _saveCustomRules,
            child: const Text('保存规则'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final s = widget.controller.settings;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Text(
                '路由模式',
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<RoutingMode>(
                segments: RoutingMode.values
                    .map((m) => ButtonSegment(value: m, label: Text(m.fullLabel)))
                    .toList(),
                selected: {s.routingMode},
                onSelectionChanged: (set) {
                  widget.controller
                      .updateSettings(s.copyWith(routingMode: set.first));
                },
              ),
              const SizedBox(height: 16),
              FocusableCard(
                onTap: () => widget.controller.updateSettings(
                  s.copyWith(bypassChinaMainland: !s.bypassChinaMainland),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.public_off_rounded,
                        color: scheme.onSurfaceVariant),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '绕过中国大陆域名 (.cn)',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '规则分流模式下自动直连常见国内域名与局域网 IP',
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
                          .updateSettings(s.copyWith(bypassChinaMainland: v)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '自定义直连域名后缀（每行一条，如 qq.com）',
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
                '自定义代理域名后缀（每行一条）',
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
                '自定义拦截域名后缀（广告/追踪屏蔽，每行一条）',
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
          );
        },
      ),
    );
  }
}
