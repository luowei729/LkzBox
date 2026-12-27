import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';

/// 实时运行日志页：
/// - 最新日志置顶展示（倒序排列，索引 0 为最新一条），无需每次手动翻到最底；
/// - 默认开启「跟随最新」自动保持在顶部，也可一键暂停跟随方便往上回看历史日志；
/// - 支持一键复制全部日志（按时间正序便于排查）与清空。
class LogScreen extends StatefulWidget {
  const LogScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _followLatest = true;
  int _lastLogCount = 0;

  @override
  void initState() {
    super.initState();
    _lastLogCount = widget.controller.logs.length;
    widget.controller.addListener(_onLogsChanged);
  }

  void _onLogsChanged() {
    final len = widget.controller.logs.length;
    if (_followLatest && len != _lastLogCount && _scrollCtrl.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients && _scrollCtrl.offset > 0) {
          _scrollCtrl.animateTo(
            0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
    _lastLogCount = len;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onLogsChanged);
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('运行日志'),
        actions: [
          IconButton(
            tooltip: _followLatest ? '已开启跟随最新（点击暂停）' : '已暂停跟随（点击开启）',
            icon: Icon(
              _followLatest
                  ? Icons.vertical_align_top_rounded
                  : Icons.pause_circle_outline_rounded,
              color: _followLatest ? scheme.primary : scheme.onSurfaceVariant,
            ),
            onPressed: () {
              setState(() => _followLatest = !_followLatest);
              if (_followLatest && _scrollCtrl.hasClients) {
                _scrollCtrl.animateTo(
                  0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                );
              }
            },
          ),
          IconButton(
            tooltip: '复制全部日志',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: () async {
              final text = widget.controller.logs.join('\n');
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
            onPressed: widget.controller.clearLogs,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final logs = widget.controller.logs;
          if (logs.isEmpty) {
            return const Center(child: Text('暂无运行日志'));
          }
          // 倒序展示：最新日志始终位于最上方第 0 行
          return SelectionArea(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(14),
              itemCount: logs.length,
              itemBuilder: (_, i) {
                final line = logs[logs.length - 1 - i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    line,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
