import 'dart:convert';

import '../config/config_generator.dart';
import '../models/proxy_node.dart';

/// 节点反向导出工具：支持导出标准分享链接（flowtls://、hysteria:// 等）或 sing-box Outbound JSON。
class NodeExporter {
  static String toSingBoxJson(ProxyNode node) {
    final map = SingBoxConfigGenerator.buildOutbound(node, tag: node.name);
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// 生成分享链接（与 v2board / PassWall 规范逐字对齐）。
  static String toShareUri(ProxyNode node) {
    final host = node.server.contains(':') && !node.server.startsWith('[')
        ? '[${node.server}]'
        : node.server;
    final tag = Uri.encodeComponent(node.name);

    switch (node.protocol) {
      case ProxyProtocol.flowtls:
        final q = <String, String>{};
        if (node.sni.isNotEmpty) q['sni'] = node.sni;
        if (node.flowTlsTransport != FlowTlsTransport.tcptls) {
          q['transport'] = node.flowTlsTransport.value;
        }
        if (node.flowTlsHandshake != 'symbolic') {
          q['handshake'] = node.flowTlsHandshake;
        }
        if (!node.flowTlsUdpEnabled) q['udp'] = '0';
        if (node.flowTlsIsnMark != null && node.flowTlsIsnMark! > 0) {
          q['isn_mark'] = node.flowTlsIsnMark.toString();
        }
        final qs = q.isEmpty
            ? ''
            : '?${q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
        return 'flowtls://${Uri.encodeComponent(node.password)}@$host:${node.port}$qs#$tag';

      case ProxyProtocol.hysteria:
        final q = <String, String>{
          'protocol': node.hy1Protocol,
          if (node.password.isNotEmpty) 'auth': node.password,
          if (node.sni.isNotEmpty) 'peer': node.sni,
          'upmbps': node.upMbps.toString(),
          'downmbps': node.downMbps.toString(),
          if (node.insecure) 'insecure': '1',
          if (node.obfs.isNotEmpty) 'obfsParam': node.obfs,
          if (node.alpn.isNotEmpty) 'alpn': node.alpn.join(','),
        };
        final qs = q.entries
            .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
            .join('&');
        return 'hysteria://$host:${node.port}?$qs#$tag';

      case ProxyProtocol.hysteria2:
        final q = <String, String>{
          if (node.sni.isNotEmpty) 'sni': node.sni,
          if (node.insecure) 'insecure': '1',
          if (node.obfs.isNotEmpty) 'obfs': node.obfs,
          if (node.obfsPassword.isNotEmpty) 'obfs-password': node.obfsPassword,
        };
        final qs = q.isEmpty
            ? ''
            : '?${q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
        return 'hysteria2://${Uri.encodeComponent(node.password)}@$host:${node.port}$qs#$tag';

      case ProxyProtocol.anytls:
        final q = <String, String>{
          if (node.sni.isNotEmpty) 'sni': node.sni,
          if (node.insecure) 'insecure': '1',
        };
        final qs = q.isEmpty
            ? ''
            : '?${q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
        return 'anytls://${Uri.encodeComponent(node.password)}@$host:${node.port}/$qs#$tag';

      default:
        // 其他复杂协议直接导出标准 sing-box JSON 片段，确保零参数丢失
        return toSingBoxJson(node);
    }
  }
}
