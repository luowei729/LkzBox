import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/app_settings.dart';
import '../models/proxy_node.dart';
import '../models/subscription.dart';

/// 应用完整持久化快照（节点 + 分组 + 全局设置）。
/// 采用纯 Dart 原子 JSON 落盘（先写 .tmp 再 rename），在 Windows/macOS/Linux/Android/TV/HarmonyOS
/// 全 6 端零原生数据库驱动依赖，同时天然支持「手动备份与合并恢复」。
class AppDataSnapshot {
  const AppDataSnapshot({
    required this.groups,
    required this.nodes,
    required this.settings,
  });

  final List<SubscriptionGroup> groups;
  final List<ProxyNode> nodes;
  final AppSettings settings;

  factory AppDataSnapshot.initial() {
    const localGroup = SubscriptionGroup(
      id: 'local',
      name: '本地节点',
      isLocal: true,
    );
    // 预置两条文档段示例节点，首次打开即可直观预览 FlowTLS 与 Hysteria v1 形态
    const demoFlowTls = ProxyNode(
      id: 'demo_flowtls_h3',
      groupId: 'local',
      name: 'FlowTLS-示例节点',
      protocol: ProxyProtocol.flowtls,
      server: '203.0.113.10',
      port: 8443,
      password: 'change-me-password',
      sni: 'example.com',
      flowTlsTransport: FlowTlsTransport.h3,
    );
    return const AppDataSnapshot(
      groups: [localGroup],
      nodes: [demoFlowTls],
      settings: AppSettings(selectedNodeId: 'demo_flowtls_h3'),
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': 1,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'groups': groups.map((e) => e.toJson()).toList(),
        'nodes': nodes.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
      };

  factory AppDataSnapshot.fromJson(Map<String, dynamic> map) {
    final groups = (map['groups'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => SubscriptionGroup.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final nodes = (map['nodes'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => ProxyNode.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final settings = map['settings'] is Map
        ? AppSettings.fromJson(Map<String, dynamic>.from(map['settings'] as Map))
        : const AppSettings();

    if (groups.every((g) => !g.isLocal)) {
      groups.insert(
        0,
        const SubscriptionGroup(id: 'local', name: '本地节点', isLocal: true),
      );
    }
    return AppDataSnapshot(groups: groups, nodes: nodes, settings: settings);
  }
}

/// 本地原子持久化仓库。
class AppStore {
  AppStore({this.overrideFile});

  final File? overrideFile;

  Future<File?> _resolveFile() async {
    if (overrideFile != null) return overrideFile!;
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}${Platform.pathSeparator}lkzbox_store.json');
    } catch (_) {
      // Web 预览或测试无文件系统时静默降级为内存态
      return null;
    }
  }

  Future<AppDataSnapshot> load() async {
    try {
      final file = await _resolveFile();
      if (file == null || !await file.exists()) {
        return AppDataSnapshot.initial();
      }
      final raw = await file.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppDataSnapshot.fromJson(map);
    } catch (_) {
      return AppDataSnapshot.initial();
    }
  }

  Future<void> save(AppDataSnapshot snapshot) async {
    final file = await _resolveFile();
    if (file == null) return;
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    final encoded = const JsonEncoder.withIndent('  ').convert(snapshot.toJson());
    await tmp.writeAsString(encoded, flush: true);
    await tmp.rename(file.path);
  }

  /// 导出备份 JSON 字符串（兼容合并恢复）。
  static String exportBackup(AppDataSnapshot snapshot) {
    return const JsonEncoder.withIndent('  ').convert(snapshot.toJson());
  }

  /// 合并恢复：保留当前已有节点并追加备份中的节点与分组，设置按备份恢复。
  static AppDataSnapshot mergeRestore(
    AppDataSnapshot current,
    String backupJson,
  ) {
    final imported =
        AppDataSnapshot.fromJson(jsonDecode(backupJson) as Map<String, dynamic>);
    final existingGroupIds = current.groups.map((g) => g.id).toSet();
    final mergedGroups = [
      ...current.groups,
      ...imported.groups.where((g) => !existingGroupIds.contains(g.id)),
    ];
    final existingNodeIds = current.nodes.map((n) => n.id).toSet();
    final mergedNodes = [
      ...current.nodes,
      ...imported.nodes.map((n) => existingNodeIds.contains(n.id)
          ? n.copyWith(id: '${n.id}_restored_${DateTime.now().millisecondsSinceEpoch}')
          : n),
    ];
    return AppDataSnapshot(
      groups: mergedGroups,
      nodes: mergedNodes,
      settings: imported.settings,
    );
  }
}
