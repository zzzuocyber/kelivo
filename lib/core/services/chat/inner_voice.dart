import '../../models/conversation.dart';
import '../../models/reasoning_request.dart';
import '../../models/token_usage.dart';
import '../../utils/model_cost.dart';
import '../../utils/token_estimator.dart';
import 'chat_service.dart';

/// 心声：助手回复之后的一句「没说出口的心里话」（自加）。
///
/// 只作用于**当前对话**，不是全局设置。全部存在对话扩展字段里，
/// 跟颜色模式、世界书绑定同一套做法，不动数据库结构：
///   innerVoice.config = { enabled, prompt, providerId, modelId,
///                        worldBookIds, injectionIds, trigger, reasoning }
///   innerVoice.items  = { messageId: 心声正文 }
///
/// 没有这两个键就是「没开、也没有任何心声」，老对话天然兼容。
enum InnerVoiceTrigger {
  /// 每条助手消息生成完，自动补一段。
  always,

  /// 点一下气泡下的爱心才生成。
  manual;

  static const String _valueAlways = 'always';
  static const String _valueManual = 'manual';

  String get value =>
      this == InnerVoiceTrigger.always ? _valueAlways : _valueManual;

  static InnerVoiceTrigger parse(Object? raw) =>
      raw == _valueAlways ? InnerVoiceTrigger.always : InnerVoiceTrigger.manual;
}

class InnerVoiceConfig {
  static const String extrasKey = 'innerVoice.config';

  /// 默认显示名。空着就用它；改了只影响界面，不进提示词。
  static const String defaultLabel = '附言';

  final bool enabled;

  /// 这个对话里它叫什么（可以叫旁白、弹幕、OS，随便）。
  final String label;

  /// 心声生成词。空着时用内置默认（见 [defaultPrompt]）。
  final String prompt;

  /// 心声专用模型；没选就跟当前助手的对话模型，再兜底全局当前模型。
  final String? providerId;
  final String? modelId;

  /// 只给心声用的世界书，与主对话的世界书互不影响。
  final List<String> worldBookIds;

  /// 世界书的条目级覆盖（entryId → 是否注入）。缺省跟随世界书页那个开关，
  /// 只有在这个面板里点过的条目才存下来。
  final Map<String, bool> worldBookEntryStates;

  /// 只给心声用的指令注入项，同样与主对话互不影响。
  final List<String> injectionIds;

  final InnerVoiceTrigger trigger;

  /// 生成时用哪一档思考；null = 不思考。
  ///
  /// 存整个 request 而不是 bool，是因为不同模型档位不一样（低/中/高、
  /// 或者按 token 预算），面板里选什么就原样发给模型什么。思考内容
  /// 不落盘、不显示，也不会进下一轮的上下文。
  final ReasoningRequest? reasoning;

  /// 送进去的上下文范围：false = 只给这一条回复（默认），true = 带上整段对话。
  final bool fullContext;

  const InnerVoiceConfig({
    this.enabled = false,
    this.label = '',
    this.prompt = '',
    this.providerId,
    this.modelId,
    this.worldBookIds = const [],
    this.worldBookEntryStates = const {},
    this.injectionIds = const [],
    this.trigger = InnerVoiceTrigger.manual,
    this.reasoning,
    this.fullContext = false,
  });

  static const InnerVoiceConfig initial = InnerVoiceConfig();

  /// 界面上显示的名字：没起名就用「附言」。
  String get displayName {
    final name = label.trim();
    return name.isEmpty ? defaultLabel : name;
  }

  /// 提示词留空时用这一句，避免新对话点爱心什么都不发生。
  static const String defaultPrompt =
      '你刚说完上面那段话。用第一人称，写一句你没说出口的心里话。'
      '只要一句话，不复述原文，不加引号，不加解释。';

  bool get hasModel => providerId != null && modelId != null;

