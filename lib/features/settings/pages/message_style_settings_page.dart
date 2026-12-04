import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_core/theme.dart';
import 'package:syncfusion_flutter_sliders/sliders.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../icons/reasoning_icons.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/widgets/ios_switch.dart';
import '../../../shared/markdown/markdown_theme_mapper.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../shared/widgets/ios_tile_button.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../theme/bubble_color_scheme.dart';
import '../../../theme/chat_bubble_style.dart';
import '../../../theme/markdown_color_style.dart';
import '../../../theme/custom_theme.dart';
import '../../../theme/palettes.dart';
import '../../../theme/theme_factory.dart';
import '../../chat/widgets/frosted/chat_frosted_backdrop.dart';
import '../../chat/widgets/frosted/frosted_surface.dart';
import '../../home/pages/home_mobile_layout.dart';
import '../widgets/custom_theme_widgets.dart';
import '../widgets/bubble_scheme_widgets.dart';
import 'package:Kelivo/shared/widgets/section_card.dart';

class MessageStyleSettingsPage extends StatelessWidget {
  const MessageStyleSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        leading: Tooltip(
          message: l10n.settingsPageBackButton,
          child: IosIconButton(
            icon: Lucide.ArrowLeft,
            color: cs.onSurface,
            size: 22,
            minSize: 44,
            semanticLabel: l10n.settingsPageBackButton,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ),
        title: Text(l10n.messageStyleSettingsPageTitle),
        actions: [
          Tooltip(
            message: l10n.messageStyleSettingsPageReset,
            child: IosIconButton(
              icon: Lucide.RotateCcw,
              color: cs.onSurface,
              size: 20,
              minSize: 44,
              semanticLabel: l10n.messageStyleSettingsPageReset,
              onTap: () => resetMessageStyleSettings(context),
            ),
          ),
        ],
      ),
      body: const MessageStyleSettingsBody(),
    );
  }
}

Future<void> resetMessageStyleSettings(BuildContext context) async {
  final ok = await _confirmReset(context);
  if (!ok || !context.mounted) return;
  final settings = context.read<SettingsProvider>();
  await Future.wait([
    settings.setChatBubbleStyleOverrides(const ChatBubbleStyleOverrides()),
    settings.resetThinkingToolCardStyle(),
    settings.setShowAssistantBodyBubble(true),
  ]);
}

Future<void> showMessageStyleSettingsDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  final cs = Theme.of(context).colorScheme;
  return showAppDialog<void>(
    context,
    maxWidth: 520,
    child: SizedBox(
      height: MediaQuery.of(context).size.height * 0.82,
      child: Column(
        children: [
          AppDialogHeader(
            title: l10n.messageStyleSettingsPageTitle,
            actions: [
              IosIconButton(
                icon: Lucide.RotateCcw,
                size: 18,
                color: cs.onSurface.withValues(alpha: 0.62),
                semanticLabel: l10n.messageStyleSettingsPageReset,
                onTap: () => resetMessageStyleSettings(context),
              ),
            ],
          ),
          const Expanded(child: MessageStyleSettingsBody()),
        ],
      ),
    ),
  );
}

/// 消息样式页的可编辑对象。
///
/// 前三项对应气泡的 [ChatBubbleStyleTarget]，最后一项是 Markdown 配色——
/// 它不属于任何气泡，所以只存在这个页面里，不进主题层的枚举。
enum _StyleTab {
  user,
  assistant,
  thinkingTool,
  markdown;

  ChatBubbleStyleTarget get bubbleTarget => switch (this) {
    _StyleTab.user => ChatBubbleStyleTarget.user,
    _StyleTab.thinkingTool => ChatBubbleStyleTarget.thinkingToolCard,
    _StyleTab.assistant || _StyleTab.markdown =>
      ChatBubbleStyleTarget.assistant,
  };
}

class MessageStyleSettingsBody extends StatefulWidget {
  const MessageStyleSettingsBody({super.key});

  @override
  State<MessageStyleSettingsBody> createState() =>
      _MessageStyleSettingsBodyState();
}

class _MessageStyleSettingsBodyState extends State<MessageStyleSettingsBody> {
  bool? _editingDark;
  _StyleTab _tab = _StyleTab.assistant;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;
  String? _previewThemeKey;

  // Debug mode: editing a saved scheme's colors without touching the global bubble.
  // null = editing the global bubble; non-null = editing that scheme's draft.
  String? _editingSchemeId;
  ChatBubbleStyleOverrides _draftUser = const ChatBubbleStyleOverrides();
  ChatBubbleStyleOverrides _draftAssistant = const ChatBubbleStyleOverrides();
  ChatBubbleStyleOverrides _draftThinkingTool =
      const ChatBubbleStyleOverrides();
  bool get _isDebuggingScheme => _editingSchemeId != null;

  bool get _isEditingDark =>
      _editingDark ?? Theme.of(context).brightness == Brightness.dark;

  /// Load a scheme's values into the bubble-detail panel for editing.
  void loadSchemeForEditing(BubbleColorScheme scheme) {
    setState(() {
      _editingSchemeId = scheme.id;
      _draftUser = scheme.userOverrides;
      _draftAssistant = scheme.assistantOverrides;
      _draftThinkingTool = scheme.thinkingToolOverrides;
      _editingDark = false;
    });
  }

  /// Start a brand-new scheme draft seeded with the current global values.
  void startNewSchemeDraft(SettingsProvider settings) {
    setState(() {
      _editingSchemeId = '__new__';
      _draftUser = settings.userChatBubbleStyleOverrides;
      _draftAssistant = settings.assistantChatBubbleStyleOverrides;
      _draftThinkingTool = settings.customizeThinkingToolCards
          ? settings.chatBubbleStyleOverridesFor(
              ChatBubbleStyleTarget.thinkingToolCard,
            )
          : settings.assistantChatBubbleStyleOverrides;
      _editingDark = false;
    });
  }

