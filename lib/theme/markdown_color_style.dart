import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 可单独调色的 Markdown 元素。
///
/// 每一项都对应渲染器里的一个颜色字段，浅色/深色各存一个值。
enum MarkdownColorSlot {
  /// 代码块底色（连同代码块标题条一起）。
  codeBackground,

  /// 代码块正文文字色（语法高亮 token 仍按高亮配色走）。
  codeText,

  /// 行内代码底色。
  inlineBackground,

  /// 行内代码文字色。
  inlineText,

  /// 折叠块底色。
  detailsBackground,

  /// 折叠块标题与正文的文字色。
  detailsText,

  /// 折叠块左边展开箭头的颜色。
  detailsChevron,

  /// 表格表头底色。
  tableHeaderBackground,

  /// 表格表体底色。
  tableBodyBackground,

  /// 表格文字色（表头 + 表体）。
  tableText,

  /// 引用块左侧竖线颜色。
  quoteBar,

  /// 引用块正文文字色（`> 示例` 那一行的字），与竖线分开存。
  quoteText,

  /// 分割线颜色。
  rule,

  /// 链接文字色（下划线同色）。
  link,

  /// 提示框底色。
  noticeBackground,

  /// 提示框边框颜色。
  noticeBorder,

  /// 任务清单未勾选时的方框边线颜色。
  taskBorder,
}

/// Markdown 自定义配色。
///
/// 每个槽位都可以为空：空 = 跟随主题默认，不插手渲染。
/// 两套（浅/深）分开存，跟随聊天页当前的亮暗。
@immutable
class MarkdownColorOverrides {
  const MarkdownColorOverrides({
    this.light = const <MarkdownColorSlot, int>{},
    this.dark = const <MarkdownColorSlot, int>{},
  });

  final Map<MarkdownColorSlot, int> light;
  final Map<MarkdownColorSlot, int> dark;

  bool get isEmpty => light.isEmpty && dark.isEmpty;

  /// 某个槽位在某套亮暗下是否被用户显式设过。
  bool hasColor(MarkdownColorSlot slot, {required bool dark}) =>
      (dark ? this.dark : this.light).containsKey(slot);

  int? argbFor(MarkdownColorSlot slot, {required bool dark}) =>
      (dark ? this.dark : this.light)[slot];

  Color? colorFor(MarkdownColorSlot slot, {required bool dark}) {
    final argb = argbFor(slot, dark: dark);
    return argb == null ? null : Color(argb);
  }

  /// 写入/清除某个槽位（[argb] 为 null 表示恢复跟随主题）。
  MarkdownColorOverrides withColor(
    MarkdownColorSlot slot, {
    required bool dark,
    required int? argb,
  }) {
    final next = Map<MarkdownColorSlot, int>.of(
      dark ? this.dark : this.light,
    );
    if (argb == null) {
      next.remove(slot);
    } else {
      next[slot] = argb;
    }
    return dark
        ? MarkdownColorOverrides(light: light, dark: next)
        : MarkdownColorOverrides(light: next, dark: this.dark);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'light': <String, int>{
      for (final entry in light.entries) entry.key.name: entry.value,
    },
    'dark': <String, int>{
      for (final entry in dark.entries) entry.key.name: entry.value,
    },
  };

  static MarkdownColorOverrides? fromJson(Object? raw) {
    if (raw is! Map) return null;
    Map<MarkdownColorSlot, int> read(Object? source) {
      if (source is! Map) return const <MarkdownColorSlot, int>{};
      final names = MarkdownColorSlot.values.asNameMap();
      final out = <MarkdownColorSlot, int>{};
      for (final entry in source.entries) {
        final slot = names[entry.key];
        final value = entry.value;
        if (slot != null && value is int) out[slot] = value;
      }
      return out;
    }

    return MarkdownColorOverrides(
      light: read(raw['light']),
      dark: read(raw['dark']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MarkdownColorOverrides &&
      mapEquals(light, other.light) &&
      mapEquals(dark, other.dark);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      light.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      dark.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}
