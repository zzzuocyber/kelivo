import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/database/usage_ledger_repository.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/services/usage/usage_recorder.dart';
import '../../../core/utils/model_cost.dart';
import '../../../desktop/widgets/desktop_form_dialog.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/responsive/screen_type_helper.dart';
import '../../../shared/widgets/custom_bottom_sheet.dart';
import '../../../shared/widgets/ios_text_button.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../utils/platform_utils.dart';
import '../../stats/utils/stats_format.dart';

/// Opens the spend summary of one conversation: every request tied to a
/// message that still exists, split by model.
Future<void> showConversationCostPanel(
  BuildContext context,
  String conversationId,
) async {
  final chat = context.read<ChatService>();
  final title = AppLocalizations.of(context)!.conversationCostTitle;
  // Desktop windows can be narrower than the tablet breakpoint. Width controls
  // density, not whether a desktop app opens a mobile bottom sheet.
  final desktop =
      PlatformUtils.isDesktopTarget || ResponsiveHelper.isDesktop(context);
  Widget panel(ScrollController? scroll) => ConversationCostPanel(
    conversationId: conversationId,
    chat: chat,
    scrollController: scroll,
  );
  if (desktop) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => DesktopFormDialog(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: SizedBox(
          width: 560,
          height: math.max(
            0,
            math.min(680, MediaQuery.sizeOf(dialogContext).height - 48),
          ),
          child: Column(
            children: [
              DesktopFormDialogHeader(
                title: title,
                closeTooltip: MaterialLocalizations.of(
                  context,
                ).closeButtonLabel,
                onClose: () => Navigator.pop(dialogContext),
              ),
              Expanded(child: panel(null)),
            ],
          ),
        ),
      ),
    );
  } else {
    await showCustomBottomSheet<void>(
      context: context,
      title: title,
      partialHeightFactor: 0.62,
      expandedHeightFactor: 0.92,
      builder: (_, scroll) => panel(scroll),
    );
  }
}

class ConversationCostPanel extends StatefulWidget {
  const ConversationCostPanel({
    super.key,
    required this.conversationId,
    required this.chat,
    this.scrollController,
  });

  final String conversationId;
  final ChatService chat;
  final ScrollController? scrollController;

  @override
  State<ConversationCostPanel> createState() => _ConversationCostPanelState();
}

class _ConversationCostPanelState extends State<ConversationCostPanel> {
  UsageConversationCost? _cost;
  UsageCurrency? _currency;
  bool _failed = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    UsageRecorder.instance.revision.addListener(_onUsageChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currency = context.watch<SettingsProvider>().usageCurrency;
    if (identical(currency, _currency)) return;
    _currency = currency;
    _load();
  }

  @override
  void dispose() {
    UsageRecorder.instance.revision.removeListener(_onUsageChanged);
    super.dispose();
  }