  factory InnerVoiceConfig.fromExtras(Map<String, dynamic>? extras) {
    final raw = extras?[extrasKey];
    if (raw is! Map) return initial;
    final ids = raw['worldBookIds'];
    final injectionIds = raw['injectionIds'];
    final entryStates = raw['worldBookEntryStates'];
    return InnerVoiceConfig(
      enabled: raw['enabled'] == true,
      label: raw['label'] is String ? raw['label'] as String : '',
      prompt: raw['prompt'] is String ? raw['prompt'] as String : '',
      providerId: raw['providerId'] is String
          ? raw['providerId'] as String
          : null,
      modelId: raw['modelId'] is String ? raw['modelId'] as String : null,
      worldBookIds: _stringList(ids),
      worldBookEntryStates: _boolMap(entryStates),
      injectionIds: _stringList(injectionIds),
      trigger: InnerVoiceTrigger.parse(raw['trigger']),
      // 老对话只存了 thinking 布尔，升级时按「自动」这一档接手。
      reasoning: raw['reasoning'] is Map
          ? ReasoningRequest.fromJson(
              Map<String, dynamic>.from(raw['reasoning'] as Map),
            )
          : (raw['thinking'] == true ? ReasoningRequest.auto : null),
      fullContext: raw['fullContext'] == true,
    );
  }

  static List<String> _stringList(Object? raw) => raw is List
      ? raw.whereType<String>().toSet().toList(growable: false)
      : const [];

  static Map<String, bool> _boolMap(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is bool)
          entry.key as String: entry.value as bool,
    };
  }

  /// 构造函数只能带类名调用，类内裸写 `fromExtras(...)` 会报 Method not found。
  static InnerVoiceConfig of(Conversation? conversation) =>
      InnerVoiceConfig.fromExtras(conversation?.extras);

  Map<String, dynamic> applyTo(Map<String, dynamic> extras) {
    final next = Map<String, dynamic>.from(extras);
    next[extrasKey] = <String, dynamic>{
      'enabled': enabled,
      'label': label,
      'prompt': prompt,
      'providerId': providerId,
      'modelId': modelId,
      'worldBookIds': worldBookIds,
      'worldBookEntryStates': worldBookEntryStates,
      'injectionIds': injectionIds,
      'trigger': trigger.value,
      'reasoning': reasoning?.toJson(),
      'fullContext': fullContext,
    };
    return next;
  }

  InnerVoiceConfig copyWith({
    bool? enabled,
    String? label,
    String? prompt,
    String? providerId,
    String? modelId,
    bool clearModel = false,
    List<String>? worldBookIds,
    Map<String, bool>? worldBookEntryStates,
    List<String>? injectionIds,
    InnerVoiceTrigger? trigger,
    ReasoningRequest? reasoning,
    bool clearReasoning = false,
    bool? fullContext,
  }) {
    return InnerVoiceConfig(
      enabled: enabled ?? this.enabled,
      label: label ?? this.label,
      prompt: prompt ?? this.prompt,
      providerId: clearModel ? null : (providerId ?? this.providerId),
      modelId: clearModel ? null : (modelId ?? this.modelId),
      worldBookIds: worldBookIds ?? this.worldBookIds,
      worldBookEntryStates: worldBookEntryStates ?? this.worldBookEntryStates,
      injectionIds: injectionIds ?? this.injectionIds,
      trigger: trigger ?? this.trigger,
      reasoning: clearReasoning ? null : (reasoning ?? this.reasoning),
      fullContext: fullContext ?? this.fullContext,
    );
  }

  static Future<void> save(
    ChatService chat,
    String conversationId,
    InnerVoiceConfig config,
  ) {
    return chat.updateConversationExtras(
      conversationId,
      (current) => config.applyTo(current),
    );
  }
}

/// 每条消息的心声正文，按 messageId 存。
class InnerVoiceItems {
  static const String extrasKey = 'innerVoice.items';

  static Map<String, String> fromExtras(Map<String, dynamic>? extras) {
    final raw = extras?[extrasKey];
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  static Map<String, String> of(Conversation? conversation) =>
      fromExtras(conversation?.extras);

  /// 写入/删除一条心声（[text] 为空即删除），返回新的扩展字段。
  ///
  /// 不设条数上限：语c 一个对话上千条很正常，聊天窗口能翻到哪条就该有哪条。
  static Map<String, dynamic> withItem(
    Map<String, dynamic> extras,
    String messageId,
    String? text,
  ) {
    final current = Map<String, String>.from(fromExtras(extras));
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty) {
      current.remove(messageId);
    } else {
      current.remove(messageId);
      current[messageId] = trimmed;
    }
    final next = Map<String, dynamic>.from(extras);
    if (current.isEmpty) {
      next.remove(extrasKey);
    } else {
      next[extrasKey] = current;
    }
    return next;
  }
}

