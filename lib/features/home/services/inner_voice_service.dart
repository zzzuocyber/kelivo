import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/models/chat_message.dart';
import '../../../core/models/model_spec.dart';
import '../../../core/models/reasoning_request.dart';
import '../../../core/models/token_usage.dart';
import '../../../core/models/usage_event.dart';
import '../../../core/models/world_book.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/instruction_injection_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/api/chat_api_service.dart';
import '../../../core/services/api/stream/stream_chunk.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/chat/inner_voice.dart';
import '../../../core/services/logging/extension_logger.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/utils/model_cost.dart';
import '../../../core/utils/token_estimator.dart';

/// 心声的 system 部分拆成三块，方便扩展日志按来源分段显示。
typedef _VoiceSystem = ({
  String text,
  String prompt,
  String books,
  String injections,
});

/// 心声的 user 部分拆成三块，同上。
typedef _VoicePrompt = ({
  String text,
  String memory,
  String input,
  String reply,
});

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
      final spec = ModelSpecResolver.instance.spec(provider, modelId);
      final window = spec.contextWindow;
      final memories = _memories(context, message.conversationId);
      final systemParts = await _systemPrompt(context, config);
      final system = systemParts.text;
      final promptParts = _userPrompt(
        message.content,
        userText,
        history,
        config.fullContext,
        memories,
      );
      final body = promptParts.text;
      // 不预留输出空间：心声要多少就发多少，只在真的塞不下时拦。
      // 输出上限取「窗口剩下的部分」，让服务端不用因为输入+默认输出超窗而报错；
      // 剩下的少，输出就短，但输入一条都不会被丢掉。
      int? outputBudget;
      if (window != null && window > 0) {
        final input = estimateTokens(system) + estimateTokens(body);
        final available = window - input;
        if (available <= 0) {
          onError?.call(StateError('context_full'));
          return null;
        }
        final cap = spec.maxOutput;
        outputBudget = cap == null ? available : math.min(available, cap);
      }
      // 只记真正发出去的请求：装不下被拦住的那次不算「发给模型」。
      ExtensionLogger.logInnerVoice(
        conversationId: message.conversationId,
        assistantName: assistant?.name ?? '',
        provider: providerKey,
        model: modelId,
        prompt: systemParts.prompt,
        worldBook: systemParts.books,
        injections: systemParts.injections,
        memory: promptParts.memory,
        input: promptParts.input,
        reply: promptParts.reply,
      );
      final dispatchedAt = DateTime.now();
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
        maxTokens: outputBudget,
        // 深度思考只影响生成过程：思考流不会进入 buffer，也不会被保存。
        // 模型不支持思考就不发这段参数——面板里那一行虽然已经灰掉，
        // 但换模型之前选过的档位还留着，不能让它在不支持的模型上生效。
        reasoning: spec.supportsReasoning
            ? (config.reasoning ?? ReasoningRequest.off)
            : ReasoningRequest.off,
        requestId: requestId(message.id),
        textOnly: true,
        parseMarkdownImageLinks: false,
      );

      // 用量快照（自加）：只给面板上那个临时统计用，不进账本也不落盘。
      // 这一次请求只有一轮，startsRequest 到了就重置，后面的是补报。
      TokenUsage? reported;
      var reportedEstimated = false;
      await for (final chunk in stream) {
        if (!identical(_runs[message.id], token)) return null;
        if (chunk is Usage) {
          reported = chunk.startsRequest || reported == null
              ? chunk.usage
              : reported!.merge(chunk.usage);
          reportedEstimated =
              (chunk.startsRequest ? false : reportedEstimated) ||
              chunk.estimated;
          continue;
        }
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
      _recordUsage(
        conversationId: message.conversationId,
        provider: provider,
        providerKey: providerKey,
        modelId: modelId,
        spec: spec,
        currency: settings.usageCurrency,
        reported: reported,
        estimated: reportedEstimated,
        dispatchedAt: dispatchedAt,
      );
      return text;
    } catch (error) {
      if (identical(_runs[message.id], token)) onError?.call(error);
      return null;
    } finally {
      if (identical(_runs[message.id], token)) _runs.remove(message.id);
    }
  }

  /// 把这一轮用量写进内存统计（自加）。
  ///
  /// 价格口径跟账本完全一致（[resolveUsagePrice]），但统计本身是临时的，
  /// 不碰 `UsageRecorder`、不写文件、重启就没。没有回报用量时记一条
  /// `estimated` 的 0，让界面显示「—」而不是编一个数字。
  void _recordUsage({
    required String conversationId,
    required ProviderConfig provider,
    required String providerKey,
    required String modelId,
    required ModelSpec spec,
    required UsageCurrency currency,
    TokenUsage? reported,
    required bool estimated,
    DateTime? dispatchedAt,
  }) {
    final usage = (reported ?? const TokenUsage()).withInferredSplit();
    final price = resolveUsagePrice(
      spec.pricing,
      claude: provider.kind == ProviderKind.claude,
      priceRate: provider.priceRate,
      topUpRate: provider.topUpRate,
      topUpCurrency: provider.topUpCurrency,
      currency: currency,
      at: dispatchedAt,
    );
    final micros = price?.micros(usage);
    InnerVoiceUsageLog.add(
      conversationId,
      InnerVoiceUsageRecord(
        time: DateTime.now(),
        providerId: providerKey,
        modelId: modelId,
        usage: usage,
        cost: price == null || micros == null
            ? null
            : ModelCost(amount: micros / 1000000, currency: price.currency),
        estimated: estimated || !usage.hasReportedTokens,
      ),
    );
  }

  /// 生成词原样进 system，不再拼「你是<助手名>。」——
  /// 那层前缀会让面板里改什么都像没生效；要身份就在生成词里自己写。
  /// 留空仍回落内置默认词：user 部分只有对话原文，没有它模型不会写心声。
  Future<_VoiceSystem> _systemPrompt(
    BuildContext context,
    InnerVoiceConfig config,
  ) async {
    final head = config.prompt.trim().isEmpty
        ? InnerVoiceConfig.defaultPrompt
        : config.prompt.trim();
    final books = await _worldBookText(
      context,
      config.worldBookIds,
      config.worldBookEntryStates,
    );
    final injections = await _injectionText(context, config.injectionIds);
    final buffer = StringBuffer(head);
    if (books.isNotEmpty) buffer.write('\n\n$books');
    // 指令注入排在设定之后：设定说「世界是什么」，指令说「这次该怎么做」。
    if (injections.isNotEmpty) buffer.write('\n\n$injections');
    return (
      text: buffer.toString(),
      prompt: head,
      books: books,
      injections: injections,
    );
  }

  /// 心声指令注入：复用它自己的 id 列表，走和主对话同一个 promptFor，
  /// 所以拼出来的顺序、空行、去重都跟加号键那边一致。
  Future<String> _injectionText(BuildContext context, List<String> ids) async {
    if (ids.isEmpty || !context.mounted) return '';
    try {
      final provider = context.read<InstructionInjectionProvider>();
      await provider.initialize();
      return provider.promptFor(null, instructionIds: ids).trim();
    } catch (_) {
      return '';
    }
  }

  /// 心声世界书：把选中书里「已启用」的条目按优先级拼成一段设定。
  ///
  /// 不走主对话那套关键词触发/粘性计时——那套是按聊天轮次算的，
  /// 心声是一次性请求，按「这本书写了什么就给模型看什么」最可预期。
  Future<String> _worldBookText(
    BuildContext context,
    List<String> ids,
    Map<String, bool> entryStates,
  ) async {
    if (ids.isEmpty || !context.mounted) return '';
    try {
      final provider = context.read<WorldBookProvider>();
      await provider.initialize();
      final books = provider.activeBooksFor(null, bookIds: ids);
      final entries = <WorldBookEntry>[
        for (final book in books)
          for (final entry in book.entries)
            // 条目级开关：这个面板里点过的照点过的，没点过的跟随世界书页。
            if ((entryStates[entry.id] ?? entry.enabled) &&
                entry.content.trim().isNotEmpty)
              entry,
      ];
      if (entries.isEmpty) return '';
      entries.sort((a, b) => b.priority.compareTo(a.priority));
      return entries.map((e) => e.content.trim()).join('\n\n');
    } catch (_) {
      return '';
    }
  }

  /// 心声自己的上下文，全量返回，不裁不滑。
  ///
  /// 语c 上千条也就两三万 token，裁掉既丢内容又让每轮前缀错位——
  /// 缓存按前缀匹配，头部一丢整段重算。
  List<String> _memories(BuildContext context, String conversationId) {
    return InnerVoiceContext.of(
      context.read<ChatService>().getConversation(conversationId),
    );
  }

  /// 拼 user 内容。三块各自成串再按原顺序相接，拼出来的正文和逐行
  /// 写进一个 buffer 完全一致；分开只是为了扩展日志能按来源显示分量。
  _VoicePrompt _userPrompt(
    String reply,
    String? userText,
    List<Map<String, String>> history,
    bool fullContext,
    List<String> memories,
  ) {
    final memory = StringBuffer();
    if (memories.isNotEmpty) {
      memory.writeln('你之前没说过的心声（从早到晚，最后一条离现在最近）：');
      memory.writeln('<<<');
      for (final entry in memories) {
        memory.writeln(entry);
      }
      memory.writeln('>>>');
      memory.writeln();
    }
    final input = StringBuffer();
    if (fullContext && history.isNotEmpty) {
      input.writeln('对话记录（按时间顺序，最后一条是用户刚说的）：');
      input.writeln('<<<');
      for (final turn in history) {
        final content = turn['content']?.trim() ?? '';
        if (content.isEmpty) continue;
        final speaker = turn['role'] == 'user' ? '用户' : '助手';
        input.writeln('$speaker：$content');
      }
      input.writeln('>>>');
      input.writeln();
      input.writeln('助手刚才回答的是：');
    } else {
      final said = userText?.trim() ?? '';
      if (said.isNotEmpty) {
        input.writeln('用户刚才说的是：');
        input.writeln('<<<');
        input.writeln(said);
        input.writeln('>>>');
        input.writeln();
      }
      input.writeln('助手回答的是：');
    }
    final tail = StringBuffer()
      ..writeln('<<<')
      ..writeln(reply.trim())
      ..writeln('>>>');
    final memoryText = memory.toString();
    final inputText = input.toString();
    final tailText = tail.toString();
    return (
      text: '$memoryText$inputText$tailText',
      memory: memoryText,
      input: inputText,
      reply: tailText,
    );
  }
}
