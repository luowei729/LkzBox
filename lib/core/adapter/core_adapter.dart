import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 核心运行状态枚举。
enum CoreConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
}

/// 单条活跃代理连接详情（用于 ConnectionsScreen 实时监控）。
class ActiveConnection {
  const ActiveConnection({
    required this.id,
    required this.destination,
    required this.network,
    required this.rule,
    required this.uploadBytes,
    required this.downloadBytes,
  });

  final String id;
  final String destination;
  final String network;
  final String rule;
  final int uploadBytes;
  final int downloadBytes;

  factory ActiveConnection.fromClashJson(Map<String, dynamic> map) {
    final meta = map['metadata'] is Map
        ? Map<String, dynamic>.from(map['metadata'] as Map)
        : const <String, dynamic>{};
    final host = (meta['host'] ?? '').toString();
    final dstIp = (meta['destinationIP'] ?? '').toString();
    final dstPort = (meta['destinationPort'] ?? '').toString();
    final target = host.isNotEmpty ? host : dstIp;
    return ActiveConnection(
      id: (map['id'] ?? '').toString(),
      destination: dstPort.isNotEmpty ? '$target:$dstPort' : target,
      network: (meta['network'] ?? 'tcp').toString().toUpperCase(),
      rule: (map['rule'] ?? 'MATCH').toString(),
      uploadBytes: (map['upload'] as num?)?.toInt() ?? 0,
      downloadBytes: (map['download'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 实时流量、速率与内存监控快照（对应主页流量卡片、内存占用卡片与连接详情页）。
class CoreRuntimeStats {
  const CoreRuntimeStats({
    this.uploadBytes = 0,
    this.downloadBytes = 0,
    this.uploadSpeedBps = 0,
    this.downloadSpeedBps = 0,
    this.memoryBytes = 0,
    this.connections = const [],
  });

  final int uploadBytes;
  final int downloadBytes;
  final int uploadSpeedBps;
  final int downloadSpeedBps;
  final int memoryBytes;
  final List<ActiveConnection> connections;
}

/// 已安装应用信息（用于 Android / HarmonyOS 分应用代理设置页）。
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.name,
    required this.isSystem,
  });

  final String packageName;
  final String name;
  final bool isSystem;
}

/// 跨平台核心桥接抽象接口。
/// 桌面端使用 DesktopCoreAdapter（拉起 lkzbox-core 子进程 + Clash API 轮询 + lkzbox-core urltest）；
/// Android / Android TV / HarmonyOS 使用 PlatformChannelCoreAdapter（桥接原生 VPN + libbox）。
abstract class CoreAdapter {
  Stream<CoreConnectionState> get stateStream;
  Stream<CoreRuntimeStats> get statsStream;
  Stream<String> get logStream;

  CoreConnectionState get currentState;

  Future<void> start(
    String configJson, {
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
    bool perAppEnabled = false,
    List<String> perAppPackages = const [],
  });
  Future<void> stop();

  /// 通过核心真实协议拨号测速（支持 Hy1 / Hy2 / TUIC / FlowTLS 等全部协议），失败返回 -1。
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 5000,
  });

  /// 获取系统已安装应用列表（桌面端返回空列表）。
  Future<List<InstalledAppInfo>> getInstalledApps();

  /// 读取 Android 12+ Material You 系统动态主色（ARGB int），不支持时返回 null。
  Future<int?> getDynamicSeedColor();

  Future<void> dispose();
}

/// 桌面端核心适配器（Windows / macOS / Linux）。
class DesktopCoreAdapter implements CoreAdapter {
  Process? _process;
  Timer? _statsTimer;
  CoreConnectionState _state = CoreConnectionState.disconnected;

  final _stateCtrl = StreamController<CoreConnectionState>.broadcast();
  final _statsCtrl = StreamController<CoreRuntimeStats>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();

  @override
  Stream<CoreConnectionState> get stateStream => _stateCtrl.stream;

  @override
  Stream<CoreRuntimeStats> get statsStream => _statsCtrl.stream;

  @override
  Stream<String> get logStream => _logCtrl.stream;

  @override
  CoreConnectionState get currentState => _state;

  void _emitState(CoreConnectionState next) {
    _state = next;
    _stateCtrl.add(next);
  }

  /// 按常见路径查找随安装包附带的 lkzbox-core 二进制。
  String _findCoreBinary() {
    final exeName = Platform.isWindows ? 'lkzbox-core.exe' : 'lkzbox-core';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      '$exeDir${Platform.pathSeparator}$exeName',
      '$exeDir${Platform.pathSeparator}core${Platform.pathSeparator}$exeName',
      '${Directory.current.path}${Platform.pathSeparator}core-go${Platform.pathSeparator}bin${Platform.pathSeparator}$exeName',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return exeName;
  }

