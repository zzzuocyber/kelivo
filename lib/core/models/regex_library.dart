import 'assistant_regex.dart';

/// 正则库里的一个分组。
///
/// 分组只是容器：删组不删规则，组内规则会退回「未分组」。
class RegexLibraryGroup {
  const RegexLibraryGroup({required this.id, required this.name});

  final String id;
  final String name;

  RegexLibraryGroup copyWith({String? id, String? name}) {
    return RegexLibraryGroup(id: id ?? this.id, name: name ?? this.name);
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  static RegexLibraryGroup fromJson(Map<String, dynamic> json) {
    return RegexLibraryGroup(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
    );
  }
}

/// 正则库里的一条规则。
///
/// 字段和 [AssistantRegex] 一一对应（作用域、仅视觉、仅发送都存库里），
/// 额外多一个 [groupId]。助手只保存 id 引用，所以两端改的是同一份数据。
class RegexLibraryRule {
  const RegexLibraryRule({
    required this.id,
    required this.name,
    required this.pattern,
    required this.replacement,
    this.groupId = '',
    this.scopes = const <AssistantRegexScope>[],
    this.visualOnly = false,
    this.replaceOnly = false,
    this.enabled = true,
  }) : assert(
         !(visualOnly && replaceOnly),
         'visualOnly and replaceOnly cannot both be true',
       );

  final String id;
  final String name;
  final String pattern;
  final String replacement;

  /// 所属分组 id；空串表示未分组。
  final String groupId;
  final List<AssistantRegexScope> scopes;
  final bool visualOnly;
  final bool replaceOnly;
  final bool enabled;

  RegexLibraryRule copyWith({
    String? id,
    String? name,
    String? pattern,
    String? replacement,
    String? groupId,
    List<AssistantRegexScope>? scopes,
    bool? visualOnly,
    bool? replaceOnly,
    bool? enabled,
  }) {
    return RegexLibraryRule(
      id: id ?? this.id,
      name: name ?? this.name,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      groupId: groupId ?? this.groupId,
      scopes: scopes ?? this.scopes,
      visualOnly: visualOnly ?? this.visualOnly,
      replaceOnly: replaceOnly ?? this.replaceOnly,
      enabled: enabled ?? this.enabled,
    );
  }

  /// 转成运行时使用的规则对象。
  AssistantRegex toAssistantRegex() {
    return AssistantRegex(
      id: id,
      name: name,
      pattern: pattern,
      replacement: replacement,
      scopes: scopes,
      visualOnly: visualOnly,
      replaceOnly: replaceOnly,
      enabled: enabled,
    );
  }

  /// 从助手原有规则升级过来（迁移用），保留 id 以便引用对得上。
  static RegexLibraryRule fromAssistantRegex(
    AssistantRegex rule, {
    String groupId = '',
  }) {
    return RegexLibraryRule(
      id: rule.id,
      name: rule.name,
      pattern: rule.pattern,
      replacement: rule.replacement,
      groupId: groupId,
      scopes: rule.scopes,
      visualOnly: rule.visualOnly,
      replaceOnly: rule.replaceOnly,
      enabled: rule.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pattern': pattern,
    'replacement': replacement,
    'groupId': groupId,
    'scopes': scopes.map((e) => e.name).toList(),
    'visualOnly': visualOnly,
    'replaceOnly': replaceOnly,
    'enabled': enabled,
  };

  static RegexLibraryRule fromJson(Map<String, dynamic> json) {
    final rawScopes = json['scopes'];
    var scopes = const <AssistantRegexScope>[];
    if (rawScopes is List) {
      scopes = rawScopes
          .map((e) => AssistantRegexScopeX.fromName(e?.toString() ?? ''))
          .whereType<AssistantRegexScope>()
          .toList();
    } else if (rawScopes is String && rawScopes.isNotEmpty) {
      scopes = <AssistantRegexScope>[
        AssistantRegexScopeX.fromName(rawScopes) ?? AssistantRegexScope.user,
      ];
    }
    final visualOnly = json['visualOnly'] as bool? ?? false;
    final replaceOnly = json['replaceOnly'] as bool? ?? false;
    return RegexLibraryRule(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      pattern: (json['pattern'] as String?) ?? '',
      replacement: (json['replacement'] as String?) ?? '',
      groupId: (json['groupId'] as String?) ?? '',
      scopes: scopes,
      visualOnly: visualOnly,
      replaceOnly: (visualOnly && replaceOnly) ? false : replaceOnly,
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

/// 按名字排序：忽略大小写，名字相同再按 id 兜底，保证顺序稳定。
int compareRegexLibraryNames(String a, String b) {
  final x = a.trim().toLowerCase();
  final y = b.trim().toLowerCase();
  final byName = x.compareTo(y);
  return byName != 0 ? byName : a.compareTo(b);
}

int compareRegexLibraryRules(RegexLibraryRule a, RegexLibraryRule b) =>
    compareRegexLibraryNames(a.name, b.name);

int compareRegexLibraryGroups(RegexLibraryGroup a, RegexLibraryGroup b) =>
    compareRegexLibraryNames(a.name, b.name);
