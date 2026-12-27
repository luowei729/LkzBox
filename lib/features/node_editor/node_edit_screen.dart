import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/config_generator.dart';
import '../../core/models/proxy_node.dart';

/// 全协议节点编辑页：支持全部 12 种协议，重点提供 FlowTLS（三模传输）与 Hysteria v1 (hy1) 专属配置项。
class NodeEditScreen extends StatefulWidget {
  const NodeEditScreen({
    super.key,
    required this.controller,
    this.initialNode,
    this.defaultGroupId = 'local',
  });

  final AppController controller;
  final ProxyNode? initialNode;
  final String defaultGroupId;

  @override
  State<NodeEditScreen> createState() => _NodeEditScreenState();
}

class _NodeEditScreenState extends State<NodeEditScreen> {
  late ProxyProtocol _protocol;
  late FlowTlsTransport _flowTlsTransport;
  late String _flowTlsHandshake;
  late bool _flowTlsUdpEnabled;
  late bool _insecure;
  late bool _disableMtuDiscovery;
  late String _hy1Protocol;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _serverCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _uuidCtrl;
  late final TextEditingController _sniCtrl;
  late final TextEditingController _alpnCtrl;
  late final TextEditingController _upMbpsCtrl;
  late final TextEditingController _downMbpsCtrl;
  late final TextEditingController _obfsCtrl;
  late final TextEditingController _isnMarkCtrl;