  @override
  Future<void> start(
    String configJson, {
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
    bool perAppEnabled = false,
    List<String> perAppPackages = const [],
  }) async {
    await stop();
    _emitState(CoreConnectionState.connecting);

    try {
      final supportDir = await getApplicationSupportDirectory();
      final cfgFile = File('${supportDir.path}${Platform.pathSeparator}runtime_config.json');
      await cfgFile.parent.create(recursive: true);
      await cfgFile.writeAsString(configJson, flush: true);

      final coreBin = _findCoreBinary();
      _logCtrl.add('[LkzBox] 启动核心: $coreBin run -c ${cfgFile.path}');

      final proc = await Process.start(coreBin, ['run', '-c', cfgFile.path]);
      _process = proc;
      final stderrBuf = StringBuffer();
      var exitedEarly = false;
      var earlyExitCode = 0;

      proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        _logCtrl.add(line);
      });
      proc.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        stderrBuf.writeln(line);
        _logCtrl.add('[ERR] $line');
      });

      proc.exitCode.then((code) {
        exitedEarly = true;
        earlyExitCode = code;
        _logCtrl.add('[LkzBox] 核心进程已退出 (exitCode=$code)');
        _statsTimer?.cancel();
        _process = null;
        if (_state != CoreConnectionState.disconnected) {
          _emitState(CoreConnectionState.disconnected);
        }
      });

      // 等待 500ms 确认核心未因权限不足(如非管理员开 TUN)或端口冲突秒退
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (exitedEarly) {
        final detail = stderrBuf.toString().trim();
        throw Exception(
          detail.isNotEmpty
              ? detail.split('\n').last
              : '核心启动失败 (exitCode=$earlyExitCode)，开启虚拟网卡需以管理员身份运行',
        );
      }

      _emitState(CoreConnectionState.connected);
      _startStatsPolling(clashApiPort, clashApiSecret);
    } catch (e) {
      _logCtrl.add('[LkzBox] 启动核心失败: $e');
      _emitState(CoreConnectionState.disconnected);
      rethrow;
    }
  }

  void _startStatsPolling(int port, String secret) {
    _statsTimer?.cancel();
    var lastUp = 0;
    var lastDown = 0;
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final resp = await http.get(
          Uri.parse('http://127.0.0.1:$port/connections'),
          headers: {'Authorization': 'Bearer $secret'},
        ).timeout(const Duration(seconds: 1));
        if (resp.statusCode == 200) {
          final data = jsonDecode(resp.body) as Map<String, dynamic>;
          final rawConns = (data['connections'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => ActiveConnection.fromClashJson(
                    Map<String, dynamic>.from(e),
                  ))
              .toList();
          final up = (data['uploadTotal'] as num?)?.toInt() ?? 0;
          final down = (data['downloadTotal'] as num?)?.toInt() ?? 0;
          final upSpeed = up >= lastUp ? (up - lastUp) ~/ 2 : 0;
          final downSpeed = down >= lastDown ? (down - lastDown) ~/ 2 : 0;
          lastUp = up;
          lastDown = down;
          _statsCtrl.add(CoreRuntimeStats(
            uploadBytes: up,
            downloadBytes: down,
            uploadSpeedBps: upSpeed,
            downloadSpeedBps: downSpeed,
            memoryBytes: (data['memory'] as num?)?.toInt() ?? 0,
            connections: rawConns,
          ));
        }
      } catch (_) {
        // 轮询偶发超时不中断主流程
      }
    });
  }

  @override
  Future<void> stop() async {
    _statsTimer?.cancel();
    _statsTimer = null;
    if (_process != null) {
      _emitState(CoreConnectionState.disconnecting);
      _process!.kill(ProcessSignal.sigterm);
      _process = null;
    }
    _emitState(CoreConnectionState.disconnected);
    _statsCtrl.add(const CoreRuntimeStats());
  }

  @override
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 5000,
  }) async {
    try {
      final tmpDir = await getTemporaryDirectory();
      final cfgFile = File(
        '${tmpDir.path}${Platform.pathSeparator}urltest_${DateTime.now().microsecondsSinceEpoch}.json',
      );
      await cfgFile.writeAsString(configJson, flush: true);
      try {
        final coreBin = _findCoreBinary();
        final res = await Process.run(
          coreBin,
          [
            'urltest',
            '-c',
            cfgFile.path,
            '-url',
            testUrl,
            '-timeout',
            timeoutMs.toString(),
          ],
        ).timeout(Duration(milliseconds: timeoutMs + 2500));
        if (res.exitCode == 0) {
          final parsed = int.tryParse(res.stdout.toString().trim());
          if (parsed != null && parsed > 0) return parsed;
        }
        return -1;
      } finally {
        if (await cfgFile.exists()) {
          await cfgFile.delete();
        }
      }
    } catch (_) {
      return -1;
    }
  }

  @override
  Future<List<InstalledAppInfo>> getInstalledApps() async => const [];

  @override
  Future<int?> getDynamicSeedColor() async => null;

  @override
  Future<void> dispose() async {
    await stop();
    await _stateCtrl.close();
    await _statsCtrl.close();
    await _logCtrl.close();
  }
}

