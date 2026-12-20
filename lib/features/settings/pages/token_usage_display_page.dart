import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/ios_checkbox.dart';
import '../../../shared/widgets/ios_switch.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/sliding_segmented_tabs.dart';
import '../../chat/models/message_token_usage.dart';
import '../widgets/settings_search_target.dart';
import '../widgets/token_usage_preview.dart';

class TokenUsageDisplayPage extends StatelessWidget {
  const TokenUsageDisplayPage({super.key});
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final s = context.watch<SettingsProvider>();
    // The legacy footer ignores placement and the per-item selection, so those
    // controls stay visible but dimmed instead of silently doing nothing.
    final legacy = s.useLegacyTokenFooter;
    Widget dimmed(Widget child) => legacy
        ? Opacity(opacity: .45, child: IgnorePointer(child: child))
        : child;
    final cs = Theme.of(context).colorScheme;
    final muted = cs.onSurface.withValues(
      alpha: Theme.of(context).brightness == Brightness.dark ? .58 : .64,
    );
    final small = TextStyle(
      fontSize: 12,
      height: 18 / 12,
      letterSpacing: 0,
      color: muted,
    );
    Widget heading(String text, {bool first = false}) => Padding(
      padding: EdgeInsets.fromLTRB(12, first ? 4 : 14, 12, 6),
      child: Text(text, style: small.copyWith(height: 16 / 12)),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Text(text, style: small),
    );
    Widget toggle(String label, bool value, ValueChanged<bool> onChanged) =>
        SettingsSearchTarget.wrap(
          context,
          label,
          SectionCard(
            radius: 14,
            borderSide: tokenSettingsBorder(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: IosCardPress(
                          baseColor: Colors.transparent,
                          onTap: () => onChanged(!value),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                label,
                                style: const TextStyle(fontSize: 15),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IosSwitch(
                      focusable: true,
                      value: value,
                      onChanged: onChanged,
                      semanticLabel: label,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        leadingWidth: 52,
        centerTitle: false,
        titleSpacing: 0,
        leading: IosIconButton(
          icon: Lucide.ArrowLeft,
          size: 22,
          semanticLabel: l.settingsPageBackButton,
          onTap: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          l.tokenUsageDisplayTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(l.tokenUsageStyle, first: true),
              SectionCard(
                radius: 14,
                borderSide: tokenSettingsBorder(context),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SlidingSegmentedTabs(
                      compact: true,
                      height: 40,
                      trackPadding: 4,
                      backgroundColor: cs.outlineVariant.withValues(
                        alpha: cs.brightness == Brightness.dark ? .08 : .05,
                      ),
                      labelStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      fitLabels: true,
                      borderRadius: 20,
                      tabs: [
                        SegmentedTab(label: l.tokenUsageStyleCurrent),
                        SegmentedTab(label: l.tokenUsageStyleLegacy),
                      ],
                      index: legacy ? 1 : 0,
                      onChanged: (i) => s.setUseLegacyTokenFooter(i == 1),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                      child: Text(
                        legacy
                            ? l.tokenUsageStyleLegacyHint
                            : l.tokenUsageStyleCurrentHint,
                        style: small,
                      ),
                    ),
                  ],
                ),
              ),
              heading(l.codeBlockPreviewButton),
              TokenUsagePreview(desktop: false, legacy: legacy),
              if (legacy) ...[
                heading(l.tokenUsageLegacyRows),
                SectionCard(
                  radius: 14,
                  borderSide: tokenSettingsBorder(context),
                  padding: EdgeInsets.zero,
                  children: [
                    for (final row in TokenDetailRow.values) ...[
                      if (row.index > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: cs.outlineVariant.withValues(
                            alpha: cs.brightness == Brightness.dark ? .12 : .08,
                          ),
                        ),
                      _DetailRow(row: row),
                    ],
                  ],
                ),
                note(l.tokenUsageLegacyRowsHint),
              ],
              dimmed(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading(l.tokenUsagePosition),
                    SectionCard(
                      radius: 14,
                      borderSide: tokenSettingsBorder(context),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SlidingSegmentedTabs(
                            compact: true,
                            height: 40,
                            trackPadding: 4,
                            backgroundColor: cs.outlineVariant.withValues(
                              alpha: cs.brightness == Brightness.dark
                                  ? .08
                                  : .05,
                            ),
                            labelStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            fitLabels: true,
                            borderRadius: 20,
                            tabs: [
                              for (final p in TokenFooterPlacement.values)
                                SegmentedTab(label: tokenPlacementLabel(p, l)),
                            ],
                            index: s.tokenFooterPlacement.index,
                            onChanged: (i) => s.setTokenFooterPlacement(
                              TokenFooterPlacement.values[i],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                            child: Text(
                              s.tokenFooterPlacement ==
                                      TokenFooterPlacement.corner
                                  ? l.tokenUsageCornerHint
                                  : l.tokenUsageBelowHint,
                              style: small,
                            ),
                          ),
                        ],
                      ),
                    ),
                    heading(l.tokenUsageInlineMobile),
                    SectionCard(
                      radius: 14,
                      borderSide: tokenSettingsBorder(context),
                      padding: EdgeInsets.zero,
                      children: [
                        for (final item in TokenFooterItem.values) ...[
                          if (item.index > 0)
                            Divider(
                              height: 1,
                              thickness: 1,
                              color: cs.outlineVariant.withValues(
                                alpha: cs.brightness == Brightness.dark
                                    ? .12
                                    : .08,
                              ),
                            ),
                          _ItemRow(item: item),
                        ],
                      ],
                    ),
                    note(l.tokenUsageRequestsHint),
                    const SizedBox(height: 14),
                    toggle(
                      l.tokenUsageEnglishFooter,
                      s.useEnglishTokenFooter,
                      s.setUseEnglishTokenFooter,
                    ),
                    note(l.tokenUsageEnglishFooterHint),
                    heading(l.tokenUsageDetails),
                    toggle(
                      l.tokenUsageShowConversationTokens,
                      s.showConversationTokens,
                      s.setShowConversationTokens,
                    ),
                    const SizedBox(height: 8),
                    toggle(
                      l.tokenUsageShowConversationCost,
                      s.showConversationCost,
                      s.setShowConversationCost,
                    ),
                    heading(l.tokenUsageMultiRequest),
                    SettingsSearchTarget.wrap(
                      context,
                      l.tokenUsageShowWholeTurn,
                      SectionCard(
                        radius: 14,
                        borderSide: tokenSettingsBorder(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Expanded(
                                  child: ExcludeSemantics(
                                    child: IosCardPress(
                                      baseColor: Colors.transparent,
                                      onTap: () => s.setShowTotalTokens(
                                        !s.showTotalTokens,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Text(
                                            l.tokenUsageShowWholeTurn,
                                            style: const TextStyle(
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                IosSwitch(
                                  focusable: true,
                                  value: s.showTotalTokens,
                                  onChanged: s.setShowTotalTokens,
                                  semanticLabel: l.tokenUsageShowWholeTurn,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    note(l.displaySettingsPageShowTotalTokensSubtitle),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row of the legacy card's per-row switch list. The row has no sample
/// value: the legacy card renders its own units, and a fake sample there would
/// contradict what the card actually prints.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.row});
  final TokenDetailRow row;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final s = context.watch<SettingsProvider>();
    final selected = s.tokenDetailRows.contains(row);
    final enabled = !selected || s.tokenDetailRows.length > 1;
    final label = row.label(l);
    return Semantics(
      checked: selected,
      enabled: enabled,
      label: label,
      child: IosCardPress(
        baseColor: Colors.transparent,
        borderRadius: BorderRadius.zero,
        onTap: enabled ? () => s.toggleTokenDetailRow(row) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 41),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: const TextStyle(fontSize: 15)),
                  ),
                  IosCheckbox(
                    value: selected,
                    onChanged: enabled
                        ? (_) => s.toggleTokenDetailRow(row)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});
  final TokenFooterItem item;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final s = context.watch<SettingsProvider>();
    final selected = s.tokenFooterItems.contains(item);
    final enabled = !selected || s.tokenFooterItems.length > 1;
    final label = item.label(l);
    final example = TokenUsagePreview.data.inlineValue(
      item,
      tokenFooterLocalizations(l, useEnglish: s.useEnglishTokenFooter),
      TokenUsagePreview.data.turn,
      TokenUsagePreview.price,
    )!;
    return Semantics(
      checked: selected,
      enabled: enabled,
      label: label,
      child: IosCardPress(
        baseColor: Colors.transparent,
        borderRadius: BorderRadius.zero,
        onTap: enabled ? () => s.toggleTokenFooterItem(item) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 41),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: const TextStyle(fontSize: 15)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      example,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: .64),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IosCheckbox(
                    value: selected,
                    onChanged: enabled
                        ? (_) => s.toggleTokenFooterItem(item)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
