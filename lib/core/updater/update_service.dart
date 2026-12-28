import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// LkzBox 发布版本信息模型（来自 GitHub Releases luowei729/LkzBox）。
class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.htmlUrl,
    this.downloadUrl,
    this.assetName,
    this.sha256Url,
  });

  final String version;
  final String tagName;
  final String releaseNotes;
  final String htmlUrl;
  final String? downloadUrl;
  final String? assetName;
  final String? sha256Url;
}

/// 自动检测更新服务：默认指向本仓库 https://github.com/luowei729/LkzBox。
class UpdateService {
  static const String repoOwner = 'luowei729';
  static const String repoName = 'LkzBox';
  /// 当前应用版本号：优先由 CI 构建期通过 `--dart-define=LKZBOX_VERSION=tag` 注入，
  /// 确保全平台（Android/Win/macOS/Linux）显示与自动更新比较始终与 git tag 逐字节一致。
  static const String currentVersion = String.fromEnvironment(
    'LKZBOX_VERSION',
    defaultValue: '2.2.28',
  );
  static const String coreVersion = '1.14.4-rev.53';

  static const String latestReleaseApi =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';

  /// 检查是否有新版本；若有则返回 ReleaseInfo，否则返回 null。
  static Future<ReleaseInfo?> checkForUpdate({
    String mirrorPrefix = '',
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final apiUrl = mirrorPrefix.trim().isNotEmpty
          ? '${mirrorPrefix.trim().replaceAll(RegExp(r'/+$'), '')}/$latestReleaseApi'
          : latestReleaseApi;

      final resp = await httpClient.get(
        Uri.parse(apiUrl),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'LkzBox/$currentVersion',
        },
      ).timeout(const Duration(seconds: 12));

      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] ?? '').toString().trim();
      final remoteVer = normalizeVersion(tagName);
      if (remoteVer.isEmpty || !isNewerVersion(remoteVer, currentVersion)) {
        return null;
      }

      final assets = (data['assets'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final matched = matchPlatformAsset(assets);
      String? shaUrl;
      for (final asset in assets) {
        final name = (asset['name'] ?? '').toString();
        if (name.toUpperCase().contains('SHA256SUMS')) {
          shaUrl = asset['browser_download_url']?.toString();
          break;
        }
      }

      return ReleaseInfo(
        version: remoteVer,
        tagName: tagName,
        releaseNotes: (data['body'] ?? '').toString(),
        htmlUrl: (data['html_url'] ??
                'https://github.com/$repoOwner/$repoName/releases')
            .toString(),
        downloadUrl: _applyMirror(
          matched?['browser_download_url']?.toString(),
          mirrorPrefix,
        ),
        assetName: matched?['name']?.toString(),
        sha256Url: _applyMirror(shaUrl, mirrorPrefix),
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// 去除版本号前导 v 字符（例如 v2.1.0 -> 2.1.0）。
  static String normalizeVersion(String raw) {
    return raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
  }

  /// 语义化版本号比较：remote > local 时返回 true。
  static bool isNewerVersion(String remote, String local) {
    final rParts = normalizeVersion(remote)
        .split(RegExp(r'[-+]'))
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final lParts = normalizeVersion(local)
        .split(RegExp(r'[-+]'))
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();

    final maxLen = rParts.length > lParts.length ? rParts.length : lParts.length;
    for (var i = 0; i < maxLen; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final l = i < lParts.length ? lParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }

  /// 按当前运行平台匹配最合适的 LkzBox 安装包资产。
  static Map<String, dynamic>? matchPlatformAsset(
    List<Map<String, dynamic>> assets, {
    String? overrideOs,
  }) {
    String os;
    try {
      os = (overrideOs ?? Platform.operatingSystem).toLowerCase();
    } catch (_) {
      os = 'linux';
    }

    final List<String> preferredPatterns;
    switch (os) {
      case 'windows':
        preferredPatterns = ['windows-amd64-setup.exe', 'windows-amd64.zip', 'windows', '.exe'];
        break;
      case 'macos':
        preferredPatterns = ['macos-arm64.dmg', 'macos', '.dmg'];
        break;
      case 'linux':
        preferredPatterns = ['linux-amd64.appimage', 'linux-amd64.tar.gz', 'linux', '.appimage', '.deb'];
        break;
      case 'android':
        preferredPatterns = ['android-arm64-v8a.apk', 'android', '.apk'];
        break;
      case 'ohos':
        preferredPatterns = ['ohos-arm64.hap', 'ohos', '.hap'];
        break;
      default:
        preferredPatterns = const ['.zip'];
    }

    for (final pattern in preferredPatterns) {
      for (final asset in assets) {
        final name = (asset['name'] ?? '').toString().toLowerCase();
        if (name.contains(pattern)) return asset;
      }
    }
    return null;
  }

  /// 计算本地文件 SHA256，用于安装前完整性校验。
  static Future<String> computeFileSha256(File file) async {
    final bytes = await file.readAsBytes();
    return sha256.convert(bytes).toString();
  }

  static String? _applyMirror(String? url, String mirrorPrefix) {
    if (url == null || url.isEmpty) return url;
    final prefix = mirrorPrefix.trim().replaceAll(RegExp(r'/+$'), '');
    if (prefix.isEmpty) return url;
    return '$prefix/$url';
  }
}
