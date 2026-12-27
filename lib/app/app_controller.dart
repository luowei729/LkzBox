import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/adapter/core_adapter.dart';
import '../core/config/config_generator.dart';
import '../core/models/app_settings.dart';
import '../core/models/proxy_node.dart';
import '../core/models/subscription.dart';
import '../core/parser/subscription_parser.dart';
import '../core/storage/app_store.dart';
import '../core/system/system_proxy_service.dart';
import '../core/updater/update_service.dart';

/// 全局应用状态控制器：集中管理节点、订阅、设置、连接状态、实时流量/内存、公网 IP 与自动更新。
class AppController extends ChangeNotifier {
  AppController({
    AppStore? store,
    CoreAdapter? coreAdapter,
  })  : _store = store ?? AppStore(),
        _core = coreAdapter ?? createPlatformCoreAdapter();

  final AppStore _store;
  final CoreAdapter _core;

  AppDataSnapshot _snapshot = AppDataSnapshot.initial();
  CoreConnectionState _connectionState = CoreConnectionState.disconnected;
  CoreRuntimeStats _stats = const CoreRuntimeStats();
  String _publicIp = '点击检测';
  bool _checkingIp = false;
  bool _checkingUpdate = false;
  ReleaseInfo? _availableRelease;
  String? _lastError;
  Color? _dynamicSeedColor;
  bool _userInitiatedStop = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;

  final ListQueue<String> _logs = ListQueue<String>();
  static const int _maxLogs = 500;

  StreamSubscription<CoreConnectionState>? _stateSub;
  StreamSubscription<CoreRuntimeStats>? _statsSub;
  StreamSubscription<String>? _logSub;

  // ── 只读视图属性 ──
  List<SubscriptionGroup> get groups => _snapshot.groups;
  List<ProxyNode> get nodes => _snapshot.nodes;
  AppSettings get settings => _snapshot.settings;
  CoreConnectionState get connectionState => _connectionState;
  CoreRuntimeStats get stats => _stats;
  String get publicIp => _publicIp;
  bool get checkingIp => _checkingIp;
  bool get checkingUpdate => _checkingUpdate;
  ReleaseInfo? get availableRelease => _availableRelease;
  String? get lastError => _lastError;
  Color? get dynamicSeedColor => _dynamicSeedColor;
  bool get supportsDynamicColor => _dynamicSeedColor != null;
  List<String> get logs => _logs.toList(growable: false);

  bool get isConnected => _connectionState == CoreConnectionState.connected;
  bool get isBusy =>
      _connectionState == CoreConnectionState.connecting ||
      _connectionState == CoreConnectionState.disconnecting;

  /// 主页与任务栏飞机图标统一 4 色状态：
  /// - 仅系统代理开启：绿色 (#4ADE80)
  /// - 仅虚拟网卡 TUN 开启：黄色 (#FACC15)
  /// - 两者同时开启：红色 (#F87171)
  /// - 未连接或均关闭：null（使用默认白色）
  Color? get airplaneStatusColor {
    if (!isConnected) return null;
    final sys = _snapshot.settings.systemProxyEnabled;
    final tun = _snapshot.settings.tunModeEnabled;
    if (sys && tun) return const Color(0xFFF87171);
    if (sys) return const Color(0xFF4ADE80);
    if (tun) return const Color(0xFFFACC15);
    return null;
  }

  ProxyNode? get selectedNode {
    if (_snapshot.nodes.isEmpty) return null;
    final id = _snapshot.settings.selectedNodeId;
    if (id != null) {
      for (final n in _snapshot.nodes) {
        if (n.id == id) return n;
      }
    }
    return _snapshot.nodes.first;
  }

  /// 初始化加载本地快照、订阅核心流，读取 Android 12+ 动态取色并按配置自动连接/检查更新。
  Future<void> init() async {
    _snapshot = await _store.load();
    final seedArgb = await _core.getDynamicSeedColor();
    if (seedArgb != null) {
      _dynamicSeedColor = Color(seedArgb);
    }
    _stateSub = _core.stateStream.listen((state) {
      final wasConnected = _connectionState == CoreConnectionState.connected;
      _connectionState = state;
      if (state == CoreConnectionState.connected) {
        _reconnectAttempts = 0;
        _userInitiatedStop = false;
      } else if (state == CoreConnectionState.disconnected &&
          wasConnected &&
          !_userInitiatedStop &&
          _snapshot.settings.autoReconnect &&
          _reconnectAttempts < 3) {
        _reconnectAttempts += 1;
        _appendLog('[LkzBox] 检测到连接意外断开，3 秒后尝试第 $_reconnectAttempts 次自动重连...');
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(const Duration(seconds: 3), () {
          if (!isConnected && !_userInitiatedStop) {
            unawaited(toggleConnection());
          }
        });
      }
      notifyListeners();
    });
    _statsSub = _core.statsStream.listen((s) {
      _stats = s;
      notifyListeners();
    });
    _logSub = _core.logStream.listen(_appendLog);
    _appendLog(
      '[LkzBox] 初始化完成 · 核心版本 ${UpdateService.coreVersion} · 节点数 ${_snapshot.nodes.length}',
    );
    notifyListeners();

    if (_snapshot.settings.autoConnectOnBoot && selectedNode != null) {
      unawaited(toggleConnection());
    }
    if (_snapshot.settings.autoCheckUpdate) {
      unawaited(checkForUpdate(silent: true));
    }
  }