  void exitSchemeEditing() {
    setState(() => _editingSchemeId = null);
  }

  Future<void> saveSchemeDraft(SettingsProvider settings) async {
    final id = _editingSchemeId;
    if (id == null) return;
    final l10n = AppLocalizations.of(context)!;
    String name;
    if (id == '__new__') {
      final nameCtrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.bubbleSchemeNew),
          content: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.bubbleSchemeNameLabel),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.bubbleSchemeCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.bubbleSchemeSave),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      name = nameCtrl.text.trim();
    } else {
      name = settings.bubbleColorScheme(id)?.name ?? '';
    }
    final scheme = BubbleColorScheme(
      id: id == '__new__' ? '' : id,
      name: name,
      userOverrides: _draftUser,
      assistantOverrides: _draftAssistant,
      thinkingToolOverrides: _draftThinkingTool,
    );
    if (id == '__new__') {
      await settings.addBubbleColorScheme(scheme);
    } else {
      await settings.updateBubbleColorScheme(scheme);
    }
    if (mounted) setState(() => _editingSchemeId = null);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final settings = context.watch<SettingsProvider>();
    final style = settings.chatMessageBackgroundStyle;
    final customCards =
        settings.canCustomizeThinkingToolCards &&
        settings.customizeThinkingToolCards;
    final markdownOn = settings.customizeMarkdownColors;
    // 只有看得见的选项才进分段控件，index 才不会和枚举序号错位。
    final tabs = <_StyleTab>[
      _StyleTab.user,
      _StyleTab.assistant,
      if (customCards) _StyleTab.thinkingTool,
      if (markdownOn) _StyleTab.markdown,
    ];
    final tab = tabs.contains(_tab) ? _tab : _StyleTab.assistant;
    final bool debugScheme = _isDebuggingScheme;
    final ChatBubbleStyleOverrides overrides = debugScheme
        ? switch (tab) {
            _StyleTab.user => _draftUser,
            _StyleTab.thinkingTool => _draftThinkingTool,
            _ => _draftAssistant,
          }
        : settings.chatBubbleStyleOverridesFor(tab.bubbleTarget);
    Future<void> updateOverrides(ChatBubbleStyleOverrides value) async {
      if (debugScheme) {
        setState(() {
          switch (tab) {
            case _StyleTab.user:
              _draftUser = value;
            case _StyleTab.thinkingTool:
              _draftThinkingTool = value;
            default:
              _draftAssistant = value;
          }
        });
        return;
      }
      await settings.setChatBubbleStyleOverridesFor(tab.bubbleTarget, value);
    }
    final editingDark = _isEditingDark;
    final isDefault = style == ChatMessageBackgroundStyle.defaultStyle;
    final previewThemes = _previewThemes(context);
    final lightTheme = previewThemes.$1;
    final darkTheme = previewThemes.$2;
    final previewTheme = editingDark ? darkTheme : lightTheme;
    final resolved = resolveBubbleStyle(
      previewTheme.colorScheme,
      previewTheme.brightness,
      style,
      overrides,
    );

    // Three rows with subtitles took a third of the screen on a phone; the
    // same three choices fit in one segmented row, with the subtitle of the
    // active choice underneath.
    final styleLabels = <String>[
      l10n.displaySettingsPageChatMessageBackgroundDefault,
      l10n.displaySettingsPageChatMessageBackgroundFrosted,
      l10n.displaySettingsPageChatMessageBackgroundSolid,
    ];
    final styleSubtitles = <String>[
      l10n.messageStyleSettingsPageStyleDefaultSubtitle,
      l10n.messageStyleSettingsPageStyleFrostedSubtitle,
      l10n.messageStyleSettingsPageStyleSolidSubtitle,
    ];
    // Light/dark used to be its own two-cell segment. It is a single button
    // now: same 40pt height as the style segments beside it, showing the theme
    // being edited, and one tap flips to the other.
    final themeToggle = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.soft();
        setState(() => _editingDark = !editingDark);
      },
      child: Container(
        width: 48,
        height: 40,
        decoration: BoxDecoration(
          color: context.appColors.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.appColors.hairline, width: 0.6),
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: Icon(
            editingDark ? Lucide.Moon : Lucide.Sun,
            key: ValueKey<bool>(editingDark),
            size: 18,
            color: cs.onSurface.withValues(alpha: 0.85),
          ),
        ),
      ),
    );
    final styleRow = Row(
      children: [
        themeToggle,
        const SizedBox(width: 8),
        Expanded(
          child: _SegmentedToggle(
            segments: <({String label, IconData? icon})>[
              for (final label in styleLabels) (label: label, icon: null),
            ],
            index: style.index,
            onChanged: (index) => settings.setChatMessageBackgroundStyle(
              ChatMessageBackgroundStyle.values[index],
            ),
          ),
        ),
      ],
    );


    // Takes its height from the layout so a short phone can give the settings
    // list a little more room without ever hiding the preview.
    Widget previewOf(double height) => _PreviewPanel(
      theme: previewTheme,
      editingDark: editingDark,
      height: height,
      style: style,
      markdown: markdownOn && tab == _StyleTab.markdown,
      userOverrides: debugScheme
          ? _draftUser
          : settings.userChatBubbleStyleOverrides,
      assistantOverrides: debugScheme
          ? _draftAssistant
          : settings.assistantChatBubbleStyleOverrides,
      thinkingToolOverrides: debugScheme
          ? _draftThinkingTool
          : (customCards
              ? settings.chatBubbleStyleOverridesFor(
                  ChatBubbleStyleTarget.thinkingToolCard,
                )
              : null),
    );

    final params = SectionCard(
      children: [
        _colorPair(
          context,
          left: _ColorRow(
            label: l10n.messageStyleSettingsPageBackgroundColor,
            color: resolved.background.withValues(alpha: 1),
            onTap: () => _pickColor(
              context,
              title: l10n.messageStyleSettingsPageBackgroundColor,
              initial: resolved.background.withValues(alpha: 1),
              onPicked: (color) {
                final argb = _opaqueArgb(color);
                updateOverrides(
                  editingDark
                      ? overrides.copyWith(backgroundArgbDark: () => argb)
                      : overrides.copyWith(backgroundArgbLight: () => argb),
                );
              },
            ),
          ),
          right: _ColorRow(
            label: l10n.messageStyleSettingsPageBorderColor,
            color: resolved.border.withValues(alpha: 1),
            onTap: () => _pickColor(
              context,
              title: l10n.messageStyleSettingsPageBorderColor,
              initial: resolved.border.withValues(alpha: 1),
              onPicked: (color) {
                final argb = _opaqueArgb(color);
                updateOverrides(
                  editingDark
                      ? overrides.copyWith(borderArgbDark: () => argb)
                      : overrides.copyWith(borderArgbLight: () => argb),
                );
              },
            ),
          ),
        ),
        _iosDivider(context, indent: 14),
        _colorPair(
          context,
          left: _ColorRow(
            label: l10n.messageStyleSettingsPageTextColor,
            color: resolved.text.withValues(alpha: 1),
            onTap: () => _pickColor(
              context,
              title: l10n.messageStyleSettingsPageTextColor,
              initial: resolved.text.withValues(alpha: 1),
              onPicked: (color) {
                final argb = _opaqueArgb(color);
                updateOverrides(
                  editingDark
                      ? overrides.copyWith(textArgbDark: () => argb)
                      : overrides.copyWith(textArgbLight: () => argb),
                );
              },
            ),
          ),
        ),
        _iosDivider(context, indent: 14),
        if (style == ChatMessageBackgroundStyle.frosted) ...[
          _SliderRow(
            label: l10n.messageStyleSettingsPageBlur,
            valueText: resolved.blurSigma.round().toString(),
            child: _ThemedSlider(
              value: resolved.blurSigma,
              min: 0,
              max: 30,
              stepSize: 1,
              onChanged: (v) =>
                  updateOverrides(overrides.copyWith(blurSigma: () => v)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Text(
              l10n.messageStyleSettingsPageBlurHint,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: cs.onSurface.withValues(alpha: 0.58),
              ),
            ),
          ),
          _iosDivider(context, indent: 14),
        ],
        _SliderRow(
          label: l10n.messageStyleSettingsPageBackgroundOpacity,
          valueText: '${((_styleOpacity(style, overrides) * 100).round())}%',
          child: _ThemedSlider(
            value: _styleOpacity(style, overrides) * 100,
            min: 0,
            max: 100,
            stepSize: 1,
            onChanged: (v) {
              final opacity = (v / 100).clamp(0.0, 1.0);
              updateOverrides(
                style == ChatMessageBackgroundStyle.frosted
                    ? overrides.copyWith(frostedOpacity: () => opacity)
                    : overrides.copyWith(solidOpacity: () => opacity),
              );
            },
          ),
        ),
        _iosDivider(context, indent: 14),
        _SliderRow(
          label: l10n.messageStyleSettingsPageBorderOpacity,
          valueText: '${((resolved.border.a * 100).round())}%',
          child: _ThemedSlider(
            value: resolved.border.a * 100,
            min: 0,
            max: 100,
            stepSize: 1,
            onChanged: (v) => updateOverrides(
              overrides.copyWith(
                borderOpacity: () => (v / 100).clamp(0.0, 1.0),
              ),
            ),
          ),
        ),
        _iosDivider(context, indent: 14),
        _SliderRow(
          label: l10n.messageStyleSettingsPageBorderWidth,
          valueText: resolved.borderWidth.toStringAsFixed(1),
          child: _ThemedSlider(
            value: resolved.borderWidth,
            min: 0,
            max: 3,
            stepSize: 0.1,
            onChanged: (v) =>
                updateOverrides(overrides.copyWith(borderWidth: () => v)),
          ),
        ),
        _iosDivider(context, indent: 14),
        _SliderRow(
          label: l10n.messageStyleSettingsPageCornerRadius,
          valueText: resolved.radius.round().toString(),
          child: _ThemedSlider(
            value: resolved.radius,
            min: 0,
            max: 28,
            stepSize: 1,
            onChanged: (v) =>
                updateOverrides(overrides.copyWith(cornerRadius: () => v)),
          ),
        ),
      ],
    );

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final markdownPreview = markdownOn && tab == _StyleTab.markdown;
          final previewHeight = constraints.hasBoundedHeight
              ? markdownPreview
                    ? (constraints.maxHeight * 0.32)
                          .clamp(190.0, 240.0)
                          .toDouble()
                    : (constraints.maxHeight * 0.26)
                          .clamp(140.0, 190.0)
                          .toDouble()
              : (markdownPreview ? 240.0 : 190.0);
          // One pinned entry replaces the five layout switches: inline they
          // were taller than a short phone, which forced the header to scroll
          // inside itself. They live in a sheet now instead.
          final fixedHeader = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionCard(
                padding: EdgeInsets.zero,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showMessageLayoutSheet(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    child: Row(
                      children: [
                        Icon(
                          Lucide.SlidersHorizontal,
                          size: 18,
                          color: cs.onSurface,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.messageStyleBubbleLayoutTitle,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: AppFontWeights.semibold,
                              color: cs.onSurface.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                        Icon(
                          Lucide.ChevronRight,
                          size: 16,
                          color: cs.onSurface.withValues(alpha: 0.45),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              previewOf(previewHeight),
              const SizedBox(height: 10),
              styleRow,
              const SizedBox(height: 6),
              Text(
                styleSubtitles[style.index],
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: cs.onSurface.withValues(alpha: 0.52),
                ),
              ),
              if (!isDefault) ...[
                const SizedBox(height: 8),
                _SegmentedToggle(
                  segments: [
                    for (final option in tabs)
                      (
                        label: switch (option) {
                          _StyleTab.user =>
                            l10n.messageStyleSettingsPageRoleUser,
                          _StyleTab.assistant =>
                            l10n.messageStyleSettingsPageRoleAssistant,
                          _StyleTab.thinkingTool =>
                            l10n.messageStyleSettingsPageRoleThinkingTool,
                          _StyleTab.markdown => l10n.messageStyleMarkdownTab,
                        },
                        icon: null,
                      ),
                  ],
                  index: tabs.indexOf(tab),
                  onChanged: (index) => setState(() => _tab = tabs[index]),
                ),
                const SizedBox(height: 6),
                Text(
                  tab == _StyleTab.markdown
                      ? l10n.messageStyleMarkdownTabHint
                      : l10n.messageStyleSettingsPageRoleAssistantHint,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ],
          );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: fixedHeader,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    children: [
                      // Saved schemes sit above the detail panel: they are the
                      // fastest way to try a palette before tuning numbers.
                      BubbleSchemeSection(
                        collapsible: true,
                        onEditScheme: (scheme) => loadSchemeForEditing(scheme),
                      ),
                      const SizedBox(height: 12),
                      if (isDefault) ...[
                        if (markdownOn) ...[
                          ..._buildMarkdownCards(
                            context,
                            settings,
                            l10n,
                            editingDark,
                          ),
                          const SizedBox(height: 12),
                        ],
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                          child: Text(
                            l10n.messageStyleSettingsPageDefaultHint,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: cs.onSurface.withValues(alpha: 0.56),
                            ),
                          ),
                        ),
                      ] else if (tab == _StyleTab.markdown) ...[
                        ..._buildMarkdownCards(
                          context,
                          settings,
                          l10n,
                          editingDark,
                        ),
                      ] else ...[
                        CollapsibleSectionCard(
                          title: debugScheme
                              ? l10n.bubbleSchemeDebugHint
                              : l10n.messageStyleBubbleParamsTitle,
                          initiallyExpanded: true,
                          trailing: debugScheme
                              ? [
                                  IosIconButton(
                                    icon: Lucide.Check,
                                    tooltip: l10n.bubbleSchemeSave,
                                    color: cs.primary,
                                    onTap: () => saveSchemeDraft(settings),
                                  ),
                                  IosIconButton(
                                    icon: Lucide.X,
                                    tooltip: l10n.bubbleSchemeExitDebug,
                                    onTap: exitSchemeEditing,
                                  ),
                                ]
                              : [
                                  IosIconButton(
                                    icon: Lucide.Plus,
                                    tooltip: l10n.messageStyleSetupCustomBubble,
                                    onTap: () => startNewSchemeDraft(settings),
                                  ),
                                ],
                          children: params.children ?? const <Widget>[],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The layout switches live in a sheet instead of the page: keeping all five
  /// inline needed more height than a short phone has, and the alternatives
  /// were an inner scroll or an overflow band.
  Future<void> showMessageLayoutSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      isScrollControlled: true,
      builder: (_) => Consumer<SettingsProvider>(
        builder: (ctx, settings, _) {
          final l10n = AppLocalizations.of(ctx)!;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.7,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.messageStyleBubbleLayoutTitle,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: AppFontWeights.semibold,
                              color: Theme.of(ctx).colorScheme.onSurface,
                            ),
                          ),
                        ),
                        IosIconButton(
                          icon: Lucide.X,
                          tooltip: MaterialLocalizations.of(
                            ctx,
                          ).closeButtonTooltip,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                      child: SectionCard(
                        children: _layoutSwitches(ctx, settings),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Builds the five switches from the *live* settings value so a tap inside
  /// the sheet flips the row immediately. Dividers are inserted between
  /// visible rows only, so no combination starts or ends with a hairline.
  List<Widget> _layoutSwitches(
    BuildContext context,
    SettingsProvider settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final isDefault =
        settings.chatMessageBackgroundStyle ==
        ChatMessageBackgroundStyle.defaultStyle;
    final customCards =
        settings.canCustomizeThinkingToolCards &&
        settings.customizeThinkingToolCards;
    final rows = <Widget>[];
    void add(Widget row) {
      if (rows.isNotEmpty) rows.add(_iosDivider(context));
      rows.add(row);
    }

    if (!isDefault) {
      add(
        _SwitchRow(
          label: l10n.messageStyleSettingsPageShowAssistantBodyBubble,
          subtitle: l10n.messageStyleSettingsPageShowAssistantBodyBubbleSubtitle,
          value: settings.assistantBodyBubbleVisible,
          onChanged: settings.setShowAssistantBodyBubble,
        ),
      );
    }
    if (settings.assistantBubbleLayoutEnabled) {
      add(
        _SwitchRow(
          label: l10n.messageStyleSettingsPageAssistantFitContent,
          subtitle: l10n.messageStyleSettingsPageAssistantFitContentSubtitle,
          value: settings.assistantBubbleFitContent,
          onChanged: settings.setAssistantBubbleFitContent,
        ),
      );
      add(
        _SwitchRow(
          label: l10n.messageStyleSettingsPageAssistantSplitParagraphs,
          subtitle:
              l10n.messageStyleSettingsPageAssistantSplitParagraphsSubtitle,
          value: settings.assistantBubbleSplitParagraphs,
          onChanged: settings.setAssistantBubbleSplitParagraphs,
        ),
      );
    }
    if (settings.canCustomizeThinkingToolCards) {
      add(
        _SwitchRow(
          label: l10n.messageStyleSettingsPageCustomizeThinkingToolCards,
          subtitle:
              l10n.messageStyleSettingsPageCustomizeThinkingToolCardsSubtitle,
          value: customCards,
          onChanged: (enabled) async {
            if (enabled) setState(() => _tab = _StyleTab.thinkingTool);
            await settings.setCustomizeThinkingToolCards(enabled);
          },
        ),
      );
    }
    add(
      _SwitchRow(
        label: l10n.messageStyleMarkdownSwitch,
        subtitle: l10n.messageStyleMarkdownSwitchSubtitle,
        value: settings.customizeMarkdownColors,
        onChanged: (enabled) async {
          if (enabled) setState(() => _tab = _StyleTab.markdown);
          await settings.setCustomizeMarkdownColors(enabled);
        },
      ),
    );
    return rows;
  }

  /// Two color rows side by side: the bubble panel owns only three colors, and
  /// stacking them one per row costs a thumb-length of scrolling for nothing.
  Widget _colorPair(
    BuildContext context, {
    required Widget left,
    Widget? right,
  }) {
    final cs = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          Container(
            width: 0.6,
            color: cs.outlineVariant.withValues(alpha: 0.45),
          ),
          Expanded(child: right ?? const SizedBox.shrink()),
        ],
      ),
    );
  }

  /// Markdown 配色的三张分组卡。
  ///
  /// 十五项平铺太长，按「代码 / 折叠与表格 / 线条与链接」分组，每组一张
  /// 可折叠卡；没设过的行显示「跟随主题」，右侧给一个还原按钮。
  List<Widget> _buildMarkdownCards(
    BuildContext context,
    SettingsProvider settings,
    AppLocalizations l10n,
    bool dark,
  ) {
    final cs = Theme.of(context).colorScheme;

    Widget row(
      String label,
      MarkdownColorSlot slot,
      Color fallback,
    ) {
      final current = settings.markdownColorOverrides.colorFor(
        slot,
        dark: dark,
      );
      final custom = settings.markdownColorOverrides.hasColor(
        slot,
        dark: dark,
      );
      return _ColorRow(
        label: label,
        color: current ?? fallback,
        inherited: !custom,
        onTap: () => _pickColor(
          context,
          title: label,
          initial: current ?? fallback,
          onPicked: (picked) => settings.setMarkdownColor(
            slot,
            dark: dark,
            argb: _opaqueArgb(picked),
          ),
        ),
        onReset: custom
            ? () => settings.setMarkdownColor(slot, dark: dark, argb: null)
            : null,
      );
    }

    Widget card(
      String title,
      List<({String label, MarkdownColorSlot slot, Color fallback})> rows,
    ) {
      return CollapsibleSectionCard(
        title: title,
        initiallyExpanded: true,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) _iosDivider(context),
            row(rows[i].label, rows[i].slot, rows[i].fallback),
          ],
        ],
      );
    }

    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(
          l10n.messageStyleMarkdownScopeHint,
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            color: cs.onSurface.withValues(alpha: 0.55),
          ),
        ),
      ),
      card(l10n.messageStyleMarkdownGroupCode, [
        (
          label: l10n.messageStyleMarkdownCodeBackground,
          slot: MarkdownColorSlot.codeBackground,
          fallback: cs.surfaceContainer,
        ),
        (
          label: l10n.messageStyleMarkdownCodeText,
          slot: MarkdownColorSlot.codeText,
          fallback: cs.onSurface,
        ),
        (
          label: l10n.messageStyleMarkdownInlineBackground,
          slot: MarkdownColorSlot.inlineBackground,
          fallback: cs.surfaceContainerHighest,
        ),
        (
          label: l10n.messageStyleMarkdownInlineText,
          slot: MarkdownColorSlot.inlineText,
          fallback: cs.onSurface,
        ),
      ]),
      const SizedBox(height: 12),
      card(l10n.messageStyleMarkdownGroupBlocks, [
        (
          label: l10n.messageStyleMarkdownDetailsBackground,
          slot: MarkdownColorSlot.detailsBackground,
          fallback: cs.surfaceContainerHigh,
        ),
        (
          label: l10n.messageStyleMarkdownDetailsText,
          slot: MarkdownColorSlot.detailsText,
          fallback: cs.onSurface,
        ),
        (
          label: l10n.messageStyleMarkdownTableHeader,
          slot: MarkdownColorSlot.tableHeaderBackground,
          fallback: cs.surfaceContainerHigh,
        ),
        (
          label: l10n.messageStyleMarkdownTableBody,
          slot: MarkdownColorSlot.tableBodyBackground,
          fallback: cs.surfaceContainer,
        ),
        (
          label: l10n.messageStyleMarkdownTableText,
          slot: MarkdownColorSlot.tableText,
          fallback: cs.onSurface,
        ),
      ]),
      const SizedBox(height: 12),
      card(l10n.messageStyleMarkdownGroupLines, [
        (
          label: l10n.messageStyleMarkdownQuoteBar,
          slot: MarkdownColorSlot.quoteBar,
          fallback: cs.outline,
        ),
        (
          label: l10n.messageStyleMarkdownQuoteText,
          slot: MarkdownColorSlot.quoteText,
          fallback: cs.onSurface,
        ),
        (
          label: l10n.messageStyleMarkdownRule,
          slot: MarkdownColorSlot.rule,
          fallback: cs.outlineVariant,
        ),
        (
          label: l10n.messageStyleMarkdownLink,
          slot: MarkdownColorSlot.link,
          fallback: cs.primary,
        ),
        (
          label: l10n.messageStyleMarkdownNoticeBackground,
          slot: MarkdownColorSlot.noticeBackground,
          fallback: cs.primaryContainer,
        ),
        (
          label: l10n.messageStyleMarkdownNoticeBorder,
          slot: MarkdownColorSlot.noticeBorder,
          fallback: cs.primary,
        ),
        (
          label: l10n.messageStyleMarkdownTaskBorder,
          slot: MarkdownColorSlot.taskBorder,
          fallback: cs.outline,
        ),
      ]),
    ];
  }

  (ThemeData, ThemeData) _previewThemes(BuildContext context) {
    final current = Theme.of(context);
    final settings = context.read<SettingsProvider>();
    final custom = settings.selectedCustomTheme;
    final key =
        '${current.brightness.name}|${settings.themePaletteId}|${custom?.id}|${settings.usePureBackground}|${settings.useLayeredSurfaces}';
    if (_cachedLightTheme != null &&
        _cachedDarkTheme != null &&
        _previewThemeKey == key) {
      return (_cachedLightTheme!, _cachedDarkTheme!);
    }

    final palette =
        settings.themePaletteId == ThemePalettes.customPaletteId &&
            custom != null
        ? buildCustomThemePalette(custom)
        : ThemePalettes.byId(settings.themePaletteId);
    final light = current.brightness == Brightness.light
        ? current
        : buildLightThemeForScheme(
            palette.light,
            pureBackground: settings.usePureBackground,
            layeredSurfaces: settings.useLayeredSurfaces,
          );
    final dark = current.brightness == Brightness.dark
        ? current
        : buildDarkThemeForScheme(
            palette.dark,
            pureBackground: settings.usePureBackground,
            layeredSurfaces: settings.useLayeredSurfaces,
          );
    _cachedLightTheme = light;
    _cachedDarkTheme = dark;
    _previewThemeKey = key;
    return (light, dark);
  }

  Future<void> _pickColor(
    BuildContext context, {
    required String title,
    required Color initial,
    required ValueChanged<Color> onPicked,
  }) async {
    final result = await showAppColorPicker(
      context,
      title: title,
      initial: initial,
    );
    if (!mounted || result == null) return;
    onPicked(result);
  }
}

