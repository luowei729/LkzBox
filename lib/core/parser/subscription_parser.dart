import 'dart:convert';

import 'package:yaml/yaml.dart';

import '../models/proxy_node.dart';

/// 订阅 HTTP 响应头中的流量与到期信息（Subscription-Userinfo）。
class SubscriptionUserInfo {
  const SubscriptionUserInfo({
    this.upload,
    this.download,
    this.total,
    this.expire,
  });

  final int? upload;
  final int? download;
  final int? total;
  final int? expire;

  /// 解析如 "upload=123; download=456; total=10737418240; expire=1800000000"。
  static SubscriptionUserInfo? parse(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    int? upload;
    int? download;
    int? total;
    int? expire;
    for (final part in header.split(';')) {
      final kv = part.split('=');
      if (kv.length != 2) continue;
      final k = kv[0].trim().toLowerCase();
      final v = int.tryParse(kv[1].trim());
      if (v == null) continue;
      switch (k) {
        case 'upload':
          upload = v;
          break;
        case 'download':
          download = v;
          break;
        case 'total':
          total = v;
          break;
        case 'expire':
          expire = v;
          break;
      }
    }
    if (upload == null && download == null && total == null && expire == null) {
      return null;
    }
    return SubscriptionUserInfo(
      upload: upload,
      download: download,
      total: total,
      expire: expire,
    );
  }
}

/// 统一订阅与单节点解析器。
/// 支持：
/// 1. sing-box JSON（完整配置中的 outbounds 数组，或单节点/节点数组 JSON）
/// 2. Clash / Clash.Meta YAML（proxies 列表）
/// 3. 分享链接列表（明文或 Base64 编码，完整支持 flowtls://、hysteria://、hy:// 及常见协议）
class SubscriptionParser {
  static int _idCounter = 0;

  static String _nextId(String prefix) {
    _idCounter += 1;
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  /// 解析任意订阅文本，返回解析成功的节点列表。
  static List<ProxyNode> parse(String rawContent, {required String groupId}) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) return const [];

