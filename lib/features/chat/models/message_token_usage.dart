import '../../../core/models/chat_message.dart';
import '../../../core/models/token_usage.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/utils/model_cost.dart';
import '../../../core/utils/token_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/app_localizations_en.dart';

typedef TokenUsageModel = ({int? window, UsagePrice? price});
typedef TokenCost = ({String amount, String? savings, Set<int> thresholds});

final _english = AppLocalizationsEn();

AppLocalizations tokenFooterLocalizations(
  AppLocalizations app, {
  required bool useEnglish,
}) => useEnglish ? _english : app;

/// The final request determines context occupancy. Output speed uses the entire
/// reply because the timer spans every request, including tool continuations.
class MessageTokenUsage {
  const MessageTokenUsage({
    required this.turn,
    this.subtaskTokens = 0,
    this.last,
    this.requestUsages = const [],
    this.messageId,
    this.requests,
    this.durationMs,
    this.firstResponseMs,
    this.firstTokenMs,
    this.conversationId,
    this.providerId,
    this.modelId,
    this.timestamp,
  });

  MessageTokenUsage.fromMessage(ChatMessage message, {this.subtaskTokens = 0})
    : turn = message.tokenUsage,
      last = message.finishUsage,
      requestUsages = message.requestUsages,
      messageId = message.id,
      requests = message.requestCount,
      durationMs = message.durationMs,
      firstResponseMs = message.firstResponseMs,
      firstTokenMs = message.firstTokenMs,
      conversationId = message.conversationId,
      providerId = message.providerId,
      modelId = message.modelId,
      timestamp = message.timestamp;

  final int subtaskTokens;
  final TokenUsage turn;
  final TokenUsage? last;
  final List<TokenUsage> requestUsages;
  final String? messageId;
  final int? requests, durationMs, firstResponseMs, firstTokenMs;
  final String? conversationId, providerId, modelId;

  /// When the reply was stored: split pricing picks its side from this rather
  /// than from the moment the card happens to be drawn.
  final DateTime? timestamp;

  TokenUsage get _turnUsage => requests == 1 ? turn.withInferredSplit() : turn;

  TokenUsage forScope(bool wholeTurn) =>
      wholeTurn ? _turnUsage : last?.withInferredSplit() ?? _turnUsage;

  /// The cache hit rate is a whole-turn metric. A later request (e.g. a tool
  /// continuation) often reports no cache counters at all, so deriving the
  /// rate from the scoped usage makes the row appear and disappear at random.
  TokenUsage get cacheRateUsage => _turnUsage;
  /// Null means the ledger is needed. Even a small aggregate can omit a
  /// request if the provider didn't report usage for one of the tool rounds.
  List<TokenUsage>? _turnRequests(UsagePrice price) {
    final fixed = price.perRequestMicros != null;
    if (!fixed && price.tiers.isEmpty) return const [];
    if (requestUsages.isNotEmpty) {
      if (requestUsages.length < (requests ?? 0) ||
          (!fixed && requestUsages.any((u) => u.hasOnlyTotal))) {
        return null;
      }
      return requestUsages;
    }
    // A dispatch with no usage may have failed before the model responded.
    if (fixed && last == null && turn.totalTokens == 0) return null;
    final multi =
        (requests ?? 0) > 1 ||
        (last != null && last!.promptTokens != _turnUsage.promptTokens);
    if (!multi) return const [];
    return requests == 2 ? _turnUsage.splitPair(last) : null;
  }

  bool needsRequests(UsagePrice? price) =>
      price != null && _turnRequests(price) == null;

  TokenCost? costForScope(
    bool wholeTurn,
    UsagePrice? price, {
    List<TokenUsage> history = const [],
  }) {
    if (price == null) return null;
    final u = forScope(wholeTurn);
    final fixed = price.perRequestMicros;
    final split = wholeTurn || last == null
        ? _turnRequests(price)
        : const <TokenUsage>[];
    if (split == null) {
      // A partial history would undercharge a resumed reply. Estimated events
      // may add to the known counts when a provider omitted one of its reports.
      // Retries can dispatch more HTTP attempts than the provider bills.
      if (history.isEmpty ||
          (fixed != null && history.length < requestUsages.length)) {
        return null;
      }
      final combined = history.reduce((a, b) => a + b);
      // With no usage report the adapter estimates a total, while the ledger
      // estimates input and output separately. These totals need not agree.
      if (combined.promptTokens < u.promptTokens ||
          combined.completionTokens < u.completionTokens ||
          (fixed == null && combined.totalTokens < u.totalTokens)) {
        return null;
      }
    }
    final rounds = split ?? history;
    String format(num amount) => formatModelCost(
      ModelCost(amount: amount / 1000000, currency: price.currency),
    );
    if (fixed != null) {
      return (
        amount: format(fixed * (rounds.isEmpty ? 1 : rounds.length)),
        savings: null,
        thresholds: const <int>{},
      );
    }
    if (rounds.isEmpty && u.promptTokens == 0 && u.completionTokens == 0) {
      return null;
    }
    var micros = 0.0;
    var saved = 0.0;
    final thresholds = <int>{};
    for (final request in rounds.isEmpty ? [u] : rounds) {
      final rates = price.ratesFor(request.promptTokens);
      if (price.tiers.isNotEmpty) thresholds.add(rates.threshold);
      final cost = price.micros(request);
      micros += rounds.isEmpty ? cost : cost.roundToDouble();
      saved +=
          request.cachedTokens * (rates.input - rates.cacheRead) +
          request.cacheWriteTokens * (rates.input - rates.cacheWrite);
    }
    return (
      amount: format(micros),
      savings: saved > 0 && u.cachedTokens > 0 ? format(saved) : null,
      thresholds: thresholds,
    );
  }

