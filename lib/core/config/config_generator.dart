import 'dart:convert';
import 'dart:io';

import '../models/app_settings.dart';
import '../models/proxy_node.dart';

/// 平台能力检测结果：用于判断当前设备是否支持 FlowTLS 的 tcptls (FakeTCP) 模式。
class PlatformCapabilities {
  /// 仅 Windows 与 Linux 桌面端支持 raw socket / WinDivert 的 tcptls 模式；
  /// macOS / Android / Android TV / HarmonyOS 默认仅支持免特权的 h3 / udp。
  static bool get supportsFlowTlsFakeTcp {
    try {
      return Platform.isWindows || Platform.isLinux;
    } catch (_) {
      // Web 预览环境无 Platform
      return false;
    }
  }

  static bool get isDesktop {
    try {
      return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    } catch (_) {
      return true;
    }
  }

  static bool get isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  static bool get isWindows {
    try {
      return Platform.isWindows;
    } catch (_) {
      return false;
    }
  }

  static bool get isMobileOrHarmony {
    try {
      return Platform.isAndroid || Platform.isIOS || Platform.operatingSystem == 'ohos';
    } catch (_) {
      return false;
    }
  }
}

/// sing-box 1.14.4 运行时配置生成器。
/// 将用户选中的 ProxyNode 与 AppSettings 转为可直接喂给 FlowTLS sing-box 核心的 JSON。
class SingBoxConfigGenerator {
  /// 生成完整配置 JSON 字符串。
  /// [clashApiPort] 与 [clashApiSecret] 用于桌面端实时拉取流量、内存、连接与日志。
  static String generate({
    required ProxyNode node,
    required AppSettings settings,
    int clashApiPort = 19090,
    String clashApiSecret = 'lkzbox-local',
    bool enableTunInbound = true,
  }) {
    final inbounds = <Map<String, dynamic>>[];

    final isAndroid = PlatformCapabilities.isAndroid;

    // 1) TUN 入站（移动端 VPN / 桌面端 TUN 模式）
    // Android 上由 VpnService.Builder 接管路由，使用 tun0 且不启用桌面专属 strict_route，避免 sing-tun 触碰受限 netlink。
    // Windows 开启 TUN 同时使用 FlowTLS tcptls (WinDivert) 时，必须把服务器 IP 排除出 TUN 路由，
    // 否则 WinDivert 的 localIPForWindows 会选中 TUN 虚拟网卡地址 (172.19.0.1) 导致路由回环连不上。
    if (enableTunInbound && (isAndroid || settings.tunModeEnabled)) {
      final tunInbound = <String, dynamic>{
        'type': 'tun',
        'tag': 'tun-in',
        'interface_name': isAndroid ? 'tun0' : 'lkzbox0',
        'address': settings.ipv6Enabled
            ? ['172.19.0.1/30', 'fdfe:dcba:9876::1/126']
            : ['172.19.0.1/30'],
        'mtu': isAndroid ? 1280 : 1400,
        'auto_route': true,
        if (!isAndroid) 'strict_route': true,
        'stack': 'gvisor',
      };
      // 桌面端 TUN 模式下，将与当前 TUN 地址族匹配的节点服务器 IP 加入 route_exclude_address，
      // 彻底避免任意协议（FlowTLS / Hy1 / Hy2 / AnyTLS）尤其是 IPv6 节点在 TUN 下发生路由回环；
      // 同时避免未启用 IPv6 TUN 时写入 IPv6 exclude 导致路由表异常。
      if (!isAndroid) {
        final serverIp = _tryNormalizeIpLiteral(node.server);
        if (serverIp != null) {
          final isV6 = serverIp.contains(':');
          if (!isV6 || settings.ipv6Enabled) {
            final prefix = isV6 ? '$serverIp/128' : '$serverIp/32';
            tunInbound['route_exclude_address'] = [prefix];
          }
        }
      }
      inbounds.add(tunInbound);
    }

    final listenAddr = settings.allowLan ? '0.0.0.0' : '127.0.0.1';

    // 2) 可选 SOCKS5 入站（默认 2080，与原 AeroBox 设置一致）
    if (settings.socksInboundEnabled || !enableTunInbound) {
      inbounds.add({
        'type': 'socks',
        'tag': 'socks-in',
        'listen': listenAddr,
        'listen_port': settings.socksInboundPort,
      });
    }

    // 3) HTTP 入站（默认 2081）：
    // - 用户手动开启「HTTP 入站」，或桌面端开启「系统代理」（系统代理依赖本地 HTTP 端口）时启动；
    // - 纯 TUN 模式或移动端关闭「HTTP 入站」时彻底不监听 2081 端口，避免无谓占用与端口冲突。
    final needHttpInbound = settings.httpInboundEnabled ||
        (PlatformCapabilities.isDesktop && settings.systemProxyEnabled);
    if (needHttpInbound) {
      inbounds.add({
        'type': 'http',
        'tag': 'http-in',
        'listen': listenAddr,
        'listen_port': settings.httpInboundPort,
      });
    }

    // 4) Android / 鸿蒙专用内部回环探测入站（127.0.0.1:19091）：
    // 因 Android VpnService 排除自身包名防回环，保留此轻量回环入站确保即使用户关闭了 2081 HTTP 入站，
    // 主页「网络检测」仍能经由当前启动的代理节点查询真实出口 IP（绝不占用 2081 端口）。
    if (isAndroid) {
      inbounds.add({
        'type': 'http',
        'tag': 'probe-in',
        'listen': '127.0.0.1',
        'listen_port': 19091,
      });
    }

    final proxyOutbound = buildOutbound(node);

    // 常见国内主流与系统服务直连后缀（弥补离线无 GeoSite 数据库时仅靠 .cn 导致“规则模式近似走全局”的问题）
    const cnDirectSuffixes = <String>[
      '.cn',
      'qq.com',
      'weixin.com',
      'wechat.com',
      'tencent.com',
      'baidu.com',
      'bdstatic.com',
      'taobao.com',
      'tmall.com',
      'alicdn.com',
      'aliyun.com',
      'alipay.com',
      'jd.com',
      'bilibili.com',
      'hdslb.com',
      'douyin.com',
      'bytedance.com',
      'toutiao.com',
      '163.com',
      '126.com',
      'sina.com',
      'weibo.com',
      'zhihu.com',
      'xiaomi.com',
      'mi.com',
      'huawei.com',
      'hicloud.com',
      'dbankcloud.com',
      'harmonyos.com',
      'vivo.com',
      'oppo.com',
      'meituan.com',
      'ele.me',
      'amap.com',
      'ctrip.com',
      'douban.com',
      'csdn.net',
      'gitee.com',
    ];

    // 4) 路由规则（严格对应主页三段式切换 + 自定义直连/代理/拦截域名规则）
    // - 必须首条开启 sniff 并同时按 port=53 与 protocol=dns 劫持 DNS；
    // - 拒绝 QUIC / UDP 443（SFA/FlClash/v2rayNG 行业标准做法），让 X.com / Google Play / Chrome
    //   0ms 平滑回落到 TCP HTTP/2，彻底消除 FlowTLS 内层 UDP 不分片与双层 QUIC 导致的页面卡死。
    final routeRules = <Map<String, dynamic>>[
      {'action': 'sniff'},
      {
        'port': [53],
        'action': 'hijack-dns',
      },
      {'protocol': 'dns', 'action': 'hijack-dns'},
      {'protocol': 'quic', 'action': 'reject'},
      {
        'network': 'udp',
        'port': [443],
        'action': 'reject',
      },
      {
        'ip_cidr': ['224.0.0.0/3', 'ff00::/8'],
        'action': 'reject',
      },
      {'ip_is_private': true, 'outbound': 'direct'},
    ];
    final dnsRules = <Map<String, dynamic>>[];
    if (settings.routingMode == RoutingMode.rule) {
      if (settings.blockDomains.isNotEmpty) {
        routeRules.add({
          'domain_suffix': settings.blockDomains,
          'action': 'reject',
        });
      }
      if (settings.directDomains.isNotEmpty) {
        routeRules.add({
          'domain_suffix': settings.directDomains,
          'outbound': 'direct',
        });
        dnsRules.add({
          'domain_suffix': settings.directDomains,
          'server': 'direct-dns',
        });
      }
      if (settings.proxyDomains.isNotEmpty) {
        routeRules.add({
          'domain_suffix': settings.proxyDomains,
          'outbound': 'proxy',
        });
      }
      if (settings.bypassChinaMainland) {
        routeRules.add({
          'domain_suffix': cnDirectSuffixes,
          'outbound': 'direct',
        });
        dnsRules.add({
          'domain_suffix': cnDirectSuffixes,
          'server': 'direct-dns',
        });
      }
    }
    final String finalOutbound;
    switch (settings.routingMode) {
      case RoutingMode.global:
        finalOutbound = 'proxy';
        break;
      case RoutingMode.direct:
        finalOutbound = 'direct';
        break;
      case RoutingMode.rule:
        // 规则分流默认走代理，私网与国内直连规则可由用户自定义/Geo 规则集叠加
        finalOutbound = 'proxy';
        break;
    }

    final config = <String, dynamic>{
      'log': {
        'level': settings.logLevel,
        'timestamp': true,
      },
      // 严格采用 sing-box 1.14 原生结构化 DNS 格式（1.14 已移除旧版 address 字段），
      // 并通过 route.default_domain_resolver = direct-dns 彻底杜绝节点域名解析回环死锁。
      'dns': {
        'servers': [
          _buildDnsServer('remote-dns', settings.remoteDns, detour: 'proxy'),
          _buildDnsServer('direct-dns', settings.directDns),
        ],
        if (dnsRules.isNotEmpty) 'rules': dnsRules,
        'final': settings.routingMode == RoutingMode.direct
            ? 'direct-dns'
            : 'remote-dns',
        'strategy': settings.ipv6Enabled ? 'prefer_ipv4' : 'ipv4_only',
        'independent_cache': true,
      },
      'inbounds': inbounds,
      'outbounds': [
        proxyOutbound,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'auto_detect_interface': true,
        // 节点自身域名解析始终允许双栈（prefer_ipv4），即使关闭「IPv6 支持」也能无障碍连接 IPv6 节点
        'default_domain_resolver': {
          'server': 'direct-dns',
          'strategy': 'prefer_ipv4',
        },
        'rules': routeRules,
        'final': finalOutbound,
      },
      'experimental': {
        'cache_file': {
          'enabled': false,
        },
        'clash_api': {
          'external_controller': '127.0.0.1:$clashApiPort',
          'secret': clashApiSecret,
        },
      },
    };

    return const JsonEncoder.withIndent('  ').convert(config);
  }

