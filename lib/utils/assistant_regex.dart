import 'package:markstream/markstream_core.dart';

import 'markdown_code_spans.dart';
import 'protected_text.dart';
import '../core/models/assistant.dart';
import '../core/models/assistant_regex.dart';
import '../core/services/regex_library_snapshot.dart';

final Map<String, RegExp?> _compiledPatternCache = <String, RegExp?>{};
const int _maxCompiledPatternCacheSize = 256;

enum AssistantRegexTransformTarget {
  /// Persist-time transform. Changes stored content.
  persist,

  /// Visual-only transform. Only affects what is rendered.
  visual,

  /// Send-time transform. Only affects content sent to the model.
  send,
}

/// 这个助手有没有任何可能生效的正则（本地规则或引用自正则库的规则）。
///
/// 各处「要不要走正则管线」的判断都得用这个，不能再只看 `regexRules`：
/// 迁移之后规则全在正则库里，`regexRules` 是空的。
bool assistantHasRegexRules(Assistant? assistant) {
  if (assistant == null) return false;
  return assistant.regexRules.isNotEmpty ||
      assistant.regexLibraryRefs.isNotEmpty;
}

/// 引用到的库规则的内容签名，用于缓存失效判断。
///
/// 库规则是共享的，库里改一个字，引用它的助手渲染缓存必须跟着失效。
/// [activeLibraryRuleIds] 非空时表示本对话只让这些库规则生效（对话级开关），
/// 它变了同样要算进签名，否则关掉开关后画面不会重绘。
String assistantRegexLibrarySignature(
  Assistant? assistant, {
  Set<String>? activeLibraryRuleIds,
}) {
  final refs = assistant?.regexLibraryRefs ?? const <String>[];
  if (refs.isEmpty) return '';
  final buffer = StringBuffer();
  for (final id in refs) {
    buffer.write(id);
    if (activeLibraryRuleIds != null) {
      buffer.write(activeLibraryRuleIds.contains(id) ? ':on' : ':off');
    }
    final rule = RegexLibrarySnapshot.byId[id];
    if (rule == null) {
      buffer.write(':missing;');
      continue;
    }
    buffer
      ..write('|')
      ..write(rule.enabled)
      ..write('|')
      ..write(rule.pattern)
      ..write('|')
      ..write(rule.replacement)
      ..write('|')
      ..write(rule.visualOnly)
      ..write('|')
      ..write(rule.replaceOnly)
      ..write('|')
      ..write(rule.scopes.map((scope) => scope.index).join(','))
      ..write(';');
  }
  return buffer.toString();
}

String applyAssistantRegexes(
  String input, {
  required Assistant? assistant,
  required AssistantRegexScope scope,
  required AssistantRegexTransformTarget target,
  Set<String>? activeLibraryRuleIds,
}) {
  if (input.isEmpty) return input;
  if (assistant == null) return input;
  if (assistant.regexRules.isEmpty && assistant.regexLibraryRefs.isEmpty) {
    return input;
  }

  var out = input;
  for (final (regex, replacement) in _activeRules(
    assistant,
    scope,
    target,
    activeLibraryRuleIds,
  )) {
    out = out.replaceAllMapped(
      regex,
      (match) => _expandReplacement(replacement, match),
    );
  }
  return out;
}

ProtectedText applyAssistantRegexesProtected(
  ProtectedText input, {
  required Assistant? assistant,
  required AssistantRegexScope scope,
  required AssistantRegexTransformTarget target,
  Set<String>? activeLibraryRuleIds,
}) {
  if (input.text.isEmpty || assistant == null) return input;
  if (assistant.regexRules.isEmpty && assistant.regexLibraryRefs.isEmpty) {
    return input;
  }
  var out = target == AssistantRegexTransformTarget.visual
      ? withMarkdownCodeProtection(input)
      : input;
  for (final (regex, replacement) in _activeRules(
    assistant,
    scope,
    target,
    activeLibraryRuleIds,
  )) {
    out = out.replaceAllMapped(
      regex,
      (match) => _expandReplacement(replacement, match),
    );
  }
  return out;
}

Iterable<(RegExp, String)> _activeRules(
  Assistant assistant,
  AssistantRegexScope scope,
  AssistantRegexTransformTarget target,
  Set<String>? activeLibraryRuleIds,
) sync* {
  // 先跑正则库里引用的规则（按助手里排好的顺序），再跑助手本地的。
  // 对话级开关只筛库规则：助手本地规则不归正则库面板管。
  final rules = <AssistantRegex>[
    ...RegexLibrarySnapshot.resolve(assistant.regexLibraryRefs).where(
      (rule) => activeLibraryRuleIds == null || activeLibraryRuleIds.contains(rule.id),
    ),
    ...assistant.regexRules,
  ];
  for (final rule in rules) {
    if (!rule.enabled) continue;
    if (!rule.scopes.contains(scope)) continue;
    if (rule.visualOnly) {
      if (target != AssistantRegexTransformTarget.visual) continue;
    } else if (rule.replaceOnly) {
      if (target != AssistantRegexTransformTarget.send) continue;
    } else {
      if (target != AssistantRegexTransformTarget.persist) continue;
    }
    final pattern = rule.pattern.trim();
    if (pattern.isEmpty) continue;
    if (!_compiledPatternCache.containsKey(pattern) &&
        _compiledPatternCache.length >= _maxCompiledPatternCacheSize) {
      _compiledPatternCache.clear();
    }
    final regex = _compiledPatternCache.putIfAbsent(pattern, () {
      try {
        return RegExp(pattern);
      } catch (_) {
        return null;
      }
    });
    if (regex == null) continue;
    yield (regex, rule.replacement);
  }
}

/// Expands replacement string with capture group references ($0, $1, $2, etc.)
String _expandReplacement(String replacement, Match match) {
  // Pattern to match $0, $1, $2, ... $99
  final refPattern = RegExp(r'\$(\d{1,2})');
  return replacement.replaceAllMapped(refPattern, (m) {
    final groupIndex = int.parse(m.group(1)!);
    if (groupIndex <= match.groupCount) {
      return match.group(groupIndex) ?? '';
    }
    // Return original reference if group doesn't exist
    return m.group(0)!;
  });
}


/// 把 Markdown 里的代码区间加入保护区。
///
/// 视觉正则替换出来的是 HTML 标记，代码块与行内代码按原样显示、不解析 HTML，
/// 于是标记会变成可见的乱码。这里让所有视觉正则都跳过这些区间。
ProtectedText withMarkdownCodeProtection(ProtectedText input) {
  final extra = markdownCodeSpans(input.text);
  if (extra.isEmpty) return input;
  final ranges = <SourceSpan>[...input.ranges, ...extra]
    ..sort((a, b) => a.start.compareTo(b.start));
  return ProtectedText(
    input.text,
    ranges,
    offsets: input.offsets,
    beforeInsertion: input.beforeInsertion,
    sourceMap: input.sourceMap,
  );
}
