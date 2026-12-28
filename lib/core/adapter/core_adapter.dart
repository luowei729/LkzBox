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
    int timeoutMs = 6000,
  });

  /// 参考 Bettbox/Mihomo 单核并发批量测速：
  /// 一次性加载全部待测节点，单实例并发拨号并通过 onResult 实时回调每个 tag 的延迟。
  Future<Map<String, int>> batchUrlTest(
    String configJson,
    List<String> tags, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
    int concurrency = 6,
    void Function(String tag, int latencyMs)? onResult,
  });

  /// 查询底层平台核心是否已在后台运行（如 Android 前台 VPN 保活后重开 App），
  /// 若在运行则同步内部状态并恢复流量统计轮询。
  Future<bool> syncRunningState({
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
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
  int _processGen = 0;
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

  /// Windows 兜底清理异常崩溃/升级残留的孤儿 lkzbox-core.exe run 进程：
  /// 1) 先用 tasklist 20ms 秒级预检是否存在 lkzbox-core.exe，无残留时直接跳过避免 PowerShell 冷启耗时；
  /// 2) 仅匹配命令行含 runtime_config.json 的进程，绝不误杀测速进程。
  Future<void> _cleanupOrphanRunProcessWindows() async {
    if (!Platform.isWindows) return;
    try {
      final probe = await Process.run(
        'tasklist',
        ['/FI', 'IMAGENAME eq lkzbox-core.exe', '/NH'],
      ).timeout(const Duration(seconds: 2));
      if (!probe.stdout.toString().toLowerCase().contains('lkzbox-core.exe')) {
        return;
      }
      await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "Get-CimInstance Win32_Process | Where-Object { \$_.Name -eq 'lkzbox-core.exe' -and \$_.CommandLine -like '*runtime_config.json*' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }",
        ],
      ).timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } catch (_) {}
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
    await _cleanupOrphanRunProcessWindows();
    _emitState(CoreConnectionState.connecting);

    try {
      final supportDir = await getApplicationSupportDirectory();
      final cfgFile = File('${supportDir.path}${Platform.pathSeparator}runtime_config.json');
      await cfgFile.parent.create(recursive: true);
      await cfgFile.writeAsString(configJson, flush: true);

      final coreBin = _findCoreBinary();
      _logCtrl.add('[LkzBox] 启动核心: $coreBin run -c ${cfgFile.path}');

      final proc = await Process.start(coreBin, ['run', '-c', cfgFile.path]);
      final myGen = ++_processGen;
      _process = proc;
      final stderrBuf = StringBuffer();
      final readyCompleter = Completer<void>();
      var exitedEarly = false;
      var earlyExitCode = 0;

      proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (myGen == _processGen) {
          _logCtrl.add(line);
          if (line.contains('lkzbox-core') && line.contains('started') && !readyCompleter.isCompleted) {
            readyCompleter.complete();
          }
        }
      });
      proc.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        stderrBuf.writeln(line);
        // sing-box 默认将 INFO/WARN/ERROR 均写往 stderr，原样透传不再硬加 [ERR] 前缀
        if (myGen == _processGen) _logCtrl.add(line);
      });

      proc.exitCode.then((code) {
        exitedEarly = true;
        earlyExitCode = code;
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete();
        }
        // 关键：仅当退出的确实是当前最新一代进程时才修改状态，彻底防止旧进程延迟退出误伤新核心并触发自动重连死循环
        if (myGen != _processGen) return;
        _logCtrl.add('[LkzBox] 核心进程已退出 (exitCode=$code)');
        _statsTimer?.cancel();
        _process = null;
        if (_state != CoreConnectionState.disconnected) {
          _emitState(CoreConnectionState.disconnected);
        }
      });

      // 真实等待核心打印 "lkzbox-core ... started"（最多 3.5 秒）或提前退出，
      // 彻底解决慢启动（如 TUN 耗时 1.2s）在旧 500ms 窗口后才报错导致误判“已连接”的问题。
      try {
        await readyCompleter.future.timeout(const Duration(milliseconds: 3500));
      } catch (_) {}
      if (exitedEarly) {
        final detail = stderrBuf.toString().trim();
        final lower = detail.toLowerCase();
        if (Platform.isWindows &&
            (lower.contains('access is denied') ||
                lower.contains('windivert') ||
                lower.contains('permission denied') ||
                lower.contains('elevation'))) {
          throw Exception(
            '权限不足：Windows 使用 FlowTLS tcptls (WinDivert) 或虚拟网卡 (TUN) 请右键以“管理员身份运行” LkzBox',
          );
        }
        throw Exception(
          detail.isNotEmpty
              ? detail.split('\n').last
              : '核心启动失败 (exitCode=$earlyExitCode)，开启虚拟网卡或 FlowTLS tcptls 需以管理员身份运行',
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
    // 递增代数，立即屏蔽旧进程的异步 exitCode/stdout/stderr 回调
    _processGen++;
    final proc = _process;
    _process = null;
    if (proc != null) {
      _emitState(CoreConnectionState.disconnecting);
      proc.kill(ProcessSignal.sigterm);
      try {
        await proc.exitCode.timeout(const Duration(milliseconds: 1800));
      } catch (_) {
        // Windows 上 SIGTERM 偶发不退出导致 2081 端口与 Wintun lkzbox0 网卡残留：强制精确按 PID 结束进程树
        if (Platform.isWindows) {
          try {
            await Process.run(
              'taskkill',
              ['/F', '/PID', proc.pid.toString(), '/T'],
            ).timeout(const Duration(seconds: 2));
          } catch (_) {}
        } else {
          proc.kill(ProcessSignal.sigkill);
        }
        try {
          await proc.exitCode.timeout(const Duration(milliseconds: 800));
        } catch (_) {}
      }
      // 留出 250ms 给 Windows Wintun 内核驱动彻底卸载 lkzbox0 虚拟网卡，避免重启时报 file already exists
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    _emitState(CoreConnectionState.disconnected);
    _statsCtrl.add(const CoreRuntimeStats());
  }

  @override
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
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
  Future<Map<String, int>> batchUrlTest(
    String configJson,
    List<String> tags, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
    int concurrency = 6,
    void Function(String tag, int latencyMs)? onResult,
  }) async {
    final results = <String, int>{};
    if (tags.isEmpty) return results;
    final tmpDir = await getTemporaryDirectory();
    final cfgFile = File(
      '${tmpDir.path}${Platform.pathSeparator}batch_urltest_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await cfgFile.writeAsString(configJson, flush: true);
    Process? proc;
    try {
      final coreBin = _findCoreBinary();
      proc = await Process.start(
        coreBin,
        [
          'batch-urltest',
          '-c',
          cfgFile.path,
          '-tags',
          tags.join(','),
          '-url',
          testUrl,
          '-timeout',
          timeoutMs.toString(),
          '-concurrency',
          concurrency.toString(),
        ],
      );
      final done = Completer<void>();
      proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          final eq = line.indexOf('=');
          if (eq <= 0) return;
          final tag = line.substring(0, eq).trim();
          final ms = int.tryParse(line.substring(eq + 1).trim());
          if (tag.isNotEmpty && ms != null) {
            results[tag] = ms;
            onResult?.call(tag, ms);
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
      // 消耗 stderr 防止管道缓冲写满阻塞子进程
      proc.stderr.drain<void>();
      final maxWaitMs = (timeoutMs * 3 + tags.length * 800).clamp(20000, 95000);
      await Future.wait([done.future, proc.exitCode])
          .timeout(Duration(milliseconds: maxWaitMs));
    } catch (_) {
      proc?.kill(ProcessSignal.sigterm);
    } finally {
      if (await cfgFile.exists()) {
        await cfgFile.delete();
      }
    }
    // 未返回结果的 tag 统一标为 -1
    for (final t in tags) {
      if (!results.containsKey(t)) {
        results[t] = -1;
        onResult?.call(t, -1);
      }
    }
    return results;
  }

  @override
  Future<bool> syncRunningState({
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
  }) async =>
      _state == CoreConnectionState.connected;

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
  Timer? _statsTimer;

  final _stateCtrl = StreamController<CoreConnectionState>.broadcast();
  final _statsCtrl = StreamController<CoreRuntimeStats>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final Map<String, void Function(String tag, int latencyMs)> _batchCallbacks = {};

  PlatformChannelCoreAdapter() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onBatchTestResult':
          if (call.arguments is Map) {
            final map = Map<String, dynamic>.from(call.arguments as Map);
            final batchId = (map['batchId'] ?? '').toString();
            final tag = (map['tag'] ?? '').toString();
            final ms = (map['ms'] as num?)?.toInt() ?? -1;
            _batchCallbacks[batchId]?.call(tag, ms);
          }
          break;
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
    _logCtrl.add('[LkzBox] 正在请求启动移动端原生 VPN 核心...');
    try {
      await _channel.invokeMethod('startVpn', {
        'config': configJson,
        'perAppEnabled': perAppEnabled,
        'perAppPackages': perAppPackages,
      });
      _state = CoreConnectionState.connected;
      _stateCtrl.add(_state);
      _logCtrl.add('[LkzBox] 移动端 VPN 核心已连接就绪');
      _startStatsPolling(clashApiPort, clashApiSecret);
    } catch (e) {
      _logCtrl.add('[LkzBox] 原生 VPN 启动失败: $e');
      _state = CoreConnectionState.disconnected;
      _stateCtrl.add(_state);
      rethrow;
    }
  }

  /// 轮询移动端内置 Clash API，让 Android 主页与实时连接页同样显示真实上下行流量与内存占用。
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
      } catch (_) {}
    });
  }

  @override
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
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
  Future<Map<String, int>> batchUrlTest(
    String configJson,
    List<String> tags, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 3500,
    int concurrency = 12,
    void Function(String tag, int latencyMs)? onResult,
  }) async {
    final results = <String, int>{};
    if (tags.isEmpty) return results;
    final batchId = 'b_${DateTime.now().microsecondsSinceEpoch}';
    final emitted = <String>{};
    if (onResult != null) {
      _batchCallbacks[batchId] = (tag, ms) {
        results[tag] = ms;
        if (emitted.add(tag)) {
          onResult(tag, ms);
        }
      };
    }
    try {
      final raw = await _channel.invokeMethod<String>('batchUrlTest', {
        'config': configJson,
        'tagsCsv': tags.join(','),
        'url': testUrl,
        'timeoutMs': timeoutMs,
        'concurrency': concurrency,
        'batchId': batchId,
      });
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final tag = k.toString();
            final ms = (v as num?)?.toInt() ?? -1;
            results[tag] = ms;
            if (emitted.add(tag)) {
              onResult?.call(tag, ms);
            }
          });
        }
      }
    } catch (_) {
      // 兜底由下方补 -1
    } finally {
      _batchCallbacks.remove(batchId);
    }
    for (final t in tags) {
      if (!results.containsKey(t)) {
        results[t] = -1;
        if (emitted.add(t)) {
          onResult?.call(t, -1);
        }
      }
    }
    return results;
  }

  @override
  Future<bool> syncRunningState({
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
  }) async {
    try {
      final running = await _channel.invokeMethod<bool>('isVpnRunning') ?? false;
      if (running) {
        _state = CoreConnectionState.connected;
        _stateCtrl.add(_state);
        _startStatsPolling(clashApiPort, clashApiSecret);
      }
      return running;
    } catch (_) {
      return false;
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
    _statsTimer?.cancel();
    _statsTimer = null;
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
    _statsTimer?.cancel();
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
