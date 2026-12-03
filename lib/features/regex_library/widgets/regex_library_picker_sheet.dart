import 'package:flutter/material.dart';

import '../../../core/models/regex_library.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../pages/regex_library_page.dart';

/// 从正则库里挑规则加进当前助手。
///
/// 返回选中的规则 id；取消返回空。已经在助手里的条目会显示为「已添加」不可勾。
Future<List<String>?> showRegexLibraryPicker(
  BuildContext context, {
  required List<RegexLibraryGroup> groups,
  required List<RegexLibraryRule> Function(String) rulesOf,
  required Set<String> already,
}) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RegexLibraryPickerSheet(
      groups: groups,
      rulesOf: rulesOf,
      already: already,
    ),
  );
}

class _RegexLibraryPickerSheet extends StatefulWidget {
  const _RegexLibraryPickerSheet({
    required this.groups,
    required this.rulesOf,
    required this.already,
  });

  final List<RegexLibraryGroup> groups;
  final List<RegexLibraryRule> Function(String) rulesOf;
  final Set<String> already;

  @override
  State<_RegexLibraryPickerSheet> createState() =>
      _RegexLibraryPickerSheetState();
}

class _RegexLibraryPickerSheetState extends State<_RegexLibraryPickerSheet> {
  final Set<String> _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ungrouped = widget.rulesOf('');
    final hasAny = ungrouped.isNotEmpty ||
        widget.groups.any((group) => widget.rulesOf(group.id).isNotEmpty);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      decoration: BoxDecoration(
        color: context.overlaySurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '从正则库添加',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: AppFontWeights.semibold,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_selected.toList()),
                    child: Text(
                      _selected.isEmpty ? '添加' : '添加 ${_selected.length} 条',
                      style: TextStyle(
                        fontWeight: AppFontWeights.semibold,
                        color: _selected.isEmpty
                            ? cs.onSurface.withValues(alpha: 0.3)
                            : cs.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!hasAny)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Column(
                  children: [
                    Icon(
                      Lucide.FileCode,
                      size: 48,
                      color: cs.onSurface.withValues(alpha: 0.2),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '正则库还是空的',
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const RegexLibraryPage(),
                          ),
                        );
                      },
                      child: const Text('去正则库建规则'),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ungrouped.isNotEmpty)
                        ..._buildGroup(context, '未分组', ungrouped),
                      for (final group in widget.groups)
                        ..._buildGroup(
                          context,
                          group.name,
                          widget.rulesOf(group.id),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildGroup(
    BuildContext context,
    String name,
    List<RegexLibraryRule> rules,
  ) {
    if (rules.isEmpty) return const <Widget>[];
    final cs = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          '$name · ${rules.length}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: AppFontWeights.medium,
            color: cs.onSurface.withValues(alpha: 0.45),
          ),
        ),
      ),
      for (final rule in rules)
        CheckboxListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          controlAffinity: ListTileControlAffinity.leading,
          value: widget.already.contains(rule.id) ||
              _selected.contains(rule.id),
          onChanged: widget.already.contains(rule.id)
              ? null
              : (checked) => setState(() {
                  if (checked == true) {
                    _selected.add(rule.id);
                  } else {
                    _selected.remove(rule.id);
                  }
                }),
          title: Text(
            rule.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              color: cs.onSurface.withValues(
                alpha: widget.already.contains(rule.id) ? 0.4 : 0.9,
              ),
            ),
          ),
          subtitle: Text(
            widget.already.contains(rule.id)
                ? '已添加'
                : rule.pattern,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              color: cs.onSurface.withValues(alpha: 0.4),
            ),
          ),
        ),
    ];
  }
}
