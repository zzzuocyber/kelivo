import '../models/regex_library.dart';
import 'json_blob_store.dart';

/// 正则库分组。整个列表一个 JSON blob。
class RegexLibraryGroupStore extends JsonBlobStore<RegexLibraryGroup> {
  RegexLibraryGroupStore(super.preferences);

  static const String _groupsKey = 'regex_library_groups_v1';

  @override
  String get storageKey => _groupsKey;

  @override
  Future<R> runExclusive<R>(Future<R> Function() operation) =>
      preferences.runExclusiveMutation(operation);

  @override
  RegexLibraryGroup decodeItem(Map<String, dynamic> json) =>
      RegexLibraryGroup.fromJson(json);

  @override
  Map<String, dynamic> encodeItem(RegexLibraryGroup item) => item.toJson();

  Future<List<RegexLibraryGroup>> getAll() => readAll();

  Future<void> save(List<RegexLibraryGroup> groups) =>
      runExclusive(() => writeAll(groups));
}

/// 正则库规则。整个列表一个 JSON blob。
class RegexLibraryRuleStore extends JsonBlobStore<RegexLibraryRule> {
  RegexLibraryRuleStore(super.preferences);

  static const String _rulesKey = 'regex_library_rules_v1';

  @override
  String get storageKey => _rulesKey;

  @override
  Future<R> runExclusive<R>(Future<R> Function() operation) =>
      preferences.runExclusiveMutation(operation);

  @override
  RegexLibraryRule decodeItem(Map<String, dynamic> json) =>
      RegexLibraryRule.fromJson(json);

  @override
  Map<String, dynamic> encodeItem(RegexLibraryRule item) => item.toJson();

  Future<List<RegexLibraryRule>> getAll() => readAll();

  Future<void> save(List<RegexLibraryRule> rules) =>
      runExclusive(() => writeAll(rules));
}