double _styleOpacity(
  ChatMessageBackgroundStyle style,
  ChatBubbleStyleOverrides overrides,
) {
  return switch (style) {
    ChatMessageBackgroundStyle.frosted => overrides.frostedOpacity ?? 0.66,
    ChatMessageBackgroundStyle.solid => overrides.solidOpacity ?? 1.0,
    ChatMessageBackgroundStyle.defaultStyle => overrides.solidOpacity ?? 1.0,
  };
}

int _opaqueArgb(Color color) => color.withValues(alpha: 1).toARGB32();

Future<bool> _confirmReset(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final cs = Theme.of(context).colorScheme;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final ok = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: cs.scrim.withValues(alpha: 0.25),
    pageBuilder: (ctx, _, __) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(ctx).maybePop(false),
        child: Material(
          type: MaterialType.transparency,
          child: Center(
            child: GestureDetector(
              onTap: () {},
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: cs.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isDark
                            ? cs.onSurface.withValues(alpha: 0.08)
                            : cs.outlineVariant.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.messageStyleSettingsPageResetConfirm,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: AppFontWeights.medium,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: IosTileButton(
                                icon: Lucide.X,
                                label: l10n.messageStyleSettingsPageCancel,
                                onTap: () => Navigator.of(ctx).maybePop(false),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: IosTileButton(
                                icon: Lucide.RotateCcw,
                                label: l10n.messageStyleSettingsPageReset,
                                backgroundColor: cs.primary,
                                foregroundColor: cs.primary,
                                onTap: () => Navigator.of(ctx).maybePop(true),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  return ok ?? false;
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    color: cs.onSurface.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.25,
                    color: cs.onSurface.withValues(alpha: 0.52),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IosSwitch(value: value, onChanged: onChanged, semanticLabel: label),
        ],
      ),
    );
  }
}

class _SegmentedToggle extends StatelessWidget {
  const _SegmentedToggle({
    required this.segments,
    required this.index,
    required this.onChanged,
  });

  final List<({String label, IconData? icon})> segments;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.appColors.hairline, width: 0.6),
      ),
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: AlignmentDirectional(
                  2 * index / (segments.length - 1) - 1,
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / segments.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.appColors.surfaceCard,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: isDark
                          ? const []
                          : [
                              BoxShadow(
                                color: cs.shadow.withValues(alpha: 0.08),
                                blurRadius: 6,
                                offset: const Offset(0, 1),
                              ),
                            ],
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < segments.length; i++)
                    Expanded(
                      child: _SegmentedToggleHit(
                        label: segments[i].label,
                        icon: segments[i].icon,
                        selected: i == index,
                        onTap: () {
                          if (i == index) return;
                          Haptics.soft();
                          onChanged(i);
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentedToggleHit extends StatelessWidget {
  const _SegmentedToggleHit({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon case final icon?) ...[
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? cs.primary
                      : cs.onSurface.withValues(alpha: 0.52),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.1,
                  fontWeight: selected
                      ? AppFontWeights.semibold
                      : AppFontWeights.regular,
                  color: selected
                      ? cs.onSurface
                      : cs.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.label,
    required this.color,
    required this.onTap,
    this.inherited = false,
    this.onReset,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  /// 该项没被单独设过、正在跟随主题：色块画成空心圈。
  final bool inherited;

  /// 已经设过时给一个还原入口，回到「跟随主题」。
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IosCardPress(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      padding: EdgeInsets.zero,
      baseColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  color: cs.onSurface.withValues(alpha: 0.9),
                ),
              ),
            ),
            if (onReset != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: InkResponse(
                  onTap: onReset,
                  radius: 16,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Lucide.RotateCcw,
                      size: 16,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: inherited ? Colors.transparent : color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: cs.outlineVariant.withValues(
                    alpha: inherited ? 0.7 : 0.4,
                  ),
                  width: 0.6,
                ),
              ),
              child: inherited
                  ? Icon(
                      Lucide.Minus,
                      size: 14,
                      color: cs.onSurface.withValues(alpha: 0.35),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.child,
  });

  final String label;
  final String valueText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    color: cs.onSurface.withValues(alpha: 0.9),
                  ),
                ),
              ),
              Text(
                valueText,
                style: TextStyle(
                  fontSize: 13,
                  color: cs.onSurface.withValues(alpha: 0.68),
                ),
              ),
            ],
          ),
          child,
        ],
      ),
    );
  }
}

