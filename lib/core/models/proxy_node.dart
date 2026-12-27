import 'dart:convert';

/// LkzBox 支持的全部代理协议枚举。
/// 在原 AeroBox 协议集合基础上，完整新增 FlowTLS（三模传输）与 Hysteria v1（hy1）。
enum ProxyProtocol {
  flowtls('flowtls', 'FlowTLS'),
  hysteria('hysteria', 'Hysteria'),
  hysteria2('hysteria2', 'Hysteria 2'),
  anytls('anytls', 'AnyTLS'),
  vless('vless', 'VLESS'),
  vmess('vmess', 'VMess'),
  trojan('trojan', 'Trojan'),
  shadowsocks('shadowsocks', 'Shadowsocks'),
  tuic('tuic', 'TUIC'),
  naive('naive', 'Naive'),
  socks('socks', 'SOCKS5'),
  http('http', 'HTTP');

  const ProxyProtocol(this.singBoxType, this.displayName);

  /// 对应 sing-box outbound 的 "type" 字段值。
  final String singBoxType;

  /// 界面展示名称（用于主页节点卡片、节点列表与编辑器）。
  final String displayName;

  /// 从 sing-box / Clash / URI 字符串反查协议枚举。
  static ProxyProtocol? fromString(String raw) {
    final lower = raw.trim().toLowerCase();
    switch (lower) {
      case 'flowtls':
      case 'flowtls+tls':
        return ProxyProtocol.flowtls;
      case 'hysteria':
      case 'hy':
      case 'hy1':
      case 'hysteria1':
        return ProxyProtocol.hysteria;
      case 'hysteria2':
      case 'hy2':
        return ProxyProtocol.hysteria2;
      case 'anytls':
        return ProxyProtocol.anytls;
      case 'vless':
        return ProxyProtocol.vless;
      case 'vmess':
        return ProxyProtocol.vmess;
      case 'trojan':
        return ProxyProtocol.trojan;
      case 'ss':
      case 'shadowsocks':
      case 'shadowsocks2022':
        return ProxyProtocol.shadowsocks;
      case 'tuic':
        return ProxyProtocol.tuic;
      case 'naive':
        return ProxyProtocol.naive;
      case 'socks':
      case 'socks5':
        return ProxyProtocol.socks;
      case 'http':
      case 'https':
        return ProxyProtocol.http;
      default:
        return null;
    }
  }
}

/// FlowTLS 传输伪装模式：
/// - tcptls：伪 TCP + 伪 TLS（仅 Windows/Linux 提权环境可用）
/// - h3：RFC 9001 QUIC/HTTP3 Initial 携带 SNI（全平台免 Root，移动/macOS/TV/鸿蒙默认推荐）
/// - udp：纯随机无 QUIC 特征加密 UDP（全平台免 Root，应对 QUIC 特征阻断）
enum FlowTlsTransport {
  tcptls('tcptls', 'FakeTCP (tcptls)'),
  h3('h3', 'HTTP/3 (h3)'),
  udp('udp', 'Pure UDP (udp)');

  const FlowTlsTransport(this.value, this.label);

  final String value;
  final String label;

  static FlowTlsTransport fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'h3':
        return FlowTlsTransport.h3;
      case 'udp':
        return FlowTlsTransport.udp;
      case 'tcptls':
      default:
        return FlowTlsTransport.tcptls;
    }
  }
}

/// 代理节点统一领域模型。
/// 使用强类型核心字段 + 可扩展 `extra` 字典，既保证 FlowTLS / Hysteria v1 编辑与校验严谨，
/// 又能无损保留 sing-box 其它协议的高级参数（如 VLESS Reality / WS / gRPC / Multiplex 等）。
class ProxyNode {
  const ProxyNode({
    required this.id,
    required this.groupId,
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.password = '',
    this.uuid = '',
    this.sni = '',
    this.insecure = false,
    this.alpn = const [],
    // FlowTLS 专属字段（严格对齐 /root/FlowTLS/sing-box/option/flowtls.go）
    this.flowTlsTransport = FlowTlsTransport.h3,
    this.flowTlsHandshake = 'symbolic',
    this.flowTlsUdpEnabled = true,
    this.flowTlsIsnMark,
    // Hysteria v1 (hy1) & Hysteria2 带宽与混淆字段
    this.upMbps = 50,
    this.downMbps = 200,
    this.obfs = '',
    this.obfsPassword = '',
    this.hy1Protocol = 'udp',
    this.recvWindowConn,
    this.recvWindow,
    this.disableMtuDiscovery = false,
    // 通用扩展参数（传输层 ws/grpc/h2、reality、ss method、原始 outbound 字段等）
    this.extra = const {},
    this.latencyMs,
  });

  final String id;
  final String groupId;
  final String name;
  final ProxyProtocol protocol;
  final String server;
  final int port;
  final String password;
  final String uuid;
  final String sni;
  final bool insecure;
  final List<String> alpn;

  final FlowTlsTransport flowTlsTransport;
  final String flowTlsHandshake;
  final bool flowTlsUdpEnabled;
  final int? flowTlsIsnMark;

  final int upMbps;
  final int downMbps;
  final String obfs;
  final String obfsPassword;
  final String hy1Protocol;
  final int? recvWindowConn;
  final int? recvWindow;
  final bool disableMtuDiscovery;