  bool get canSwitchScope =>
      last != null &&
      ((requests ?? 0) > 1 ||
          subtaskTokens > 0 ||
          turn.totalTokens != last!.totalTokens);

  double? get speed {
    final output = _turnUsage.completionTokens;
    return (durationMs ?? 0) > 0 && output > 0
        ? output * 1000 / durationMs!
        : null;
  }

  TokenUsageModel resolveModel(SettingsProvider settings) {
    final provider = providerId?.trim();
    final model = modelId?.trim();
    if (provider == null ||
        provider.isEmpty ||
        model == null ||
        model.isEmpty) {
      return (window: null, price: null);
    }
    final config = settings.getProviderConfig(provider);
    final spec = ModelSpecResolver.instance.spec(config, model);
    return (
      window: spec.contextWindow,
      price: resolveUsagePrice(
        spec.pricing,
        claude: config.forModelProtocol(model).kind == ProviderKind.claude,
        priceRate: config.priceRateForModel(model),
        topUpRate: config.topUpRate,
        topUpCurrency: config.topUpCurrency,
        currency: settings.usageCurrency,
        at: timestamp,
      ),
    );
  }

  String? inlineValue(
    TokenFooterItem item,
    AppLocalizations l,
    TokenUsage u,
    UsagePrice? price, {
    bool wholeTurn = true,
    List<TokenUsage> history = const [],
  }) => switch (item) {
    TokenFooterItem.total => l.tokenDetailTotalTokens(
      formatTokenCount(
        u.totalTokens + (wholeTurn ? subtaskTokens : 0),
        round: true,
      ),
    ),
    TokenFooterItem.inputOutput
        when u.promptTokens > 0 || u.completionTokens > 0 =>
      '↑${formatTokenCount(u.promptTokens, round: true)} ↓${formatTokenCount(u.completionTokens, round: true)}',
    TokenFooterItem.cache when cacheRateUsage.promptTokens > 0 =>
      l.tokenUsageCachePercent(
        formatCacheHitRate(
          cacheRateUsage.cachedTokens / cacheRateUsage.promptTokens,
        ),
      ),
    TokenFooterItem.speed when speed != null => l.tokenDetailSpeed(
      speed!.toStringAsFixed(1),
    ),
    TokenFooterItem.duration when (durationMs ?? 0) > 0 =>
      l.tokenDetailDuration((durationMs! / 1000).toStringAsFixed(1)),
    TokenFooterItem.cost => costForScope(
      wholeTurn,
      price,
      history: history,
    )?.amount,
    TokenFooterItem.requests when (requests ?? 0) > 1 =>
      l.statsPageRequestCount(requests.toString()),
    _ => null,
  };
}

String tokenPercent(int part, int total) => '${(100 * part / total).round()}%';

String? tokenCost(TokenUsage u, UsagePrice? price) =>
    price == null || (u.promptTokens == 0 && u.completionTokens == 0)
    ? null
    : formatModelCost(
        ModelCost(amount: price.micros(u) / 1000000, currency: price.currency),
      );

String? tokenCacheSavings(TokenUsage u, UsagePrice? price) {
  if (price == null || u.cachedTokens <= 0) return null;
  final saved =
      u.cachedTokens * (price.input - price.cacheRead) +
      u.cacheWriteTokens * (price.input - price.cacheWrite);
  return saved > 0
      ? formatModelCost(
          ModelCost(amount: saved / 1000000, currency: price.currency),
        )
      : null;
}

extension TokenFooterItemLabel on TokenFooterItem {
  String label(AppLocalizations l) => switch (this) {
    TokenFooterItem.total => l.tokenUsageTotalItem,
    TokenFooterItem.inputOutput => l.tokenUsageInputOutput,
    TokenFooterItem.cache => l.tokenUsageCacheRate,
    TokenFooterItem.speed => l.tokenUsageSpeed,
    TokenFooterItem.duration => l.statsPageDurationColumn,
    TokenFooterItem.cost => l.statsPageCostColumn,
    TokenFooterItem.requests => l.tokenUsageRequests,
  };
}

extension TokenDetailRowLabel on TokenDetailRow {
  String label(AppLocalizations l) => switch (this) {
    TokenDetailRow.input => l.statsPageInputColumn,
    TokenDetailRow.output => l.statsPageOutputColumn,
    TokenDetailRow.cacheHitRate => l.tokenUsageCacheRate,
    TokenDetailRow.speed => l.tokenUsageSpeed,
    TokenDetailRow.firstResponse => l.tokenUsageFirstResponse,
    TokenDetailRow.firstOutput => l.tokenUsageFirstOutput,
    TokenDetailRow.duration => l.statsPageDurationColumn,
    TokenDetailRow.cost => l.statsPageCostColumn,
  };
}
