import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';

/// 实时运行日志页：展示 FlowTLS sing-box 与 LkzBox 调度日志，支持一键复制与清空。
class LogScreen extends StatelessWidget {
  const LogScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('运行日志'),
        actions: [
          IconButton(
            tooltip: '复制全部日志',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: () async {
              final text = controller.logs.join('\n');
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('日志已复制到剪贴板')),
                );
              }
            },
          ),
          IconButton(
            tooltip: '清空日志',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: controller.clearLogs,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final logs = controller.logs;
          if (logs.isEmpty) {
            return const Center(child: Text('暂无运行日志'));
          }
          return SelectionArea(
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: logs.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  logs[i],
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
