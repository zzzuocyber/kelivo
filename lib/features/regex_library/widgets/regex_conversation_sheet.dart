import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/assistant_regex.dart';
import '../../../core/models/regex_library.dart';
import '../../../core/providers/regex_library_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../chat/utils/prompt_injection_selection.dart';
import '../pages/regex_library_page.dart';

/// 对话里的「正则库」面板。
///
/// 外观照正则库页那套走：分组标题 + 圆角规则卡片（名字 / 规则 / 作用域）。
/// 功能只有勾选：开关只写本对话（或助手）的选择集合，
/// 库里的规则本体、分组、顺序一个字都不动，也不给编辑入口。
///
/// 与助手的正则页同源：助手级开关直接改 `assistant.regexLibraryRefs`，
/// 对话级开关写进 conversation.extras 的 `prompt.regexIds`。
Future<void> showRegexConversationSheet(
  BuildContext context, {
  required String? assistantId,
  String? conversationId,
}) async {
  final provider = context.read<RegexLibraryProvider>();
  await provider.initialize();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RegexConversationSheet(
      assistantId: assistantId,
      conversationId: conversationId,
    ),
  );
}

class _RegexConversationSheet extends StatefulWidget {
  const _RegexConversationSheet({
    required this.assistantId,
    this.conversationId,
  });

  final String? assistantId;
  final String? conversationId;

  @override
  State<_RegexConversationSheet> createState() =>
      _RegexConversationSheetState();
}

class _RegexConversationSheetState extends State<_RegexConversationSheet> {
  /// 折叠的分组 id（空串 = 未分组）。
  final Set<String> _collapsed = <String>{};

  Set<String> get _selected => promptSelectionIds(
    context,
    kind: PromptSelectionKind.regex,
    assistantId: widget.assistantId,
    conversationId: widget.conversationId,
  ).toSet();

  Future<void> _toggleRule(RegexLibraryRule rule) async {
    Haptics.light();
    await togglePromptSelection(
      context,
      rule.id,
      kind: PromptSelectionKind.regex,
      assistantId: widget.assistantId,
      conversationId: widget.conversationId,
    );
  }

  /// 整组开 / 整组关。只动库里本身就启用的规则，停用的不去点亮。
  Future<void> _toggleGroup(List<RegexLibraryRule> rules) async {
    Haptics.light();
    final available = <String>{
      for (final rule in rules)
        if (rule.enabled) rule.id,
    };
    if (available.isEmpty) return;
    final selected = _selected;
    final next = Set<String>.from(selected);
    if (available.every(next.contains)) {
      next.removeAll(available);
    } else {
      next.addAll(available);
    }
    await setPromptSelection(
      context,
      next.toList(),
      kind: PromptSelectionKind.regex,
      assistantId: widget.assistantId,
      conversationId: widget.conversationId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<RegexLibraryProvider>();
    final groups = lib.groups;
    final ungrouped = lib.rulesInGroup('');
    final selected = _selected;
    final enabledCount = lib.rules
        .where((rule) => rule.enabled && selected.contains(rule.id))
        .length;

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.85,
        minChildSize: 0.45,
        builder: (ctx, controller) {
          final cs = Theme.of(ctx).colorScheme;
          return Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: Column(
              children: [
                _TopBar(
                  title: '正则库 ($enabledCount/${lib.rules.length})',
                  onBack: () => Navigator.of(ctx).maybePop(),
                  onManage: () {
                    Haptics.light();
                    final rootNav = Navigator.of(context, rootNavigator: true);
                    Navigator.of(ctx).maybePop();
                    Future.microtask(() {
                      if (!rootNav.mounted) return;
                      rootNav.push(
                        MaterialPageRoute(
                          builder: (_) => const RegexLibraryPage(),
                        ),
                      );
                    });
                  },
                ),
                Expanded(
                  child: lib.rules.isEmpty
                      ? _EmptyBody()
                      : ListView(
                          controller: controller,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          children: [
                            if (widget.conversationId != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  '只影响当前对话，正则库本身不会被改动',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            if (groups.isEmpty)
                              for (final rule in ungrouped)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _ruleCard(ctx, rule, selected),
                                )
                            else ...[
                              if (ungrouped.isNotEmpty)
                                ..._groupSection(
                                  ctx,
                                  id: '',
                                  name: '未分组',
                                  rules: ungrouped,
                                  selected: selected,
                                ),
                              for (final group in groups)
                                ..._groupSection(
                                  ctx,
                                  id: group.id,
                                  name: group.name,
                                  rules: lib.rulesInGroup(group.id),
                                  selected: selected,
                                ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _groupSection(
    BuildContext ctx, {
    required String id,
    required String name,
    required List<RegexLibraryRule> rules,
    required Set<String> selected,
  }) {
    if (rules.isEmpty) return const <Widget>[];
    final cs = Theme.of(ctx).colorScheme;
    final collapsed = _collapsed.contains(id);
    final available = <String>{
      for (final rule in rules)
        if (rule.enabled) rule.id,
    };
    final allOn = available.isNotEmpty && available.every(selected.contains);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  Haptics.light();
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
            if (available.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: allOn ? '整组不用' : '整组启用',
                icon: Icon(
                  allOn ? Lucide.CircleCheck : Lucide.Circle,
                  size: 18,
                  color: allOn
                      ? cs.primary
                      : cs.onSurface.withValues(alpha: 0.3),
                ),
                onPressed: () => _toggleGroup(rules),
              ),
          ],
        ),
      ),
      if (!collapsed)
        for (final rule in rules) _ruleCard(ctx, rule, selected),
    ];
  }

  /// 卡片照正则库页的样式：名字 + `规则 → 替换` + 作用域小字，右侧一个开关。
  /// 库里停用的规则开关置灰——本对话点了也不会生效，不给出错误暗示。
  Widget _ruleCard(
    BuildContext ctx,
    RegexLibraryRule rule,
    Set<String> selected,
  ) {
    final cs = Theme.of(ctx).colorScheme;
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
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
    final on = rule.enabled && selected.contains(rule.id);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: ctx.appColors.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: isDark ? 0.1 : 0.08),
              width: 0.6,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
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
                      rule.enabled ? flags : '$flags · 库中已停用',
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
              const SizedBox(width: 4),
              Switch.adaptive(
                value: on,
                onChanged: rule.enabled ? (_) => _toggleRule(rule) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.onBack,
    required this.onManage,
  });

  final String title;
  final VoidCallback onBack;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 8, 2),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Lucide.ArrowLeft, color: cs.onSurface, size: 20),
            onPressed: onBack,
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: AppFontWeights.semibold,
                color: cs.onSurface,
              ),
            ),
          ),
          IconButton(
            tooltip: '打开正则库',
            icon: Icon(
              Lucide.Settings2,
              size: 18,
              color: cs.onSurface.withValues(alpha: 0.6),
            ),
            onPressed: onManage,
          ),
        ],
      ),
    );
  }
}

class _EmptyBody extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
          ],
        ),
      ),
    );
  }
}
