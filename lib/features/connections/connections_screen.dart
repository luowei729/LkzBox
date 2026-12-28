import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/strings.dart';
import '../../widgets/focusable_card.dart';

/// 实时连接详情页（点击主页「内存占用」卡片进入，延续原 AeroBox 交互）。
class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(LkzStrings.t(context, '活动连接', '活動連線', 'Active Connections')),
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final all = widget.controller.stats.connections;
          final filtered = _query.isEmpty
              ? all
              : all
                  .where((c) =>
                      c.destination.toLowerCase().contains(_query.toLowerCase()) ||
                      c.rule.toLowerCase().contains(_query.toLowerCase()))
                  .toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: LkzStrings.t(
                      context,
                      '搜索域名、IP 或规则...',
                      '搜尋網域、IP 或規則...',
                      'Search domain, IP or rule...',
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          widget.controller.isConnected
                              ? LkzStrings.t(
                                  context,
                                  '当前暂无匹配的活动连接',
                                  '目前暫無符合的活動連線',
                                  'No matching active connections',
                                )
                              : LkzStrings.t(
                                  context,
                                  '核心未连接，连接后可实时查看流量明细',
                                  '核心未連線，連線後可即時檢視流量明細',
                                  'Core disconnected. Connect to inspect live traffic.',
                                ),
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final c = filtered[i];
                          return FocusableCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.secondaryContainer,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        c.network,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        c.destination,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${LkzStrings.t(context, "规则", "規則", "Rule")}: ${c.rule}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '↑ ${_fmt(c.uploadBytes)}  ↓ ${_fmt(c.downloadBytes)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ],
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
      ),
    );
  }

  static String _fmt(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)}MB';
  }
}