class _ThemedSlider extends StatelessWidget {
  const _ThemedSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.stepSize,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final double stepSize;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return SfSliderTheme(
      data: SfSliderThemeData(
        activeTrackHeight: 8,
        inactiveTrackHeight: 8,
        overlayRadius: 14,
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.onSurface.withValues(
          alpha: isDark ? 0.25 : 0.20,
        ),
        tooltipBackgroundColor: cs.primary,
        tooltipTextStyle: TextStyle(
          color: cs.onPrimary,
          fontWeight: AppFontWeights.semibold,
        ),
        activeTickColor: cs.onSurface.withValues(alpha: isDark ? 0.45 : 0.35),
        inactiveTickColor: cs.onSurface.withValues(alpha: isDark ? 0.30 : 0.25),
        activeMinorTickColor: cs.onSurface.withValues(
          alpha: isDark ? 0.34 : 0.28,
        ),
        inactiveMinorTickColor: cs.onSurface.withValues(
          alpha: isDark ? 0.24 : 0.20,
        ),
      ),
      child: SfSlider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        stepSize: stepSize,
        enableTooltip: true,
        shouldAlwaysShowTooltip: false,
        tooltipShape: const SfPaddleTooltipShape(),
        thumbIcon: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: cs.primary,
            shape: BoxShape.circle,
            boxShadow: isDark
                ? []
                : [
                    BoxShadow(
                      color: cs.shadow.withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
        ),
        onChanged: (v) => onChanged((v as double).clamp(min, max)),
      ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({
    required this.theme,
    required this.editingDark,
    required this.style,
    required this.userOverrides,
    required this.assistantOverrides,
    required this.thinkingToolOverrides,
    this.markdown = false,
    this.height = 190,
  });

  final ThemeData theme;
  final bool editingDark;
  final ChatMessageBackgroundStyle style;
  final ChatBubbleStyleOverrides userOverrides;
  final ChatBubbleStyleOverrides assistantOverrides;
  final ChatBubbleStyleOverrides? thinkingToolOverrides;

  /// 选到 Markdown 段时，预览换成代码块 / 行内代码 / 折叠等元素的示意。
  final bool markdown;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: isDark ? 0.12 : 0.10),
          width: 0.6,
        ),
      ),
      child: SizedBox(
        height: height,
        child: Theme(
          key: ValueKey<bool>(editingDark),
          data: theme,
          child: markdown
              ? const _MarkdownPreview()
              : _PreviewScene(
                  style: style,
                  userOverrides: userOverrides,
                  assistantOverrides: assistantOverrides,
                  thinkingToolOverrides: thinkingToolOverrides,
                ),
        ),
      ),
    );
  }
}