  final Map<String, dynamic> extra;
  final int? latencyMs;

  /// 主页节点卡片上显示的协议副标题，例如 "FlowTLS · H3"、"Hysteria"、"AnyTLS"。
  String get protocolBadge {
    if (protocol == ProxyProtocol.flowtls) {
      return 'FlowTLS · ${flowTlsTransport.value.toUpperCase()}';
    }
    return protocol.displayName;
  }

  ProxyNode copyWith({
    String? id,
    String? groupId,
    String? name,
    ProxyProtocol? protocol,
    String? server,
    int? port,
    String? password,
    String? uuid,
    String? sni,
    bool? insecure,
    List<String>? alpn,
    FlowTlsTransport? flowTlsTransport,
    String? flowTlsHandshake,
    bool? flowTlsUdpEnabled,
    int? flowTlsIsnMark,
    int? upMbps,
    int? downMbps,
    String? obfs,
    String? obfsPassword,
    String? hy1Protocol,
    int? recvWindowConn,
    int? recvWindow,
    bool? disableMtuDiscovery,
    Map<String, dynamic>? extra,
    int? latencyMs,
  }) {
    return ProxyNode(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      server: server ?? this.server,
      port: port ?? this.port,
      password: password ?? this.password,
      uuid: uuid ?? this.uuid,
      sni: sni ?? this.sni,
      insecure: insecure ?? this.insecure,
      alpn: alpn ?? this.alpn,
      flowTlsTransport: flowTlsTransport ?? this.flowTlsTransport,
      flowTlsHandshake: flowTlsHandshake ?? this.flowTlsHandshake,
      flowTlsUdpEnabled: flowTlsUdpEnabled ?? this.flowTlsUdpEnabled,
      flowTlsIsnMark: flowTlsIsnMark ?? this.flowTlsIsnMark,
      upMbps: upMbps ?? this.upMbps,
      downMbps: downMbps ?? this.downMbps,
      obfs: obfs ?? this.obfs,
      obfsPassword: obfsPassword ?? this.obfsPassword,
      hy1Protocol: hy1Protocol ?? this.hy1Protocol,
      recvWindowConn: recvWindowConn ?? this.recvWindowConn,
      recvWindow: recvWindow ?? this.recvWindow,
      disableMtuDiscovery: disableMtuDiscovery ?? this.disableMtuDiscovery,
      extra: extra ?? this.extra,
      latencyMs: latencyMs ?? this.latencyMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'groupId': groupId,
        'name': name,
        'protocol': protocol.singBoxType,
        'server': server,
        'port': port,
        'password': password,
        'uuid': uuid,
        'sni': sni,
        'insecure': insecure,
        'alpn': alpn,
        'flowTlsTransport': flowTlsTransport.value,
        'flowTlsHandshake': flowTlsHandshake,
        'flowTlsUdpEnabled': flowTlsUdpEnabled,
        if (flowTlsIsnMark != null) 'flowTlsIsnMark': flowTlsIsnMark,
        'upMbps': upMbps,
        'downMbps': downMbps,
        'obfs': obfs,
        'obfsPassword': obfsPassword,
        'hy1Protocol': hy1Protocol,
        if (recvWindowConn != null) 'recvWindowConn': recvWindowConn,
        if (recvWindow != null) 'recvWindow': recvWindow,
        'disableMtuDiscovery': disableMtuDiscovery,
        if (extra.isNotEmpty) 'extra': extra,
      };

  factory ProxyNode.fromJson(Map<String, dynamic> map) {
    return ProxyNode(
      id: (map['id'] ?? '').toString(),
      groupId: (map['groupId'] ?? 'local').toString(),
      name: (map['name'] ?? '未命名节点').toString(),
      protocol: ProxyProtocol.fromString((map['protocol'] ?? '').toString()) ??
          ProxyProtocol.flowtls,
      server: (map['server'] ?? '').toString(),
      port: (map['port'] as num?)?.toInt() ?? 443,
      password: (map['password'] ?? '').toString(),
      uuid: (map['uuid'] ?? '').toString(),
      sni: (map['sni'] ?? '').toString(),
      insecure: map['insecure'] == true,
      alpn: (map['alpn'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      flowTlsTransport: FlowTlsTransport.fromString(map['flowTlsTransport']?.toString()),
      flowTlsHandshake: (map['flowTlsHandshake'] ?? 'symbolic').toString(),
      flowTlsUdpEnabled: map['flowTlsUdpEnabled'] != false,
      flowTlsIsnMark: (map['flowTlsIsnMark'] as num?)?.toInt(),
      upMbps: (map['upMbps'] as num?)?.toInt() ?? 50,
      downMbps: (map['downMbps'] as num?)?.toInt() ?? 200,
      obfs: (map['obfs'] ?? '').toString(),
      obfsPassword: (map['obfsPassword'] ?? '').toString(),
      hy1Protocol: (map['hy1Protocol'] ?? 'udp').toString(),
      recvWindowConn: (map['recvWindowConn'] as num?)?.toInt(),
      recvWindow: (map['recvWindow'] as num?)?.toInt(),
      disableMtuDiscovery: map['disableMtuDiscovery'] == true,
      extra: (map['extra'] is Map)
          ? Map<String, dynamic>.from(map['extra'] as Map)
          : const {},
    );
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}