  /// 生成专用于真实协议 UrlTest 测速的极简配置：
  /// 1) 不启动任何 inbound / clash_api，零端口冲突；
  /// 2) direct-dns 直接走 UDP 223.5.5.5:53，避免 DoH TLS 冷启动拖慢测速；
  /// 3) 开启 auto_detect_interface，确保 Windows/macOS/Linux UDP 路由准确。
  static String generateForUrlTest({required ProxyNode node}) {
    final config = <String, dynamic>{
      'log': {'level': 'error'},
      'dns': {
        'servers': [
          {
            'type': 'udp',
            'tag': 'direct-dns',
            'server': '223.5.5.5',
            'server_port': 53,
          },
        ],
        'final': 'direct-dns',
        'strategy': 'prefer_ipv4',
      },
      'outbounds': [
        buildOutbound(node),
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        // Android 11+ SELinux 禁止普通 App 访问 Linux netlink，测速实例无 PlatformInterface 必须关闭 auto_detect_interface（与原 AeroBox 一致）
        'auto_detect_interface': !PlatformCapabilities.isAndroid,
        'default_domain_resolver': 'direct-dns',
        'final': 'proxy',
      },
    };
    return const JsonEncoder.withIndent('  ').convert(config);
  }

  /// 参考 Bettbox/Mihomo 单核并发批量测速方案：
  /// 一次性将全部待测节点打包进单个轻量 sing-box 配置（零 inbound、共享 UDP DNS），
  /// 彻底告别每测一个节点启动一个独立进程造成的防火墙锁争抢、抖动与超时。
  static ({String configJson, Map<String, String> tagToNodeId})
      generateForBatchUrlTest({required List<ProxyNode> nodes}) {
    final outbounds = <Map<String, dynamic>>[];
    final tagToNodeId = <String, String>{};
    for (var i = 0; i < nodes.length; i++) {
      final tag = 'n$i';
      tagToNodeId[tag] = nodes[i].id;
      outbounds.add(buildOutbound(nodes[i], tag: tag));
    }
    outbounds.add({'type': 'direct', 'tag': 'direct'});

    final config = <String, dynamic>{
      'log': {'level': 'error'},
      'dns': {
        'servers': [
          {
            'type': 'udp',
            'tag': 'direct-dns',
            'server': '223.5.5.5',
            'server_port': 53,
          },
        ],
        'final': 'direct-dns',
        'strategy': 'prefer_ipv4',
      },
      'outbounds': outbounds,
      'route': {
        'auto_detect_interface': !PlatformCapabilities.isAndroid,
        'default_domain_resolver': 'direct-dns',
        'final': 'direct',
      },
    };
    return (
      configJson: const JsonEncoder.withIndent('  ').convert(config),
      tagToNodeId: tagToNodeId,
    );
  }

