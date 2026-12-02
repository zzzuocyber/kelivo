import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../core/utils/model_cost.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_semantic_colors.dart';
import '../models/message_token_usage.dart';

/// The usage breakdown as it looked before the typography rework: a flat card
/// that hugs its widest row, one icon + one line per metric.
class LegacyTokenDetailPopup extends StatelessWidget {
  const LegacyTokenDetailPopup({super.key, required this.data});

  final MessageTokenUsage data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    // The old footer reported the final request's tokens, while speed and the
    // timing rows always described the whole reply.
    final u = data.forScope(false);
    // Reasoning is the one counter the final request usually reports as zero
    // (some providers only attach it to the whole-turn total), so fall back to
    // the turn before dropping the row entirely.
    final reasoningTokens = u.reasoningTokens > 0
        ? u.reasoningTokens
        : data.turn.reasoningTokens;
    // Which of the eight rows the user kept on. A row whose data is missing
    // (no cache hit, no timing sample, no price) still drops out on its own.
    final visibleRows = context.select<SettingsProvider, Set<TokenDetailRow>>(
      (s) => s.tokenDetailRows,
    );
    bool shows(TokenDetailRow row) => visibleRows.contains(row);
    final rows = <Widget>[];
    void add(IconData icon, String text) =>
        rows.add(_buildRow(icon: icon, text: text, cs: cs));

    if (u.promptTokens > 0 && shows(TokenDetailRow.input)) {
      // Prompt total, with the cached count in parentheses but no label — the
      // row is already about prompt tokens, so `缓存` was just noise.
      add(
        Lucide.ArrowUp,
        u.cachedTokens > 0
            ? l.tokenDetailPromptTokensWithCache(u.promptTokens, u.cachedTokens)
            : l.tokenDetailPromptTokens(u.promptTokens),
      );
    }
    if (u.completionTokens > 0 && shows(TokenDetailRow.output)) {
      // Reasoning rides along in the output row: it is output the model wrote
      // before the answer, so a separate row repeated the same unit.
      add(
        Lucide.ArrowDown,
        reasoningTokens > 0
            ? l.tokenDetailCompletionTokensWithReasoning(
                u.completionTokens,
                reasoningTokens,
              )
            : l.tokenDetailCompletionTokens(u.completionTokens),
      );
    }
    if (shows(TokenDetailRow.cacheHitRate) &&
        data.cacheRateUsage.promptTokens > 0) {
      // Share of the prompt served from cache, measured over the whole turn:
      // the last request frequently reports no cache counters at all. Two
      // decimals so a nearly full hit does not round up to a flat 100%.
      final hitRate =
          (data.cacheRateUsage.cachedTokens * 100 /
                  data.cacheRateUsage.promptTokens)
              .toStringAsFixed(2);
      add(Lucide.Database, l.tokenDetailCacheHitRate(hitRate));
    }
    if (data.speed case final speed? when shows(TokenDetailRow.speed)) {
      add(Lucide.Zap, l.tokenDetailSpeed(speed.toStringAsFixed(1)));
    }
    if (data.firstResponseMs case final ms?
        when ms >= 0 && shows(TokenDetailRow.firstResponse)) {
      add(
        Lucide.Activity,
        l.tokenDetailFirstResponse((ms / 1000).toStringAsFixed(2)),
      );
    }
    if (data.firstTokenMs case final ms?
        when ms >= 0 && shows(TokenDetailRow.firstOutput)) {
      add(
        Lucide.Timer,
        l.tokenDetailFirstOutput((ms / 1000).toStringAsFixed(2)),
      );
    }
    if (data.durationMs case final ms?
        when ms > 0 && shows(TokenDetailRow.duration)) {
      add(Lucide.clock, l.tokenDetailDuration((ms / 1000).toStringAsFixed(1)));
    }
    final price = context.select<SettingsProvider, UsagePrice?>(
      (s) => data.resolveModel(s).price,
    );
    final cost = shows(TokenDetailRow.cost) ? tokenCost(u, price) : null;
    if (cost != null) add(Lucide.Coins, l.tokenDetailCost(cost));

    if (rows.isEmpty) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // This card floats over the wallpaper, so it must take its fill from
          // the same (possibly conversation-local) theme as its text. The
          // global-resolving `overlaySurface` gave a light fill under the dark
          // theme's white ink, i.e. an unreadable white-on-white card.
          color: context.floatingCardSurface,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.06),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: SingleChildScrollView(
          primary: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const SizedBox(height: 4),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRow({
    required IconData icon,
    required String text,
    required ColorScheme cs,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: cs.onSurface.withValues(alpha: 0.5)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.8),
            ),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
