import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/models/chat_message.dart';
import '../../../core/models/reasoning_request.dart';
import '../../../core/models/usage_event.dart';
import '../../../core/models/world_book.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/api/chat_api_service.dart';
import '../../../core/services/api/stream/stream_chunk.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/chat/inner_voice.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/utils/token_estimator.dart';

/// 心声生成（自加）。
///
/// 跟翻译同一条路子：一次性请求、流式取正文。区别只有两点：
/// 1. 只认 [TextDelta]，思考流直接丢掉——深度思考开着也不落盘、不显示。
/// 2. 结果不写消息表，交给调用方存进对话扩展字段。
class InnerVoiceService {
  InnerVoiceService({required BuildContext Function() getContext})
    : _getContext = getContext;

  final BuildContext Function() _getContext;
  final Map<String, Object> _runs = <String, Object>{};

  static String requestId(String messageId) => 'inner-voice-$messageId';

  /// 丢掉这条消息上还在跑的请求（重新生成时用）。
  void cancel(String messageId) {
    _runs.remove(messageId);
    ChatApiService.cancelRequest(requestId(messageId));
  }

  /// 生成一条心声。成功返回正文；失败或取消返回 null（[onError] 可拿到原因）。
  Future<String?> generate(
    ChatMessage message, {
    String? userText,
    List<Map<String, String>> history = const [],
    void Function(String text)? onDelta,
    void Function(Object error)? onError,
  }) async {
    final context = _getContext();
    if (!context.mounted) return null;
    final settings = context.read<SettingsProvider>();
    final assistant = context.read<AssistantProvider>().currentAssistant;
    final config = InnerVoiceConfig.of(
      context.read<ChatService>().getConversation(message.conversationId),
    );

    final providerKey =
        config.providerId ??
        assistant?.chatModelProvider ??
        settings.currentModelProvider;
    final modelId =
        config.modelId ?? assistant?.chatModelId ?? settings.currentModelId;
    if (providerKey == null || modelId == null) {
      onError?.call(StateError('no_model'));
      return null;
    }

    final token = Object();
    _runs[message.id] = token;
    final buffer = StringBuffer();
    try {
      final provider = settings.getProviderConfig(providerKey);
      final window = ModelSpecResolver.instance
          .spec(provider, modelId)
          .contextWindow;
      final memories = _memories(context, message.conversationId, window);
      final system = await _systemPrompt(context, config, assistant?.name);
      final body = _userPrompt(
        message.content,
        userText,
        history,
        config.fullContext,
        memories,
      );
      final stream = ChatApiService.sendMessageStream(
        attribution: UsageAttribution(
          UsagePurpose.other,
          conversationId: message.conversationId,
          assistantId: assistant?.id,
          messageId: message.id,
        ),
        conversationId: message.conversationId,
        config: provider,
        modelId: modelId,
        messages: [
          if (system.isNotEmpty) {'role': 'system', 'content': system},
          {'role': 'user', 'content': body},
        ],
        // 深度思考只影响生成过程：思考流不会进入 buffer，也不会被保存。
        reasoning: config.thinking
            ? (assistant?.reasoning ?? ReasoningRequest.auto)
            : ReasoningRequest.off,
        requestId: requestId(message.id),
        textOnly: true,
        parseMarkdownImageLinks: false,
      );

      await for (final chunk in stream) {
        if (!identical(_runs[message.id], token)) return null;
        if (chunk is! TextDelta || chunk.text.isEmpty) continue;
        buffer.write(chunk.text);
        onDelta?.call(buffer.toString());
      }
      if (!identical(_runs[message.id], token)) return null;
      final text = buffer.toString().trim();
      // 只有思考没有正文时不能给一个空白心声。
      if (text.isEmpty) {
        onError?.call(StateError('empty'));
        return null;
      }
      return text;
    } catch (error) {
      if (identical(_runs[message.id], token)) onError?.call(error);
      return null;
    } finally {
      if (identical(_runs[message.id], token)) _runs.remove(message.id);
    }
  }

