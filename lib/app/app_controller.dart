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
  String _publicIpLocation = '';
  bool _checkingIp = false;
  bool _checkingUpdate = false;
  ReleaseInfo? _availableRelease;
  String? _lastError;
  Color? _dynamicSeedColor;
  bool _initialized = false;
  bool _userInitiatedStop = false;
  bool _coreOpInFlight = false;
  bool _reloadPending = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  int _delayTestEpoch = 0;
  int _logSequence = 0;
  final Set<String> _pendingDelayNodeIds = <String>{};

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
  String get publicIpLocation => _publicIpLocation;
  bool get checkingIp => _checkingIp;
  bool get checkingUpdate => _checkingUpdate;
  ReleaseInfo? get availableRelease => _availableRelease;
  String? get lastError => _lastError;
  Color? get dynamicSeedColor => _dynamicSeedColor;
  bool get supportsDynamicColor => _dynamicSeedColor != null;
  List<String> get logs => _logs.toList(growable: false);
  int get logSequence => _logSequence;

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
    if (_initialized) return;
    _initialized = true;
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
    // 同步底层平台已在后台运行的 VPN 状态（例如 Android 前台服务保活后重新打开 App）
    final alreadyRunning = await _core.syncRunningState();
    if (alreadyRunning) {
      _connectionState = CoreConnectionState.connected;
      _appendLog('[LkzBox] 检测到后台 VPN 核心运行中，已自动同步连接状态');
    }
    _appendLog(
      '[LkzBox] 初始化完成 · 核心版本 ${UpdateService.coreVersion} · 节点数 ${_snapshot.nodes.length}',
    );
    notifyListeners();

    if (!alreadyRunning &&
        _snapshot.settings.autoConnectOnBoot &&
        selectedNode != null) {
      unawaited(toggleConnection());
    }
    if (_snapshot.settings.autoCheckUpdate) {
      unawaited(checkForUpdate(silent: true));
    }
  }

  static final RegExp _ansiEscapeRe = RegExp(r'\x1B\[[0-9;]*[A-Za-z]');

  void _appendLog(String line) {
    final cleaned = line.replaceAll(_ansiEscapeRe, '').trim();
    if (cleaned.isEmpty) return;
    if (_logs.length >= _maxLogs) {
      _logs.removeFirst();
    }
    _logs.addLast(cleaned);
    _logSequence++;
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
    if (_coreOpInFlight) return null;
    _coreOpInFlight = true;
    try {
      return await _toggleConnectionLocked();
    } finally {
      _coreOpInFlight = false;
      _flushPendingReloadIfNeeded();
    }
  }

  /// 若上一次核心操作期间有配置变更请求了热重载，在锁释放后自动补执行一次，防止配置丢单。
  void _flushPendingReloadIfNeeded() {
    if (_reloadPending && isConnected && !_coreOpInFlight) {
      _reloadPending = false;
      unawaited(restartCore());
    } else {
      _reloadPending = false;
    }
  }

  Future<String?> _toggleConnectionLocked() async {
    _lastError = null;
    if (isConnected || _connectionState == CoreConnectionState.connecting) {
      _userInitiatedStop = true;
      _reconnectTimer?.cancel();
      _appendLog('[LkzBox] 正在断开代理连接...');
      await SystemProxyService.disable();
      await _core.stop();
      return null;
    }
    _userInitiatedStop = false;

    final node = selectedNode;
    if (node == null) {
      return '请先在「订阅管理」中添加或导入至少一个节点';
    }

    // 桌面端若系统代理和虚拟网卡均未开启，点大圆按钮默认开启系统代理，避免“已连接但无代理入口”的困惑
    if (PlatformCapabilities.isDesktop &&
        !_snapshot.settings.systemProxyEnabled &&
        !_snapshot.settings.tunModeEnabled) {
      await updateSettings(
        _snapshot.settings.copyWith(systemProxyEnabled: true),
        autoReload: false,
      );
    }

    return _startCoreWithCurrentSettings(node);
  }

  /// 使用当前设置启动核心（调用方需已持有 _coreOpInFlight 互斥锁）。
  Future<String?> _startCoreWithCurrentSettings(ProxyNode node) async {
    // 无特权平台拦截 FlowTLS tcptls，提示用户一键切为 h3/udp
    if (node.protocol == ProxyProtocol.flowtls &&
        node.flowTlsTransport == FlowTlsTransport.tcptls &&
        !PlatformCapabilities.supportsFlowTlsFakeTcp) {
      return '当前平台不支持免 Root 运行 FlowTLS tcptls (FakeTCP)，请在节点编辑中切换为 h3 或 udp 模式';
    }
    // Windows WinDivert 底层仅支持 IPv4 FakeTCP，提前给出清晰提示
    if (PlatformCapabilities.isWindows &&
        node.protocol == ProxyProtocol.flowtls &&
        node.flowTlsTransport == FlowTlsTransport.tcptls &&
        node.server.contains(':')) {
      return 'Windows 下 FlowTLS tcptls (FakeTCP) 仅支持 IPv4 节点，请改用 IPv4 节点或将传输模式切换为 h3';
    }

    _appendLog(
      '[LkzBox] 准备连接节点: ${node.name} (${node.protocol.displayName}'
      '${node.protocol == ProxyProtocol.flowtls ? "/${node.flowTlsTransport.value}" : ""})'
      ' | 路由=${_snapshot.settings.routingMode.shortLabel}'
      '${PlatformCapabilities.isDesktop ? " | 系统代理=${_snapshot.settings.systemProxyEnabled} TUN=${_snapshot.settings.tunModeEnabled}" : ""}',
    );

    final cfgJson = SingBoxConfigGenerator.generate(
      node: node,
      settings: _snapshot.settings,
      enableTunInbound: PlatformCapabilities.isAndroid || _snapshot.settings.tunModeEnabled,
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
      } else if (PlatformCapabilities.isDesktop) {
        await SystemProxyService.disable();
      }
      return null;
    } catch (e) {
      _lastError = e.toString();
      _appendLog('[LkzBox] 连接失败: $e');
      notifyListeners();
      return '连接失败：$e';
    }
  }

  /// 桌面端一键开关「系统代理」：
  /// 严禁与 updateSettings 热重载并发互搏；若开启失败自动回滚开关状态。
  Future<String?> setSystemProxyEnabled(bool enabled) async {
    if (!PlatformCapabilities.isDesktop) {
      await updateSettings(
        _snapshot.settings.copyWith(systemProxyEnabled: enabled),
        autoReload: false,
      );
      return null;
    }
    if (_coreOpInFlight) return '核心正在切换状态，请稍候';
    _coreOpInFlight = true;
    try {
      final prev = _snapshot.settings;
      await updateSettings(
        prev.copyWith(systemProxyEnabled: enabled),
        autoReload: false,
      );

      if (enabled) {
        final node = selectedNode;
        if (node == null) {
          await updateSettings(prev, autoReload: false);
          return '请先在「订阅管理」中添加或导入至少一个节点';
        }
          if (!isConnected) {
          _reconnectTimer?.cancel();
          _userInitiatedStop = false;
          final err = await _startCoreWithCurrentSettings(node);
          if (err != null) {
            // 启动失败自动回滚系统代理开关，避免脏状态影响后续操作
            await SystemProxyService.disable();
            await updateSettings(prev, autoReload: false);
            return err;
          }
        } else if (!prev.httpInboundEnabled) {
          // 之前纯 TUN 模式下未开启 HTTP 入站，现开启系统代理需重启核心补开 http-in 端口
          _reconnectTimer?.cancel();
          _userInitiatedStop = true;
          await _core.stop();
          _userInitiatedStop = false;
          final err = await _startCoreWithCurrentSettings(node);
          if (err != null) {
            await SystemProxyService.disable();
            await updateSettings(prev, autoReload: false);
            if (prev.tunModeEnabled) {
              await _startCoreWithCurrentSettings(node);
            }
            return err;
          }
        } else {
          // 核心已运行且 HTTP 入站已监听，直接启用系统代理无需重启核心
          await SystemProxyService.enable(
            httpPort: _snapshot.settings.httpInboundPort,
            socksPort: _snapshot.settings.socksInboundPort,
          );
        }
      } else {
        await SystemProxyService.disable();
        // 若虚拟网卡也关闭，则一并停止核心；若虚拟网卡开着，无需重启核心直接保持 TUN 运行
        if (!_snapshot.settings.tunModeEnabled && isConnected) {
          _reconnectTimer?.cancel();
          _userInitiatedStop = true;
          await _core.stop();
        }
      }
      return null;
    } finally {
      _coreOpInFlight = false;
      _flushPendingReloadIfNeeded();
    }
  }

  /// 桌面端一键开关「虚拟网卡 (TUN)」：
  /// 严禁与系统代理互搏；若开启 TUN 失败（如非管理员权限），自动回滚 TUN 开关并恢复原系统代理状态。
  Future<String?> setTunModeEnabled(bool enabled) async {
    if (!PlatformCapabilities.isDesktop) {
      await updateSettings(
        _snapshot.settings.copyWith(tunModeEnabled: enabled),
        autoReload: false,
      );
      return null;
    }
    if (_coreOpInFlight) return '核心正在切换状态，请稍候';
    _coreOpInFlight = true;
    try {
      final prev = _snapshot.settings;
      final wasConnected = isConnected;
      await updateSettings(
        prev.copyWith(tunModeEnabled: enabled),
        autoReload: false,
      );

      if (enabled) {
        final node = selectedNode;
        if (node == null) {
          await updateSettings(prev, autoReload: false);
          return '请先在「订阅管理」中添加或导入至少一个节点';
        }
        _reconnectTimer?.cancel();
        _userInitiatedStop = true;
        if (wasConnected) await _core.stop();
        _userInitiatedStop = false;
        final err = await _startCoreWithCurrentSettings(node);
        if (err != null) {
          // 开启 TUN 失败（常见为未以管理员运行），立即回滚 TUN 开关，
          // 若之前系统代理处于运行状态则自动恢复纯系统代理，绝不把系统代理一起搞挂。
          await updateSettings(prev, autoReload: false);
          if (wasConnected && prev.systemProxyEnabled) {
            await _startCoreWithCurrentSettings(node);
          }
          return err;
        }
      } else {
        if (wasConnected) {
          _reconnectTimer?.cancel();
          _userInitiatedStop = true;
          await _core.stop();
          if (_snapshot.settings.systemProxyEnabled && selectedNode != null) {
            _userInitiatedStop = false;
            await _startCoreWithCurrentSettings(selectedNode!);
          } else {
            await SystemProxyService.disable();
          }
        }
      }
      return null;
    } finally {
      _coreOpInFlight = false;
      _flushPendingReloadIfNeeded();
    }
  }

  /// 重启核心（供托盘右键「重启核心」及配置热重载调用）。
  Future<String?> restartCore() async {
    if (_coreOpInFlight) {
      _reloadPending = true;
      return null;
    }
    _coreOpInFlight = true;
    try {
      final node = selectedNode;
      if (node == null) return '请先选择节点';
      _appendLog('[LkzBox] 正在重启核心...');
      _reconnectTimer?.cancel();
      _userInitiatedStop = true;
      await _core.stop();
      _userInitiatedStop = false;
      return await _startCoreWithCurrentSettings(node);
    } finally {
      _coreOpInFlight = false;
      _flushPendingReloadIfNeeded();
    }
  }

  /// 退出应用前彻底清理系统代理并停止核心，避免残留代理导致系统断网。
  Future<void> shutdownForExit() async {
    await SystemProxyService.disable();
    await _core.stop();
  }

  Future<void> selectNode(String nodeId) async {
    await updateSettings(
      _snapshot.settings.copyWith(selectedNodeId: nodeId),
      autoReload: false,
    );
    if (isConnected) {
      // 已连接时切换节点自动平滑重载
      await restartCore();
    }
  }

  Future<void> updateSettings(AppSettings next, {bool autoReload = true}) async {
    final prev = _snapshot.settings;
    await _persist(
      AppDataSnapshot(
        groups: _snapshot.groups,
        nodes: _snapshot.nodes,
        settings: next,
      ),
    );
    if (!autoReload) return;
    // 已连接状态下，若修改了会影响 sing-box 运行配置的选项，立即热重载核心使其真实生效
    final coreConfigChanged = prev.routingMode != next.routingMode ||
        prev.remoteDns != next.remoteDns ||
        prev.directDns != next.directDns ||
        prev.logLevel != next.logLevel ||
        prev.socksInboundEnabled != next.socksInboundEnabled ||
        prev.socksInboundPort != next.socksInboundPort ||
        prev.httpInboundEnabled != next.httpInboundEnabled ||
        prev.httpInboundPort != next.httpInboundPort ||
        prev.allowLan != next.allowLan ||
        prev.ipv6Enabled != next.ipv6Enabled ||
        prev.bypassChinaMainland != next.bypassChinaMainland ||
        prev.perAppProxyEnabled != next.perAppProxyEnabled ||
        prev.perAppPackages.join(',') != next.perAppPackages.join(',') ||
        prev.directDomains.join(',') != next.directDomains.join(',') ||
        prev.proxyDomains.join(',') != next.proxyDomains.join(',') ||
        prev.blockDomains.join(',') != next.blockDomains.join(',');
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
          logLevel: _snapshot.settings.logLevel,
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

  /// 取消当前正在进行的批量测速轮次（借鉴 Bettbox DelayTestCoordinator.epoch 机制）。
  void cancelDelayTests() {
    _delayTestEpoch++;
    _pendingDelayNodeIds.clear();
  }

  /// 对单个节点执行真实协议延迟测速（统一走核心真实握手 + HTTP 204 校验，彻底移除假 TCP Socket 回退）：
  /// 1) 借鉴 Bettbox 请求去重池，同一节点测速中不会重复触发；
  /// 2) 严格经由 sing-box 真实 outbound 握手请求 generate_204，确保 FlowTLS (tcptls/h3/udp)、Hy1、Hy2、AnyTLS 全部测准。
  Future<int> testNodeLatency(ProxyNode node) async {
    if (_pendingDelayNodeIds.contains(node.id)) return node.latencyMs ?? -1;
    _pendingDelayNodeIds.add(node.id);
    final epoch = _delayTestEpoch;
    _updateLatencyInMemory(node.id, 0);
    try {
      // Windows WinDivert 仅支持 IPv4 FakeTCP，IPv6 tcptls 直接标不可用并记日志
      if (PlatformCapabilities.isWindows &&
          node.protocol == ProxyProtocol.flowtls &&
          node.flowTlsTransport == FlowTlsTransport.tcptls &&
          node.server.contains(':')) {
        _appendLog('[测速] ${node.name}: Windows FlowTLS tcptls 仅支持 IPv4');
        if (epoch == _delayTestEpoch) _updateLatencyInMemory(node.id, -1);
        return -1;
      }

      final batch = SingBoxConfigGenerator.generateForBatchUrlTest(nodes: [node]);
      final res = await _core.batchUrlTest(
        batch.configJson,
        batch.tagToNodeId.keys.toList(),
        timeoutMs: 3000,
        concurrency: 1,
      );
      final ms = res['n0'] ?? -1;
      if (epoch == _delayTestEpoch) {
        _updateLatencyInMemory(node.id, ms);
      }
      return ms;
    } finally {
      _pendingDelayNodeIds.remove(node.id);
    }
  }

  /// 参考 Bettbox / Mihomo 单核并发批量测速：
  /// 只启动 1 个轻量 sing-box 实例加载全部待测节点，并发限流 6 路（tcptls 自动串行防 WinDivert 冲突），
  /// 每测完 1 个节点立即流式刷新 UI，并由 epoch 防止过期结果脏写。
  Future<void> testNodesLatency(List<ProxyNode> targetNodes) async {
    if (targetNodes.isEmpty) return;
    final epoch = ++_delayTestEpoch;
    _pendingDelayNodeIds
      ..clear()
      ..addAll(targetNodes.map((e) => e.id));

    // 先将待测节点标记为 0（测速中态）
    final targetIds = targetNodes.map((e) => e.id).toSet();
    final marked = _snapshot.nodes
        .map((n) => targetIds.contains(n.id) ? n.copyWith(latencyMs: 0) : n)
        .toList();
    _snapshot = AppDataSnapshot(
      groups: _snapshot.groups,
      nodes: marked,
      settings: _snapshot.settings,
    );
    notifyListeners();

    try {
      // 预过滤当前平台原生不支持的节点（如移动端 FlowTLS tcptls、Windows IPv6 tcptls），
      // 0ms 直接标不可用，避免送进内核白等超时拖慢整批测速速度。
      final testable = <ProxyNode>[];
      for (final n in targetNodes) {
        final unsupportedTcptls = n.protocol == ProxyProtocol.flowtls &&
            n.flowTlsTransport == FlowTlsTransport.tcptls &&
            (!PlatformCapabilities.supportsFlowTlsFakeTcp ||
                (PlatformCapabilities.isWindows && n.server.contains(':')));
        if (unsupportedTcptls) {
          _pendingDelayNodeIds.remove(n.id);
          _updateLatencyInMemory(n.id, -1);
        } else {
          testable.add(n);
        }
      }
      if (testable.isEmpty) return;

      final batch = SingBoxConfigGenerator.generateForBatchUrlTest(
        nodes: testable,
      );
      _appendLog('[测速] 启动单核极速批量测速：共 ${testable.length} 个节点（并发=16，超时=3.0s）');
      await _core.batchUrlTest(
        batch.configJson,
        batch.tagToNodeId.keys.toList(),
        timeoutMs: 3000,
        concurrency: 16,
        onResult: (tag, ms) {
          if (epoch != _delayTestEpoch) return;
          final nodeId = batch.tagToNodeId[tag];
          if (nodeId != null) {
            _pendingDelayNodeIds.remove(nodeId);
            _updateLatencyInMemory(nodeId, ms);
          }
        },
      );
      if (epoch == _delayTestEpoch) {
        _appendLog('[测速] 批量测速完成');
      }
    } finally {
      if (epoch == _delayTestEpoch) {
        _pendingDelayNodeIds.clear();
      }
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

  /// 常见国家/地区 ISO2 代码映射中文名与国旗（离线零延迟，无须本地 GeoIP 数据库）。
  static const Map<String, String> _countryLabels = {
    'HK': '🇭🇰 香港',
    'TW': '🇹🇼 台湾',
    'MO': '🇲🇴 澳门',
    'CN': '🇨🇳 中国',
    'SG': '🇸🇬 新加坡',
    'JP': '🇯🇵 日本',
    'KR': '🇰🇷 韩国',
    'US': '🇺🇸 美国',
    'GB': '🇬🇧 英国',
    'DE': '🇩🇪 德国',
    'FR': '🇫🇷 法国',
    'NL': '🇳🇱 荷兰',
    'CA': '🇨🇦 加拿大',
    'AU': '🇦🇺 澳大利亚',
    'IN': '🇮🇳 印度',
    'RU': '🇷🇺 俄罗斯',
    'TR': '🇹🇷 土耳其',
    'MY': '🇲🇾 马来西亚',
    'TH': '🇹🇭 泰国',
    'VN': '🇻🇳 越南',
    'PH': '🇵🇭 菲律宾',
    'ID': '🇮🇩 印尼',
    'BR': '🇧🇷 巴西',
    'CH': '🇨🇭 瑞士',
    'SE': '🇸🇪 瑞典',
    'IE': '🇮🇪 爱尔兰',
    'IT': '🇮🇹 意大利',
    'ES': '🇪🇸 西班牙',
    'PL': '🇵🇱 波兰',
  };

  static String _formatGeoLocation(String countryCode, String country, String city) {
    final code = countryCode.trim().toUpperCase();
    final mapped = _countryLabels[code];
    final base = mapped ?? (country.trim().isNotEmpty ? country.trim() : code);
    final c = city.trim();
    if (base.isEmpty) return c;
    if (c.isEmpty ||
        c.toLowerCase() == country.trim().toLowerCase() ||
        base.contains(c)) {
      return base;
    }
    return '$base · $c';
  }

  /// 检测当前公网出口 IP 与归属地（对应主页左下「网络检测」卡片）：
  /// - Android / 鸿蒙已连接时经由专用内部回环探测入站 127.0.0.1:19091（不依赖用户是否开启 2081 HTTP 入站）；
  /// - 桌面端已连接且开启系统代理或 HTTP 入站时走 127.0.0.1:httpInboundPort，纯 TUN 时直连自动走 TUN；
  /// - 参考 Clash Verge / FlClash / Hiddify 多源双栈策略：优先 api.ip.sb/geoip，回退 ipwho.is 与 api64.ipify.org。
  Future<void> detectPublicIp() async {
    if (_checkingIp) return;
    _checkingIp = true;
    notifyListeners();
    HttpClient? ioClient;
    try {
      ioClient = HttpClient()..connectionTimeout = const Duration(seconds: 7);
      if (isConnected) {
        if (PlatformCapabilities.isAndroid) {
          ioClient.findProxy = (_) => 'PROXY 127.0.0.1:19091';
        } else if (_snapshot.settings.httpInboundEnabled ||
            _snapshot.settings.systemProxyEnabled) {
          final port = _snapshot.settings.httpInboundPort;
          ioClient.findProxy = (_) => 'PROXY 127.0.0.1:$port';
        } else {
          ioClient.findProxy = (_) => 'DIRECT';
        }
      } else {
        ioClient.findProxy = (_) => 'DIRECT';
      }

      String? detectedIp;
      String detectedLoc = '';
      for (final url in const [
        'https://api.ip.sb/geoip',
        'https://ipwho.is/?lang=zh-CN',
        'https://api64.ipify.org?format=json',
      ]) {
        try {
          final req = await ioClient
              .getUrl(Uri.parse(url))
              .timeout(const Duration(seconds: 7));
          req.headers.set('User-Agent', 'LkzBox/${UpdateService.currentVersion}');
          final resp = await req.close().timeout(const Duration(seconds: 7));
          final body = (await resp.transform(utf8.decoder).join()).trim();
          if (resp.statusCode == 200 && body.startsWith('{')) {
            final map = jsonDecode(body) as Map<String, dynamic>;
            final ip = (map['ip'] ?? '').toString().trim();
            if (ip.isNotEmpty) {
              detectedIp = ip;
              final cc = (map['country_code'] ?? '').toString();
              final country = (map['country'] ?? '').toString();
              final city = (map['city'] ?? '').toString();
              detectedLoc = _formatGeoLocation(cc, country, city);
              break;
            }
          }
        } catch (_) {}
      }
      _publicIp = detectedIp ?? '网络不可达';
      _publicIpLocation = detectedIp != null ? detectedLoc : '';
    } catch (_) {
      _publicIp = '网络不可达';
      _publicIpLocation = '';
    } finally {
      ioClient?.close(force: true);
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
