import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/assistant_regex.dart';
import '../../../core/models/regex_library.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../shared/widgets/snackbar.dart';

/// 打开正则库的规则编辑器。新建时 [rule] 为空。
///
/// 返回空表示取消；返回的规则已经带了 id（新建时自动生成）和分组。
Future<RegexLibraryRule?> showRegexLibraryRuleEditor(
  BuildContext context, {
  RegexLibraryRule? rule,
  List<RegexLibraryGroup> groups = const <RegexLibraryGroup>[],
  String defaultGroupId = '',
}) {
  return showModalBottomSheet<RegexLibraryRule>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RegexLibraryEditorSheet(
      rule: rule,
      groups: groups,
      defaultGroupId: defaultGroupId,
    ),
  );
}

class _RegexLibraryEditorSheet extends StatefulWidget {
  const _RegexLibraryEditorSheet({
    this.rule,
    this.groups = const <RegexLibraryGroup>[],
    this.defaultGroupId = '',
  });

  final RegexLibraryRule? rule;
  final List<RegexLibraryGroup> groups;
  final String defaultGroupId;

  @override
  State<_RegexLibraryEditorSheet> createState() =>
      _RegexLibraryEditorSheetState();
}

class _RegexLibraryEditorSheetState extends State<_RegexLibraryEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _patternCtrl;
  late final TextEditingController _replacementCtrl;
  late final TextEditingController _jsonCtrl;
  late final FocusNode _patternFocus;

  late Set<AssistantRegexScope> _scopes;
  late bool _visualOnly;
  late bool _replaceOnly;
  late String _groupId;
  bool _jsonMode = false;

  bool get _isEditing => widget.rule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _nameCtrl = TextEditingController(text: rule?.name ?? '');
    _patternCtrl = TextEditingController(text: rule?.pattern ?? '');
    _replacementCtrl = TextEditingController(text: rule?.replacement ?? '');
    _jsonCtrl = TextEditingController();
    _patternFocus = FocusNode();
    _scopes = <AssistantRegexScope>{
      for (final scope in (rule?.scopes ?? const <AssistantRegexScope>[]))
        scope,
    };
    if (_scopes.isEmpty) _scopes.add(AssistantRegexScope.assistant);
    _visualOnly = rule?.visualOnly ?? false;
    _replaceOnly = rule?.replaceOnly ?? false;
    final initialGroup = rule?.groupId ?? '';
    _groupId = initialGroup.isNotEmpty
        ? initialGroup
        : (widget.groups.any((g) => g.id == widget.defaultGroupId)
              ? widget.defaultGroupId
              : '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _patternCtrl.dispose();
    _replacementCtrl.dispose();
    _jsonCtrl.dispose();
    _patternFocus.dispose();
    super.dispose();
  }

  void _showError(String message) {
    showAppSnackBar(context, message: message);
  }

  String _composeJson() {
    return const JsonEncoder.withIndent('  ').convert(<String, String>{
      'name': _nameCtrl.text,
      'pattern': _patternCtrl.text,
      'replacement': _replacementCtrl.text,
    });
  }

  /// 宽松读一条规则：字段名认 name/pattern/replacement，也认 replace。
  Map<String, String>? _parseOne(Object? decoded) {
    if (decoded is! Map) return null;
    final map = decoded.cast<Object?, Object?>();
    final pattern = (map['pattern'] ?? '').toString();
    if (pattern.trim().isEmpty) return null;
    return <String, String>{
      'name': (map['name'] ?? '').toString(),
      'pattern': pattern,
      'replacement':
          (map['replacement'] ?? map['replace'] ?? '').toString(),
    };
  }

  void _syncJsonToFields() {
    final raw = _jsonCtrl.text.trim();
    if (raw.isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      _showError('这段 JSON 读不出来，原文没动，改好再切');
      return;
    }
    final parsed = _parseOne(decoded);
    if (parsed == null) {
      _showError('这段 JSON 里没有 pattern 字段');
      return;
    }
    _nameCtrl.text = parsed['name'] ?? '';
    _patternCtrl.text = parsed['pattern'] ?? '';
    _replacementCtrl.text = parsed['replacement'] ?? '';
    setState(() => _jsonMode = false);
  }

  void _toggleJsonMode() {
    if (_jsonMode) {
      _syncJsonToFields();
      return;
    }
    _jsonCtrl.text = _composeJson();
    setState(() => _jsonMode = true);
  }

  void _save() {
    if (_jsonMode) {
      _syncJsonToFields();
      if (_jsonMode) return;
    }
    final pattern = _patternCtrl.text.trim();
    if (pattern.isEmpty) {
      _showError('正则不能为空');
      _patternFocus.requestFocus();
      return;
    }
    final name = _nameCtrl.text.trim();
    final scopes = _scopes.isEmpty
        ? <AssistantRegexScope>[AssistantRegexScope.assistant]
        : (_scopes.toList()..sort((a, b) => a.index.compareTo(b.index)));
    final result = RegexLibraryRule(
      id: widget.rule?.id ?? const Uuid().v4(),
      name: name.isEmpty ? '未命名规则' : name,
      pattern: pattern,
      replacement: _replacementCtrl.text,
      groupId: _groupId,
      scopes: scopes,
      visualOnly: _visualOnly,
      replaceOnly: _replaceOnly,
      enabled: widget.rule?.enabled ?? true,
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
          child: SingleChildScrollView(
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing ? '编辑正则' : '新建正则',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: AppFontWeights.semibold,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _save,
                      child: Text(
                        '保存',
                        style: TextStyle(
                          fontWeight: AppFontWeights.semibold,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (_isEditing)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '这条属于正则库，改动会对所有使用它的助手生效。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: cs.onSurface.withValues(alpha: 0.42),
                      ),
                    ),
                  ),
                if (_jsonMode)
                  _RuleTextField(
                    controller: _jsonCtrl,
                    label: '规则 JSON',
                    hint: '支持 {"name","pattern","replacement"}，也可直接粘多条组成的数组',
                    multiline: true,
                    minLines: 8,
                  )
                else ...[
                  _RuleTextField(controller: _nameCtrl, label: '名称'),
                  const SizedBox(height: 12),
                  _RuleTextField(
                    controller: _patternCtrl,
                    label: '正则',
                    focusNode: _patternFocus,
                    hint: r'例如 (思考中\.\.\.)',
                  ),
                  const SizedBox(height: 12),
                  _RuleTextField(
                    controller: _replacementCtrl,
                    label: '替换为',
                    multiline: true,
                    hint: r'留空表示删掉匹配内容；支持 $1 $2',
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(text: '作用域'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _ScopeChip(
                          label: '用户消息',
                          selected: _scopes.contains(
                            AssistantRegexScope.user,
                          ),
                          onTap: () => _toggleScope(AssistantRegexScope.user),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ScopeChip(
                          label: '助手消息',
                          selected: _scopes.contains(
                            AssistantRegexScope.assistant,
                          ),
                          onTap: () =>
                              _toggleScope(AssistantRegexScope.assistant),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel(text: '生效方式'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _ScopeChip(
                          label: '仅视觉',
                          selected: _visualOnly,
                          onTap: () => setState(() {
                            _visualOnly = !_visualOnly;
                            if (_visualOnly) _replaceOnly = false;
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ScopeChip(
                          label: '仅发送',
                          selected: _replaceOnly,
                          onTap: () => setState(() {
                            _replaceOnly = !_replaceOnly;
                            if (_replaceOnly) _visualOnly = false;
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (widget.groups.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _SectionLabel(text: '分组'),
                    const SizedBox(height: 8),
                    _GroupSelector(
                      groups: widget.groups,
                      value: _groupId,
                      onChanged: (value) => setState(() => _groupId = value),
                      isDark: isDark,
                    ),
                  ],
                ],
                const SizedBox(height: 14),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _toggleJsonMode,
                    icon: Icon(
                      _jsonMode ? Lucide.ListTree : Lucide.Braces,
                      size: 16,
                      color: cs.primary,
                    ),
                    label: Text(
                      _jsonMode ? '回到表单' : 'JSON 模式',
                      style: TextStyle(color: cs.primary, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _toggleScope(AssistantRegexScope scope) {
    setState(() {
      if (_scopes.contains(scope)) {
        _scopes.remove(scope);
      } else {
        _scopes.add(scope);
      }
    });
  }
}

class _GroupSelector extends StatelessWidget {
  const _GroupSelector({
    required this.groups,
    required this.value,
    required this.onChanged,
    required this.isDark,
  });

  final List<RegexLibraryGroup> groups;
  final String value;
  final ValueChanged<String> onChanged;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: isDark ? 0.35 : 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: isDark ? 0.16 : 0.3),
          width: 0.8,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: groups.any((group) => group.id == value) ? value : '',
          items: [
            const DropdownMenuItem<String>(value: '', child: Text('未分组')),
            for (final group in groups)
              DropdownMenuItem<String>(
                value: group.id,
                child: Text(group.name),
              ),
          ],
          onChanged: (v) => onChanged(v ?? ''),
          style: TextStyle(fontSize: 14, color: cs.onSurface),
          icon: Icon(Lucide.ChevronDown, size: 18, color: cs.onSurface),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: AppFontWeights.medium,
        color: cs.onSurface.withValues(alpha: 0.55),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? cs.primary.withValues(alpha: 0.14)
              : cs.surface.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? cs.primary.withValues(alpha: 0.55)
                : cs.outlineVariant.withValues(alpha: 0.3),
            width: selected ? 1.2 : 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: AppFontWeights.medium,
            color: selected ? cs.primary : cs.onSurface.withValues(alpha: 0.75),
          ),
        ),
      ),
    );
  }
}

class _RuleTextField extends StatelessWidget {
  const _RuleTextField({
    required this.controller,
    required this.label,
    this.hint,
    this.multiline = false,
    this.minLines,
    this.focusNode,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool multiline;
  final int? minLines;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      minLines: multiline ? (minLines ?? 2) : 1,
      maxLines: multiline ? null : 1,
      style: TextStyle(fontSize: 14, color: cs.onSurface),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintMaxLines: 3,
        labelStyle: TextStyle(
          fontSize: 13,
          color: cs.onSurface.withValues(alpha: 0.55),
        ),
        hintStyle: TextStyle(
          fontSize: 13,
          color: cs.onSurface.withValues(alpha: 0.35),
        ),
        filled: true,
        fillColor: cs.surface.withValues(alpha: isDark ? 0.35 : 0.6),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.3),
            width: 0.8,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: cs.outlineVariant.withValues(alpha: isDark ? 0.16 : 0.3),
            width: 0.8,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: cs.primary.withValues(alpha: 0.7),
            width: 1.2,
          ),
        ),
      ),
    );
  }
}