  /// 判断地址是否为合法 IPv4 / IPv6 字面量，若是则返回去括号后的纯 IP 字符串。
  static String? _tryNormalizeIpLiteral(String raw) {
    final cleaned = raw.trim().replaceAll('[', '').replaceAll(']', '');
    if (cleaned.isEmpty) return null;
    final parsed = InternetAddress.tryParse(cleaned);
    return parsed?.address;
  }

  /// 将用户输入或默认的 DNS 地址（https:// / tls:// / udp IP）转为 sing-box 1.14 结构化 DNS 对象。
  static Map<String, dynamic> _buildDnsServer(
    String tag,
    String rawAddress, {
    String? detour,
  }) {
    final addr = rawAddress.trim();
    final map = <String, dynamic>{'tag': tag};
    if (addr.startsWith('https://')) {
      final uri = Uri.tryParse(addr);
      map['type'] = 'https';
      map['server'] = uri?.host.isNotEmpty == true ? uri!.host : '1.1.1.1';
      map['server_port'] = uri?.hasPort == true ? uri!.port : 443;
      map['path'] =
          (uri?.path.isNotEmpty == true) ? uri!.path : '/dns-query';
    } else if (addr.startsWith('tls://')) {
      final uri = Uri.tryParse(addr);
      map['type'] = 'tls';
      map['server'] = uri?.host.isNotEmpty == true ? uri!.host : '1.1.1.1';
      map['server_port'] = uri?.hasPort == true ? uri!.port : 853;
    } else if (addr == 'local') {
      map['type'] = 'local';
    } else {
      final cleaned = addr.replaceFirst(RegExp(r'^udp://'), '');
      final parts = cleaned.split(':');
      map['type'] = 'udp';
      map['server'] = parts.first.isNotEmpty ? parts.first : '223.5.5.5';
      map['server_port'] =
          parts.length > 1 ? (int.tryParse(parts[1]) ?? 53) : 53;
    }
    if (detour != null && detour.isNotEmpty) {
      map['detour'] = detour;
    }
    return map;
  }

