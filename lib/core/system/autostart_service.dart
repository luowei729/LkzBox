import 'dart:io';

/// 桌面端（Windows / macOS / Linux）真实开机自启动管理服务。
class AutoStartService {
  static const String _windowsRunKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String _appName = 'LkzBox';

  static Future<void> setEnabled(bool enabled) async {
    try {
      final exe = Platform.resolvedExecutable;
      if (Platform.isWindows) {
        if (enabled) {
          await Process.run('reg', [
            'add',
            _windowsRunKey,
            '/v',
            _appName,
            '/t',
            'REG_SZ',
            '/d',
            '"$exe"',
            '/f',
          ]);
        } else {
          await Process.run('reg', [
            'delete',
            _windowsRunKey,
            '/v',
            _appName,
            '/f',
          ]);
        }
      } else if (Platform.isLinux) {
        final home = Platform.environment['HOME'] ?? '';
        if (home.isEmpty) return;
        final file = File('$home/.config/autostart/lkzbox.desktop');
        if (enabled) {
          await file.parent.create(recursive: true);
          await file.writeAsString(
            '[Desktop Entry]\n'
            'Type=Application\n'
            'Name=LkzBox\n'
            'Exec="$exe"\n'
            'X-GNOME-Autostart-enabled=true\n',
          );
        } else if (await file.exists()) {
          await file.delete();
        }
      } else if (Platform.isMacOS) {
        final home = Platform.environment['HOME'] ?? '';
        if (home.isEmpty) return;
        final file = File('$home/Library/LaunchAgents/com.lkzbox.app.plist');
        if (enabled) {
          await file.parent.create(recursive: true);
          await file.writeAsString(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
            '<plist version="1.0"><dict>\n'
            '<key>Label</key><string>com.lkzbox.app</string>\n'
            '<key>ProgramArguments</key><array><string>$exe</string></array>\n'
            '<key>RunAtLoad</key><true/>\n'
            '</dict></plist>\n',
          );
        } else if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {}
  }
}
