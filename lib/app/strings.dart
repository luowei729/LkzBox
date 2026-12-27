import 'package:flutter/material.dart';

/// 轻量多语言字典（支持简体中文 / 繁體中文 / English），切换语言后立即生效。
class LkzStrings {
  static bool _isEn(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'en';

  static bool _isTw(BuildContext context) {
    final l = Localizations.localeOf(context);
    return l.languageCode == 'zh' &&
        (l.countryCode == 'TW' || l.countryCode == 'HK' || l.scriptCode == 'Hant');
  }

  static String t(BuildContext context, String zhCn, String zhTw, String en) {
    if (_isEn(context)) return en;
    if (_isTw(context)) return zhTw;
    return zhCn;
  }
}
