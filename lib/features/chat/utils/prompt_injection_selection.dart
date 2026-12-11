import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/instruction_injection_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/chat/chat_service.dart';

enum PromptSelectionKind { instruction, worldBook, regex }

/// 助手当前引用的正则库规则 id（助手级选择）。
///
/// 正则的助手级不是独立 store，直接存在 `assistant.regexLibraryRefs` 里。
List<String> assistantRegexRefs(
  BuildContext context,
  String? assistantId, {
  bool listen = true,
}) {
  final provider = listen
      ? context.watch<AssistantProvider>()
      : context.read<AssistantProvider>();
  final assistant = assistantId == null
      ? provider.currentAssistant
      : provider.getById(assistantId);
  return List<String>.unmodifiable(
    assistant?.regexLibraryRefs ?? const <String>[],
  );
}

/// A non-null [conversationId] selects conversation scope. Callers only supply
/// it when the assistant enables per-conversation prompt injections.
List<String> promptSelectionIds(
  BuildContext context, {
  required PromptSelectionKind kind,
  String? assistantId,
  String? conversationId,
  bool listen = true,
}) {
  if (kind == PromptSelectionKind.regex) {
    if (conversationId != null) {
      bool hasScope(ChatService chat) =>
          ConversationPromptSettings.fromExtras(
            chat.getConversation(conversationId)?.extras ?? const {},
          ).hasRegexScope;
      final scoped = listen
          ? context.select<ChatService, bool>(hasScope)
          : hasScope(context.read<ChatService>());
      // 没动过正则开关的对话 = 跟随助手，不能把「空集」当成「一条都不用」。
      if (!scoped) {
        return assistantRegexRefs(context, assistantId, listen: listen);
      }
      List<String> select(ChatService chat) =>
          ConversationPromptSettings.fromExtras(
            chat.getConversation(conversationId)?.extras ?? const {},
          ).regexIds;
      return listen
          ? context.select<ChatService, List<String>>(select)
          : select(context.read<ChatService>());
    }
    return assistantRegexRefs(context, assistantId, listen: listen);
  }
  if (conversationId != null) {
    List<String> select(ChatService chat) {
      final settings = ConversationPromptSettings.fromExtras(
        chat.getConversation(conversationId)?.extras ?? const {},
      );
      return kind == PromptSelectionKind.worldBook
          ? settings.worldBookIds
          : settings.instructionIds;
    }

    return listen
        ? context.select<ChatService, List<String>>(select)
        : select(context.read<ChatService>());
  }
  if (kind == PromptSelectionKind.worldBook) {
    final provider = listen
        ? context.watch<WorldBookProvider>()
        : context.read<WorldBookProvider>();
    return provider.activeBookIdsFor(assistantId);
  }
  final provider = listen
      ? context.watch<InstructionInjectionProvider>()
      : context.read<InstructionInjectionProvider>();
  return provider.activeIdsFor(assistantId);
}

Future<void> setPromptSelection(
  BuildContext context,
  List<String> ids, {
  required PromptSelectionKind kind,
  String? assistantId,
  String? conversationId,
}) {
  if (kind == PromptSelectionKind.regex) {
    final next = ids.toSet().toList();
    if (conversationId != null) {
      return context.read<ChatService>().updateConversationExtras(
        conversationId,
        (extras) => {
          ...extras,
          ConversationPromptSettings.regexIdsKey: next,
        },
      );
    }
    final provider = context.read<AssistantProvider>();
    final assistant = assistantId == null
        ? provider.currentAssistant
        : provider.getById(assistantId);
    if (assistant == null) return Future<void>.value();
    return provider.setRegexLibraryRefs(assistant.id, next);
  }
  if (conversationId != null) {
    final key = kind == PromptSelectionKind.worldBook
        ? ConversationPromptSettings.worldBookIdsKey
        : ConversationPromptSettings.instructionIdsKey;
    return context.read<ChatService>().updateConversationExtras(
      conversationId,
      (extras) => {...extras, key: ids.toSet().toList()},
    );
  }
  return kind == PromptSelectionKind.worldBook
      ? context.read<WorldBookProvider>().setActiveBookIds(
          ids,
          assistantId: assistantId,
        )
      : context.read<InstructionInjectionProvider>().setActiveIds(
          ids,
          assistantId: assistantId,
        );
}