  /// 统一清理服务器地址（去除 IPv6 字面量可能带有的方括号 `[]`），防止 sing-box 把 `[2001:...]` 当成非法域名。
  static String _cleanServerHost(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }

  /// 将单个 ProxyNode 转换为合法的 sing-box outbound 对象。
  static Map<String, dynamic> buildOutbound(
    ProxyNode node, {
    String tag = 'proxy',
  }) {
    final cleanNode = node.copyWith(server: _cleanServerHost(node.server));
    switch (cleanNode.protocol) {
      case ProxyProtocol.flowtls:
        return _buildFlowTlsOutbound(cleanNode, tag);
      case ProxyProtocol.hysteria:
        return _buildHysteriaV1Outbound(cleanNode, tag);
      case ProxyProtocol.hysteria2:
        return _buildHysteria2Outbound(cleanNode, tag);
      case ProxyProtocol.anytls:
        return _buildAnyTlsOutbound(cleanNode, tag);
      case ProxyProtocol.shadowsocks:
        return {
          'type': 'shadowsocks',
          'tag': tag,
          'server': cleanNode.server,
          'server_port': cleanNode.port,
          'method': (cleanNode.extra['method'] ?? 'aes-256-gcm').toString(),
          'password': cleanNode.password,
        };
      case ProxyProtocol.socks:
        return {
          'type': 'socks',
          'tag': tag,
          'server': cleanNode.server,
          'server_port': cleanNode.port,
          if (cleanNode.password.isNotEmpty) 'password': cleanNode.password,
        };
      case ProxyProtocol.http:
        return {
          'type': 'http',
          'tag': tag,
          'server': cleanNode.server,
          'server_port': cleanNode.port,
          if (cleanNode.password.isNotEmpty) 'password': cleanNode.password,
        };
      default:
        // 其余协议（vless/vmess/trojan/tuic/naive）基于 extra 无损回填核心字段
        final out = Map<String, dynamic>.from(cleanNode.extra);
        out['type'] = cleanNode.protocol.singBoxType;
        out['tag'] = tag;
        out['server'] = cleanNode.server;
        out['server_port'] = cleanNode.port;
        if (cleanNode.uuid.isNotEmpty) out['uuid'] = cleanNode.uuid;
        if (cleanNode.password.isNotEmpty) out['password'] = cleanNode.password;
        if (cleanNode.sni.isNotEmpty || cleanNode.insecure || cleanNode.alpn.isNotEmpty) {
          final tls = out['tls'] is Map
              ? Map<String, dynamic>.from(out['tls'] as Map)
              : <String, dynamic>{'enabled': true};
          tls['enabled'] = true;
          if (cleanNode.sni.isNotEmpty) tls['server_name'] = cleanNode.sni;
          if (cleanNode.insecure) tls['insecure'] = true;
          if (cleanNode.alpn.isNotEmpty) tls['alpn'] = cleanNode.alpn;
          out['tls'] = tls;
        }
        return out;
    }
  }

