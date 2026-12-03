import 'package:flutter/foundation.dart';

import '../database/business_preferences.dart';
import '../models/assistant_regex.dart';
import '../models/regex_library.dart';
import '../services/regex_library_snapshot.dart';
import '../services/regex_library_store.dart';

/// 全局正则库。
///
/// 规则和分组各存一个 JSON blob；每次写盘后都会刷新
/// [RegexLibrarySnapshot]，让同步的替换逻辑能立刻看到新内容。
class RegexLibraryProvider extends ChangeNotifier {
  RegexLibraryProvider({required this.preferences})
    : _groupStore = RegexLibraryGroupStore(preferences),
      _ruleStore = RegexLibraryRuleStore(preferences) {
    // 正则替换要在任何页面都能直接读到规则，所以建好就开始加载，
    // 不等设置页打开（快照空的话对话里的正则会失效）。
    initialize();
  }

  final BusinessPreferences preferences;
  final RegexLibraryGroupStore _groupStore;
  final RegexLibraryRuleStore _ruleStore;

  List<RegexLibraryGroup> _groups = <RegexLibraryGroup>[];
  List<RegexLibraryRule> _rules = <RegexLibraryRule>[];
  bool _initialized = false;
  Future<void>? _initializationFuture;

  /// 分组，按名字排序。
  List<RegexLibraryGroup> get groups {
    final sorted = List<RegexLibraryGroup>.of(_groups)
      ..sort(compareRegexLibraryGroups);
    return List.unmodifiable(sorted);
  }

  /// 全部规则，按名字排序。
  List<RegexLibraryRule> get rules {
    final sorted = List<RegexLibraryRule>.of(_rules)
      ..sort(compareRegexLibraryRules);
    return List.unmodifiable(sorted);
  }

  bool get isEmpty => _rules.isEmpty && _groups.isEmpty;

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initializationFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      await loadAll();
      _initialized = true;
    } finally {
      _initializationFuture = null;
    }
  }

  Future<void> loadAll() async {
    try {
      final groups = await _groupStore.getAll();
      final rules = await _ruleStore.getAll();
      _groups = groups;
      _rules = rules;
      RegexLibrarySnapshot.update(_rules);
    } catch (e) {
      debugPrint('Failed to load regex library: $e');
      _groups = <RegexLibraryGroup>[];
      _rules = <RegexLibraryRule>[];
      RegexLibrarySnapshot.update(const <RegexLibraryRule>[]);
    }
    notifyListeners();
  }

  /// 组内规则（已按名字排序）。
  List<RegexLibraryRule> rulesInGroup(String groupId) {
    final list = _rules.where((rule) => rule.groupId == groupId).toList()
      ..sort(compareRegexLibraryRules);
    return List.unmodifiable(list);
  }

  int countInGroup(String groupId) =>
      _rules.where((rule) => rule.groupId == groupId).length;

  RegexLibraryRule? ruleById(String id) {
    for (final rule in _rules) {
      if (rule.id == id) return rule;
    }
    return null;
  }

  RegexLibraryGroup? groupById(String id) {
    for (final group in _groups) {
      if (group.id == id) return group;
    }
    return null;
  }

  /// 重名分组返回已存在的那个，避免出现两个同名组。
  RegexLibraryGroup? groupByName(String name) {
    final target = name.trim().toLowerCase();
    if (target.isEmpty) return null;
    for (final group in _groups) {
      if (group.name.trim().toLowerCase() == target) return group;
    }
    return null;
  }

  Future<RegexLibraryGroup?> createGroup(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final existing = groupByName(trimmed);
    if (existing != null) return existing;
    final group = RegexLibraryGroup(
      id: 'rg_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
    );
    _groups = [..._groups, group];
    notifyListeners();
    await _groupStore.save(_groups);
    return group;
  }

  Future<void> renameGroup(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final index = _groups.indexWhere((group) => group.id == id);
    if (index == -1) return;
    final clash = groupByName(trimmed);
    if (clash != null && clash.id != id) return;
    _groups = List<RegexLibraryGroup>.of(_groups)
      ..[index] = _groups[index].copyWith(name: trimmed);
    notifyListeners();
    await _groupStore.save(_groups);
  }

  /// 删组不删规则：组内规则退回未分组。
  Future<void> deleteGroup(String id) async {
    if (!_groups.any((group) => group.id == id)) return;
    _groups = _groups.where((group) => group.id != id).toList();
    var touched = false;
    _rules = _rules.map((rule) {
      if (rule.groupId != id) return rule;
      touched = true;
      return rule.copyWith(groupId: '');
    }).toList();
    notifyListeners();
    await _groupStore.save(_groups);
    if (touched) {
      RegexLibrarySnapshot.update(_rules);
      await _ruleStore.save(_rules);
    }
  }

  Future<void> addRule(RegexLibraryRule rule) async {
    _rules = [..._rules, rule];
    notifyListeners();
    RegexLibrarySnapshot.update(_rules);
    await _ruleStore.save(_rules);
  }

  /// 批量添加（JSON 粘数组时一次建多条）。
  Future<void> addRules(List<RegexLibraryRule> rules) async {
    if (rules.isEmpty) return;
    _rules = [..._rules, ...rules];
    notifyListeners();
    RegexLibrarySnapshot.update(_rules);
    await _ruleStore.save(_rules);
  }

  Future<void> updateRule(RegexLibraryRule rule) async {
    final index = _rules.indexWhere((item) => item.id == rule.id);
    if (index == -1) return;
    _rules = List<RegexLibraryRule>.of(_rules)..[index] = rule;
    notifyListeners();
    RegexLibrarySnapshot.update(_rules);
    await _ruleStore.save(_rules);
  }

  Future<void> setRuleEnabled(String id, bool enabled) async {
    final rule = ruleById(id);
    if (rule == null || rule.enabled == enabled) return;
    await updateRule(rule.copyWith(enabled: enabled));
  }

  Future<void> moveRuleToGroup(String id, String groupId) async {
    final rule = ruleById(id);
    if (rule == null || rule.groupId == groupId) return;
    await updateRule(rule.copyWith(groupId: groupId));
  }

  Future<void> deleteRule(String id) async {
    if (!_rules.any((rule) => rule.id == id)) return;
    _rules = _rules.where((rule) => rule.id != id).toList();
    notifyListeners();
    RegexLibrarySnapshot.update(_rules);
    await _ruleStore.save(_rules);
  }

  /// 批量删除：列表和磁盘各只动一次，删几十条也不会卡。
  Future<void> deleteRules(Iterable<String> ids) async {
    final targets = <String>{
      for (final id in ids)
        if (id.isNotEmpty) id,
    };
    if (targets.isEmpty) return;
    final next = _rules.where((rule) => !targets.contains(rule.id)).toList();
    if (next.length == _rules.length) return;
    _rules = next;
    notifyListeners();
    RegexLibrarySnapshot.update(_rules);
    await _ruleStore.save(_rules);
  }

  Future<void> clear() async {
    _groups = <RegexLibraryGroup>[];
    _rules = <RegexLibraryRule>[];
    notifyListeners();
    RegexLibrarySnapshot.update(const <RegexLibraryRule>[]);
    await _groupStore.save(_groups);
    await _ruleStore.save(_rules);
  }

  /// 给助手侧用：按引用顺序展开成运行时规则。
  List<AssistantRegex> resolveRefs(List<String> refIds) =>
      RegexLibrarySnapshot.resolve(refIds);
}