  @override
  void initState() {
    super.initState();
    final n = widget.initialNode;
    _protocol = n?.protocol ?? ProxyProtocol.flowtls;
    _flowTlsTransport = n?.flowTlsTransport ?? FlowTlsTransport.h3;
    _flowTlsHandshake = n?.flowTlsHandshake ?? 'symbolic';
    _flowTlsUdpEnabled = n?.flowTlsUdpEnabled ?? true;
    _insecure = n?.insecure ?? false;
    _disableMtuDiscovery = n?.disableMtuDiscovery ?? false;
    _hy1Protocol = n?.hy1Protocol ?? 'udp';

    _nameCtrl = TextEditingController(text: n?.name ?? '');
    _serverCtrl = TextEditingController(text: n?.server ?? '');
    _portCtrl = TextEditingController(text: (n?.port ?? 8443).toString());
    _passwordCtrl = TextEditingController(text: n?.password ?? '');
    _uuidCtrl = TextEditingController(text: n?.uuid ?? '');
    _sniCtrl = TextEditingController(text: n?.sni ?? '');
    _alpnCtrl = TextEditingController(text: (n?.alpn ?? const []).join(','));
    _upMbpsCtrl = TextEditingController(text: (n?.upMbps ?? 50).toString());
    _downMbpsCtrl = TextEditingController(text: (n?.downMbps ?? 200).toString());
    _obfsCtrl = TextEditingController(text: n?.obfs ?? '');
    _isnMarkCtrl =
        TextEditingController(text: n?.flowTlsIsnMark?.toString() ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _serverCtrl.dispose();
    _portCtrl.dispose();
    _passwordCtrl.dispose();
    _uuidCtrl.dispose();
    _sniCtrl.dispose();
    _alpnCtrl.dispose();
    _upMbpsCtrl.dispose();
    _downMbpsCtrl.dispose();
    _obfsCtrl.dispose();
    _isnMarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final server = _serverCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim());
    if (server.isEmpty || port == null || port <= 0 || port > 65535) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写合法的服务器地址与端口 (1-65535)')),
      );
      return;
    }

    final node = ProxyNode(
      id: widget.initialNode?.id ??
          'node_${DateTime.now().microsecondsSinceEpoch}',
      groupId: widget.initialNode?.groupId ?? widget.defaultGroupId,
      name: _nameCtrl.text.trim().isEmpty
          ? '${_protocol.displayName}-$server'
          : _nameCtrl.text.trim(),
      protocol: _protocol,
      server: server,
      port: port,
      password: _passwordCtrl.text.trim(),
      uuid: _uuidCtrl.text.trim(),
      sni: _sniCtrl.text.trim(),
      insecure: _insecure,
      alpn: _alpnCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      flowTlsTransport: _flowTlsTransport,
      flowTlsHandshake: _flowTlsHandshake,
      flowTlsUdpEnabled: _flowTlsUdpEnabled,
      flowTlsIsnMark: int.tryParse(_isnMarkCtrl.text.trim()),
      upMbps: int.tryParse(_upMbpsCtrl.text.trim()) ?? 50,
      downMbps: int.tryParse(_downMbpsCtrl.text.trim()) ?? 200,
      obfs: _obfsCtrl.text.trim(),
      hy1Protocol: _hy1Protocol,
      disableMtuDiscovery: _disableMtuDiscovery,
      extra: widget.initialNode?.extra ?? const {},
    );

    await widget.controller.upsertNode(node);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showTcptlsWarn = _protocol == ProxyProtocol.flowtls &&
        _flowTlsTransport == FlowTlsTransport.tcptls &&
        !PlatformCapabilities.supportsFlowTlsFakeTcp;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialNode == null ? '新建节点' : '编辑节点'),
        actions: [
          FilledButton(
            onPressed: _save,
            child: const Text('保存'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<ProxyProtocol>(
            value: _protocol,
            decoration: const InputDecoration(labelText: '协议类型'),
            items: ProxyProtocol.values
                .map((p) => DropdownMenuItem(
                      value: p,
                      child: Text(p.displayName),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _protocol = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: '节点名称'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _serverCtrl,
                  decoration: const InputDecoration(labelText: '服务器地址'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _portCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '端口'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_protocol == ProxyProtocol.vless ||
              _protocol == ProxyProtocol.vmess ||
              _protocol == ProxyProtocol.tuic) ...[
            TextField(
              controller: _uuidCtrl,
              decoration: const InputDecoration(labelText: 'UUID'),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _passwordCtrl,
            decoration: InputDecoration(
              labelText: _protocol == ProxyProtocol.hysteria
                  ? '认证密钥 (auth_str)'
                  : '密码 / 凭据',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sniCtrl,
            decoration: const InputDecoration(labelText: 'SNI / 伪装域名'),
          ),

          // ── FlowTLS 专属配置区 ──
          if (_protocol == ProxyProtocol.flowtls) ...[
            const SizedBox(height: 16),
            Text(
              'FlowTLS 传输伪装模式',
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<FlowTlsTransport>(
              segments: FlowTlsTransport.values
                  .map((t) => ButtonSegment(value: t, label: Text(t.value)))
                  .toList(),
              selected: {_flowTlsTransport},
              onSelectionChanged: (set) =>
                  setState(() => _flowTlsTransport = set.first),
            ),
            if (showTcptlsWarn) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '提示：当前平台不支持免 Root 的 tcptls (FakeTCP)，建议切换为 h3 或 udp（FlowTLS 服务端同端口默认三模共存）。',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile(
              title: const Text('启用 UDP 转发'),
              value: _flowTlsUdpEnabled,
              onChanged: (v) => setState(() => _flowTlsUdpEnabled = v),
            ),
            TextField(
              controller: _isnMarkCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '自定义 ISN 标记（留空自动从密码派生）',
              ),
            ),
          ],

          // ── Hysteria v1 (hy1) 专属配置区 ──
          if (_protocol == ProxyProtocol.hysteria) ...[
            const SizedBox(height: 16),
            Text(
              'Hysteria v1 (Hy1) 参数',
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _upMbpsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '上传带宽 (Mbps)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _downMbpsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '下载带宽 (Mbps)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _obfsCtrl,
              decoration: const InputDecoration(labelText: '混淆密钥 (obfs，可选)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _alpnCtrl,
              decoration: const InputDecoration(labelText: 'ALPN（逗号分隔，如 h3）'),
            ),
            SwitchListTile(
              title: const Text('跳过证书校验 (insecure)'),
              value: _insecure,
              onChanged: (v) => setState(() => _insecure = v),
            ),
            SwitchListTile(
              title: const Text('禁用 MTU 探测'),
              value: _disableMtuDiscovery,
              onChanged: (v) => setState(() => _disableMtuDiscovery = v),
            ),
          ],

          // ── 其他协议通用 TLS 开关 ──
          if (_protocol != ProxyProtocol.flowtls &&
              _protocol != ProxyProtocol.hysteria) ...[
            const SizedBox(height: 12),
            SwitchListTile(
              title: const Text('跳过证书校验 (insecure)'),
              value: _insecure,
              onChanged: (v) => setState(() => _insecure = v),
            ),
          ],
        ],
      ),
    );
  }
}
