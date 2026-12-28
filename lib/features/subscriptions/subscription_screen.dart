import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/models/proxy_node.dart';
import '../../core/models/subscription.dart';
import '../../core/parser/node_exporter.dart';
import '../../widgets/focusable_card.dart';
import '../node_editor/node_edit_screen.dart';

/// 订阅与分组节点管理页：
/// - 远程订阅添加/刷新/编辑/删除 + 流量进度条与到期日显示；
/// - 剪贴板/文本批量导入；
/// - 分组节点页支持实时搜索、按延迟/名称排序、批量多选删除/复制、单节点导出 URI / sing-box JSON。
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  final Set<String> _refreshingGroupIds = <String>{};
  String? _busyHint;

  AppController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final isBusy = _busyHint != null || _refreshingGroupIds.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('订阅管理'),
        bottom: isBusy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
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
        onPressed: () => _showAddOrEditSubscriptionDialog(context),
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('添加订阅'),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          // 没有本地节点时隐藏「本地节点」分组，不白白占用订阅管理列表空间
          final groups = controller.groups.where((g) {
            if (!g.isLocal) return true;
            return controller.nodes.any((n) => n.groupId == g.id);
          }).toList();
          final scheme = Theme.of(context).colorScheme;
          if (groups.isEmpty) {
            return Center(
              child: Text(
                _busyHint ?? '暂无订阅或节点，点击右下角「添加订阅」或右上角导入',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            );
          }
          return Column(
            children: [
              if (_busyHint != null)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: scheme.surfaceContainerHigh,
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _busyHint!,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            itemCount: groups.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final g = groups[index];
              final isRefreshing = _refreshingGroupIds.contains(g.id);
              final groupNodes =
                  controller.nodes.where((n) => n.groupId == g.id).toList();
              final used = (g.uploadBytes ?? 0) + (g.downloadBytes ?? 0);
              final total = g.totalBytes ?? 0;
              final progress =
                  total > 0 ? (used / total).clamp(0.0, 1.0) : null;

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
                          color: scheme.primary,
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
                                isRefreshing
                                    ? '正在拉取并解析最新节点...'
                                    : '${groupNodes.length} 个节点'
                                        '${g.isLocal ? ' · 本地分组（支持增删改）' : ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isRefreshing
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!g.isLocal) ...[
                          IconButton(
                            tooltip: '编辑订阅',
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: isRefreshing
                                ? null
                                : () => _showAddOrEditSubscriptionDialog(
                                      context,
                                      existing: g,
                                    ),
                          ),
                          IconButton(
                            tooltip: isRefreshing ? '正在刷新...' : '刷新订阅',
                            icon: isRefreshing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 20),
                            onPressed: isRefreshing
                                ? null
                                : () async {
                                    setState(() {
                                      _refreshingGroupIds.add(g.id);
                                      _busyHint = '正在更新订阅「${g.name}」...';
                                    });
                                    try {
                                      final count = await controller
                                          .addOrRefreshSubscription(
                                        name: g.name,
                                        url: g.url,
                                        existingGroupId: g.id,
                                      );
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                '已更新「${g.name}」：$count 个节点'),
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(content: Text('更新失败：$e')),
                                        );
                                      }
                                    } finally {
                                      if (mounted) {
                                        setState(() {
                                          _refreshingGroupIds.remove(g.id);
                                          if (_refreshingGroupIds.isEmpty) {
                                            _busyHint = null;
                                          }
                                        });
                                      }
                                    }
                                  },
                          ),
                          IconButton(
                            tooltip: '删除订阅',
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 20),
                            onPressed: () =>
                                controller.deleteSubscriptionGroup(g.id),
                          ),
                        ],
                      ],
                    ),
                    if (progress != null || g.expireTimestamp != null) ...[
                      const SizedBox(height: 10),
                      if (progress != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: scheme.surfaceContainerHigh,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Row(
                        children: [
                          if (total > 0)
                            Text(
                              '已用 ${_fmtGB(used)} / ${_fmtGB(total)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          const Spacer(),
                          if (g.expireTimestamp != null &&
                              g.expireTimestamp! > 0)
                            Text(
                              '到期 ${_fmtDate(g.expireTimestamp!)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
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

  static String _fmtGB(int bytes) {
    final gb = bytes / (1024 * 1024 * 1024);
    return '${gb.toStringAsFixed(2)} GB';
  }

  static String _fmtDate(int tsSeconds) {
    final dt = DateTime.fromMillisecondsSinceEpoch(tsSeconds * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  void _showAddOrEditSubscriptionDialog(
    BuildContext context, {
    SubscriptionGroup? existing,
  }) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(text: existing?.url ?? '');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '添加远程订阅' : '编辑订阅'),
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
                labelText: '订阅地址 (v2board / Clash / URI / sing-box)',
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
              final rawName = nameCtrl.text;
              final subName = rawName.trim().isEmpty ? '新订阅' : rawName.trim();
              Navigator.pop(ctx);
              if (mounted) {
                setState(() => _busyHint = '正在拉取订阅「$subName」...');
              }
              try {
                final count = await controller.addOrRefreshSubscription(
                  name: rawName,
                  url: url,
                  existingGroupId: existing?.id,
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('订阅拉取成功：共 $count 个节点')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('订阅拉取失败：$e')),
                  );
                }
              } finally {
                if (mounted) {
                  setState(() => _busyHint = null);
                }
              }
            },
            child: const Text('保存并拉取'),
          ),
        ],
      ),
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        nameCtrl.dispose();
        urlCtrl.dispose();
      });
    });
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
            hintText:
                '支持 flowtls://、hysteria://、hysteria2://、anytls://、Clash YAML 或 sing-box JSON...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final raw = textCtrl.text;
              final count = await controller.importRawText(raw);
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
    ).whenComplete(() {
      Future<void>.delayed(const Duration(milliseconds: 300), textCtrl.dispose);
    });
  }
}

