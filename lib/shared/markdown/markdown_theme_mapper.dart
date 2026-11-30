import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:markstream/markstream.dart';
import 'package:Kelivo/features/chat/widgets/frosted/chat_frosted_backdrop.dart';
import 'package:Kelivo/shared/widgets/export_capture_scope.dart';
import 'markdown_surface_scope.dart';
import 'package:Kelivo/core/providers/settings_provider.dart';
import 'package:Kelivo/theme/app_font_weights.dart';
import 'package:Kelivo/theme/custom_theme.dart' show buildCustomThemePalette;
import 'package:Kelivo/theme/palettes.dart' show ThemePalettes;
import 'package:Kelivo/theme/surface_ladder.dart' show atTone, surfaceTone;
import 'package:Kelivo/theme/theme_factory.dart'
    show buildLightThemeForScheme, getPlatformFontFallback;

/// 夜间模式下的「白底卡片」补丁
/// ---------------------------------------------------------------------------
/// 目标：夜间模式下，行内代码、代码块、表格、折叠块这四类元素改用时用的
/// 浅色配色（白底深字），其余内容（正文、标题、列表、任务框、链接、代码高亮
/// 以外的语法色）保持夜间不变。
///
/// 例外：引用块竖线、分割线、链接、提示框、任务框边线在夜间这套里按「白字白线」
/// 或夜间强调色算，落在浅色气泡上看不见或发灰，所以气泡是浅底时改用浅色主题
/// 对应的颜色（009、010）。
///
/// 做法：用 App 自己的浅色主题配色再算一套 Markstream 主题，只从里面挑出
/// 这四类元素的配色（外加卡片内部工具条用到的 chrome），覆盖到夜间主题上；
/// 夜间主题的正文、气泡底色等原样保留。
///
/// 要退回原样：把这份文件删掉，换回上游仓库里的同名文件即可。
MarkstreamTheme mapMarkdownTheme(
  BuildContext context,
  SettingsProvider settings,
  TextStyle? baseStyle,
) {
  final scheme = Theme.of(context).colorScheme;
  final family = settings.appFontFamily;
  final body =
      (baseStyle ?? Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
          .copyWith(
            fontFamily: family == null || family.isEmpty
                ? baseStyle?.fontFamily
                : family,
            fontFamilyFallback:
                baseStyle?.fontFamilyFallback ?? getPlatformFontFallback(),
            fontSize: baseStyle?.fontSize ?? 15.5,
            height: baseStyle?.height ?? 1.55,
            letterSpacing:
                baseStyle?.letterSpacing ??
                (Localizations.localeOf(context).languageCode == 'zh'
                    ? 0
                    : .05),
            color: DefaultTextStyle.of(context).style.color ?? scheme.onSurface,
          );
  final desktop =
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows;
  final backdrop = resolveMarkdownBackdrop(context, settings);
  final exporting = ExportCaptureScope.of(context);
  final surface = MarkdownSurfaceScope.maybeOf(context);
  final customBackground = exporting ? null : surface?.customBackground;
  final maskStrength = backdrop == MarkstreamBackdrop.plain
      ? 1.0
      : settings.chatBackgroundMaskStrength;
  final codeFontFamily = (settings.codeFontFamily?.isNotEmpty ?? false)
      ? settings.codeFontFamily!
      : 'monospace';

  /// 用给定配色算一套完整的 Markdown 主题（含旧版样式开关）。
  MarkstreamTheme assemble(ColorScheme raw) {
    // 旧版渲染器在只有行内代码的那一段留的是一行空正文，行高 1.15。
    final legacyCodeSpacing =
        (MediaQuery.textScalerOf(context).scale(body.fontSize!) * 1.15)
            .roundToDouble();
    var resolved = raw;
    if (backdrop != MarkstreamBackdrop.plain && customBackground != null) {
      // Fixed syntax colors need a near-dark or near-light block surface, even
      // over arbitrary wallpaper. Retain the bubble's hue, but always follow
      // the app's brightness rather than inferring it from the bubble color.
      final tone = surfaceTone(customBackground);
      final isDark = resolved.brightness == Brightness.dark;
      final blockTone = isDark
          ? tone.clamp(0.0, 5.0)
          : tone.clamp(98.0, 100.0);
      resolved = resolved.copyWith(
        surface: blockTone == tone
            ? customBackground
            : atTone(customBackground, blockTone),
        onSurface: isDark ? Colors.white : Colors.black,
      );
    }
    var theme = MarkstreamTheme.fromColorScheme(
      resolved,
      backdrop: backdrop,
      maskStrength: maskStrength,
      // Fixed syntax colors need an opaque surface over arbitrary custom
      // bubbles, including diagram source tabs that use the shared palette.
      blockBackgroundColor: customBackground == null || backdrop == MarkstreamBackdrop.plain
          ? null
          : resolved.surface,
      bodyStyle: body,
      desktop: desktop,
      codeFontFamily: codeFontFamily,
      fontWeightResolver: AppFontWeights.normalize,
    );
    if (settings.useLegacyCodeBlockStyle) {
      theme = theme.copyWith(
        code: _legacyCodeBlockTheme(
          theme,
          resolved,
          adjacentSpacing: legacyCodeSpacing,
          customSurface: customBackground != null,
          exporting: exporting,
        ),
      );
    }
    if (settings.useLegacyDetailsBlockStyle) {
      theme = theme.copyWith(
        details: _legacyDetailsBlockTheme(
          theme,
          resolved,
          surface?.backgroundColor,
        ),
      );
    }
    if (settings.useLegacyInlineCodeStyle) {
      theme = _applyLegacyInlineCode(
        theme,
        bubbleFill: surface?.backgroundColor,
        paragraphSpacing: legacyCodeSpacing,
      );
    }
    return theme;
  }

  final theme = assemble(scheme);
  if (scheme.brightness != Brightness.dark) return theme;

  // 夜间：把四类块级元素换成浅色主题里的那一份。
  final light = assemble(_lightSchemeFor(settings));
  final resolved = theme.copyWith(
    // 让代码语法高亮走浅色那套配色，否则夜间的高饱和浅色 token 落在白底上看不清。
    brightness: Brightness.light,
    // 卡片内部的工具条（代码块头、表格工具条、折叠块箭头）都要跟着卡片变深。
    chrome: light.chrome,
    inlineCode: light.inlineCode,
    keyboard: light.keyboard,
    code: light.code,
    table: light.table,
    details: light.details,
    // 折叠块展开后的正文用的是 ink2，必须跟着换深，否则白底白字。
    colors: theme.colors.copyWith(ink2: light.colors.ink2),
  );

  // 下面这几样在夜间这套里是按「白字白线」或夜间强调色算出来的，落在浅色气泡上
  // 不是隐身就是发灰。只有气泡本身是浅底（正文用深色字）时才换成浅色模式那份，
  // 深底气泡保持夜间原样。
  final proseInk = resolved.body.color ?? scheme.onSurface;
  if (proseInk.computeLuminance() >= 0.5) return resolved;
  return resolved.copyWith(
    // 引用块的竖线。
    quote: resolved.quote.copyWith(barColor: light.quote.barColor),
    // 分割线。
    ruleColor: light.ruleColor,
    // 链接：颜色与下划线整份用浅色的。
    link: light.link,
    // 提示框：备注走 accent，提示走 tip，警告走 warning，谨慎与危险走 danger，
    // 重要走 important。背景与边框是这几个色按透明度算出来的，换色即可。
    colors: resolved.colors.copyWith(
      accent: light.colors.accent,
      tip: light.colors.tip,
      warning: light.colors.warning,
      danger: light.colors.danger,
      important: light.colors.important,
    ),
    // 任务清单没勾上时那个方框的边线。
    task: resolved.task.copyWith(borderColor: light.task.borderColor),
  );
}

/// 取 App 当前的浅色配色（和白天模式用的是同一份），按设置缓存。
ColorScheme? _lightSchemeCache;
String? _lightSchemeKey;

ColorScheme _lightSchemeFor(SettingsProvider settings) {
  final key =
      '${settings.themePaletteId}|${settings.selectedCustomThemeId}|'
      '${settings.usePureBackground}|${settings.useLayeredSurfaces}';
  final cached = _lightSchemeCache;
  if (cached != null && _lightSchemeKey == key) return cached;
  final custom = settings.selectedCustomTheme;
  final palette =
      settings.themePaletteId == ThemePalettes.customPaletteId && custom != null
      ? buildCustomThemePalette(custom)
      : ThemePalettes.byId(settings.themePaletteId);
  final scheme = buildLightThemeForScheme(
    palette.light,
    pureBackground: settings.usePureBackground,
    layeredSurfaces: settings.useLayeredSurfaces,
  ).colorScheme;
  _lightSchemeKey = key;
  _lightSchemeCache = scheme;
  return scheme;
}

MarkstreamTheme _applyLegacyInlineCode(
  MarkstreamTheme theme, {
  required Color? bubbleFill,
  required double paragraphSpacing,
}) {
  final translucent =
      theme.backdrop == MarkstreamBackdrop.wallpaper ||
      theme.backdrop == MarkstreamBackdrop.frostedBubble;
  // 001：气泡上是背景图或毛玻璃时用主题的块底色，纯色气泡沿用原来的白 12 / 灰。
  final inlineFill = translucent
      ? theme.colors.fillBlock
      : theme.brightness == Brightness.dark
      ? Colors.white12
      : const Color(0x66F1F3F5);
  return theme.copyWith(
    inlineCode: theme.inlineCode.copyWith(
      text: theme.inlineCode.text.copyWith(
        fontSize: 13,
        height: 1.4,
        leadingDistribution: TextLeadingDistribution.proportional,
        color: theme.colors.ink,
      ),
      // 上游：按对比度判断行内代码该不该继承正文色，浅底深字时更稳。
      inheritBodyColor: _legacyInlineUsesBodyColor(theme, inlineFill, bubbleFill),
      alignToLineMiddle: true,
      paragraphSpacing: paragraphSpacing,
      // The old Container inset the content by the 1 dp border too.
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      backgroundColor: inlineFill,
      // 001：描边跟主题走，夜间浅色气泡上也看得见。
      borderColor: theme.colors.border,
    ),
  );
}

bool _legacyInlineUsesBodyColor(
  MarkstreamTheme theme,
  Color inlineFill,
  Color? bubbleFill,
) {
  final bodyInk = theme.body.color;
  final blockInk = theme.colors.ink;
  if (bodyInk == null || bodyInk == blockInk) return false;
  final overWallpaper =
      theme.backdrop == MarkstreamBackdrop.wallpaper ||
      theme.backdrop == MarkstreamBackdrop.frostedBubble;
  // A plain export may omit the wallpaper its body text color was chosen for.
  if (!overWallpaper && (bubbleFill == null || bubbleFill.a == 0)) return false;

  final fill = Color.alphaBlend(inlineFill, bubbleFill ?? Colors.transparent);
  final darkest = Color.alphaBlend(fill, Colors.black);
  final lightest = fill.a < 1 ? Color.alphaBlend(fill, Colors.white) : darkest;
  final low = darkest.computeLuminance() + .05;
  final high = lightest.computeLuminance() + .05;
  double ratio(double a, double b) => a >= b ? a / b : b / a;

  ({double minimum, double bestEndpoint}) contrast(Color ink) {
    final inkLow = Color.alphaBlend(ink, darkest).computeLuminance() + .05;
    final inkHigh = ink.a == 1 || lightest == darkest
        ? inkLow
        : Color.alphaBlend(ink, lightest).computeLuminance() + .05;
    // Overlapping ink and surface luminance ranges can have contrast 1:1.
    final minimum = math.max(1.0, math.max(inkLow / high, low / inkHigh));
    return (
      minimum: minimum,
      bestEndpoint: math.max(ratio(inkLow, low), ratio(inkHigh, high)),
    );
  }

  const readable = 4.5;
  final body = contrast(bodyInk);
  if (body.minimum >= readable) return true;
  final block = contrast(blockInk);
  if (block.minimum >= readable) return false;
  // Plain Markdown can sit on a card with its own canvas. Keep the existing
  // theme ink when a translucent bubble cannot establish a readable body ink.
  if (!overWallpaper && fill.a < 1) return false;
  // If neither ink covers the entire wallpaper range, prefer the user's
  // color when it can work against the wallpaper they chose.
  if (body.bestEndpoint >= readable) return true;
  if (block.bestEndpoint >= readable) return false;
  return body.minimum >= block.minimum;
}

CodeBlockTheme _legacyCodeBlockTheme(
  MarkstreamTheme theme,
  ColorScheme scheme, {
  required double adjacentSpacing,
  required bool customSurface,
  required bool exporting,
}) {
  final dark = theme.brightness == Brightness.dark;
  final outline = scheme.outlineVariant;
  final border = outline == Colors.black || outline == Colors.white
      ? Color.alphaBlend(
          scheme.onSurfaceVariant.withValues(alpha: dark ? .32 : .24),
          scheme.surface,
        )
      : outline;
  // Custom chat colors still need the paired block surface/ink resolved above.
  // Other surfaces retain the original theme-container colors and 80% fill.
  final fillAlpha = exporting ? 1.0 : .8;
  final backdropTint = !exporting && theme.backdrop != MarkstreamBackdrop.plain;
  return theme.code.copyWith(
    text: theme.code.text.copyWith(fontSize: 13, height: 1.5),
    margin: const EdgeInsets.symmetric(vertical: 6),
    adjacentSpacing: adjacentSpacing,
    bodyPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    titlePadding: EdgeInsets.zero,
    actionSpacing: 16,
    radius: 16,
    backgroundColor: customSurface
        ? theme.code.backgroundColor
        : scheme.surfaceContainer.withValues(alpha: fillAlpha),
    borderColor: customSurface ? theme.colors.border : border,
    chrome: theme.code.chrome.copyWith(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      // The code surface already paints the backdrop fill. Use only a light
      // tint here instead of stacking another 80% layer over the wallpaper.
      background: backdropTint
          ? theme.colors.fillHead
          : (customSurface ? scheme.surface : scheme.surfaceContainerHighest)
                .withValues(alpha: fillAlpha),
      divider: Colors.transparent,
      label: theme.code.chrome.label.copyWith(
        fontSize: 12,
        letterSpacing: theme.body.letterSpacing,
        color: backdropTint
            ? theme.colors.ink.withValues(alpha: .9)
            : customSurface
            ? theme.colors.ink2
            : scheme.onSurfaceVariant.withValues(alpha: .72),
      ),
      actionSize: 24,
      actionIconSize: 16,
      actionRadius: 4,
      actionColor: backdropTint
          ? theme.colors.ink2
          : customSurface
          ? theme.colors.ink3
          : scheme.onSurfaceVariant.withValues(alpha: .5),
    ),
  );
}

DetailsTheme _legacyDetailsBlockTheme(
  MarkstreamTheme theme,
  ColorScheme scheme,
  Color? bubbleFill,
) {
  final dark = theme.brightness == Brightness.dark;
  // Exposed wallpaper needs a stronger fill for the expanded text. A frosted
  // bubble already provides a backing surface for the translucent block.
  final opacity = switch (theme.backdrop) {
    MarkstreamBackdrop.wallpaper => dark ? .76 : .62,
    MarkstreamBackdrop.frostedBubble => theme.details.backgroundColor.a,
    _ => .55,
  };
  final legacyFill = Color.alphaBlend(
    scheme.onSurface.withValues(alpha: dark ? .05 : .025),
    scheme.surface,
  ).withValues(alpha: opacity);
  final currentFill = theme.details.backgroundColor;
  // A translucent bubble can still reveal wallpaper. Check the endpoint that
  // gives the text the least separation after compositing the bubble.
  final canvas = switch (theme.backdrop) {
    MarkstreamBackdrop.wallpaper ||
    MarkstreamBackdrop.frostedBubble => dark ? Colors.white : Colors.black,
    _ => scheme.surface,
  };
  final backing = Color.alphaBlend(bubbleFill ?? Colors.transparent, canvas);
  double contrast(Color ink, Color background) {
    final surfaceLuminance = background.computeLuminance() + .05;
    final inkLuminance =
        Color.alphaBlend(ink, background).computeLuminance() + .05;
    return dark
        ? inkLuminance / surfaceLuminance
        : surfaceLuminance / inkLuminance;
  }

  final currentBackground = Color.alphaBlend(currentFill, backing);
  bool readable(Color fill) {
    final background = Color.alphaBlend(fill, backing);
    for (final (ink, target) in [
      (theme.colors.ink2, 4.5),
      (theme.colors.ink3, 3.0),
      (theme.link.color ?? theme.colors.ink, 4.5),
    ]) {
      final candidate = contrast(ink, background);
      if (candidate < target && candidate < contrast(ink, currentBackground)) {
        return false;
      }
    }
    return true;
  }

  // Keep the legacy tint where it meets the contrast targets or improves on
  // a current surface that already falls below them.
  var fill = legacyFill;
  if (!readable(fill)) {
    final blended = Color.lerp(legacyFill, currentFill, .5)!;
    fill = readable(blended) ? blended : currentFill;
  }
  return theme.details.copyWith(
    radius: 16,
    backgroundColor: fill,
    borderColor: scheme.outlineVariant.withValues(alpha: dark ? .18 : .30),
    borderWidth: .8,
    summaryPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    chevronSize: 15,
  );
}

MarkstreamBackdrop resolveMarkdownBackdrop(
  BuildContext context,
  SettingsProvider settings,
) {
  if (ExportCaptureScope.of(context)) return MarkstreamBackdrop.plain;
  // ChatBackdropSpec already resolves this with stable provider selectors.
  // Reuse that boolean instead of registering another selector per stream tick.
  final scope = ChatFrostedBackdropScope.maybeOf(context);
  if (scope == null || !scope.backgroundActive) return MarkstreamBackdrop.plain;
  final surface = MarkdownSurfaceScope.maybeOf(context);
  // Custom bubbles need the readable block fill even when the outer bubble is
  // opaque: a small tint cannot shield fixed syntax colors from a midtone.
  if (surface?.customBackground != null) {
    return MarkstreamBackdrop.wallpaper;
  }
  return switch (surface?.kind) {
    MarkdownSurfaceKind.solid => MarkstreamBackdrop.solidBubble,
    MarkdownSurfaceKind.frosted => MarkstreamBackdrop.frostedBubble,
    // User/reasoning tints can be only 8% opaque and cannot shield the text
    // like a frosted bubble. Keep the wallpaper readability guard here.
    MarkdownSurfaceKind.tinted => MarkstreamBackdrop.wallpaper,
    null => MarkstreamBackdrop.wallpaper,
  };
}
