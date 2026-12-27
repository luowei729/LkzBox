import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/subscription.dart';
import '../../widgets/focusable_card.dart';
import '../node_editor/node_edit_screen.dart';

/// 订阅与分组节点管理页：支持远程订阅添加/刷新、URI/Clash/JSON 批量导入、节点编辑与复制到本地分组。
class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('订阅管理'),
        actions: [
          IconButton(
            tooltip: '导入文本/链接',
            icon: const Icon(Icons.paste_rounded),
            onPressed: () => _showImportTextDialog(context),
          ),
          IconButton(
            tooltip: '新建单节点',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NodeEditScreen(controller: controller),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddSubscriptionDialog(context),
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('添加订阅'),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final groups = controller.groups;
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: groups.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final g = groups[index];
              final groupNodes =
                  controller.nodes.where((n) => n.groupId == g.id).toList();
              return FocusableCard(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _GroupNodesScreen(
                        controller: controller,
                        group: g,
                      ),
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          g.isLocal
                              ? Icons.folder_outlined
                              : Icons.cloud_download_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                g.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${groupNodes.length} 个节点'
                                '${g.isLocal ? ' · 本地保留分组' : ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!g.isLocal) ...[
                          IconButton(
                            tooltip: '刷新订阅',
                            icon: const Icon(Icons.refresh_rounded),
                            onPressed: () async {
                              try {
                                final count =
                                    await controller.addOrRefreshSubscription(
                                  name: g.name,
                                  url: g.url,
                                  existingGroupId: g.id,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('已更新「${g.name}」：$count 个节点'),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('更新失败：$e')),
                                  );
                                }
                              }
                            },
                          ),
                          IconButton(
                            tooltip: '删除订阅',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () =>
                                controller.deleteSubscriptionGroup(g.id),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _showAddSubscriptionDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加远程订阅'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '订阅名称'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: '订阅地址 (支持 v2board / Clash / URI / sing-box)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final url = urlCtrl.text.trim();
              if (url.isEmpty) return;
              Navigator.pop(ctx);
              try {
                final count = await controller.addOrRefreshSubscription(
                  name: nameCtrl.text,
                  url: url,
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('订阅导入成功：共 $count 个节点')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('订阅拉取失败：$e')),
                  );
                }
              }
            },
            child: const Text('添加并拉取'),
          ),
        ],
      ),
    );
  }

  void _showImportTextDialog(BuildContext context) {
    final textCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入节点链接 / YAML / JSON'),
        content: TextField(
          controller: textCtrl,
          maxLines: 7,
          decoration: const InputDecoration(
            hintText: '支持 flowtls://、hysteria://、hysteria2://、anytls://、Clash YAML 或 sing-box JSON...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final count = await controller.importRawText(textCtrl.text);
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(count > 0 ? '成功导入 $count 个节点' : '未识别到有效节点'),
                  ),
                );
              }
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }
}

class _GroupNodesScreen extends StatelessWidget {
  const _GroupNodesScreen({
    required this.controller,
    required this.group,
  });

  final AppController controller;
  final SubscriptionGroup group;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(group.name),
        actions: [
          IconButton(
            tooltip: '本组测速',
            icon: const Icon(Icons.speed_rounded),
            onPressed: () {
              final groupNodes =
                  controller.nodes.where((n) => n.groupId == group.id).toList();
              controller.testNodesLatency(groupNodes);
            },
          ),
          IconButton(
            tooltip: '新增节点',
            icon: const Icon(Icons.add),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NodeEditScreen(
                    controller: controller,
                    defaultGroupId: group.id,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final nodes =
              controller.nodes.where((n) => n.groupId == group.id).toList();
          final selectedId = controller.selectedNode?.id;
          if (nodes.isEmpty) {
            return const Center(child: Text('该分组暂无节点'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: nodes.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final n = nodes[index];
              final selected = n.id == selectedId;
              final scheme = Theme.of(context).colorScheme;
              return FocusableCard(
                color: selected
                    ? scheme.secondaryContainer
                    : scheme.surfaceContainerLow,
                onTap: () => controller.selectNode(n.id),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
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
                    if (n.latencyMs != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          n.latencyMs! > 0 ? '${n.latencyMs}ms' : '超时',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: n.latencyMs! <= 0
                                ? scheme.error
                                : (n.latencyMs! < 180
                                    ? Colors.greenAccent
                                    : Colors.amberAccent),
                          ),
                        ),
                      ),
                    if (!group.isLocal)
                      IconButton(
                        tooltip: '复制到本地分组',
                        icon: const Icon(Icons.copy_rounded, size: 20),
                        onPressed: () async {
                          await controller.copyNodeToLocal(n);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制到本地分组')),
                            );
                          }
                        },
                      ),
                    IconButton(
                      tooltip: '编辑',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () {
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
                      tooltip: '删除',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      onPressed: () => controller.deleteNode(n.id),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
