import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../app/strings.dart';

/// 实时运行日志页：
/// - 最新日志置顶展示（倒序排列，索引 0 为最新一条），无需每次手动翻到最底；
/// - 默认开启「跟随最新」自动保持在顶部，也可一键暂停跟随方便回看历史；
/// - 支持手动切换「前端展示级别筛选（全部 / DEBUG / INFO / WARN / ERROR）」与「sing-box 核心输出级别」；
/// - 支持一键复制全部日志与清空。
class LogScreen extends StatefulWidget {
  const LogScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _followLatest = true;
  int _lastLogSeq = 0;
  String _filterLevel = 'all';

  static const List<String> _coreLevels = ['debug', 'info', 'warn', 'error'];

  @override
  void initState() {
    super.initState();
    _lastLogSeq = widget.controller.logSequence;
    widget.controller.addListener(_onLogsChanged);
  }

  void _onLogsChanged() {
    final seq = widget.controller.logSequence;
    if (_followLatest && seq != _lastLogSeq && _scrollCtrl.hasClients) {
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
    _lastLogSeq = seq;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onLogsChanged);
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool _matchesFilter(String line) {
    if (_filterLevel == 'all') return true;
    final upper = line.toUpperCase();
    switch (_filterLevel) {
      case 'error':
        return upper.contains('ERROR') ||
            upper.contains('FATAL') ||
            upper.contains('[ERR]') ||
            upper.contains('失败') ||
            upper.contains('EXCEPTION');
      case 'warn':
        return upper.contains('WARN') ||
            upper.contains('ERROR') ||
            upper.contains('FATAL') ||
            upper.contains('[ERR]');
      case 'info':
        return upper.contains('INFO') ||
            upper.contains('[LKZBOX]') ||
            upper.contains('[VPN]') ||
            upper.contains('[测速]') ||
            upper.contains('WARN') ||
            upper.contains('ERROR');
      case 'debug':
        return upper.contains('DEBUG');
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final coreLevel = widget.controller.settings.logLevel;
        final allLogs = widget.controller.logs;
        final filtered = allLogs.where(_matchesFilter).toList(growable: false);

        return Scaffold(
          appBar: AppBar(
            title: Text(LkzStrings.t(context, '运行日志', '執行日誌', 'Runtime Logs')),
            actions: [
              PopupMenuButton<String>(
                tooltip: LkzStrings.t(
                  context,
                  '切换核心输出日志级别',
                  '切換核心輸出日誌級別',
                  'Core log level',
                ),
                initialValue: coreLevel,
                onSelected: (level) async {
                  await widget.controller.updateSettings(
                    widget.controller.settings.copyWith(logLevel: level),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          LkzStrings.t(
                            context,
                            '核心日志级别已设为 ${level.toUpperCase()}',
                            '核心日誌級別已設為 ${level.toUpperCase()}',
                            'Core log level set to ${level.toUpperCase()}',
                          ),
                        ),
                      ),
                    );
                  }
                },
                itemBuilder: (_) => _coreLevels
                    .map(
                      (lv) => PopupMenuItem<String>(
                        value: lv,
                        child: Row(
                          children: [
                            Expanded(child: Text(lv.toUpperCase())),
                            if (lv == coreLevel)
                              const Icon(Icons.check_rounded, size: 18),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        coreLevel.toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                      Icon(Icons.arrow_drop_down_rounded,
                          size: 18, color: scheme.primary),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: _followLatest
                    ? LkzStrings.t(context, '已开启跟随最新', '已開啟跟隨最新', 'Following latest')
                    : LkzStrings.t(context, '已暂停跟随', '已暫停跟隨', 'Follow paused'),
                icon: Icon(
                  _followLatest
                      ? Icons.vertical_align_top_rounded
                      : Icons.pause_circle_outline_rounded,
                  color:
                      _followLatest ? scheme.primary : scheme.onSurfaceVariant,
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
                tooltip: LkzStrings.t(context, '复制日志', '複製日誌', 'Copy logs'),
                icon: const Icon(Icons.copy_all_rounded),
                onPressed: () async {
                  final text = filtered.join('\n');
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          LkzStrings.t(
                            context,
                            '已复制 ${filtered.length} 条日志到剪贴板',
                            '已複製 ${filtered.length} 條日誌到剪貼簿',
                            'Copied ${filtered.length} log lines',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
              IconButton(
                tooltip: LkzStrings.t(context, '清空日志', '清空日誌', 'Clear logs'),
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: widget.controller.clearLogs,
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                // ── 顶部日志级别快捷筛选条 ──
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                  child: Row(
                    children: [
                      for (final item in [
                        ('all', LkzStrings.t(context, '全部', '全部', 'ALL')),
                        ('debug', 'DEBUG'),
                        ('info', 'INFO'),
                        ('warn', 'WARN+'),
                        ('error', 'ERROR'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                          selected: _filterLevel == item.$1,
                          onSelected: (_) =>
                              setState(() => _filterLevel = item.$1),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            LkzStrings.t(
                              context,
                              '当前筛选条件下暂无日志',
                              '目前篩選條件下暫無日誌',
                              'No logs for selected level',
                            ),
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        )
                      : SelectionArea(
                          child: ListView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final line = filtered[filtered.length - 1 - i];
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
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