/// 心声自己的上下文：按时间顺序记下「想过什么」（自加）。
///
/// 与主对话上下文彻底隔离，这是刻意的设计而不是巧合：
/// - 这里的内容**永远不进**主对话的 messages，所以不占主对话 token；
/// - 主对话的压缩、清空上下文只动 context operation，碰不到这里；
/// - 只由心声生成成功时追加，只由「清空上下文（心声）」清空。
///
/// 心声不能反向喂给对话模型——否则同一句话既是回复的注释又要算进下一轮
/// 输入，token 归属和清空边界会同时失去定义。要加功能时不要打破这一条。
class InnerVoiceContext {
  static const String extrasKey = 'innerVoice.context';

  static List<String> fromExtras(Map<String, dynamic>? extras) {
    final raw = extras?[extrasKey];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty) item,
    ];
  }

  static List<String> of(Conversation? conversation) =>
      fromExtras(conversation?.extras);

  static int tokens(List<String> entries) {
    var total = 0;
    for (final entry in entries) {
      total += estimateTokens(entry);
    }
    return total;
  }

  /// 只在尾部追加，绝不从头部丢——这是缓存能不能命中的分界线。
  ///
  /// 条数不设上限：语c 上千条心声也就两三万 token，几百 KB 文本，
  /// 裁掉反而既丢内容又让每轮前缀错位、缓存全刷。
  static Map<String, dynamic> withAppended(
    Map<String, dynamic> extras,
    String text,
  ) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return extras;
    final current = List<String>.from(fromExtras(extras))..add(trimmed);
    final next = Map<String, dynamic>.from(extras);
    next[extrasKey] = current;
    return next;
  }

  /// 重新生成某条回复时摘掉上一次的心声。只认末尾那一条，对不上就不动。
  static Map<String, dynamic> withoutLast(
    Map<String, dynamic> extras,
    String text,
  ) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return extras;
    final current = List<String>.from(fromExtras(extras));
    if (current.isEmpty || current.last != trimmed) return extras;
    current.removeLast();
    final next = Map<String, dynamic>.from(extras);
    if (current.isEmpty) {
      next.remove(extrasKey);
    } else {
      next[extrasKey] = current;
    }
    return next;
  }

  /// 只清「模型记得的」，气泡上已经显示的心声正文不动。
  static Map<String, dynamic> cleared(Map<String, dynamic> extras) {
    return Map<String, dynamic>.from(extras)..remove(extrasKey);
  }

  static Future<void> save(
    ChatService chat,
    String conversationId,
    Map<String, dynamic> Function(Map<String, dynamic> current) update,
  ) {
    return chat.updateConversationExtras(conversationId, update);
  }
}

/// 心声每一轮的用量快照（自加）。
///
/// 只活在内存里：不写扩展字段、不写日志、卸载或重启就没了。
/// 跟账本是两笔账——账本记全部模型请求，这里只看「附言」这一条。
class InnerVoiceUsageRecord {
  const InnerVoiceUsageRecord({
    required this.time,
    required this.providerId,
    required this.modelId,
    required this.usage,
    required this.cost,
    required this.estimated,
  });

  final DateTime time;
  final String providerId;
  final String modelId;
  final TokenUsage usage;
  final ModelCost? cost;

  /// provider 没报 token 时账本用的是本地估算，不能当真实用量看。
  final bool estimated;

  /// 缓存命中率，输入为 0 或没有命中数据返回 null（界面显示「—」）。
  double? get cacheRate {
    if (estimated || usage.promptTokens <= 0) return null;
    final cached = usage.cachedTokens;
    if (cached <= 0) return 0;
    return cached / usage.promptTokens;
  }
}

/// 附言 tokens 统计：按对话分开，只留最近 20 轮（自加）。
///
/// 纯内存临时数据，重启即空；不进对话 extras，也不进账本。
class InnerVoiceUsageLog {
  InnerVoiceUsageLog._();

  static const int keep = 20;
  static final Map<String, List<InnerVoiceUsageRecord>> _byConversation =
      <String, List<InnerVoiceUsageRecord>>{};

  static List<InnerVoiceUsageRecord> of(String conversationId) =>
      List<InnerVoiceUsageRecord>.unmodifiable(
        _byConversation[conversationId] ?? const <InnerVoiceUsageRecord>[],
      );

  /// 新一轮插在最前，超过 20 条丢最旧的。
  static void add(String conversationId, InnerVoiceUsageRecord record) {
    final list = _byConversation.putIfAbsent(
      conversationId,
      () => <InnerVoiceUsageRecord>[],
    );
    list.insert(0, record);
    if (list.length > keep) list.removeRange(keep, list.length);
  }
}
