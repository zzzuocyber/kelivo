import 'package:flutter/material.dart';

/// 局部主题的「还原标记」。
///
/// 包在对话页自己的 [Theme] 内层。正常渲染时它是个透明的 InheritedWidget，
/// 不改变任何颜色；只有当后代弹出浮层时，Flutter 会把调用路径上的
/// InheritedTheme 捕获并塞进浮层里（`InheritedTheme.capture`）—— 这时本类
/// 的 [wrap] 生效，把浮层主题换回传入的全局主题。
///
/// 也就是说：**页面本体按对话主题画，弹出来的一切仍是 Kelivo 全局样子**。
///
/// 单独成文件（不依赖 `conversation_color_mode.dart`），是为了让
/// `app_semantic_colors.dart` 能安全引用它而不引入 chat 服务的依赖。
class AppThemeRestore extends InheritedTheme {
  const AppThemeRestore({
    super.key,
    required this.data,
    required super.child,
  });

  /// 全局（Kelivo 本身）当前生效的主题。
  final ThemeData data;

  /// 当前子树若处在「对话局部主题」里，返回被还原用的全局主题；否则 null。
  ///
  /// 用不建立依赖的查找：调用方只想知道「有没有全局主题可退」，不需要跟着重建。
  static ThemeData? peek(BuildContext context) {
    final widget = context.getInheritedWidgetOfExactType<AppThemeRestore>();
    return widget?.data;
  }

  @override
  Widget wrap(BuildContext context, Widget child) =>
      Theme(data: data, child: child);

  @override
  bool updateShouldNotify(covariant AppThemeRestore oldWidget) =>
      data != oldWidget.data;
}
