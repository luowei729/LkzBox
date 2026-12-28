/// 路由分流模式：对应主页三段式胶囊选择器（规则 / 全局 / 直连）。
enum RoutingMode {
  rule('rule', '规则', '规则分流'),
  global('global', '全局', '全局代理'),
  direct('direct', '直连', '全局直连');

  const RoutingMode(this.value, this.shortLabel, this.fullLabel);

  final String value;
  final String shortLabel;
  final String fullLabel;

  static RoutingMode fromString(String? raw) {
    switch (raw) {
      case 'global':
        return RoutingMode.global;
      case 'direct':
        return RoutingMode.direct;
      case 'rule':
      default:
        return RoutingMode.rule;
    }
  }
}

/// 主题模式设置。
enum AppThemePreference {
  system('system', '跟随系统'),
  dark('dark', '深色'),
  light('light', '浅色');

  const AppThemePreference(this.value, this.label);
  final String value;
  final String label;

  static AppThemePreference fromString(String? raw) {
    switch (raw) {
      case 'dark':
        return AppThemePreference.dark;
      case 'light':
        return AppThemePreference.light;
      default:
        return AppThemePreference.system;
    }
  }
}

/// 全局应用设置，完整保留原 AeroBox 设置页的全部开关与参数，并新增自动更新与桌面端选项。
class AppSettings {
  const AppSettings({
    this.routingMode = RoutingMode.rule,
    this.perAppProxyEnabled = false,
    this.perAppPackages = const [],
    this.dynamicColor = true,
    this.themeMode = AppThemePreference.dark,
    this.localeCode = 'system',
    this.remoteDns = 'https://1.1.1.1/dns-query',
    this.directDns = 'udp://223.5.5.5',
    this.logLevel = 'info',
    this.socksInboundEnabled = false,
    this.socksInboundPort = 2080,
    this.httpInboundEnabled = false,
    this.httpInboundPort = 2081,
    this.allowLan = false,
    this.autoConnectOnBoot = false,
    this.ipv6Enabled = false,
    this.autoReconnect = true,
    this.systemProxyEnabled = false,
    this.tunModeEnabled = true,
    this.autoCheckUpdate = true,
    this.updateMirrorPrefix = '',
    this.bypassChinaMainland = true,
    this.directDomains = const [],
    this.proxyDomains = const [],
    this.blockDomains = const [],
    this.selectedNodeId,
  });

  final RoutingMode routingMode;
  final bool perAppProxyEnabled;
  final List<String> perAppPackages;
  final bool dynamicColor;
  final AppThemePreference themeMode;
  final String localeCode;
  final String remoteDns;
  final String directDns;
  final String logLevel;
  final bool socksInboundEnabled;
  final int socksInboundPort;
  final bool httpInboundEnabled;
  final int httpInboundPort;
  final bool allowLan;
  final bool autoConnectOnBoot;
  final bool ipv6Enabled;
  final bool autoReconnect;
  final bool systemProxyEnabled;
  final bool tunModeEnabled;
  final bool autoCheckUpdate;
  final String updateMirrorPrefix;
  final bool bypassChinaMainland;
  final List<String> directDomains;
  final List<String> proxyDomains;
  final List<String> blockDomains;
  final String? selectedNodeId;

