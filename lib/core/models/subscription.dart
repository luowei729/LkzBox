/// 订阅分组模型。
/// 支持「本地分组」（isLocal=true，用于手动添加或复制保留的节点）
/// 以及「远程订阅分组」（自动解析 Subscription-Userinfo 流量与到期时间）。
class SubscriptionGroup {
  const SubscriptionGroup({
    required this.id,
    required this.name,
    this.url = '',
    this.isLocal = false,
    this.autoUpdateHours = 24,
    this.lastUpdatedAt,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireTimestamp,
  });

  final String id;
  final String name;
  final String url;
  final bool isLocal;
  final int autoUpdateHours;
  final DateTime? lastUpdatedAt;
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final int? expireTimestamp;

  SubscriptionGroup copyWith({
    String? id,
    String? name,
    String? url,
    bool? isLocal,
    int? autoUpdateHours,
    DateTime? lastUpdatedAt,
    int? uploadBytes,
    int? downloadBytes,
    int? totalBytes,
    int? expireTimestamp,
  }) {
    return SubscriptionGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      isLocal: isLocal ?? this.isLocal,
      autoUpdateHours: autoUpdateHours ?? this.autoUpdateHours,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      uploadBytes: uploadBytes ?? this.uploadBytes,
      downloadBytes: downloadBytes ?? this.downloadBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      expireTimestamp: expireTimestamp ?? this.expireTimestamp,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'isLocal': isLocal,
        'autoUpdateHours': autoUpdateHours,
        if (lastUpdatedAt != null) 'lastUpdatedAt': lastUpdatedAt!.toIso8601String(),
        if (uploadBytes != null) 'uploadBytes': uploadBytes,
        if (downloadBytes != null) 'downloadBytes': downloadBytes,
        if (totalBytes != null) 'totalBytes': totalBytes,
        if (expireTimestamp != null) 'expireTimestamp': expireTimestamp,
      };

  factory SubscriptionGroup.fromJson(Map<String, dynamic> map) {
    return SubscriptionGroup(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '默认分组').toString(),
      url: (map['url'] ?? '').toString(),
      isLocal: map['isLocal'] == true,
      autoUpdateHours: (map['autoUpdateHours'] as num?)?.toInt() ?? 24,
      lastUpdatedAt: map['lastUpdatedAt'] != null
          ? DateTime.tryParse(map['lastUpdatedAt'].toString())
          : null,
      uploadBytes: (map['uploadBytes'] as num?)?.toInt(),
      downloadBytes: (map['downloadBytes'] as num?)?.toInt(),
      totalBytes: (map['totalBytes'] as num?)?.toInt(),
      expireTimestamp: (map['expireTimestamp'] as num?)?.toInt(),
    );
  }
}
