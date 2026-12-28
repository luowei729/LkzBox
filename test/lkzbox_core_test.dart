import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lkzbox/app/app_controller.dart';
import 'package:lkzbox/core/adapter/core_adapter.dart';
import 'package:lkzbox/core/config/config_generator.dart';
import 'package:lkzbox/core/models/app_settings.dart';
import 'package:lkzbox/core/models/proxy_node.dart';
import 'package:lkzbox/core/parser/node_exporter.dart';
import 'package:lkzbox/core/parser/subscription_parser.dart';
import 'package:lkzbox/core/storage/app_store.dart';
import 'package:lkzbox/core/updater/update_service.dart';
import 'package:lkzbox/main.dart';

class _FakeCoreAdapter implements CoreAdapter {
  @override
  CoreConnectionState get currentState => CoreConnectionState.disconnected;

  @override
  Stream<String> get logStream => const Stream.empty();

  @override
  Stream<CoreConnectionState> get stateStream => const Stream.empty();

  @override
  Stream<CoreRuntimeStats> get statsStream => const Stream.empty();

  @override
  Future<void> dispose() async {}

  @override
  Future<void> start(
    String configJson, {
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
    bool perAppEnabled = false,
    List<String> perAppPackages = const [],
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<int> urlTest(
    String configJson, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
  }) async =>
      42;

  @override
  Future<Map<String, int>> batchUrlTest(
    String configJson,
    List<String> tags, {
    String testUrl = 'http://www.gstatic.com/generate_204',
    int timeoutMs = 6000,
    int concurrency = 6,
    void Function(String tag, int latencyMs)? onResult,
  }) async {
    final map = <String, int>{};
    for (final t in tags) {
      map[t] = 42;
      onResult?.call(t, 42);
    }
    return map;
  }

  @override
  Future<bool> syncRunningState({
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
  }) async =>
      false;

  @override
  Future<List<InstalledAppInfo>> getInstalledApps() async => const [];

  @override
  Future<int?> getDynamicSeedColor() async => null;
}

void main() {
  group('SubscriptionParser - FlowTLS 与 Hysteria v1 解析', () {
    test('解析 flowtls:// 三模 URI（h3 / udp / tcptls）', () {
      const uri =
          'flowtls://my-secret@203.0.113.10:8443?sni=example.com&transport=h3&handshake=symbolic&udp=1&isn_mark=12345#FlowTLS-%E9%A6%99%E6%B8%AF';
      final nodes = SubscriptionParser.parse(uri, groupId: 'sub1');
      expect(nodes, hasLength(1));
      final n = nodes.first;
      expect(n.protocol, ProxyProtocol.flowtls);
      expect(n.name, 'FlowTLS-香港');
      expect(n.server, '203.0.113.10');
      expect(n.port, 8443);
      expect(n.password, 'my-secret');
      expect(n.sni, 'example.com');
      expect(n.flowTlsTransport, FlowTlsTransport.h3);
      expect(n.flowTlsUdpEnabled, isTrue);
      expect(n.flowTlsIsnMark, 12345);
    });

    test('解析 hysteria:// (Hy1) URI', () {
      const uri =
          'hysteria://203.0.113.20:443?protocol=udp&auth=hy1-token&peer=example.com&insecure=1&upmbps=50&downmbps=200&alpn=h3&obfs=xplus&obfsParam=obfs-key#Hy1-%E6%97%A5%E6%9C%AC';
      final nodes = SubscriptionParser.parse(uri, groupId: 'sub1');
      expect(nodes, hasLength(1));
      final n = nodes.first;
      expect(n.protocol, ProxyProtocol.hysteria);
      expect(n.name, 'Hy1-日本');
      expect(n.server, '203.0.113.20');
      expect(n.port, 443);
      expect(n.password, 'hy1-token');
      expect(n.sni, 'example.com');
      expect(n.insecure, isTrue);
      expect(n.upMbps, 50);
      expect(n.downMbps, 200);
      expect(n.alpn, ['h3']);
      expect(n.obfs, 'obfs-key');
    });

    test('解析 Clash YAML 中的 hysteria (Hy1) 与 flowtls 节点', () {
      const yaml = '''
proxies:
  - name: "Hy1-Clash"
    type: hysteria
    server: 203.0.113.30
    port: 8443
    auth-str: secret-hy1
    up: "80 Mbps"
    down: "300 Mbps"
    obfs: my-obfs
    sni: example.com
    skip-cert-verify: true
  - name: "FlowTLS-Clash"
    type: flowtls
    server: 203.0.113.31
    port: 9443
    password: ft-password
    sni: example.com
    transport: udp
''';
      final nodes = SubscriptionParser.parse(yaml, groupId: 'clash');
      expect(nodes, hasLength(2));
      expect(nodes[0].protocol, ProxyProtocol.hysteria);
      expect(nodes[0].upMbps, 80);
      expect(nodes[0].downMbps, 300);
      expect(nodes[0].obfs, 'my-obfs');
      expect(nodes[1].protocol, ProxyProtocol.flowtls);
      expect(nodes[1].flowTlsTransport, FlowTlsTransport.udp);
    });
  });

  group('SingBoxConfigGenerator - Outbound 生成校验', () {
    test('FlowTLS 配置不含外层 tls 块且包含 transport', () {
      const node = ProxyNode(
        id: 'ft1',
        groupId: 'local',
        name: 'FT-H3',
        protocol: ProxyProtocol.flowtls,
        server: '203.0.113.10',
        port: 8443,
        password: 'pw',
        sni: 'example.com',
        flowTlsTransport: FlowTlsTransport.h3,
      );
      final jsonText = SingBoxConfigGenerator.generate(
        node: node,
        settings: const AppSettings(),
      );
      final map = jsonDecode(jsonText) as Map<String, dynamic>;
      final proxy = (map['outbounds'] as List).first as Map<String, dynamic>;
      expect(proxy['type'], 'flowtls');
      expect(proxy['transport'], 'h3');
      expect(proxy.containsKey('tls'), isFalse);
    });

    test('Hysteria v1 (Hy1) 配置完整输出 auth_str / up_mbps / down_mbps / tls', () {
      const node = ProxyNode(
        id: 'hy1',
        groupId: 'local',
        name: 'HY1',
        protocol: ProxyProtocol.hysteria,
        server: '203.0.113.20',
        port: 443,
        password: 'auth-value',
        sni: 'example.com',
        upMbps: 60,
        downMbps: 250,
        obfs: 'obfs-secret',
        alpn: ['h3'],
      );
      final out = SingBoxConfigGenerator.buildOutbound(node);
      expect(out['type'], 'hysteria');
      expect(out['auth_str'], 'auth-value');
      expect(out['up_mbps'], 60);
      expect(out['down_mbps'], 250);
      expect(out['obfs'], 'obfs-secret');
      expect((out['tls'] as Map)['server_name'], 'example.com');
    });
  });

  group('UpdateService - 版本比较与 6 端资产匹配', () {
    test('语义化版本比较正确', () {
      expect(UpdateService.isNewerVersion('v2.1.0', '2.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('2.0.1', '2.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('2.0.0', '2.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('1.9.9', '2.0.0'), isFalse);
    });

    test('按平台自动匹配 LkzBox 安装包', () {
      final assets = [
        {'name': 'LkzBox-2.1.0-windows-amd64-setup.exe', 'browser_download_url': 'https://example.com/win.exe'},
        {'name': 'LkzBox-2.1.0-macos-arm64.dmg', 'browser_download_url': 'https://example.com/mac.dmg'},
        {'name': 'LkzBox-2.1.0-linux-amd64.AppImage', 'browser_download_url': 'https://example.com/linux.AppImage'},
        {'name': 'LkzBox-2.1.0-android-arm64-v8a.apk', 'browser_download_url': 'https://example.com/android.apk'},
        {'name': 'LkzBox-2.1.0-ohos-arm64.hap', 'browser_download_url': 'https://example.com/ohos.hap'},
      ];
      expect(UpdateService.matchPlatformAsset(assets, overrideOs: 'windows')?['name'], contains('windows'));
      expect(UpdateService.matchPlatformAsset(assets, overrideOs: 'macos')?['name'], contains('macos'));
      expect(UpdateService.matchPlatformAsset(assets, overrideOs: 'linux')?['name'], contains('linux'));
      expect(UpdateService.matchPlatformAsset(assets, overrideOs: 'android')?['name'], contains('android'));
      expect(UpdateService.matchPlatformAsset(assets, overrideOs: 'ohos')?['name'], contains('ohos'));
    });
  });

  group('AppDataSnapshot 与 NodeExporter 回归校验', () {
    test('初始状态不包含示例节点', () {
      final snap = AppDataSnapshot.initial();
      expect(snap.nodes, isEmpty);
      expect(snap.groups.length, 1);
      expect(snap.groups.first.isLocal, isTrue);
    });

    test('FlowTLS 与 Hysteria v1 分享链接导出后再解析逐字段一致', () {
      const ft = ProxyNode(
        id: '1',
        groupId: 'local',
        name: 'FT-H3',
        protocol: ProxyProtocol.flowtls,
        server: '203.0.113.10',
        port: 8443,
        password: 'pw1',
        sni: 'example.com',
        flowTlsTransport: FlowTlsTransport.h3,
      );
      final ftUri = NodeExporter.toShareUri(ft);
      final ftParsed = SubscriptionParser.parse(ftUri, groupId: 'local').first;
      expect(ftParsed.protocol, ProxyProtocol.flowtls);
      expect(ftParsed.flowTlsTransport, FlowTlsTransport.h3);
      expect(ftParsed.sni, 'example.com');

      const hy1 = ProxyNode(
        id: '2',
        groupId: 'local',
        name: 'HY1-Node',
        protocol: ProxyProtocol.hysteria,
        server: '203.0.113.20',
        port: 443,
        password: 'auth1',
        sni: 'example.com',
        upMbps: 60,
        downMbps: 220,
        obfs: 'obfs1',
      );
      final hyUri = NodeExporter.toShareUri(hy1);
      final hyParsed = SubscriptionParser.parse(hyUri, groupId: 'local').first;
      expect(hyParsed.protocol, ProxyProtocol.hysteria);
      expect(hyParsed.password, 'auth1');
      expect(hyParsed.upMbps, 60);
      expect(hyParsed.downMbps, 220);
      expect(hyParsed.obfs, 'obfs1');
    });
  });

  group('LkzBox UI Widget 冒烟测试', () {
    testWidgets('主页与设置页渲染完整并可切换', (tester) async {
      final controller = AppController(
        store: AppStore(),
        coreAdapter: _FakeCoreAdapter(),
      );
      await tester.runAsync(() => controller.init());
      await tester.pumpWidget(LkzBoxApp(controller: controller));
      await tester.pumpAndSettle();

      // 1) 测试环境默认英文 locale：验证英文多语言生效
      expect(find.text('Disconnected'), findsOneWidget);
      expect(find.text('Rule'), findsOneWidget);

      // 2) 切换为简体中文：验证主页与设置页全界面实时切换为简体中文
      await tester.runAsync(() async {
        await controller.updateSettings(
          controller.settings.copyWith(localeCode: 'zh_CN'),
          autoReload: false,
        );
      });
      await tester.pumpAndSettle();

      expect(find.text('未连接'), findsOneWidget);
      expect(find.text('规则'), findsOneWidget);
      expect(find.text('全局'), findsOneWidget);
      expect(find.text('直连'), findsOneWidget);
      expect(find.text('网络检测'), findsOneWidget);
      expect(find.text('内存占用'), findsOneWidget);

      // 切换到设置页并验证首屏与滚动到底部的配置项（使用图标定位以兼容中英文 locale）
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('订阅管理'), findsWidgets);
      expect(find.text('外观'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('DNS 设置'), 300);
      expect(find.text('DNS 设置'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('版本与更新'), 300);
      expect(find.text('版本与更新'), findsOneWidget);
    });
  });
}