  void _onUsageChanged() {
    if (mounted) _load();
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  Future<void> _load() async {
    final loadId = ++_loadId;
    try {
      final settings = context.read<SettingsProvider>();
      final recorder = UsageRecorder.instance;
      // A reply can finish just before its batch is written to the ledger.
      if (recorder.isAttached) await recorder.flush();
      final ledger = await widget.chat.usageLedger();
      await ledger.priceBackfillOnce(settings.usagePriceFor);
      final cost = await ledger.conversationCost(
        widget.conversationId,
        currency: settings.usageCurrency,
      );
      if (!mounted || loadId != _loadId) return;
      setState(() {
        _cost = cost;
        _failed = false;
      });
    } catch (error) {
      debugPrint('[ConversationCost] Load failed: $error');
      if (!mounted || loadId != _loadId) return;
      setState(() => _failed = _cost == null);
    }
  }

  String _modelName(
    BuildContext context,
    AppLocalizations l10n,
    String providerId,
    String modelId,
  ) {
    if (modelId.isEmpty) return l10n.statsPageUnknownModel;
    final config = context.read<SettingsProvider>().providerConfigs[providerId];
    if (config == null) return modelId;
    return ModelSpecResolver.instance
            .resolve(config, modelId)
            .override
            .displayName ??
        modelId;
  }

  String _providerName(
    BuildContext context,
    AppLocalizations l10n,
    String providerId,
  ) {
    if (providerId.isEmpty) return l10n.statsPageUnknownProvider;
    final config = context.read<SettingsProvider>().providerConfigs[providerId];
    final name = config?.name.trim() ?? '';
    return name.isEmpty ? providerId : name;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    final currency = settings.usageCurrency;
    final cost = _cost;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = constraints.maxWidth >= 520 ? 24.0 : 16.0;
        if (cost == null) {
          if (_failed) {
            return ListView(
              controller: widget.scrollController,
              padding: EdgeInsets.fromLTRB(inset, 48, inset, 36),
              children: [
                Column(
                  children: [
                    Icon(Lucide.CircleAlert, size: 28, color: cs.error),
                    const SizedBox(height: 14),
                    Text(
                      l10n.conversationCostLoadFailed,
                      style: TextStyle(fontSize: 14, color: cs.error),
                    ),
                    const SizedBox(height: 6),
                    IosTextButton(label: l10n.retry, onPressed: _retry),
                  ],
                ),
              ],
            );
          }
          return const Center(child: CupertinoActivityIndicator());
        }
        if (cost.requests == 0) {
          return ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(inset, 48, inset, 36),
            children: [
              Column(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: context.appColors.surfaceCardFill,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Lucide.Coins,
                      size: 28,
                      color: cs.onSurface.withValues(alpha: 0.35),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    l10n.conversationCostEmpty,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: AppFontWeights.medium,
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        final muted = cs.onSurface.withValues(alpha: 0.55);
        final series = context.appColors.chartSeries;
        return ListView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(inset, 12, inset, 24),
          children: [
            SectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.conversationCostTotal,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatStatsCost(cost.costMicros, currency.display),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: AppFontWeights.emphasis,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.conversationCostMeta(
                      formatStatsCount(cost.requests),
                      formatStatsTokens(cost.tokens),
                    ),
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  if (cost.unpricedRequests > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Lucide.CircleAlert,
                            size: 14,
                            color: cs.onSurface.withValues(alpha: 0.45),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.conversationCostUnpriced(
                              cost.unpricedRequests,
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: cs.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                l10n.conversationCostByModel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: AppFontWeights.semibold,
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
            SectionCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, model) in cost.models.indexed) ...[
                    if (index > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        thickness: 0.6,
                        color: context.appColors.hairline,
                      ),
                    _ModelCostRow(
                      model: model,
                      name: _modelName(
                        context,
                        l10n,
                        model.providerId,
                        model.modelId,
                      ),
                      provider: _providerName(context, l10n, model.providerId),
                      currency: currency,
                      totalCostMicros: cost.costMicros,
                      color: series[index % series.length],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ModelCostRow extends StatelessWidget {
  const _ModelCostRow({
    required this.model,
    required this.name,
    required this.provider,
    required this.currency,
    required this.totalCostMicros,
    required this.color,
  });

  final UsageConversationModelCost model;
  final String name;
  final String provider;
  final UsageCurrency currency;
  final int totalCostMicros;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final muted = cs.onSurface.withValues(alpha: 0.55);
    final share = totalCostMicros > 0
        ? model.costMicros / totalCostMicros
        : 0.0;
    final allUnpriced =
        model.requests > 0 && model.unpricedRequests == model.requests;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: AppFontWeights.semibold,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      provider,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    allUnpriced
                        ? l10n.statsPageUnpriced
                        : formatStatsCost(model.costMicros, currency.display),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: AppFontWeights.semibold,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    allUnpriced ? '—' : formatStatsPercent(share),
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 5,
              color: color.withValues(alpha: 0.12),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: share.clamp(0.0, 1.0),
                heightFactor: 1,
                child: ColoredBox(color: color),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.conversationCostMeta(
              formatStatsCount(model.requests),
              formatStatsTokens(model.tokens),
            ),
            style: TextStyle(fontSize: 11, color: muted),
          ),
        ],
      ),
    );
  }
}