  Future<String> _systemPrompt(
    BuildContext context,
    InnerVoiceConfig config,
    String? assistantName,
  ) async {
    final base = config.prompt.trim().isEmpty
        ? InnerVoiceConfig.defaultPrompt
        : config.prompt.trim();
    final head = assistantName == null || assistantName.trim().isEmpty
        ? base
        : '你是${assistantName.trim()}。$base';
    final books = await _worldBookText(context, config.worldBookIds);
    if (books.isEmpty) return head;
    return '$head\n\n$books';
  }

  /// 心声世界书：把选中书里「已启用」的条目按优先级拼成一段设定。
  ///
  /// 不走主对话那套关键词触发/粘性计时——那套是按聊天轮次算的，
  /// 心声是一次性请求，按「这本书写了什么就给模型看什么」最可预期。
  Future<String> _worldBookText(BuildContext context, List<String> ids) async {
    if (ids.isEmpty || !context.mounted) return '';
    try {
      final provider = context.read<WorldBookProvider>();
      await provider.initialize();
      final books = provider.activeBooksFor(null, bookIds: ids);
      final entries = <WorldBookEntry>[
        for (final book in books)
          for (final entry in book.entries)
            if (entry.enabled && entry.content.trim().isNotEmpty) entry,
      ];
      if (entries.isEmpty) return '';
      entries.sort((a, b) => b.priority.compareTo(a.priority));
      return entries.map((e) => e.content.trim()).join('\n\n');
    } catch (_) {
      return '';
    }
  }

  /// 心声自己的上下文占模型窗口的比例。剩下的留给生成词、世界书、
  /// 对话记录和这一次的回复。
  static const double _memoryWindowShare = 0.5;
  static const int _memoryFallbackBudget = 6000;

  /// 从最近一条心声往回取，取到预算为止，再按时间正序还原。
  ///
  /// 这里做的是「滑动窗口」不是压缩：超了就从最旧的丢，永远留下最近的想法。
  List<String> _memories(
    BuildContext context,
    String conversationId,
    int? window,
  ) {
    final entries = InnerVoiceContext.of(
      context.read<ChatService>().getConversation(conversationId),
    );
    if (entries.isEmpty) return const [];
    final budget = window == null || window <= 0
        ? _memoryFallbackBudget
        : (window * _memoryWindowShare).floor();
    final picked = <String>[];
    var used = 0;
    for (var i = entries.length - 1; i >= 0; i--) {
      final text = entries[i];
      final cost = estimateTokens(text);
      if (picked.isNotEmpty && used + cost > budget) break;
      picked.add(text);
      used += cost;
      if (used >= budget) break;
    }
    return picked.reversed.toList(growable: false);
  }

  String _userPrompt(
    String reply,
    String? userText,
    List<Map<String, String>> history,
    bool fullContext,
    List<String> memories,
  ) {
    final buffer = StringBuffer();
    if (memories.isNotEmpty) {
      buffer.writeln('你之前没说过的心声（从早到晚，最后一条离现在最近）：');
      buffer.writeln('<<<');
      for (final memory in memories) {
        buffer.writeln(memory);
      }
      buffer.writeln('>>>');
      buffer.writeln();
    }
    if (fullContext && history.isNotEmpty) {
      buffer.writeln('对话记录（按时间顺序，最后一条是用户刚说的）：');
      buffer.writeln('<<<');
      for (final turn in history) {
        final content = turn['content']?.trim() ?? '';
        if (content.isEmpty) continue;
        final speaker = turn['role'] == 'user' ? '用户' : '助手';
        buffer.writeln('$speaker：$content');
      }
      buffer.writeln('>>>');
      buffer.writeln();
      buffer.writeln('助手刚才回答的是：');
    } else {
      final said = userText?.trim() ?? '';
      if (said.isNotEmpty) {
        buffer.writeln('用户刚才说的是：');
        buffer.writeln('<<<');
        buffer.writeln(said);
        buffer.writeln('>>>');
        buffer.writeln();
      }
      buffer.writeln('助手回答的是：');
    }
    buffer.writeln('<<<');
    buffer.writeln(reply.trim());
    buffer.writeln('>>>');
    return buffer.toString();
  }
}
