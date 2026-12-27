import 'dart:io';

/// 跨平台桌面系统代理控制器（Windows / macOS / Linux）。
/// 开启后将系统 HTTP/HTTPS 代理指向 LkzBox 本地入站端口；关闭或应用退出时务必清理，防止断网。
class SystemProxyService {
  static const String _windowsRegKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  /// 开启系统代理（默认指向 `127.0.0.1:<httpPort>`）。
  static Future<void> enable({
    String host = '127.0.0.1',
    required int httpPort,
    int? socksPort,
  }) async {
    try {
      if (Platform.isWindows) {
        await Process.run('reg', [
          'add',
          _windowsRegKey,
          '/v',
          'ProxyEnable',
          '/t',
          'REG_DWORD',
          '/d',
          '1',
          '/f',
        ]);
        await Process.run('reg', [
          'add',
          _windowsRegKey,
          '/v',
          'ProxyServer',
          '/t',
          'REG_SZ',
          '/d',
          '$host:$httpPort',
          '/f',
        ]);
        await Process.run('reg', [
          'add',
          _windowsRegKey,
          '/v',
          'ProxyOverride',
          '/t',
          'REG_SZ',
          '/d',
          'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;192.168.*;<local>',
          '/f',
        ]);
        await _notifyWindowsProxyChanged();
      } else if (Platform.isMacOS) {
        final services = await _macNetworkServices();
        for (final svc in services) {
          await Process.run(
              'networksetup', ['-setwebproxy', svc, host, '$httpPort']);
          await Process.run(
              'networksetup', ['-setsecurewebproxy', svc, host, '$httpPort']);
          await Process.run('networksetup', ['-setwebproxystate', svc, 'on']);
          await Process.run(
              'networksetup', ['-setsecurewebproxystate', svc, 'on']);
          if (socksPort != null) {
            await Process.run('networksetup',
                ['-setsocksfirewallproxy', svc, host, '$socksPort']);
            await Process.run(
                'networksetup', ['-setsocksfirewallproxystate', svc, 'on']);
          }
        }
      } else if (Platform.isLinux) {
        await Process.run('gsettings',
            ['set', 'org.gnome.system.proxy', 'mode', 'manual']);
        await Process.run('gsettings',
            ['set', 'org.gnome.system.proxy.http', 'host', host]);
        await Process.run('gsettings',
            ['set', 'org.gnome.system.proxy.http', 'port', '$httpPort']);
        await Process.run('gsettings',
            ['set', 'org.gnome.system.proxy.https', 'host', host]);
        await Process.run('gsettings',
            ['set', 'org.gnome.system.proxy.https', 'port', '$httpPort']);
      }
    } catch (_) {
      // 某些精简桌面环境可能缺少 gsettings/networksetup，不阻断主流程
    }
  }

  /// 关闭系统代理（恢复直连）。
  static Future<void> disable() async {
    try {
      if (Platform.isWindows) {
        await Process.run('reg', [
          'add',
          _windowsRegKey,
          '/v',
          'ProxyEnable',
          '/t',
          'REG_DWORD',
          '/d',
          '0',
          '/f',
        ]);
        await _notifyWindowsProxyChanged();
      } else if (Platform.isMacOS) {
        final services = await _macNetworkServices();
        for (final svc in services) {
          await Process.run('networksetup', ['-setwebproxystate', svc, 'off']);
          await Process.run(
              'networksetup', ['-setsecurewebproxystate', svc, 'off']);
          await Process.run(
              'networksetup', ['-setsocksfirewallproxystate', svc, 'off']);
        }
      } else if (Platform.isLinux) {
        await Process.run(
            'gsettings', ['set', 'org.gnome.system.proxy', 'mode', 'none']);
      }
    } catch (_) {}
  }

  /// 通知 Windows WinINet 立即生效代理变更，无需重启浏览器。
  static Future<void> _notifyWindowsProxyChanged() async {
    const ps = r'''
$sig = '[DllImport("wininet.dll", SetLastError=true)] public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);'
$type = Add-Type -MemberDefinition $sig -Name WinInet -Namespace LkzBox -PassThru
$type::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0) | Out-Null
$type::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0) | Out-Null
''';
    await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-Command',
      ps,
    ]);
  }

  static Future<List<String>> _macNetworkServices() async {
    final res = await Process.run('networksetup', ['-listallnetworkservices']);
    if (res.exitCode != 0) return const [];
    return res.stdout
        .toString()
        .split('\n')
        .map((e) => e.trim())
        .where((e) =>
            e.isNotEmpty &&
            !e.startsWith('An asterisk') &&
            !e.startsWith('*'))
        .toList();
  }
}
