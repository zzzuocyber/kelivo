import 'package:flutter/material.dart';

import '../core/services/chat/conversation_color_mode.dart';

/// 应用级「亮 / 暗」两套主题的取用入口。
///
/// 由 `main.dart` 在 MaterialApp 内侧注入。对话页要单独切深浅时，从这里
/// 取现成的 [ThemeData] 直接复用 —— 不重新构造配色，也就没有额外开销。
class AppThemeScope extends InheritedWidget {
  const AppThemeScope({
    super.key,
    required this.light,
    required this.dark,
    required super.child,
  });

  final ThemeData light;
  final ThemeData dark;

  static AppThemeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppThemeScope>();

  /// 该模式对应的主题；「跟随 Kelivo」返回 null，表示不覆盖。
  static ThemeData? resolve(
    BuildContext context,
    ConversationColorMode mode,
  ) {
    if (mode.isFollow) return null;
    final scope = maybeOf(context);
    if (scope == null) return null;
    return mode == ConversationColorMode.dark ? scope.dark : scope.light;
  }

  @override
  bool updateShouldNotify(AppThemeScope oldWidget) =>
      light != oldWidget.light || dark != oldWidget.dark;
}