  void _appendLog(String line) {
    if (line.trim().isEmpty) return;
    if (_logs.length >= _maxLogs) {
      _logs.removeFirst();
    }
    _logs.addLast(line);
    notifyListeners();
  }

  void clearLogs() {
    _logs.clear();
    notifyListeners();
  }

  Future<void> _persist(AppDataSnapshot next) async {
    _snapshot = next;
    notifyListeners();
    await _store.save(next);
  }

  /// 切换连接状态（主页大圆飞机按钮）。
  Future<String?> toggleConnection() async {
    _lastError = null;
    if (isConnected || _connectionState == CoreConnectionState.connecting) {
      _userInitiatedStop = true;
      _reconnectTimer?.cancel();
      await SystemProxyService.disable();
      await _core.stop();
      return null;
    }
    _userInitiatedStop = false;

    final node = selectedNode;
    if (node == null) {
      return '请先在「订阅管理」中添加或导入至少一个节点';
    }

    // 无特权平台拦截 FlowTLS tcptls，提示用户一键切为 h3/udp
    if (node.protocol == ProxyProtocol.flowtls &&
        node.flowTlsTransport == FlowTlsTransport.tcptls &&
        !PlatformCapabilities.supportsFlowTlsFakeTcp) {
      return '当前平台不支持免 Root 运行 FlowTLS tcptls (FakeTCP)，请在节点编辑中切换为 h3 或 udp 模式';
    }

    final cfgJson = SingBoxConfigGenerator.generate(
      node: node,
      settings: _snapshot.settings,
      enableTunInbound: _snapshot.settings.tunModeEnabled,
    );
    try {
      await _core.start(
        cfgJson,
        perAppEnabled: _snapshot.settings.perAppProxyEnabled,
        perAppPackages: _snapshot.settings.perAppPackages,
      );
      if (PlatformCapabilities.isDesktop && _snapshot.settings.systemProxyEnabled) {
        await SystemProxyService.enable(
          httpPort: _snapshot.settings.httpInboundPort,
          socksPort: _snapshot.settings.socksInboundPort,
        );
      }
      return null;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return '连接失败：$e';
    }
  }

  /// 桌面端一键开关「系统代理」：开启时自动确保核心运行并配置系统代理；关闭时立即清除系统代理。
  Future<String?> setSystemProxyEnabled(bool enabled) async {
    await updateSettings(
      _snapshot.settings.copyWith(
        systemProxyEnabled: enabled,
        httpInboundEnabled: enabled ? true : _snapshot.settings.httpInboundEnabled,
      ),
    );
    if (!PlatformCapabilities.isDesktop) return null;

    if (enabled) {
      if (!isConnected) {
        return toggleConnection();
      }
      await SystemProxyService.enable(
        httpPort: _snapshot.settings.httpInboundPort,
        socksPort: _snapshot.settings.socksInboundPort,
      );
    } else {
      await SystemProxyService.disable();
      // 若虚拟网卡也关闭，则一并停止核心
      if (!_snapshot.settings.tunModeEnabled && isConnected) {
        await _core.stop();
      }
    }
    return null;
  }

  /// 桌面端一键开关「虚拟网卡 (TUN)」：实时重载核心以应用或关闭 TUN 入站。
  Future<String?> setTunModeEnabled(bool enabled) async {
    await updateSettings(_snapshot.settings.copyWith(tunModeEnabled: enabled));
    if (!PlatformCapabilities.isDesktop) return null;

    if (enabled) {
      if (isConnected) {
        await restartCore();
      } else {
        return toggleConnection();
      }
    } else {
      if (isConnected) {
        if (_snapshot.settings.systemProxyEnabled) {
          await restartCore();
        } else {
          await _core.stop();
        }
      }
    }
    return null;
  }