/// 移动端与 HarmonyOS 7 核心适配器：通过统一 MethodChannel 桥接原生 VPN 与 libbox。
class PlatformChannelCoreAdapter implements CoreAdapter {
  static const _channel = MethodChannel('com.lkzbox/core');
  CoreConnectionState _state = CoreConnectionState.disconnected;

  final _stateCtrl = StreamController<CoreConnectionState>.broadcast();
  final _statsCtrl = StreamController<CoreRuntimeStats>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();

  PlatformChannelCoreAdapter() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onStateChanged':
          final raw = call.arguments?.toString() ?? 'disconnected';
          _state = CoreConnectionState.values.firstWhere(
            (e) => e.name == raw,
            orElse: () => CoreConnectionState.disconnected,
          );
          _stateCtrl.add(_state);
          break;
        case 'onStatsUpdated':
          if (call.arguments is Map) {
            final map = Map<String, dynamic>.from(call.arguments as Map);
            _statsCtrl.add(CoreRuntimeStats(
              uploadBytes: (map['upload'] as num?)?.toInt() ?? 0,
              downloadBytes: (map['download'] as num?)?.toInt() ?? 0,
              memoryBytes: (map['memory'] as num?)?.toInt() ?? 0,
            ));
          }
          break;
        case 'onLog':
          _logCtrl.add(call.arguments?.toString() ?? '');
          break;
      }
    });
  }

  @override
  Stream<CoreConnectionState> get stateStream => _stateCtrl.stream;

  @override
  Stream<CoreRuntimeStats> get statsStream => _statsCtrl.stream;

  @override
  Stream<String> get logStream => _logCtrl.stream;

  @override
  CoreConnectionState get currentState => _state;

  @override
  Future<void> start(
    String configJson, {
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
    bool perAppEnabled = false,
    List<String> perAppPackages = const [],
  }) async {
    _state = CoreConnectionState.connecting;
    _stateCtrl.add(_state);
    try {
      await _channel.invokeMethod('startVpn', {
        'config': configJson,
        'perAppEnabled': perAppEnabled,
        'perAppPackages': perAppPackages,
      });
      _state = CoreConnectionState.connected;
      _stateCtrl.add(_state);
    } catch (e) {
      _logCtrl.add('[LkzBox] 原生 VPN 启动失败: $e');
      _state = CoreConnectionState.disconnected;
      _stateCtrl.add(_state);
      rethrow;
    }
  }

  @override
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 5000,
  }) async {
    try {
      final res = await _channel.invokeMethod<int>('urlTest', {
        'config': configJson,
        'url': testUrl,
        'timeoutMs': timeoutMs,
      });
      return res ?? -1;
    } catch (_) {
      return -1;
    }
  }

  @override
  Future<List<InstalledAppInfo>> getInstalledApps() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getInstalledApps');
      if (raw == null) return const [];
      return raw.whereType<Map>().map((e) {
        final m = Map<String, dynamic>.from(e);
        return InstalledAppInfo(
          packageName: (m['packageName'] ?? '').toString(),
          name: (m['name'] ?? '').toString(),
          isSystem: m['isSystem'] == true,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<int?> getDynamicSeedColor() async {
    try {
      return await _channel.invokeMethod<int>('getDynamicSeedColor');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> stop() async {
    _state = CoreConnectionState.disconnecting;
    _stateCtrl.add(_state);
    try {
      await _channel.invokeMethod('stopVpn');
    } finally {
      _state = CoreConnectionState.disconnected;
      _stateCtrl.add(_state);
      _statsCtrl.add(const CoreRuntimeStats());
    }
  }

  @override
  Future<void> dispose() async {
    await _stateCtrl.close();
    await _statsCtrl.close();
    await _logCtrl.close();
  }
}

/// 根据当前平台自动创建对应的核心适配器。
CoreAdapter createPlatformCoreAdapter() {
  try {
    if (Platform.isAndroid || Platform.operatingSystem == 'ohos') {
      return PlatformChannelCoreAdapter();
    }
  } catch (_) {
    // Web 预览环境回退到桌面适配器（不会真实拉起进程）
  }
  return DesktopCoreAdapter();
}
