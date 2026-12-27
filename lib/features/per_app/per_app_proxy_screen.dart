import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/adapter/core_adapter.dart';
import '../../widgets/focusable_card.dart';

/// 分应用代理设置页（Android / Android TV / HarmonyOS）：
/// 完整支持总开关、应用搜索、系统应用过滤、逐项勾选并实时写入 VPN 配置。
class PerAppProxyScreen extends StatefulWidget {
  const PerAppProxyScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<PerAppProxyScreen> createState() => _PerAppProxyScreenState();
}

class _PerAppProxyScreenState extends State<PerAppProxyScreen> {
  List<InstalledAppInfo> _apps = const [];
  bool _loading = true;
  bool _showSystemApps = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  Future<void> _loadApps() async {
    final list = await widget.controller.loadInstalledApps();
    if (mounted) {
      setState(() {
        _apps = list;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分应用代理'),
        actions: [
          IconButton(
            tooltip: _showSystemApps ? '隐藏系统应用' : '显示系统应用',
            icon: Icon(
              _showSystemApps
                  ? Icons.android_rounded
                  : Icons.android_outlined,
            ),
            onPressed: () =>
                setState(() => _showSystemApps = !_showSystemApps),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final s = widget.controller.settings;
          final selectedSet = s.perAppPackages.toSet();
          final visibleApps = _apps.where((a) {
            if (!_showSystemApps && a.isSystem) return false;
            if (_query.isEmpty) return true;
            final q = _query.toLowerCase();
            return a.name.toLowerCase().contains(q) ||
                a.packageName.toLowerCase().contains(q);
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FocusableCard(
                  onTap: () => widget.controller.updateSettings(
                    s.copyWith(perAppProxyEnabled: !s.perAppProxyEnabled),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '启用分应用代理（白名单模式）',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              s.perAppProxyEnabled
                                  ? '仅代理下方已勾选的 ${selectedSet.length} 个应用'
                                  : '关闭时所有应用均走系统代理',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: s.perAppProxyEnabled,
                        onChanged: (v) => widget.controller
                            .updateSettings(s.copyWith(perAppProxyEnabled: v)),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: '搜索应用名或包名...',
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : visibleApps.isEmpty
                        ? Center(
                            child: Text(
                              '当前环境未获取到已安装应用列表',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                            itemCount: visibleApps.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final app = visibleApps[i];
                              final checked =
                                  selectedSet.contains(app.packageName);
                              return FocusableCard(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                onTap: () {
                                  final next = Set<String>.from(selectedSet);
                                  if (checked) {
                                    next.remove(app.packageName);
                                  } else {
                                    next.add(app.packageName);
                                  }
                                  widget.controller.updateSettings(
                                    s.copyWith(perAppPackages: next.toList()),
                                  );
                                },
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            app.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            app.packageName,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Checkbox(
                                      value: checked,
                                      onChanged: (_) {
                                        final next =
                                            Set<String>.from(selectedSet);
                                        if (checked) {
                                          next.remove(app.packageName);
                                        } else {
                                          next.add(app.packageName);
                                        }
                                        widget.controller.updateSettings(
                                          s.copyWith(
                                              perAppPackages: next.toList()),
                                        );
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
      ),
    );
  }
}
