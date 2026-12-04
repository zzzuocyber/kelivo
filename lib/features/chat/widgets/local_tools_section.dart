import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:Kelivo/core/models/assistant.dart';
import 'package:Kelivo/core/providers/assistant_provider.dart';
import 'package:Kelivo/features/home/services/local_tool_labels.dart';
import 'package:Kelivo/features/home/services/local_tool_toggle.dart';
import 'package:Kelivo/features/home/services/local_tools_service.dart';
import 'package:Kelivo/icons/lucide_adapter.dart';
import 'package:Kelivo/l10n/app_localizations.dart';
import 'package:Kelivo/shared/widgets/ios_switch.dart';
import 'package:Kelivo/shared/widgets/ios_tactile.dart';
import 'package:Kelivo/shared/widgets/section_card.dart';
import 'package:Kelivo/theme/app_font_weights.dart';

import 'tools_sheet_row.dart';

/// Header key of the local tool block, kept for the widget tests that look it
/// up by name.
const Key localToolsGroupKey = ValueKey<String>('chat-tools-group-local');

Key localToolKey(String id) => ValueKey<String>('chat-tools-local-$id');

/// The twelve device-local tool switches, folded under the world book entry in
/// the composer ＋ sheet.
///
/// The header is a normal [ToolsSheetRow] so it sits in the same one-line
/// rhythm as its neighbours; opening it drops a two-column grid of compact
/// tiles underneath instead of a full-width row per tool.
class LocalToolsSection extends StatefulWidget {
  const LocalToolsSection({
    super.key,
    required this.assistantId,
    this.initiallyExpanded = false,
  });

  final String assistantId;
  final bool initiallyExpanded;

  @override
  State<LocalToolsSection> createState() => _LocalToolsSectionState();
}

class _LocalToolsSectionState extends State<LocalToolsSection> {
  late bool _expanded = widget.initiallyExpanded;

  void _toggle() {
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    if (DeviceLocalTools.iosDeviceToolsSupported) {
      // Weather / health availability is only known after the capability
      // prefetch resolves; rebuild once it does so those rows can appear.
      return FutureBuilder<bool>(
        future: DeviceLocalTools.prefetchIosCapabilities(),
        builder: (context, _) => _build(context),
      );
    }
    return _build(context);
  }

  Widget _build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final assistant = context.select<AssistantProvider, Assistant?>(
      (provider) => provider.getById(widget.assistantId),
    );
    if (assistant == null) return const SizedBox.shrink();
    final ids = availableLocalToolIds();
    final hasImageModel = watchHasDefaultImageModel(context);
    final enabled = assistant.localToolIds.toSet();
    if (!hasImageModel) enabled.remove(LocalToolNames.generateImage);
    final enabledCount = ids.where(enabled.contains).length;
    final cs = Theme.of(context).colorScheme;

    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ToolsSheetRow(
            key: localToolsGroupKey,
            icon: Lucide.Wrench,
            label: l10n.assistantEditPageLocalToolsTab,
            detail: '$enabledCount/${ids.length}',
            detailColor: enabledCount == 0
                ? cs.onSurface.withValues(alpha: 0.55)
                : cs.primary,
            onTap: _toggle,
            trailing: AnimatedRotation(
              turns: _expanded ? 0.25 : 0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Icon(
                Lucide.ChevronRight,
                size: 18,
                color: cs.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < ids.length; i += 2) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _tileRow(
                            context,
                            l10n,
                            assistant,
                            ids.sublist(
                              i,
                              i + 2 > ids.length ? ids.length : i + 2,
                            ),
                            enabled,
                            hasImageModel,
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  /// Two tiles per row, always — the image tool included. When it still needs
  /// a default model its hint shrinks into a second line under the label, so
  /// every tile keeps the same footprint instead of breaking the grid.
  Widget _tileRow(
    BuildContext context,
    AppLocalizations l10n,
    Assistant assistant,
    List<String> pair,
    Set<String> enabled,
    bool hasImageModel,
  ) {
    // IntrinsicHeight + stretch keeps the pair level when one tile carries a
    // second line of hint text.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tile(context, l10n, assistant, pair.first, enabled, hasImageModel),
          const SizedBox(width: 8),
          if (pair.length > 1)
            _tile(context, l10n, assistant, pair[1], enabled, hasImageModel)
          else
            const Spacer(),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    AppLocalizations l10n,
    Assistant assistant,
    String id,
    Set<String> enabled,
    bool hasImageModel,
  ) {
    final cs = Theme.of(context).colorScheme;
    final isOn = enabled.contains(id);
    final onColor = isOn ? cs.primary : cs.onSurface;
    final hint = id == LocalToolNames.generateImage && !hasImageModel
        ? l10n.creationSelectDefaultImage
        : null;
    final label = Text(
      localToolTitle(l10n, id),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        fontWeight: AppFontWeights.medium,
        color: onColor,
      ),
    );
    return Expanded(
      child: SizedBox(
        key: localToolKey(id),
        child: IosCardPress(
          borderRadius: BorderRadius.circular(14),
          baseColor: sheetTileColor(context),
          duration: const Duration(milliseconds: 260),
          onTap: () => unawaited(
            setLocalToolEnabled(
              context,
              assistant: assistant,
              toolId: id,
              value: !isOn,
            ),
          ),
          padding: const EdgeInsetsDirectional.only(
            start: 10,
            end: 8,
            top: 11,
            bottom: 11,
          ),
          child: Row(
            children: [
              Icon(localToolIcon(id), size: 18, color: onColor),
              const SizedBox(width: 8),
              Expanded(
                child: hint == null
                    ? label
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label,
                          Text(
                            hint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.2,
                              color: cs.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 4),
              IosSwitch(
                value: isOn,
                semanticLabel: localToolTitle(l10n, id),
                onChanged: (value) => unawaited(
                  setLocalToolEnabled(
                    context,
                    assistant: assistant,
                    toolId: id,
                    value: value,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