/// Markdown 配色的预览：把代码块、行内代码、折叠、表格、提示框、引用、
/// 分割线、链接、任务框一次性摆出来，改色立刻能对比。
class _MarkdownPreview extends StatelessWidget {
  const _MarkdownPreview();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    final l10n = AppLocalizations.of(context)!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 和聊天里同一套装配逻辑，预览看到的就是真实效果。
    final md = mapMarkdownTheme(context, settings, null);
    final prose = TextStyle(
      fontSize: 11.5,
      height: 1.45,
      color: cs.onSurface,
    );
    Color inkOn(Color background) =>
        background.computeLuminance() > .5 ? Colors.black : Colors.white;

    Widget inlineCode(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: md.inlineCode.backgroundColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: md.inlineCode.borderColor, width: .6),
      ),
      child: Text(
        text,
        style: md.inlineCode.text.copyWith(fontSize: 11, height: 1.3),
      ),
    );

    final noticeBackground =
        md.notice.background ??
        md.colors.accent.withValues(alpha: dark ? .10 : .06);
    final noticeBorder =
        md.notice.border ??
        md.colors.accent.withValues(alpha: dark ? .26 : .22);

    return ColoredBox(
      color: cs.surface,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 行内代码 + 链接
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                Text(l10n.messageStyleMarkdownPreviewProse, style: prose),
                inlineCode('inline()'),
                Text(
                  l10n.messageStyleMarkdownPreviewLink,
                  style: md.link.copyWith(
                    fontSize: 11.5,
                    color: md.link.color ?? cs.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // 引用块（`> 示例`）：竖线用 quote.barColor，文字用 quote.textColor。
            Container(
              padding: const EdgeInsets.only(left: 8),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: md.quote.barColor, width: 2.5),
                ),
              ),
              child: Text(
                '> ${l10n.messageStyleMarkdownPreviewQuote}',
                style: prose.copyWith(color: md.quote.textColor),
              ),
            ),
            const SizedBox(height: 8),
            // 分割线
            Container(height: .8, color: md.ruleColor),
            const SizedBox(height: 8),
            // 提示框
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: noticeBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: noticeBorder, width: .8),
              ),
              child: Row(
                children: [
                  Icon(Lucide.info, size: 13, color: md.colors.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.messageStyleMarkdownPreviewNotice,
                      style: prose.copyWith(
                        fontSize: 11.5,
                        color: inkOn(noticeBackground),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 表格
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: md.table.borderColor, width: .6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: md.table.headerBackgroundColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      l10n.messageStyleMarkdownPreviewTableHeader,
                      style: md.table.heading.copyWith(fontSize: 11),
                    ),
                  ),
                  Container(height: .6, color: md.table.borderColor),
                  Container(
                    color: md.table.bodyBackgroundColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      l10n.messageStyleMarkdownPreviewTableBody,
                      style: md.table.body.copyWith(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 代码块
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: md.code.backgroundColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: md.code.borderColor, width: .6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: md.code.chrome.background,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Text(
                          l10n.messageStyleMarkdownPreviewCodeTitle,
                          style: md.code.chrome.label.copyWith(fontSize: 10),
                        ),
                        const Spacer(),
                        Icon(
                          Lucide.Copy,
                          size: 11,
                          color: md.code.chrome.actionColor,
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'void main() {',
                          style: md.code.text.copyWith(fontSize: 10.5),
                        ),
                        Text(
                          '  print("hi");',
                          style: md.code.text.copyWith(fontSize: 10.5),
                        ),
                        Text(
                          '}',
                          style: md.code.text.copyWith(fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 折叠块
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: md.details.backgroundColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: md.details.borderColor, width: .6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Lucide.ChevronRight,
                        size: 12,
                        color: md.chrome.actionColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.messageStyleMarkdownPreviewDetailsTitle,
                        style: md.details.summary.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.messageStyleMarkdownPreviewDetailsBody,
                    style: prose.copyWith(
                      fontSize: 11,
                      color: md.details.bodyColor ?? md.colors.ink2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 任务框
            Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: md.task.borderColor, width: 1.2),
                  ),
                ),
                const SizedBox(width: 6),
                Text(l10n.messageStyleMarkdownPreviewTask, style: prose),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewScene extends StatelessWidget {
  const _PreviewScene({
    required this.style,
    required this.userOverrides,
    required this.assistantOverrides,
    required this.thinkingToolOverrides,
  });

  final ChatMessageBackgroundStyle style;
  final ChatBubbleStyleOverrides userOverrides;
  final ChatBubbleStyleOverrides assistantOverrides;
  final ChatBubbleStyleOverrides? thinkingToolOverrides;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final brightness = Theme.of(context).brightness;
    final userResolved = resolveBubbleStyle(
      cs,
      brightness,
      style,
      userOverrides,
    );
    final assistantResolved = resolveBubbleStyle(
      cs,
      brightness,
      style,
      assistantOverrides,
    );
    final cardOverrides = thinkingToolOverrides;
    final cardResolved = cardOverrides == null
        ? assistantResolved
        : resolveBubbleStyle(cs, brightness, style, cardOverrides);
    final cardStrong = _previewStrong(context, cardResolved);

    return ChatFrostedBackdrop(
      backdrop: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: cs.surface),
          const MobileBackgroundLayer(),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: _PreviewSurface(
                      style: style,
                      resolved: userResolved,
                      defaultColor: brightness == Brightness.dark
                          ? cs.primary.withValues(alpha: 0.15)
                          : cs.primary.withValues(alpha: 0.08),
                      padding: const EdgeInsets.all(11),
                      child: Text(
                        l10n.messageStyleSettingsPagePreviewUser,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color:
                              style == ChatMessageBackgroundStyle.defaultStyle
                              ? cs.onSurface
                              : userResolved.text,
                        ),
                      ),
                    ),
                  ),
                ),
                _PreviewSurface(
                  style: style,
                  resolved: cardResolved,
                  defaultColor: cs.primaryContainer.withValues(
                    alpha: brightness == Brightness.dark ? 0.25 : 0.30,
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                  child: Row(
                    children: [
                      ReasoningIcons.thinkingCardIcon(
                        size: 16,
                        color: cardStrong,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.messageStyleSettingsPagePreviewThinking,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: AppFontWeights.emphasis,
                            color: cardStrong,
                          ),
                        ),
                      ),
                      Icon(Lucide.ChevronRight, size: 16, color: cardStrong),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: _PreviewSurface(
                      style: style,
                      resolved: assistantResolved,
                      bare: !context.select<SettingsProvider, bool>(
                        (s) => s.assistantBodyBubbleVisible,
                      ),
                      padding: const EdgeInsets.all(11),
                      child: Text(
                        l10n.messageStyleSettingsPagePreviewAssistant,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color:
                              style == ChatMessageBackgroundStyle.defaultStyle
                              ? cs.onSurface
                              : assistantResolved.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _previewStrong(BuildContext context, ResolvedBubbleStyle resolved) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final style = context.read<SettingsProvider>().chatMessageBackgroundStyle;
  if (style == ChatMessageBackgroundStyle.defaultStyle) {
    return cs.secondary;
  }
  final isDark = theme.brightness == Brightness.dark;
  return resolved.text.withValues(alpha: isDark ? 0.88 : 0.78);
}

class _PreviewSurface extends StatelessWidget {
  const _PreviewSurface({
    required this.style,
    required this.resolved,
    required this.padding,
    required this.child,
    this.defaultColor,
    this.bare = false,
  });

  final ChatMessageBackgroundStyle style;
  final ResolvedBubbleStyle resolved;
  final EdgeInsetsGeometry padding;
  final Widget child;
  final Color? defaultColor;
  final bool bare;

  @override
  Widget build(BuildContext context) {
    if (bare) return child;
    final padded = Padding(padding: padding, child: child);
    switch (style) {
      case ChatMessageBackgroundStyle.frosted:
        return FrostedSurface(
          style: resolved,
          borderRadius: BorderRadius.circular(resolved.radius),
          child: padded,
        );
      case ChatMessageBackgroundStyle.solid:
        final radius = BorderRadius.circular(resolved.radius);
        return DecoratedBox(
          decoration: BoxDecoration(
            color: resolved.background,
            borderRadius: radius,
            border: Border.all(
              color: resolved.border,
              width: resolved.borderWidth,
            ),
          ),
          child: padded,
        );
      case ChatMessageBackgroundStyle.defaultStyle:
        if (defaultColor == null) return padded;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: defaultColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: padded,
        );
    }
  }
}

Widget _iosDivider(BuildContext context, {double indent = 14}) {
  final cs = Theme.of(context).colorScheme;
  return Divider(
    height: 6,
    thickness: 0.6,
    indent: indent,
    endIndent: 12,
    color: cs.outlineVariant.withValues(alpha: 0.18),
  );
}