    // 1) 优先尝试 JSON（sing-box 配置或节点数组）
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final jsonNodes = _tryParseJson(trimmed, groupId);
      if (jsonNodes.isNotEmpty) return jsonNodes;
    }

    // 2) 尝试 Clash / Clash.Meta YAML
    if (trimmed.contains('proxies:')) {
      final yamlNodes = _tryParseClashYaml(trimmed, groupId);
      if (yamlNodes.isNotEmpty) return yamlNodes;
    }

    // 3) 尝试 URI 列表（若直接没有协议头，再尝试 Base64 解码）
    final directUris = _parseUriLines(trimmed, groupId);
    if (directUris.isNotEmpty) return directUris;

    final decoded = _tryBase64Decode(trimmed);
    if (decoded != null) {
      if (decoded.trim().startsWith('{') || decoded.trim().startsWith('[')) {
        final jsonNodes = _tryParseJson(decoded.trim(), groupId);
        if (jsonNodes.isNotEmpty) return jsonNodes;
      }
      return _parseUriLines(decoded, groupId);
    }

    return const [];
  }

  static List<ProxyNode> _tryParseJson(String text, String groupId) {
    try {
      final decoded = jsonDecode(text);
      final List<dynamic> rawList;
      if (decoded is Map<String, dynamic>) {
        if (decoded['outbounds'] is List) {
          rawList = decoded['outbounds'] as List<dynamic>;
        } else if (decoded['type'] != null) {
          rawList = [decoded];
        } else {
          return const [];
        }
      } else if (decoded is List) {
        rawList = decoded;
      } else {
        return const [];
      }

      final nodes = <ProxyNode>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final node = _parseSingBoxOutbound(map, groupId);
        if (node != null) nodes.add(node);
      }
      return nodes;
    } catch (_) {
      return const [];
    }
  }

  /// 将 sing-box outbound JSON 转为统一 ProxyNode。
  static ProxyNode? _parseSingBoxOutbound(
    Map<String, dynamic> map,
    String groupId,
  ) {
    final type = (map['type'] ?? '').toString().toLowerCase();
    // 跳过控制类/非代理出站
    if (type == 'direct' ||
        type == 'block' ||
        type == 'dns' ||
        type == 'selector' ||
        type == 'urltest') {
      return null;
    }
    final protocol = ProxyProtocol.fromString(type);
    if (protocol == null) return null;

    final server = (map['server'] ?? '').toString().trim();
    if (server.isEmpty) return null;
    final port = _parsePort(map['server_port']) ??
        _parseFirstPortFromRange(map['server_ports']) ??
        443;
    final name = (map['tag'] ?? '$server:$port').toString();

    final tls = map['tls'] is Map
        ? Map<String, dynamic>.from(map['tls'] as Map)
        : const <String, dynamic>{};
    final alpn = (tls['alpn'] is List)
        ? (tls['alpn'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    if (protocol == ProxyProtocol.flowtls) {
      return ProxyNode(
        id: _nextId('ft'),
        groupId: groupId,
        name: name,
        protocol: ProxyProtocol.flowtls,
        server: server,
        port: port,
        password: (map['password'] ?? '').toString(),
        sni: (map['sni'] ?? '').toString(),
        insecure: map['insecure'] == true,
        flowTlsTransport:
            FlowTlsTransport.fromString(map['transport']?.toString()),
        flowTlsHandshake: (map['handshake'] ?? 'symbolic').toString(),
        flowTlsUdpEnabled: map['udp_enabled'] != false,
        flowTlsIsnMark: (map['isn_mark'] as num?)?.toInt(),
        upMbps: (map['up_mbps'] as num?)?.toInt() ?? 0,
        downMbps: (map['down_mbps'] as num?)?.toInt() ?? 0,
      );
    }

    if (protocol == ProxyProtocol.hysteria) {
      return ProxyNode(
        id: _nextId('hy1'),
        groupId: groupId,
        name: name,
        protocol: ProxyProtocol.hysteria,
        server: server,
        port: port,
        password: (map['auth_str'] ?? map['auth'] ?? '').toString(),
        sni: (tls['server_name'] ?? '').toString(),
        insecure: tls['insecure'] == true,
        alpn: alpn,
        upMbps: _parseMbps(map['up_mbps'] ?? map['up']) ?? 50,
        downMbps: _parseMbps(map['down_mbps'] ?? map['down']) ?? 200,
        obfs: (map['obfs'] ?? '').toString(),
        recvWindowConn: (map['recv_window_conn'] as num?)?.toInt(),
        recvWindow: (map['recv_window'] as num?)?.toInt(),
        disableMtuDiscovery: map['disable_mtu_discovery'] == true,
      );
    }

    // 其余协议保留完整原始 outbound 字段在 extra 中，确保导出零损失
    final extra = Map<String, dynamic>.from(map)
      ..remove('tag')
      ..remove('type')
      ..remove('server')
      ..remove('server_port');

    return ProxyNode(
      id: _nextId(protocol.singBoxType),
      groupId: groupId,
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      password: (map['password'] ?? '').toString(),
      uuid: (map['uuid'] ?? '').toString(),
      sni: (tls['server_name'] ?? '').toString(),
      insecure: tls['insecure'] == true,
      alpn: alpn,
      upMbps: _parseMbps(map['up_mbps']) ?? 50,
      downMbps: _parseMbps(map['down_mbps']) ?? 200,
      extra: extra,
    );
  }

  static List<ProxyNode> _tryParseClashYaml(String text, String groupId) {
    try {
      final doc = loadYaml(text);
      if (doc is! YamlMap || doc['proxies'] is! YamlList) return const [];
      final proxies = doc['proxies'] as YamlList;
      final nodes = <ProxyNode>[];
      for (final item in proxies) {
        if (item is! YamlMap) continue;
        final map = _yamlMapToDart(item);
        final node = _parseClashProxy(map, groupId);
        if (node != null) nodes.add(node);
      }
      return nodes;
    } catch (_) {
      return const [];
    }
  }

  static ProxyNode? _parseClashProxy(
    Map<String, dynamic> map,
    String groupId,
  ) {
    final protocol = ProxyProtocol.fromString((map['type'] ?? '').toString());
    if (protocol == null) return null;

    final server = (map['server'] ?? '').toString().trim();
    final port = _parsePort(map['port']) ?? 443;
    if (server.isEmpty) return null;
    final name = (map['name'] ?? '$server:$port').toString();
    final sni = (map['sni'] ?? map['servername'] ?? '').toString();
    final insecure = map['skip-cert-verify'] == true || map['insecure'] == true;
    final alpn = (map['alpn'] is List)
        ? (map['alpn'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    if (protocol == ProxyProtocol.flowtls) {
      return ProxyNode(
        id: _nextId('ft'),
        groupId: groupId,
        name: name,
        protocol: ProxyProtocol.flowtls,
        server: server,
        port: port,
        password: (map['password'] ?? '').toString(),
        sni: sni,
        insecure: insecure,
        flowTlsTransport:
            FlowTlsTransport.fromString(map['transport']?.toString()),
        flowTlsHandshake: (map['handshake'] ?? 'symbolic').toString(),
        flowTlsUdpEnabled: map['udp'] != false && map['udp_enabled'] != false,
        flowTlsIsnMark: (map['isn_mark'] as num?)?.toInt(),
      );
    }

    if (protocol == ProxyProtocol.hysteria) {
      return ProxyNode(
        id: _nextId('hy1'),
        groupId: groupId,
        name: name,
        protocol: ProxyProtocol.hysteria,
        server: server,
        port: port,
        password: (map['auth-str'] ?? map['auth_str'] ?? map['auth'] ?? '')
            .toString(),
        sni: sni,
        insecure: insecure,
        alpn: alpn,
        upMbps: _parseMbps(map['up']) ?? _parseMbps(map['up-mbps']) ?? 50,
        downMbps:
            _parseMbps(map['down']) ?? _parseMbps(map['down-mbps']) ?? 200,
        obfs: (map['obfs'] ?? '').toString(),
        hy1Protocol: (map['protocol'] ?? 'udp').toString(),
        recvWindowConn: (map['recv-window-conn'] as num?)?.toInt(),
        recvWindow: (map['recv-window'] as num?)?.toInt(),
        disableMtuDiscovery: map['disable_mtu_discovery'] == true ||
            map['disable-mtu-discovery'] == true,
      );
    }

    return ProxyNode(
      id: _nextId(protocol.singBoxType),
      groupId: groupId,
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      password: (map['password'] ?? '').toString(),
      uuid: (map['uuid'] ?? '').toString(),
      sni: sni,
      insecure: insecure,
      alpn: alpn,
      upMbps: _parseMbps(map['up']) ?? 50,
      downMbps: _parseMbps(map['down']) ?? 200,
      obfs: (map['obfs'] ?? '').toString(),
      obfsPassword: (map['obfs-password'] ?? '').toString(),
      extra: map,
    );
  }

  static List<ProxyNode> _parseUriLines(String text, String groupId) {
    final nodes = <ProxyNode>[];
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty || !line.contains('://')) continue;
      final node = parseSingleUri(line, groupId: groupId);
      if (node != null) nodes.add(node);
    }
    return nodes;
  }

  /// 解析单条分享链接（支持 flowtls://、hysteria://、hy://、hysteria2://、anytls://、vless:// 等）。
  static ProxyNode? parseSingleUri(String line, {required String groupId}) {
    final lower = line.toLowerCase();
    if (lower.startsWith('flowtls://') || lower.startsWith('flowtls+tls://')) {
      return _parseFlowTlsUri(line, groupId);
    }
    if (lower.startsWith('hysteria://') || lower.startsWith('hy://')) {
      return _parseHysteriaV1Uri(line, groupId);
    }
    if (lower.startsWith('hysteria2://') || lower.startsWith('hy2://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.hysteria2);
    }
    if (lower.startsWith('anytls://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.anytls);
    }
    if (lower.startsWith('vless://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.vless);
    }
    if (lower.startsWith('trojan://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.trojan);
    }
    if (lower.startsWith('tuic://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.tuic);
    }
    if (lower.startsWith('vmess://')) {
      return _parseVmessUri(line, groupId);
    }
    if (lower.startsWith('ss://')) {
      return _parseShadowsocksUri(line, groupId);
    }
    if (lower.startsWith('socks://') || lower.startsWith('socks5://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.socks);
    }
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return _parseStandardUri(line, groupId, ProxyProtocol.http);
    }
    return null;
  }

  /// 严格对齐 v2board Helper::buildFlowtlsUri 与 PassWall flowtls_subscribe.lua 的解析规则：
  /// `flowtls://<password>@<host>:<port>?sni=..&transport=tcptls|h3|udp&handshake=..&udp=1&isn_mark=..#<名称>`
  static ProxyNode? _parseFlowTlsUri(String link, String groupId) {
    final schemeIdx = link.indexOf('://');
    if (schemeIdx < 0) return null;
    var rest = link.substring(schemeIdx + 3).trim();

    // 1) 先切 #名称（名称里可能包含 @ 或 ?）
    var tag = '';
    final hashIdx = rest.indexOf('#');
    if (hashIdx >= 0) {
      tag = _safeDecode(rest.substring(hashIdx + 1));
      rest = rest.substring(0, hashIdx);
    }

    // 2) 再切 ?query
    final params = <String, String>{};
    final qIdx = rest.indexOf('?');
    if (qIdx >= 0) {
      final query = rest.substring(qIdx + 1);
      rest = rest.substring(0, qIdx);
      for (final kv in query.split('&')) {
        if (kv.isEmpty) continue;
        final eq = kv.indexOf('=');
        if (eq <= 0) continue;
        final k = kv.substring(0, eq).toLowerCase();
        final v = _safeDecode(kv.substring(eq + 1).replaceAll('+', ' '));
        params[k] = v;
      }
    }
    rest = rest.replaceAll(RegExp(r'/+$'), '');

    // 3) 用最后一个 @ 切 password 与 host:port（兼容 password 含 @）
    final atIdx = rest.lastIndexOf('@');
    if (atIdx <= 0) return null;
    final password = _safeDecode(rest.substring(0, atIdx));
    if (password.isEmpty) return null;

    final hp = _parseHostPort(rest.substring(atIdx + 1));
    if (hp == null) return null;

    final sni = params['sni'] ?? params['peer'] ?? '';
    final transport = FlowTlsTransport.fromString(params['transport']);
    final handshake =
        (params['handshake'] == 'none') ? 'none' : 'symbolic';
    final udpParam = params['udp'] ?? params['udp_enabled'];
    final udpEnabled = udpParam != '0' && udpParam != 'false';
    final mark = int.tryParse(params['isn_mark'] ?? '');

    return ProxyNode(
      id: _nextId('ft'),
      groupId: groupId,
      name: tag.isNotEmpty ? tag : '${hp.$1}:${hp.$2}',
      protocol: ProxyProtocol.flowtls,
      server: hp.$1,
      port: hp.$2,
      password: password,
      sni: sni,
      insecure: params['insecure'] == '1' || params['insecure'] == 'true',
      flowTlsTransport: transport,
      flowTlsHandshake: handshake,
      flowTlsUdpEnabled: udpEnabled,
      flowTlsIsnMark:
          (mark != null && mark > 0 && mark <= 65535) ? mark : null,
    );
  }

  /// 解析 Hysteria v1 (hy1) 分享链接：
  /// `hysteria://<host>:<port>?protocol=udp&auth=<auth>&peer=<sni>&insecure=1&upmbps=50&downmbps=200&alpn=h3&obfs=xplus&obfsParam=xxx#<名称>`
  static ProxyNode? _parseHysteriaV1Uri(String link, String groupId) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty) return null;

    final params = <String, String>{};
    uri.queryParameters.forEach((k, v) {
      params[k.toLowerCase()] = v;
    });

    final tag = _safeDecode(uri.fragment);
    final auth = params['auth'] ??
        params['auth_str'] ??
        params['auth-str'] ??
        uri.userInfo;
    final sni = params['peer'] ?? params['sni'] ?? '';
    final alpnRaw = params['alpn'] ?? '';
    final alpn = alpnRaw.isEmpty
        ? const <String>[]
        : alpnRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    // 兼容 obfsParam / obfs 两种常见参数写法
    final obfsValue = (params['obfsparam']?.isNotEmpty == true)
        ? params['obfsparam']!
        : (params['obfs'] ?? '');

    return ProxyNode(
      id: _nextId('hy1'),
      groupId: groupId,
      name: tag.isNotEmpty ? tag : '${uri.host}:${uri.hasPort ? uri.port : 443}',
      protocol: ProxyProtocol.hysteria,
      server: uri.host,
      port: uri.hasPort ? uri.port : 443,
      password: auth,
      sni: sni,
      insecure: params['insecure'] == '1' || params['insecure'] == 'true',
      alpn: alpn,
      upMbps: _parseMbps(params['upmbps'] ?? params['up']) ?? 50,
      downMbps: _parseMbps(params['downmbps'] ?? params['down']) ?? 200,
      obfs: obfsValue,
      hy1Protocol: params['protocol'] ?? 'udp',
      recvWindowConn: int.tryParse(params['recv_window_conn'] ?? ''),
      recvWindow: int.tryParse(params['recv_window'] ?? ''),
      disableMtuDiscovery: params['disable_mtu_discovery'] == '1' ||
          params['disable_mtu_discovery'] == 'true',
    );
  }

  static ProxyNode? _parseStandardUri(
    String link,
    String groupId,
    ProxyProtocol protocol,
  ) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty) return null;
    final params = <String, String>{};
    uri.queryParameters.forEach((k, v) => params[k.toLowerCase()] = v);

    final tag = _safeDecode(uri.fragment);
    final userInfo = _safeDecode(uri.userInfo);
    final isUuidProto =
        protocol == ProxyProtocol.vless || protocol == ProxyProtocol.tuic;

    return ProxyNode(
      id: _nextId(protocol.singBoxType),
      groupId: groupId,
      name: tag.isNotEmpty ? tag : '${uri.host}:${uri.hasPort ? uri.port : 443}',
      protocol: protocol,
      server: uri.host,
      port: uri.hasPort ? uri.port : 443,
      password: isUuidProto ? (params['password'] ?? '') : userInfo,
      uuid: isUuidProto ? userInfo.split(':').first : '',
      sni: params['sni'] ?? params['peer'] ?? '',
      insecure: params['insecure'] == '1' ||
          params['allowinsecure'] == '1' ||
          params['insecure'] == 'true',
      alpn: (params['alpn'] ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      obfs: params['obfs'] ?? '',
      obfsPassword: params['obfs-password'] ?? '',
      extra: params,
    );
  }

  static ProxyNode? _parseVmessUri(String link, String groupId) {
    final raw = link.substring('vmess://'.length).trim();
    final decoded = _tryBase64Decode(raw);
    if (decoded == null) return null;
    try {
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      final host = (map['add'] ?? '').toString().trim();
      final port = _parsePort(map['port']) ?? 443;
      if (host.isEmpty) return null;
      return ProxyNode(
        id: _nextId('vmess'),
        groupId: groupId,
        name: (map['ps'] ?? '$host:$port').toString(),
        protocol: ProxyProtocol.vmess,
        server: host,
        port: port,
        uuid: (map['id'] ?? '').toString(),
        sni: (map['sni'] ?? map['host'] ?? '').toString(),
        extra: map,
      );
    } catch (_) {
      return null;
    }
  }

  static ProxyNode? _parseShadowsocksUri(String link, String groupId) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty) return null;
    final tag = _safeDecode(uri.fragment);
    var userInfo = _safeDecode(uri.userInfo);
    if (!userInfo.contains(':')) {
      userInfo = _tryBase64Decode(userInfo) ?? userInfo;
    }
    final colon = userInfo.indexOf(':');
    final method = colon > 0 ? userInfo.substring(0, colon) : 'aes-256-gcm';
    final password = colon > 0 ? userInfo.substring(colon + 1) : userInfo;

    return ProxyNode(
      id: _nextId('ss'),
      groupId: groupId,
      name: tag.isNotEmpty ? tag : '${uri.host}:${uri.hasPort ? uri.port : 8388}',
      protocol: ProxyProtocol.shadowsocks,
      server: uri.host,
      port: uri.hasPort ? uri.port : 8388,
      password: password,
      extra: {'method': method},
    );
  }

  static (String, int)? _parseHostPort(String hostPort) {
    final ipv6Match = RegExp(r'^\[([^\]]+)\]:(\d+)$').firstMatch(hostPort);
    if (ipv6Match != null) {
      return (ipv6Match.group(1)!, int.parse(ipv6Match.group(2)!));
    }
    final v4Match = RegExp(r'^([^:]+):(\d+)$').firstMatch(hostPort);
    if (v4Match != null) {
      return (v4Match.group(1)!, int.parse(v4Match.group(2)!));
    }
    return null;
  }

  static int? _parsePort(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static int? _parseFirstPortFromRange(dynamic value) {
    if (value is List && value.isNotEmpty) {
      final first = value.first.toString().split(':').first;
      return int.tryParse(first);
    }
    return null;
  }

  /// 解析诸如 "100 Mbps" / "50" / 200 等带宽写法。
  static int? _parseMbps(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    final m = RegExp(r'(\d+)').firstMatch(value.toString());
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  static String _safeDecode(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  static String? _tryBase64Decode(String input) {
    try {
      final normalized = input.replaceAll(RegExp(r'\s+'), '');
      final padded = normalized.padRight((normalized.length + 3) ~/ 4 * 4, '=');
      return utf8.decode(base64Decode(padded), allowMalformed: false);
    } catch (_) {
      try {
        final normalized = input.replaceAll(RegExp(r'\s+'), '');
        final padded =
            normalized.padRight((normalized.length + 3) ~/ 4 * 4, '=');
        return utf8.decode(base64Url.decode(padded), allowMalformed: false);
      } catch (_) {
        return null;
      }
    }
  }

  static Map<String, dynamic> _yamlMapToDart(YamlMap yamlMap) {
    final result = <String, dynamic>{};
    for (final entry in yamlMap.entries) {
      final k = entry.key.toString();
      final v = entry.value;
      if (v is YamlMap) {
        result[k] = _yamlMapToDart(v);
      } else if (v is YamlList) {
        result[k] = v.map((e) => e is YamlMap ? _yamlMapToDart(e) : e).toList();
      } else {
        result[k] = v;
      }
    }
    return result;
  }
}