enum _NodeSortMode { original, latency, name }

class _GroupNodesScreen extends StatefulWidget {
  const _GroupNodesScreen({
    required this.controller,
    required this.group,
  });

  final AppController controller;
  final SubscriptionGroup group;

  @override
  State<_GroupNodesScreen> createState() => _GroupNodesScreenState();
}

class _GroupNodesScreenState extends State<_GroupNodesScreen> {
  String _query = '';
  _NodeSortMode _sortMode = _NodeSortMode.original;
  bool _multiSelect = false;
  final Set<String> _pickedIds = {};

  List<ProxyNode> _filteredAndSorted(List<ProxyNode> source) {
    var list = source.where((n) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return n.name.toLowerCase().contains(q) ||
          n.protocolBadge.toLowerCase().contains(q) ||
          n.server.toLowerCase().contains(q);
    }).toList();

    switch (_sortMode) {
      case _NodeSortMode.latency:
        list.sort((a, b) {
          final la = (a.latencyMs != null && a.latencyMs! > 0)
              ? a.latencyMs!
              : 999999;
          final lb = (b.latencyMs != null && b.latencyMs! > 0)
              ? b.latencyMs!
              : 999999;
          return la.compareTo(lb);
        });
        break;
      case _NodeSortMode.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case _NodeSortMode.original:
        break;
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final groupNodes = widget.controller.nodes
            .where((n) => n.groupId == widget.group.id)
            .toList();
        final nodes = _filteredAndSorted(groupNodes);
        final selectedId = widget.controller.selectedNode?.id;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              _multiSelect
                  ? '已选 ${_pickedIds.length} 项'
                  : '${widget.group.name} (${groupNodes.length})',
            ),
            actions: [
              if (_multiSelect) ...[
                IconButton(
                  tooltip: '全选',
                  icon: const Icon(Icons.select_all_rounded),
                  onPressed: () {
                    setState(() {
                      if (_pickedIds.length == nodes.length) {
                        _pickedIds.clear();
                      } else {
                        _pickedIds
                          ..clear()
                          ..addAll(nodes.map((e) => e.id));
                      }
                    });
                  },
                ),
                IconButton(
                  tooltip: '批量删除',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: _pickedIds.isEmpty
                      ? null
                      : () async {
                          final ids = Set<String>.from(_pickedIds);
                          await widget.controller.deleteNodes(ids);
                          setState(() {
                            _pickedIds.clear();
                            _multiSelect = false;
                          });
                        },
                ),
                IconButton(
                  tooltip: '退出多选',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _pickedIds.clear();
                    _multiSelect = false;
                  }),
                ),
              ] else ...[
                IconButton(
                  tooltip: '本组测速',
                  icon: const Icon(Icons.speed_rounded),
                  onPressed: () => widget.controller.testNodesLatency(nodes),
                ),
                PopupMenuButton<_NodeSortMode>(
                  tooltip: '排序方式',
                  icon: const Icon(Icons.sort_rounded),
                  onSelected: (m) => setState(() => _sortMode = m),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: _NodeSortMode.original, child: Text('默认顺序')),
                    PopupMenuItem(
                        value: _NodeSortMode.latency, child: Text('按延迟从低到高')),
                    PopupMenuItem(
                        value: _NodeSortMode.name, child: Text('按名称排序')),
                  ],
                ),
                IconButton(
                  tooltip: '批量管理',
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () => setState(() => _multiSelect = true),
                ),
                IconButton(
                  tooltip: '新增节点',
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => NodeEditScreen(
                          controller: widget.controller,
                          defaultGroupId: widget.group.id,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: '搜索节点名称、协议或地址...',
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: nodes.isEmpty
                    ? Center(
                        child: Text(
                          groupNodes.isEmpty ? '暂无节点，点击右上角 + 添加或导入' : '无匹配节点',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: nodes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final n = nodes[index];
                          final isCurrent = n.id == selectedId;
                          final isPicked = _pickedIds.contains(n.id);
                          return FocusableCard(
                            color: isCurrent
                                ? scheme.secondaryContainer
                                : scheme.surfaceContainerLow,
                            onTap: () {
                              if (_multiSelect) {
                                setState(() {
                                  if (isPicked) {
                                    _pickedIds.remove(n.id);
                                  } else {
                                    _pickedIds.add(n.id);
                                  }
                                });
                              } else {
                                widget.controller.selectNode(n.id);
                              }
                            },
                            child: Row(
                              children: [
                                if (_multiSelect)
                                  Checkbox(
                                    value: isPicked,
                                    onChanged: (_) {
                                      setState(() {
                                        if (isPicked) {
                                          _pickedIds.remove(n.id);
                                        } else {
                                          _pickedIds.add(n.id);
                                        }
                                      });
                                    },
                                  ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        n.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600),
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
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () =>
                                      widget.controller.testNodeLatency(n),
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
                                if (!_multiSelect) ...[
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert_rounded,
                                        size: 20),
                                    onSelected: (action) async {
                                      switch (action) {
                                        case 'test':
                                          await widget.controller
                                              .testNodeLatency(n);
                                          break;
                                        case 'edit':
                                          if (!context.mounted) return;
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => NodeEditScreen(
                                                controller: widget.controller,
                                                initialNode: n,
                                              ),
                                            ),
                                          );
                                          break;
                                        case 'copy_local':
                                          await widget.controller
                                              .copyNodeToLocal(n);
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                  content: Text('已复制到本地分组')),
                                            );
                                          }
                                          break;
                                        case 'export_uri':
                                          final uri = NodeExporter.toShareUri(n);
                                          await Clipboard.setData(
                                              ClipboardData(text: uri));
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                  content: Text('已复制分享链接')),
                                            );
                                          }
                                          break;
                                        case 'export_json':
                                          final json =
                                              NodeExporter.toSingBoxJson(n);
                                          await Clipboard.setData(
                                              ClipboardData(text: json));
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                  content:
                                                      Text('已复制 sing-box JSON')),
                                            );
                                          }
                                          break;
                                        case 'delete':
                                          await widget.controller
                                              .deleteNode(n.id);
                                          break;
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                          value: 'test', child: Text('延迟测速')),
                                      const PopupMenuItem(
                                          value: 'edit', child: Text('编辑节点')),
                                      if (!widget.group.isLocal)
                                        const PopupMenuItem(
                                            value: 'copy_local',
                                            child: Text('复制到本地分组')),
                                      const PopupMenuItem(
                                          value: 'export_uri',
                                          child: Text('复制分享链接')),
                                      const PopupMenuItem(
                                          value: 'export_json',
                                          child: Text('复制 sing-box JSON')),
                                      const PopupMenuItem(
                                          value: 'delete', child: Text('删除节点')),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