Future<void> togglePromptSelection(
  BuildContext context,
  String id, {
  required PromptSelectionKind kind,
  String? assistantId,
  String? conversationId,
}) {
  if (kind == PromptSelectionKind.regex) {
    final current = promptSelectionIds(
      context,
      kind: kind,
      assistantId: assistantId,
      conversationId: conversationId,
      listen: false,
    );
    final next = current.toSet();
    if (!next.remove(id)) next.add(id);
    return setPromptSelection(
      context,
      next.toList(),
      kind: kind,
      assistantId: assistantId,
      conversationId: conversationId,
    );
  }
  if (conversationId == null) {
    return kind == PromptSelectionKind.worldBook
        ? context.read<WorldBookProvider>().toggleActiveBookId(
            id,
            assistantId: assistantId,
          )
        : context.read<InstructionInjectionProvider>().toggleActiveId(
            id,
            assistantId: assistantId,
          );
  }
  return _updateConversationSelection(context, conversationId, kind, (ids) {
    final next = ids.toSet();
    if (!next.remove(id)) next.add(id);
    return next.toList();
  });
}

Future<void> toggleWorldBookGroupSelection(
  BuildContext context, {
  required Set<String> bookIds,
  required Set<String> enabledBookIds,
  String? assistantId,
  String? conversationId,
}) {
  List<String> toggle(List<String> ids) {
    final next = ids.toSet();
    if (next.containsAll(enabledBookIds)) {
      next.removeAll(bookIds);
    } else {
      next.addAll(enabledBookIds);
    }
    return next.toList();
  }

  if (conversationId != null) {
    return _updateConversationSelection(
      context,
      conversationId,
      PromptSelectionKind.worldBook,
      toggle,
    );
  }
  return context.read<WorldBookProvider>().updateActiveBookIds(
    toggle,
    assistantId: assistantId,
  );
}

/// Per-entry switches owned by one conversation. An entry missing from the map
/// follows the switch on the world book page, so only touched rows are stored.
Map<String, bool> conversationWorldBookEntryStates(
  BuildContext context,
  String conversationId, {
  bool listen = true,
}) {
  Map<String, bool> select(ChatService chat) =>
      ConversationPromptSettings.fromExtras(
        chat.getConversation(conversationId)?.extras ?? const {},
      ).worldBookEntryStates;
  return listen
      ? context.select<ChatService, Map<String, bool>>(select)
      : select(context.read<ChatService>());
}

/// Flips a single entry for this conversation only; the world book page keeps
/// its own switch untouched.
Future<void> setConversationWorldBookEntryState(
  BuildContext context,
  String conversationId, {
  required String entryId,
  required bool enabled,
}) {
  return context.read<ChatService>().updateConversationExtras(conversationId, (
    extras,
  ) {
    final settings = ConversationPromptSettings.fromExtras(extras);
    final states = Map<String, bool>.from(settings.worldBookEntryStates)
      ..[entryId] = enabled;
    return {
      ...extras,
      ConversationPromptSettings.worldBookEntryStatesKey: states,
    };
  });
}

Future<void> _updateConversationSelection(
  BuildContext context,
  String conversationId,
  PromptSelectionKind kind,
  List<String> Function(List<String>) update,
) {
  final key = kind == PromptSelectionKind.worldBook
      ? ConversationPromptSettings.worldBookIdsKey
      : ConversationPromptSettings.instructionIdsKey;
  return context.read<ChatService>().updateConversationExtras(conversationId, (
    extras,
  ) {
    final settings = ConversationPromptSettings.fromExtras(extras);
    final ids = kind == PromptSelectionKind.worldBook
        ? settings.worldBookIds
        : settings.instructionIds;
    return {...extras, key: update(ids)};
  });
}
