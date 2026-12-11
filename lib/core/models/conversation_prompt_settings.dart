import 'assistant.dart';

/// Prompt overrides owned by a conversation, persisted in its Drift extras.
class ConversationPromptSettings {
  static const systemPromptKey = 'prompt.system';
  static const instructionIdsKey = 'prompt.instructionIds';
  static const worldBookIdsKey = 'prompt.worldBookIds';
  static const worldBookEntryStatesKey = 'prompt.worldBookEntryStates';

  /// 本对话启用的正则库规则 id（对话面板里勾的那些）。
  ///
  /// 只有 [hasRegexScope] 为真时才作数：没动过开关的对话不写这个 key，
  /// 直接跟随助手的 `regexLibraryRefs`，免得老对话突然一条正则都不跑。
  static const regexIdsKey = 'prompt.regexIds';

  final String systemPrompt;
  final List<String> instructionIds;
  final List<String> worldBookIds;

  /// Per-entry switches for this conversation only, keyed by entry id.
  ///
  /// Missing means "follow the entry's own switch" — so a conversation that
  /// never touched an entry keeps behaving exactly like the world book page.
  final Map<String, bool> worldBookEntryStates;

  /// 正则库规则 id 集合；[hasRegexScope] 为假时这个字段无意义。
  final List<String> regexIds;

  /// 本对话是否已经改过正则开关。假 = 跟随助手。
  final bool hasRegexScope;

  const ConversationPromptSettings({
    this.systemPrompt = '',
    this.instructionIds = const [],
    this.worldBookIds = const [],
    this.worldBookEntryStates = const {},
    this.regexIds = const [],
    this.hasRegexScope = false,
  });

  factory ConversationPromptSettings.fromExtras(Map<String, dynamic> extras) {
    List<String> ids(String key) {
      final raw = extras[key];
      return raw is List ? raw.whereType<String>().toSet().toList() : const [];
    }

    Map<String, bool> states(String key) {
      final raw = extras[key];
      if (raw is! Map) return const {};
      return {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is bool)
            entry.key as String: entry.value as bool,
      };
    }

    return ConversationPromptSettings(
      systemPrompt: extras[systemPromptKey] is String
          ? extras[systemPromptKey] as String
          : '',
      instructionIds: ids(instructionIdsKey),
      worldBookIds: ids(worldBookIdsKey),
      worldBookEntryStates: states(worldBookEntryStatesKey),
      regexIds: ids(regexIdsKey),
      hasRegexScope: extras.containsKey(regexIdsKey),
    );
  }

  String effectiveSystemPrompt(Assistant? assistant) =>
      assistant?.allowConversationSystemPrompt == true &&
          systemPrompt.trim().isNotEmpty
      ? systemPrompt
      : assistant?.systemPrompt ?? '';

  Map<String, dynamic> applyTo(Map<String, dynamic> extras) {
    final next = Map<String, dynamic>.from(extras);
    for (final key in [
      systemPromptKey,
      instructionIdsKey,
      worldBookIdsKey,
      worldBookEntryStatesKey,
      regexIdsKey,
    ]) {
      next.remove(key);
    }
    if (systemPrompt.isNotEmpty) next[systemPromptKey] = systemPrompt;
    if (instructionIds.isNotEmpty) {
      next[instructionIdsKey] = List<String>.from(instructionIds);
    }
    if (worldBookIds.isNotEmpty) {
      next[worldBookIdsKey] = List<String>.from(worldBookIds);
    }
    if (worldBookEntryStates.isNotEmpty) {
      next[worldBookEntryStatesKey] = Map<String, bool>.from(
        worldBookEntryStates,
      );
    }
    // 空集也要写：用户可能是「本对话一条正则都不用」，那是有意义的显式状态。
    if (hasRegexScope) next[regexIdsKey] = List<String>.from(regexIds);
    return next;
  }
}

/// 给发送 / 渲染管线用的读取器（不依赖 BuildContext）。
///
/// 返回 null 表示「不受对话级开关限制」，行为与加这个功能之前完全一致：
/// 助手没开「允许对话内覆盖」、或这段对话从没动过正则开关，都走这条。
Set<String>? conversationActiveLibraryRuleIds(
  Map<String, dynamic>? extras,
  Assistant? assistant,
) {
  if (assistant?.allowConversationPromptInjection != true) return null;
  if (extras == null) return null;
  final settings = ConversationPromptSettings.fromExtras(extras);
  if (!settings.hasRegexScope) return null;
  return settings.regexIds.toSet();
}

/// 把助手收窄成「本对话只启用这些正则库规则」的副本。
///
/// 给那些拿不到会话上下文、又必须走正则管线的静态工具用：把它们喂进来的
/// assistant 先过一遍这个函数，下游的 `applyAssistantRegexes` 就只会看到
/// 本对话允许的库规则，不用再穿参数。
Assistant? assistantScopedToConversation(
  Assistant? assistant,
  Map<String, dynamic>? extras,
) {
  if (assistant == null) return null;
  final active = conversationActiveLibraryRuleIds(extras, assistant);
  if (active == null) return assistant;
  final refs = assistant.regexLibraryRefs
      .where(active.contains)
      .toList(growable: false);
  if (refs.length == assistant.regexLibraryRefs.length) return assistant;
  return assistant.copyWith(regexLibraryRefs: refs);
}
