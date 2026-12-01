import 'assistant.dart';

/// Prompt overrides owned by a conversation, persisted in its Drift extras.
class ConversationPromptSettings {
  static const systemPromptKey = 'prompt.system';
  static const instructionIdsKey = 'prompt.instructionIds';
  static const worldBookIdsKey = 'prompt.worldBookIds';
  static const worldBookEntryStatesKey = 'prompt.worldBookEntryStates';

  final String systemPrompt;
  final List<String> instructionIds;
  final List<String> worldBookIds;

  /// Per-entry switches for this conversation only, keyed by entry id.
  ///
  /// Missing means "follow the entry's own switch" — so a conversation that
  /// never touched an entry keeps behaving exactly like the world book page.
  final Map<String, bool> worldBookEntryStates;

  const ConversationPromptSettings({
    this.systemPrompt = '',
    this.instructionIds = const [],
    this.worldBookIds = const [],
    this.worldBookEntryStates = const {},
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
    return next;
  }
}
