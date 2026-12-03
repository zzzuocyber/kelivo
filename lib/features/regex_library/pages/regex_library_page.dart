import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/assistant_regex.dart';
import '../../../core/models/regex_library.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/regex_library_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../widgets/regex_library_editor_sheet.dart';

/// 设置 → 助手能力 → 正则库。
///
/// 规则按分组显示，组和组内规则都按名字排序；助手那边引用同一批 id，
/// 所以在这页改完，用到的助手立刻生效。
class RegexLibraryPage extends StatefulWidget {
  const RegexLibraryPage({super.key});

  @override
  State<RegexLibraryPage> createState() => _RegexLibraryPageState();
}

class _RegexLibraryPageState extends State<RegexLibraryPage> {
  final Set<String> _collapsed = <String>{};

  /// 多选删除：进模式后点卡片是勾选，不再打开编辑器。
  bool _selecting = false;
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<RegexLibraryProvider>().initialize();
    });
  }

  RegexLibraryProvider get _library => context.read<RegexLibraryProvider>();

  Future<void> _addRule({String groupId = ''}) async {
    final lib = _library;
    final result = await showRegexLibraryRuleEditor(
      context,
      groups: lib.groups,
      defaultGroupId: groupId,
    );
    if (result == null || !mounted) return;
    await lib.addRule(result);
  }

  Future<void> _editRule(RegexLibraryRule rule) async {
    final lib = _library;
    final result = await showRegexLibraryRuleEditor(
      context,
      rule: rule,
      groups: lib.groups,
    );
    if (result == null || !mounted) return;
    await lib.updateRule(result);
  }

  Future<void> _deleteRule(RegexLibraryRule rule) async {
    final lib = _library;
    final assistants = context.read<AssistantProvider>();
    final users = assistants.assistantNamesUsingRegexLibraryRule(rule.id);
    final message = users.isEmpty
        ? '删除「${rule.name}」？这个操作不可撤销。'
        : '「${rule.name}」正被 ${users.length} 个助手使用'
              '（${users.join('、')}）。删除后它们也会移除这条，确定删？';
    final ok = await _confirm(title: '删除规则', message: message, danger: true);
    if (ok != true || !mounted) return;
    await lib.deleteRule(rule.id);
    await assistants.removeRegexLibraryRefFromAll(rule.id);
  }

  // ---- 多选删除 ----

  void _enterSelection() {
    Haptics.light();
    setState(() {
      _selecting = true;
      _selected.clear();
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggleSelected(String id) {
    Haptics.light();
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  /// 选择模式下点分组头 = 整组选中/取消。
  void _toggleGroupSelection(List<RegexLibraryRule> rules) {
    if (rules.isEmpty) return;
    final ids = <String>{for (final rule in rules) rule.id};
    Haptics.light();
    setState(() {
      if (ids.every(_selected.contains)) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _selectAll() {
    final all = <String>{for (final rule in _library.rules) rule.id};
    Haptics.light();
    setState(() {
      if (_selected.length >= all.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(all);
      }
    });
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) return;
    final lib = _library;
    final assistants = context.read<AssistantProvider>();
    final ids = Set<String>.of(_selected);
    final names = <String>{
      for (final id in ids)
        ...assistants.assistantNamesUsingRegexLibraryRule(id),
    };
    final message = names.isEmpty
        ? '删除选中的 ${ids.length} 条规则？这个操作不可撤销。'
        : '删除选中的 ${ids.length} 条规则？其中正被 ${names.length} 个助手引用'
              '（${names.join('、')}）。删除后它们也会移除对应的引用。';
    final ok = await _confirm(title: '删除规则', message: message, danger: true);
    if (ok != true || !mounted) return;
    await lib.deleteRules(ids);
    await assistants.removeRegexLibraryRefsFromAll(ids);
    if (!mounted) return;
    _exitSelection();
    _toast('已删除 ${ids.length} 条');
  }

  Future<void> _showRuleMenu(RegexLibraryRule rule) async {
    final lib = _library;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SheetRow(
              icon: Lucide.Pencil,
              label: '编辑',
              onTap: () => Navigator.of(ctx).pop('edit'),
            ),
            _SheetRow(
              icon: Lucide.Layers,
              label: '移动分组',
              onTap: () => Navigator.of(ctx).pop('move'),
            ),
            _SheetRow(
              icon: Lucide.Trash2,
              label: '删除',
              danger: true,
              onTap: () => Navigator.of(ctx).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'edit':
        await _editRule(rule);
      case 'move':
        await _moveRule(rule);
      case 'delete':
        await _deleteRule(rule);
    }
  }

  Future<void> _moveRule(RegexLibraryRule rule) async {
    final lib = _library;
    final groups = lib.groups;
    if (groups.isEmpty) {
      await _addGroup();
      return;
    }
    final target = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              _SheetRow(
                icon: Lucide.Layers,
                label: '未分组',
                onTap: () => Navigator.of(ctx).pop(''),
              ),
              for (final group in groups)
                _SheetRow(
                  icon: Lucide.FolderOpen,
                  label: group.name,
                  onTap: () => Navigator.of(ctx).pop(group.id),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (target == null || !mounted) return;
    await lib.moveRuleToGroup(rule.id, target);
  }

  Future<void> _addGroup() async {
    final name = await _promptText(
      title: '新建分组',
      hint: '分组名',
      confirm: '创建',
    );
    if (name == null || !mounted) return;
    final lib = _library;
    if (lib.groupByName(name) != null) {
      _toast('已经有同名分组了');
      return;
    }
    await lib.createGroup(name);
  }

  Future<void> _renameGroup(RegexLibraryGroup group) async {
    final name = await _promptText(
      title: '重命名分组',
      hint: '分组名',
      initial: group.name,
      confirm: '保存',
    );
    if (name == null || !mounted) return;
    final lib = _library;
    final clash = lib.groupByName(name);
    if (clash != null && clash.id != group.id) {
      _toast('已经有同名分组了');
      return;
    }
    await lib.renameGroup(group.id, name);
  }

  Future<void> _deleteGroup(RegexLibraryGroup group) async {
    final count = _library.countInGroup(group.id);
    final ok = await _confirm(
      title: '删除分组',
      message: count == 0
          ? '删除分组「${group.name}」？'
          : '分组「${group.name}」里还有 $count 条规则。删组不会删规则，它们会退回「未分组」。',
      danger: true,
    );
    if (ok != true || !mounted) return;
    await _library.deleteGroup(group.id);
  }

  Future<void> _showManageGroups() async {
    final lib = _library;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => _ManageGroupsSheet(
        onAdd: () async {
          Navigator.of(ctx).pop();
          await _addGroup();
        },
        onRename: (group) async {
          Navigator.of(ctx).pop();
          await _renameGroup(group);
        },
        onDelete: (group) async {
          Navigator.of(ctx).pop();
          await _deleteGroup(group);
        },
        groups: lib.groups,
        countOf: lib.countInGroup,
      ),
    );
  }

  Future<void> _batchImport() async {
    final lib = _library;
    final raw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _BatchImportSheet(),
    );
    if (raw == null || !mounted) return;
    final rules = parseRegexLibraryImport(raw);
    if (rules.isEmpty) {
      _toast('没读到有效规则（要有 pattern 字段）');
      return;
    }
    await lib.addRules(rules);
    _toast('已导入 ${rules.length} 条');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    bool danger = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              '确定',
              style: TextStyle(color: danger ? cs.error : cs.primary),
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptText({
    required String title,
    required String hint,
    String initial = '',
    String confirm = '确定',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.of(ctx).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<RegexLibraryProvider>();
    final cs = Theme.of(context).colorScheme;
    final groups = lib.groups;
    final ungrouped = lib.rulesInGroup('');
    final isEmpty = lib.rules.isEmpty && groups.isEmpty;

    return PopScope(
      // 多选时系统返回先退选择模式，别一下退出整页。
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelection();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _selecting
              ? IconButton(
                  tooltip: '退出多选',
                  icon: Icon(Lucide.X, color: cs.onSurface),
                  onPressed: _exitSelection,
                )
              : IconButton(
                  icon: Icon(Lucide.ArrowLeft, color: cs.onSurface),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
          title: _selecting
              ? Text('已选 ${_selected.length} 条')
              : const Text('正则库'),
          actions: _selecting
              ? [
                  TextButton(
                    onPressed: lib.rules.isEmpty ? null : _selectAll,
                    child: Text(
                      _selected.length >= lib.rules.length ? '取消全选' : '全选',
                    ),
                  ),
                  const SizedBox(width: 4),
                ]
              : [
                  IconButton(
                    tooltip: '分组管理',
                    icon: Icon(Lucide.FolderOpen, color: cs.onSurface),
                    onPressed: _showManageGroups,
                  ),
                  IconButton(
                    tooltip: '粘贴 JSON 批量导入',
                    icon: Icon(Lucide.ClipboardPaste, color: cs.onSurface),
                    onPressed: _batchImport,
                  ),
                  IconButton(
                    tooltip: '多选删除',
                    icon: Icon(Lucide.ListChecks, color: cs.onSurface),
                    onPressed: lib.rules.isEmpty ? null : _enterSelection,
                  ),
                  const SizedBox(width: 4),
                ],
        ),
        body: isEmpty
            ? _EmptyState(onAdd: () => _addRule())
            : ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 96),
                children: [
                  if (ungrouped.isNotEmpty)
                    ..._buildGroupSection(
                      context,
                      id: '',
                      name: '未分组',
                      rules: ungrouped,
                      locked: true,
                    ),
                  for (final group in groups)
                    ..._buildGroupSection(
                      context,
                      id: group.id,
                      name: group.name,
                      rules: lib.rulesInGroup(group.id),
                      group: group,
                    ),
                ],
              ),
        bottomNavigationBar: _selecting
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: _selected.isEmpty ? null : _deleteSelected,
                      style: FilledButton.styleFrom(
                        backgroundColor: cs.error,
                        foregroundColor: cs.onError,
                        disabledBackgroundColor: cs.error.withValues(alpha: 0.3),
                        disabledForegroundColor: cs.onError.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      icon: const Icon(Lucide.Trash2, size: 18),
                      label: Text(
                        _selected.isEmpty
                            ? '删除'
                            : '删除选中的 ${_selected.length} 条',
                      ),
                    ),
                  ),
                ),
              )
            : null,
        floatingActionButton: isEmpty || _selecting
            ? null
            : FloatingActionButton(
                onPressed: () => _addRule(),
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                child: const Icon(Lucide.Plus),
              ),
      ),
    );
  }

  List<Widget> _buildGroupSection(
    BuildContext context, {
    required String id,
    required String name,
    required List<RegexLibraryRule> rules,
    RegexLibraryGroup? group,
    bool locked = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    // 多选时不让折叠，省得勾了的规则被藏起来找不着；点组头 = 整组勾选。
    final collapsed = !_selecting && _collapsed.contains(id);
    final allInGroup =
        rules.isNotEmpty && rules.every((rule) => _selected.contains(rule.id));
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  if (_selecting) {
                    _toggleGroupSelection(rules);
                    return;
                  }
                  setState(() {
                    if (collapsed) {
                      _collapsed.remove(id);
                    } else {
                      _collapsed.add(id);
                    }
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      if (_selecting)
                        Icon(
                          allInGroup ? Lucide.CircleCheck : Lucide.Circle,
                          size: 17,
                          color: allInGroup
                              ? cs.primary
                              : cs.onSurface.withValues(alpha: 0.3),
                        )
                      else
                        Icon(
                          collapsed ? Lucide.ChevronRight : Lucide.ChevronDown,
                          size: 16,
                          color: cs.onSurface.withValues(alpha: 0.45),
                        ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: AppFontWeights.semibold,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${rules.length}',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurface.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_selecting)
              const SizedBox(width: 8)
            else ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '在此组新建',
                icon: Icon(
                  Lucide.Plus,
                  size: 17,
                  color: cs.onSurface.withValues(alpha: 0.55),
                ),
                onPressed: () => _addRule(groupId: id),
              ),
              if (!locked && group != null)
                PopupMenuButton<String>(
                  icon: Icon(
                    Lucide.Ellipsis,
                    size: 18,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                  onSelected: (value) {
                    if (value == 'rename') _renameGroup(group);
                    if (value == 'delete') _deleteGroup(group);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('重命名分组')),
                    PopupMenuItem(value: 'delete', child: Text('删除分组')),
                  ],
                )
              else
                const SizedBox(width: 8),
            ],
          ],
        ),
      ),
      if (!collapsed)
        if (rules.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 2, 16, 8),
            child: Text(
              '这个分组还是空的',
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.3),
              ),
            ),
          )
        else
          for (final rule in rules) _buildRuleCard(context, rule),
    ];
  }

  Widget _buildRuleCard(BuildContext context, RegexLibraryRule rule) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final replacement = rule.replacement.trim().isEmpty
        ? '（删除匹配内容）'
        : rule.replacement.replaceAll('\n', ' ');
    final scopes = rule.scopes.isEmpty
        ? '未设作用域'
        : rule.scopes
              .map(
                (scope) =>
                    scope == AssistantRegexScope.user ? '用户' : '助手',
              )
              .join('/');
    final flags = <String>[
      scopes,
      if (rule.visualOnly) '仅视觉',
      if (rule.replaceOnly) '仅发送',
    ].join(' · ');

    final picked = _selecting && _selected.contains(rule.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: context.appColors.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            if (_selecting) {
              _toggleSelected(rule.id);
              return;
            }
            Haptics.light();
            _editRule(rule);
          },
          onLongPress: _selecting
              ? null
              : () {
                  Haptics.light();
                  _showRuleMenu(rule);
                },
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: picked
                    ? cs.primary.withValues(alpha: 0.7)
                    : cs.outlineVariant.withValues(
                        alpha: isDark ? 0.1 : 0.08,
                      ),
                width: picked ? 1.2 : 0.6,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rule.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: AppFontWeights.medium,
                          color: cs.onSurface.withValues(
                            alpha: rule.enabled ? 0.92 : 0.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${rule.pattern}  →  $replacement',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: cs.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        flags,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurface.withValues(alpha: 0.3),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_selecting)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, left: 4),
                    child: Icon(
                      picked ? Lucide.CircleCheck : Lucide.Circle,
                      size: 22,
                      color: picked
                          ? cs.primary
                          : cs.onSurface.withValues(alpha: 0.22),
                    ),
                  )
                else
                  Switch.adaptive(
                    value: rule.enabled,
                    onChanged: (value) =>
                        _library.setRuleEnabled(rule.id, value),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 把粘贴的 JSON 转成规则。支持单条对象或数组；认 name/pattern/replacement，
/// 也认 replace 和 scopes。
List<RegexLibraryRule> parseRegexLibraryImport(
  String raw, {
  String groupId = '',
}) {
  final text = raw.trim();
  if (text.isEmpty) return const <RegexLibraryRule>[];
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return const <RegexLibraryRule>[];
  }
  final items = decoded is List ? decoded : <Object?>[decoded];
  final out = <RegexLibraryRule>[];
  for (final item in items) {
    if (item is! Map) continue;
    final pattern = (item['pattern'] ?? '').toString().trim();
    if (pattern.isEmpty) continue;
    final name = (item['name'] ?? '').toString().trim();
    var scopes = const <AssistantRegexScope>[];
    final rawScopes = item['scopes'];
    if (rawScopes is List) {
      scopes = rawScopes
          .map((e) => AssistantRegexScopeX.fromName(e?.toString() ?? ''))
          .whereType<AssistantRegexScope>()
          .toList();
    } else if (rawScopes is String && rawScopes.isNotEmpty) {
      final parsed = AssistantRegexScopeX.fromName(rawScopes);
      if (parsed != null) scopes = <AssistantRegexScope>[parsed];
    }
    if (scopes.isEmpty) {
      scopes = const <AssistantRegexScope>[AssistantRegexScope.assistant];
    }
    final visualOnly = item['visualOnly'] as bool? ?? false;
    final replaceOnly = item['replaceOnly'] as bool? ?? false;
    out.add(
      RegexLibraryRule(
        id: const Uuid().v4(),
        name: name.isEmpty ? '未命名规则' : name,
        pattern: pattern,
        replacement: (item['replacement'] ?? item['replace'] ?? '').toString(),
        groupId: groupId,
        scopes: scopes,
        visualOnly: visualOnly,
        replaceOnly: visualOnly ? false : replaceOnly,
        enabled: item['enabled'] as bool? ?? true,
      ),
    );
  }
  return out;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Lucide.FileCode,
              size: 56,
              color: cs.onSurface.withValues(alpha: 0.22),
            ),
            const SizedBox(height: 14),
            Text(
              '这里还没有正则',
              style: TextStyle(
                fontSize: 15,
                fontWeight: AppFontWeights.medium,
                color: cs.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '正则库里的规则可以被所有助手引用；\n在助手那边改，这里也会跟着变。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: cs.onSurface.withValues(alpha: 0.45),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Lucide.Plus, size: 18),
              label: const Text('新建规则'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = danger ? cs.error : cs.onSurface;
    return ListTile(
      leading: Icon(icon, size: 20, color: color),
      title: Text(label, style: TextStyle(fontSize: 15, color: color)),
      onTap: onTap,
    );
  }
}

class _ManageGroupsSheet extends StatelessWidget {
  const _ManageGroupsSheet({
    required this.groups,
    required this.countOf,
    required this.onAdd,
    required this.onRename,
    required this.onDelete,
  });

  final List<RegexLibraryGroup> groups;
  final int Function(String) countOf;
  final VoidCallback onAdd;
  final ValueChanged<RegexLibraryGroup> onRename;
  final ValueChanged<RegexLibraryGroup> onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '分组管理',
              style: TextStyle(
                fontSize: 16,
                fontWeight: AppFontWeights.semibold,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  '还没有分组，按助手名或用途建一个吧',
                  style: TextStyle(
                    fontSize: 13,
                    color: cs.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final group in groups)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Lucide.FolderOpen,
                            size: 20,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                          title: Text(group.name, style: const TextStyle(fontSize: 15)),
                          subtitle: Text(
                            '${countOf(group.id)} 条规则',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurface.withValues(alpha: 0.4),
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Lucide.Pencil,
                                  size: 18,
                                  color: cs.onSurface.withValues(alpha: 0.55),
                                ),
                                onPressed: () => onRename(group),
                              ),
                              IconButton(
                                icon: Icon(
                                  Lucide.Trash2,
                                  size: 18,
                                  color: cs.error,
                                ),
                                onPressed: () => onDelete(group),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Lucide.FolderPlus, size: 18),
              label: const Text('新建分组'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchImportSheet extends StatefulWidget {
  const _BatchImportSheet();

  @override
  State<_BatchImportSheet> createState() => _BatchImportSheetState();
}

class _BatchImportSheetState extends State<_BatchImportSheet> {
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: context.overlaySurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: cs.onSurface.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '粘贴 JSON 批量导入',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持一条 {"name","pattern","replacement"}，也支持由多条组成的数组。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: cs.onSurface.withValues(alpha: 0.45),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _ctrl,
                  minLines: 6,
                  maxLines: 12,
                  style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    hintText: '[\n  {"name": "去掉思考中", "pattern": "\\\\(思考中\\\\.\\\\.\\\\.\\\\)", "replacement": ""}\n]',
                    hintMaxLines: 4,
                    errorText: _error,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    final raw = _ctrl.text.trim();
                    if (raw.isEmpty) {
                      setState(() => _error = '先粘点东西进来');
                      return;
                    }
                    final parsed = parseRegexLibraryImport(raw);
                    if (parsed.isEmpty) {
                      setState(() => _error = '没读到有效规则（要有 pattern 字段）');
                      return;
                    }
                    Navigator.of(context).pop(raw);
                  },
                  child: const Text('导入'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