  /// 生成 FlowTLS 出站配置：严格不输出外层 tls 块（与 sing-box/option/flowtls.go 对齐）。
  static Map<String, dynamic> _buildFlowTlsOutbound(
    ProxyNode node,
    String tag,
  ) {
    final map = <String, dynamic>{
      'type': 'flowtls',
      'tag': tag,
      'server': node.server,
      'server_port': node.port,
      'password': node.password,
      'transport': node.flowTlsTransport.value,
      'handshake': node.flowTlsHandshake,
      'udp_enabled': node.flowTlsUdpEnabled,
    };
    if (node.sni.isNotEmpty) {
      map['sni'] = node.sni;
    }
    if (node.flowTlsIsnMark != null && node.flowTlsIsnMark! > 0) {
      map['isn_mark'] = node.flowTlsIsnMark;
    }
    if (node.upMbps > 0) {
      map['up_mbps'] = node.upMbps;
    }
    if (node.downMbps > 0) {
      map['down_mbps'] = node.downMbps;
    }
    return map;
  }

  /// 生成 Hysteria v1 (hy1) 出站配置，严格对齐 sing-box option.HysteriaOutboundOptions。
  static Map<String, dynamic> _buildHysteriaV1Outbound(
    ProxyNode node,
    String tag,
  ) {
    final map = <String, dynamic>{
      'type': 'hysteria',
      'tag': tag,
      'server': node.server,
      'server_port': node.port,
      'up_mbps': node.upMbps > 0 ? node.upMbps : 50,
      'down_mbps': node.downMbps > 0 ? node.downMbps : 200,
      if (node.password.isNotEmpty) 'auth_str': node.password,
      if (node.obfs.isNotEmpty) 'obfs': node.obfs,
      if (node.recvWindowConn != null) 'recv_window_conn': node.recvWindowConn,
      if (node.recvWindow != null) 'recv_window': node.recvWindow,
      if (node.disableMtuDiscovery) 'disable_mtu_discovery': true,
      'tls': {
        'enabled': true,
        if (node.sni.isNotEmpty) 'server_name': node.sni,
        if (node.alpn.isNotEmpty) 'alpn': node.alpn,
        'insecure': node.insecure,
      },
    };
    return map;
  }

  static Map<String, dynamic> _buildHysteria2Outbound(
    ProxyNode node,
    String tag,
  ) {
    return {
      'type': 'hysteria2',
      'tag': tag,
      'server': node.server,
      'server_port': node.port,
      'password': node.password,
      if (node.upMbps > 0) 'up_mbps': node.upMbps,
      if (node.downMbps > 0) 'down_mbps': node.downMbps,
      if (node.obfs.isNotEmpty)
        'obfs': {
          'type': node.obfs,
          'password': node.obfsPassword,
        },
      'tls': {
        'enabled': true,
        if (node.sni.isNotEmpty) 'server_name': node.sni,
        'insecure': node.insecure,
      },
    };
  }

  static Map<String, dynamic> _buildAnyTlsOutbound(
    ProxyNode node,
    String tag,
  ) {
    return {
      'type': 'anytls',
      'tag': tag,
      'server': node.server,
      'server_port': node.port,
      'password': node.password,
      'tls': {
        'enabled': true,
        if (node.sni.isNotEmpty) 'server_name': node.sni,
        'insecure': node.insecure,
        if (node.alpn.isNotEmpty) 'alpn': node.alpn,
      },
    };
  }
}
