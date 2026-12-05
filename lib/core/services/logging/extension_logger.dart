import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../utils/app_directories.dart';
import '../../utils/token_estimator.dart';
import 'context_log_models.dart';

/// 扩展日志（自加）：把「心声」这一次真正发给模型的东西记下来。
///
/// 格式与上下文日志完全一致——一行一个 [ContextLogSnapshot] 的 JSON——
/// 所以设置里的日志页直接复用上下文的读取与展示，不需要第二套解析器。
///
/// 和上下文日志只有一点不同：这里没有开关。心声本身就是用户主动开的，
/// 开一次就留一次痕，否则「它为什么会这么想」永远没法查。
class ExtensionLogger {
  ExtensionLogger._();

  static const String activeFileName = 'extension_logs.txt';
  static const String rotatedFilePrefix = 'extension_logs_';

  static IOSink? _sink;
  static DateTime? _sinkDate;
  static Future<void> _writeQueue = Future<void>.value();
  static bool _writeErrorReported = false;

  static String _two(int v) => v.toString().padLeft(2, '0');
  static DateTime _dayOf(DateTime dt) => DateTime(dt.year, dt.month, dt.day);
  static String _formatDate(DateTime dt) =>
      '${dt.year}-${_two(dt.month)}-${_two(dt.day)}';

  static Future<void> _closeSink() async {
    try {
      await _sink?.flush();
    } catch (_) {}
    try {
      await _sink?.close();
    } catch (_) {}
    _sink = null;
    _sinkDate = null;
  }

  /// 和上下文日志同款轮转：当天写 [activeFileName]，跨天改名为带日期的文件。
  static Future<IOSink> _ensureSink() async {
    final today = _dayOf(DateTime.now());
    if (_sink != null && _sinkDate == today) return _sink!;
    await _closeSink();
    _sinkDate = today;

    final dir = await AppDirectories.getContentDirectory();
    final logsDir = Directory('${dir.path}/logs');
    if (!await logsDir.exists()) {
      await logsDir.create(recursive: true);
    }

    final active = File('${logsDir.path}/$activeFileName');
    if (await active.exists()) {
      try {
        final stat = await active.stat();
        final fileDay = _dayOf(stat.modified.toLocal());
        if (fileDay != today) {
          final suffix = _formatDate(fileDay);
          var rotated = File('${logsDir.path}/$rotatedFilePrefix$suffix.txt');
          if (await rotated.exists()) {
            int i = 1;
            while (await File(
              '${logsDir.path}/$rotatedFilePrefix${suffix}_$i.txt',
            ).exists()) {
              i++;
            }
            rotated = File(
              '${logsDir.path}/$rotatedFilePrefix${suffix}_$i.txt',
            );
          }
          await active.rename(rotated.path);
        }
      } catch (_) {}
    }

    _sink = active.openWrite(mode: FileMode.append);
    return _sink!;
  }

  static ContextSegment _segment(ContextSource source, String text) =>
      ContextSegment(source: source, text: text, tokens: estimateTokens(text));

  /// 记一次心声请求。
  ///
  /// [prompt] 是生成词（可能带「你是 XX。」前缀），[worldBook] 是拼进去的
  /// 设定，[injections] 是它的指令注入，[memory] 是心声自己的流水，
  /// [input] 是这一次喂进来的对话，[reply] 是正在为哪条回复写心声。
  /// 全部按真实发送的原文保存，不做截断——截断过的日志在排查时会骗人。
  static void logInnerVoice({
    required String conversationId,
    required String assistantName,
    required String provider,
    required String model,
    required String prompt,
    required String worldBook,
    required String injections,
    required String memory,
    required String input,
    required String reply,
  }) {
    final systemSegments = <ContextSegment>[
      if (prompt.trim().isNotEmpty)
        _segment(ContextSource.systemPrompt, prompt),
      if (worldBook.trim().isNotEmpty)
        _segment(ContextSource.worldBook, worldBook),
      if (injections.trim().isNotEmpty)
        _segment(ContextSource.instructionInjection, injections),
    ];
    final userSegments = <ContextSegment>[
      if (memory.trim().isNotEmpty)
        _segment(ContextSource.innerVoiceMemory, memory),
      if (input.trim().isNotEmpty) _segment(ContextSource.chatHistory, input),
      if (reply.trim().isNotEmpty)
        _segment(ContextSource.innerVoiceReply, reply),
    ];

    final messages = <ContextLogMessage>[
      if (systemSegments.isNotEmpty)
        ContextLogMessage(role: 'system', segments: systemSegments),
      ContextLogMessage(role: 'user', segments: userSegments),
    ];

    final snapshot = ContextLogSnapshot(
      timestamp: DateTime.now(),
      conversationId: conversationId,
      assistantName: assistantName,
      provider: provider,
      model: model,
      messages: messages,
      totalTokens: messages.fold<int>(0, (sum, m) => sum + m.tokens),
    );

    List<int> bytes;
    try {
      bytes = utf8.encode('${jsonEncode(snapshot.toJson())}\n');
    } catch (_) {
      return;
    }

    _writeQueue = _writeQueue.then((_) async {
      try {
        final sink = await _ensureSink();
        sink.add(bytes);
        await sink.flush();
      } catch (_) {
        await _closeSink();
        if (!_writeErrorReported) {
          _writeErrorReported = true;
          try {
            stderr.writeln(
              '[ExtensionLogger] write failed; further write errors will be '
              'suppressed.',
            );
          } catch (_) {}
        }
      }
    });
  }
}