  /// 重启核心（供托盘右键「重启核心」及配置热重载调用）。
  Future<String?> restartCore() async {
    _appendLog('[LkzBox] 正在重启核心...');
    await _core.stop();
    return toggleConnection();
  }

  /// 退出应用前彻底清理系统代理并停止核心，避免残留代理导致系统断网。
  Future<void> shutdownForExit() async {
    await SystemProxyService.disable();
    await _core.stop();
  }

  Future<void> selectNode(String nodeId) async {
    await updateSettings(_snapshot.settings.copyWith(selectedNodeId: nodeId));
    if (isConnected) {
      // 已连接时切换节点自动平滑重载
      await _core.stop();
      await toggleConnection();
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    final prev = _snapshot.settings;
    await _persist(
      AppDataSnapshot(
        groups: _snapshot.groups,
        nodes: _snapshot.nodes,
        settings: next,
      ),
    );
    // 已连接状态下，若修改了会影响 sing-box 运行配置的选项，立即热重载核心使其真实生效
    final coreConfigChanged = prev.routingMode != next.routingMode ||
        prev.remoteDns != next.remoteDns ||
        prev.directDns != next.directDns ||
        prev.socksInboundEnabled != next.socksInboundEnabled ||
        prev.socksInboundPort != next.socksInboundPort ||
        prev.httpInboundEnabled != next.httpInboundEnabled ||
        prev.httpInboundPort != next.httpInboundPort ||
        prev.allowLan != next.allowLan ||
        prev.ipv6Enabled != next.ipv6Enabled ||
        prev.bypassChinaMainland != next.bypassChinaMainland ||
        prev.perAppProxyEnabled != next.perAppProxyEnabled;
    if (isConnected && coreConfigChanged) {
      _appendLog('[LkzBox] 配置已变更，自动热重载核心...');
      await restartCore();
    }
  }

  /// 保存新增或编辑后的节点。
  Future<void> upsertNode(ProxyNode node) async {
    final list = List<ProxyNode>.from(_snapshot.nodes);
    final idx = list.indexWhere((n) => n.id == node.id);
    if (idx >= 0) {
      list[idx] = node;
    } else {
      list.add(node);
    }
    final nextSelected = _snapshot.settings.selectedNodeId ?? node.id;
    await _persist(
      AppDataSnapshot(
        groups: _snapshot.groups,
        nodes: list,
        settings: _snapshot.settings.copyWith(selectedNodeId: nextSelected),
      ),
    );
  }

  Future<void> deleteNode(String nodeId) async {
    await deleteNodes({nodeId});
  }

  /// 批量删除多个节点（支持本地节点与任意分组节点一键清理）。
  Future<void> deleteNodes(Set<String> nodeIds) async {
    if (nodeIds.isEmpty) return;
    final remaining =
        _snapshot.nodes.where((n) => !nodeIds.contains(n.id)).toList();
    final currentSelected = _snapshot.settings.selectedNodeId;
    final nextSelected =
        (currentSelected != null && nodeIds.contains(currentSelected))
            ? (remaining.isNotEmpty ? remaining.first.id : null)
            : currentSelected;
    await _persist(
      AppDataSnapshot(
        groups: _snapshot.groups,
        nodes: remaining,
        settings: AppSettings(
          routingMode: _snapshot.settings.routingMode,
          perAppProxyEnabled: _snapshot.settings.perAppProxyEnabled,
          perAppPackages: _snapshot.settings.perAppPackages,
          dynamicColor: _snapshot.settings.dynamicColor,
          themeMode: _snapshot.settings.themeMode,
          localeCode: _snapshot.settings.localeCode,
          remoteDns: _snapshot.settings.remoteDns,
          directDns: _snapshot.settings.directDns,
          socksInboundEnabled: _snapshot.settings.socksInboundEnabled,
          socksInboundPort: _snapshot.settings.socksInboundPort,
          httpInboundEnabled: _snapshot.settings.httpInboundEnabled,
          httpInboundPort: _snapshot.settings.httpInboundPort,
          allowLan: _snapshot.settings.allowLan,
          autoConnectOnBoot: _snapshot.settings.autoConnectOnBoot,
          ipv6Enabled: _snapshot.settings.ipv6Enabled,
          autoReconnect: _snapshot.settings.autoReconnect,
          systemProxyEnabled: _snapshot.settings.systemProxyEnabled,
          tunModeEnabled: _snapshot.settings.tunModeEnabled,
          autoCheckUpdate: _snapshot.settings.autoCheckUpdate,
          updateMirrorPrefix: _snapshot.settings.updateMirrorPrefix,
          bypassChinaMainland: _snapshot.settings.bypassChinaMainland,
          directDomains: _snapshot.settings.directDomains,
          proxyDomains: _snapshot.settings.proxyDomains,
          blockDomains: _snapshot.settings.blockDomains,
          selectedNodeId: nextSelected,
        ),
      ),
    );
  }

  /// 复制任意节点到本地分组（防止远程订阅刷新覆盖用户编辑）。
  Future<void> copyNodeToLocal(ProxyNode node) async {
    final copied = node.copyWith(
      id: 'local_${DateTime.now().microsecondsSinceEpoch}',
      groupId: 'local',
      name: '${node.name} (副本)',
    );
    await upsertNode(copied);
  }

  /// 直接从剪贴板/文本导入节点（支持 flowtls://、hysteria://、Clash YAML、sing-box JSON）。
  Future<int> importRawText(String rawText, {String groupId = 'local'}) async {
    final parsed = SubscriptionParser.parse(rawText, groupId: groupId);
    if (parsed.isEmpty) return 0;
    final list = [..._snapshot.nodes, ...parsed];
    final nextSelected = _snapshot.settings.selectedNodeId ?? parsed.first.id;
    await _persist(
      AppDataSnapshot(
        groups: _snapshot.groups,
        nodes: list,
        settings: _snapshot.settings.copyWith(selectedNodeId: nextSelected),
      ),
    );
    _appendLog('[LkzBox] 导入成功：共 ${parsed.length} 个节点');
    return parsed.length;
  }

  /// 添加或刷新远程订阅（发 LkzBox + sing-box UA，让 v2board 直接下发完整 flowtls + hy1 订阅）。
  Future<int> addOrRefreshSubscription({
    required String name,
    required String url,
    String? existingGroupId,
  }) async {
    final resp = await http.get(
      Uri.parse(url.trim()),
      headers: const {
        'User-Agent': 'LkzBox/${UpdateService.currentVersion} (sing-box 1.14.4)',
      },
    ).timeout(const Duration(seconds: 20));

    if (resp.statusCode != 200) {
      throw Exception('HTTP ${resp.statusCode}');
    }

    final groupId =
        existingGroupId ?? 'sub_${DateTime.now().millisecondsSinceEpoch}';
    final parsed = SubscriptionParser.parse(resp.body, groupId: groupId);
    final userInfo =
        SubscriptionUserInfo.parse(resp.headers['subscription-userinfo']);

    final group = SubscriptionGroup(
      id: groupId,
      name: name.trim().isEmpty ? '远程订阅' : name.trim(),
      url: url.trim(),
      isLocal: false,
      lastUpdatedAt: DateTime.now(),
      uploadBytes: userInfo?.upload,
      downloadBytes: userInfo?.download,
      totalBytes: userInfo?.total,
      expireTimestamp: userInfo?.expire,
    );

    final nextGroups = List<SubscriptionGroup>.from(_snapshot.groups);
    final gIdx = nextGroups.indexWhere((g) => g.id == groupId);
    if (gIdx >= 0) {
      nextGroups[gIdx] = group;
    } else {
      nextGroups.add(group);
    }

    // 远程订阅更新覆盖该分组下旧节点，保留其他分组与本地分组节点
    final keptNodes =
        _snapshot.nodes.where((n) => n.groupId != groupId).toList();
    final nextNodes = [...keptNodes, ...parsed];
    final nextSelected = _snapshot.settings.selectedNodeId ??
        (nextNodes.isNotEmpty ? nextNodes.first.id : null);

    await _persist(
      AppDataSnapshot(
        groups: nextGroups,
        nodes: nextNodes,
        settings: _snapshot.settings.copyWith(selectedNodeId: nextSelected),
      ),
    );
    _appendLog('[LkzBox] 订阅「${group.name}」更新完成：${parsed.length} 个节点');
    return parsed.length;
  }

  Future<void> deleteSubscriptionGroup(String groupId) async {
    if (groupId == 'local') return;
    final nextGroups = _snapshot.groups.where((g) => g.id != groupId).toList();
    final nextNodes =
        _snapshot.nodes.where((n) => n.groupId != groupId).toList();
    await _persist(
      AppDataSnapshot(
        groups: nextGroups,
        nodes: nextNodes,
        settings: _snapshot.settings,
      ),
    );
  }

  /// 获取已安装应用列表（供分应用代理页展示）。
  Future<List<InstalledAppInfo>> loadInstalledApps() => _core.getInstalledApps();

  /// 对单个节点执行真实协议延迟测速：
  /// 1) 优先通过核心 UrlTest（经由 sing-box 真实 outbound 握手请求 generate_204），
  ///    完美支持 Hysteria v1 / Hysteria 2 / TUIC / FlowTLS (h3/udp) 等 UDP/QUIC 协议；
  /// 2) 仅对纯 TCP 类协议在核心不可用时回退 Socket TCP 握手，避免 UDP 协议误报超时。
  Future<int> testNodeLatency(ProxyNode node) async {
    final probeCfg = SingBoxConfigGenerator.generate(
      node: node,
      settings: _snapshot.settings,
      enableTunInbound: false,
    );
    final realMs = await _core.urlTest(probeCfg, timeoutMs: 5000);
    if (realMs > 0) {
      _updateLatencyInMemory(node.id, realMs);
      return realMs;
    }

    // UDP/QUIC 协议（Hy1/Hy2/TUIC/FlowTLS-h3/udp）禁止回退 TCP 握手，直接返回真实结果
    final isUdpBased = node.protocol == ProxyProtocol.hysteria ||
        node.protocol == ProxyProtocol.hysteria2 ||
        node.protocol == ProxyProtocol.tuic ||
        (node.protocol == ProxyProtocol.flowtls &&
            node.flowTlsTransport != FlowTlsTransport.tcptls);
    if (isUdpBased) {
      _updateLatencyInMemory(node.id, -1);
      return -1;
    }

    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        node.server,
        node.port,
        timeout: const Duration(seconds: 3),
      );
      sw.stop();
      sock.destroy();
      final ms = sw.elapsedMilliseconds.clamp(1, 9999);
      _updateLatencyInMemory(node.id, ms);
      return ms;
    } catch (_) {
      sw.stop();
      _updateLatencyInMemory(node.id, -1);
      return -1;
    }
  }

  /// 批量测速指定节点列表（控制并发度为 6，避免瞬间打满移动端 socket 句柄）。
  Future<void> testNodesLatency(List<ProxyNode> targetNodes) async {
    const batchSize = 6;
    for (var i = 0; i < targetNodes.length; i += batchSize) {
      final end = (i + batchSize < targetNodes.length)
          ? i + batchSize
          : targetNodes.length;
      final batch = targetNodes.sublist(i, end);
      await Future.wait(batch.map(testNodeLatency));
    }
  }

  void _updateLatencyInMemory(String nodeId, int latencyMs) {
    final nextNodes = _snapshot.nodes
        .map((n) => n.id == nodeId ? n.copyWith(latencyMs: latencyMs) : n)
        .toList();
    _snapshot = AppDataSnapshot(
      groups: _snapshot.groups,
      nodes: nextNodes,
      settings: _snapshot.settings,
    );
    notifyListeners();
  }

  /// 检测当前公网出口 IP（对应主页左下「网络检测」卡片）。
  Future<void> detectPublicIp() async {
    if (_checkingIp) return;
    _checkingIp = true;
    notifyListeners();
    try {
      final resp = await http
          .get(Uri.parse('https://api.ipify.org?format=json'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final map = jsonDecode(resp.body) as Map<String, dynamic>;
        _publicIp = (map['ip'] ?? '检测失败').toString();
      } else {
        _publicIp = '检测失败';
      }
    } catch (_) {
      _publicIp = '网络不可达';
    } finally {
      _checkingIp = false;
      notifyListeners();
    }
  }

  /// 检查 luowei729/LkzBox 最新 Release。
  Future<ReleaseInfo?> checkForUpdate({bool silent = false}) async {
    if (_checkingUpdate) return _availableRelease;
    _checkingUpdate = true;
    if (!silent) notifyListeners();
    try {
      final info = await UpdateService.checkForUpdate(
        mirrorPrefix: _snapshot.settings.updateMirrorPrefix,
      );
      _availableRelease = info;
      if (info != null) {
        _appendLog('[LkzBox] 发现新版本: v${info.version} (${info.assetName ?? "通用包"})');
      }
      return info;
    } catch (e) {
      if (!silent) _appendLog('[LkzBox] 检查更新失败: $e');
      return null;
    } finally {
      _checkingUpdate = false;
      notifyListeners();
    }
  }

  String exportBackupJson() => AppStore.exportBackup(_snapshot);

  Future<void> importBackupJson(String jsonText) async {
    final merged = AppStore.mergeRestore(_snapshot, jsonText);
    await _persist(merged);
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _stateSub?.cancel();
    _statsSub?.cancel();
    _logSub?.cancel();
    unawaited(_core.dispose());
    super.dispose();
  }
}