  AppSettings copyWith({
    RoutingMode? routingMode,
    bool? perAppProxyEnabled,
    List<String>? perAppPackages,
    bool? dynamicColor,
    AppThemePreference? themeMode,
    String? localeCode,
    String? remoteDns,
    String? directDns,
    String? logLevel,
    bool? socksInboundEnabled,
    int? socksInboundPort,
    bool? httpInboundEnabled,
    int? httpInboundPort,
    bool? allowLan,
    bool? autoConnectOnBoot,
    bool? ipv6Enabled,
    bool? autoReconnect,
    bool? systemProxyEnabled,
    bool? tunModeEnabled,
    bool? autoCheckUpdate,
    String? updateMirrorPrefix,
    bool? bypassChinaMainland,
    List<String>? directDomains,
    List<String>? proxyDomains,
    List<String>? blockDomains,
    String? selectedNodeId,
  }) {
    return AppSettings(
      routingMode: routingMode ?? this.routingMode,
      perAppProxyEnabled: perAppProxyEnabled ?? this.perAppProxyEnabled,
      perAppPackages: perAppPackages ?? this.perAppPackages,
      dynamicColor: dynamicColor ?? this.dynamicColor,
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      remoteDns: remoteDns ?? this.remoteDns,
      directDns: directDns ?? this.directDns,
      logLevel: logLevel ?? this.logLevel,
      socksInboundEnabled: socksInboundEnabled ?? this.socksInboundEnabled,
      socksInboundPort: socksInboundPort ?? this.socksInboundPort,
      httpInboundEnabled: httpInboundEnabled ?? this.httpInboundEnabled,
      httpInboundPort: httpInboundPort ?? this.httpInboundPort,
      allowLan: allowLan ?? this.allowLan,
      autoConnectOnBoot: autoConnectOnBoot ?? this.autoConnectOnBoot,
      ipv6Enabled: ipv6Enabled ?? this.ipv6Enabled,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      systemProxyEnabled: systemProxyEnabled ?? this.systemProxyEnabled,
      tunModeEnabled: tunModeEnabled ?? this.tunModeEnabled,
      autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
      updateMirrorPrefix: updateMirrorPrefix ?? this.updateMirrorPrefix,
      bypassChinaMainland: bypassChinaMainland ?? this.bypassChinaMainland,
      directDomains: directDomains ?? this.directDomains,
      proxyDomains: proxyDomains ?? this.proxyDomains,
      blockDomains: blockDomains ?? this.blockDomains,
      selectedNodeId: selectedNodeId ?? this.selectedNodeId,
    );
  }

  Map<String, dynamic> toJson() => {
        'routingMode': routingMode.value,
        'perAppProxyEnabled': perAppProxyEnabled,
        'perAppPackages': perAppPackages,
        'dynamicColor': dynamicColor,
        'themeMode': themeMode.value,
        'localeCode': localeCode,
        'remoteDns': remoteDns,
        'directDns': directDns,
        'logLevel': logLevel,
        'socksInboundEnabled': socksInboundEnabled,
        'socksInboundPort': socksInboundPort,
        'httpInboundEnabled': httpInboundEnabled,
        'httpInboundPort': httpInboundPort,
        'allowLan': allowLan,
        'autoConnectOnBoot': autoConnectOnBoot,
        'ipv6Enabled': ipv6Enabled,
        'autoReconnect': autoReconnect,
        'systemProxyEnabled': systemProxyEnabled,
        'tunModeEnabled': tunModeEnabled,
        'autoCheckUpdate': autoCheckUpdate,
        'updateMirrorPrefix': updateMirrorPrefix,
        'bypassChinaMainland': bypassChinaMainland,
        'directDomains': directDomains,
        'proxyDomains': proxyDomains,
        'blockDomains': blockDomains,
        if (selectedNodeId != null) 'selectedNodeId': selectedNodeId,
      };

  factory AppSettings.fromJson(Map<String, dynamic> map) {
    return AppSettings(
      routingMode: RoutingMode.fromString(map['routingMode']?.toString()),
      perAppProxyEnabled: map['perAppProxyEnabled'] == true,
      perAppPackages:
          (map['perAppPackages'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      dynamicColor: map['dynamicColor'] != false,
      themeMode: AppThemePreference.fromString(map['themeMode']?.toString()),
      localeCode: (map['localeCode'] ?? 'system').toString(),
      remoteDns: (map['remoteDns'] ?? 'https://1.1.1.1/dns-query').toString(),
      directDns: (map['directDns'] ?? 'udp://223.5.5.5').toString(),
      logLevel: (map['logLevel'] ?? 'info').toString(),
      socksInboundEnabled: map['socksInboundEnabled'] == true,
      socksInboundPort: (map['socksInboundPort'] as num?)?.toInt() ?? 2080,
      httpInboundEnabled: map['httpInboundEnabled'] == true,
      httpInboundPort: (map['httpInboundPort'] as num?)?.toInt() ?? 2081,
      allowLan: map['allowLan'] == true,
      autoConnectOnBoot: map['autoConnectOnBoot'] == true,
      ipv6Enabled: map['ipv6Enabled'] == true,
      autoReconnect: map['autoReconnect'] != false,
      systemProxyEnabled: map['systemProxyEnabled'] == true,
      tunModeEnabled: map['tunModeEnabled'] != false,
      autoCheckUpdate: map['autoCheckUpdate'] != false,
      updateMirrorPrefix: (map['updateMirrorPrefix'] ?? '').toString(),
      bypassChinaMainland: map['bypassChinaMainland'] != false,
      directDomains: (map['directDomains'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      proxyDomains: (map['proxyDomains'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      blockDomains: (map['blockDomains'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      selectedNodeId: map['selectedNodeId']?.toString(),
    );
  }
}
