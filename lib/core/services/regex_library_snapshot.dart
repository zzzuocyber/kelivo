import '../models/assistant_regex.dart';
import '../models/regex_library.dart';

/// 正则库的只读快照。
///
/// 正则替换发生在消息渲染、发送前处理、列表高度估算这些很深的同步路径里，
/// 那些地方拿不到 BuildContext，也不适合把 provider 一路传下去。所以库一变
/// 就把已经转好的规则放进这张静态表，运行时按 id 直接取。
///
/// 只由 [RegexLibraryProvider] 写入，其它地方只读。
class RegexLibrarySnapshot {
  RegexLibrarySnapshot._();

  static Map<String, AssistantRegex> _byId = const <String, AssistantRegex>{};

  static Map<String, AssistantRegex> get byId => _byId;

  static int get version => _version;
  static int _version = 0;

  static void update(Iterable<RegexLibraryRule> rules) {
    _byId = <String, AssistantRegex>{
      for (final rule in rules) rule.id: rule.toAssistantRegex(),
    };
    _version++;
  }

  /// 按助手的引用顺序展开；已被删掉的引用直接跳过。
  static List<AssistantRegex> resolve(List<String> refIds) {
    if (refIds.isEmpty || _byId.isEmpty) return const <AssistantRegex>[];
    final out = <AssistantRegex>[];
    for (final id in refIds) {
      final rule = _byId[id];
      if (rule != null) out.add(rule);
    }
    return out;
  }
}
