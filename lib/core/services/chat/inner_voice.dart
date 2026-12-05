import '../../models/conversation.dart';
import '../../utils/token_estimator.dart';
import 'chat_service.dart';

/// 心声：助手回复之后的一句「没说出口的心里话」（自加）。
///
/// 只作用于**当前对话**，不是全局设置。全部存在对话扩展字段里，
/// 跟颜色模式、世界书绑定同一套做法，不动数据库结构：
///   innerVoice.config = { enabled, prompt, providerId, modelId,
///                        worldBookIds, trigger, thinking }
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

  final bool enabled;

  /// 心声生成词。空着时用内置默认（见 [defaultPrompt]）。
  final String prompt;

  /// 心声专用模型；没选就跟当前助手的对话模型，再兜底全局当前模型。
  final String? providerId;
  final String? modelId;

  /// 只给心声用的世界书，与主对话的世界书互不影响。
  final List<String> worldBookIds;

  final InnerVoiceTrigger trigger;

  /// 生成心声时要不要让模型先思考。思考内容不落盘、不显示。
  final bool thinking;

  /// 送进去的上下文范围：false = 只给这一条回复（默认），true = 带上整段对话。
  final bool fullContext;

  const InnerVoiceConfig({
    this.enabled = false,
    this.prompt = '',
    this.providerId,
    this.modelId,
    this.worldBookIds = const [],
    this.trigger = InnerVoiceTrigger.manual,
    this.thinking = false,
    this.fullContext = false,
  });

  static const InnerVoiceConfig initial = InnerVoiceConfig();

  /// 提示词留空时用这一句，避免新对话点爱心什么都不发生。
  static const String defaultPrompt =
      '你刚说完上面那段话。用第一人称，写一句你没说出口的心里话。'
      '只要一句话，不复述原文，不加引号，不加解释。';

  bool get hasModel => providerId != null && modelId != null;

  factory InnerVoiceConfig.fromExtras(Map<String, dynamic>? extras) {
    final raw = extras?[extrasKey];
    if (raw is! Map) return initial;
    final ids = raw['worldBookIds'];
    return InnerVoiceConfig(
      enabled: raw['enabled'] == true,
      prompt: raw['prompt'] is String ? raw['prompt'] as String : '',
      providerId: raw['providerId'] is String
          ? raw['providerId'] as String
          : null,
      modelId: raw['modelId'] is String ? raw['modelId'] as String : null,
      worldBookIds: ids is List
          ? ids.whereType<String>().toSet().toList(growable: false)
          : const [],
      trigger: InnerVoiceTrigger.parse(raw['trigger']),
      thinking: raw['thinking'] == true,
      fullContext: raw['fullContext'] == true,
    );
  }

  static InnerVoiceConfig of(Conversation? conversation) =>
      fromExtras(conversation?.extras);

  Map<String, dynamic> applyTo(Map<String, dynamic> extras) {
    final next = Map<String, dynamic>.from(extras);
    next[extrasKey] = <String, dynamic>{
      'enabled': enabled,
      'prompt': prompt,
      'providerId': providerId,
      'modelId': modelId,
      'worldBookIds': worldBookIds,
      'trigger': trigger.value,
      'thinking': thinking,
      'fullContext': fullContext,
    };
    return next;
  }

  InnerVoiceConfig copyWith({
    bool? enabled,
    String? prompt,
    String? providerId,
    String? modelId,
    bool clearModel = false,
    List<String>? worldBookIds,
    InnerVoiceTrigger? trigger,
    bool? thinking,
    bool? fullContext,
  }) {
    return InnerVoiceConfig(
      enabled: enabled ?? this.enabled,
      prompt: prompt ?? this.prompt,
      providerId: clearModel ? null : (providerId ?? this.providerId),
      modelId: clearModel ? null : (modelId ?? this.modelId),
      worldBookIds: worldBookIds ?? this.worldBookIds,
      trigger: trigger ?? this.trigger,
      thinking: thinking ?? this.thinking,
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

  /// 一个对话最多留这么多条，避免扩展字段越滚越大。
  static const int maxEntries = 50;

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
  /// 超出 [maxEntries] 时按插入顺序丢掉最早的几条。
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
      while (current.length > maxEntries) {
        current.remove(current.keys.first);
      }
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

  /// 条数硬上限；真正的约束是按模型窗口在生成时裁。
  static const int maxEntries = 200;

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

  static Map<String, dynamic> withAppended(
    Map<String, dynamic> extras,
    String text,
  ) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return extras;
    final current = List<String>.from(fromExtras(extras))..add(trimmed);
    while (current.length > maxEntries) {
      current.removeAt(0);
    }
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
