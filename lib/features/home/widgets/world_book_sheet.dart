import 'package:Kelivo/features/chat/utils/prompt_injection_selection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/world_book.dart';
import '../../../core/models/world_book_grouping_rules.dart';
import '../../../core/providers/world_book_group_provider.dart';
import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/action_sheet.dart';
import '../../../shared/widgets/adaptive_form.dart';
import '../../../shared/widgets/form_sheet.dart';
import '../../../shared/widgets/ios_settings_rows.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/snackbar.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../world_book/widgets/world_book_entry_widgets.dart';
import '../../world_book/widgets/world_book_group_actions.dart';

/// 对话里的「插入世界书」面板。
///
/// 外观照世界书页那套走：分组是圆角容器，一本书一张卡（浅色标题条 +
/// 可展开的条目只读列表）。功能仍是纯勾选，不提供条目编辑：
/// 单选、整组全选 / 清空、移到分组、新建分组、删除分组，
/// 右上角「…」另有「管理分组」（全部分组含空组，可新建 / 改名 / 删除）。
/// 外部选择（附言用）：面板只读写这份集合，不碰主对话的注入选择。
///
/// 不给这个对象时，面板的行为与原来完全一致——它仍然是「本对话 / 本助手
/// 的世界书勾选面板」。给了之后界面一行不改，只是把选中状态和写入目标
/// 换成调用方自己那一份。
class WorldBookSelectionScope {
  const WorldBookSelectionScope({
    required this.selectedIds,
    required this.onToggleBook,
    required this.onToggleGroup,
    this.entryStates = const {},
    this.onToggleEntry,
  });

  final Set<String> selectedIds;

  final Future<void> Function(String bookId) onToggleBook;

  /// [bookIds] 是这一组里的全部书，[enabledBookIds] 是其中真正可选的那些。
  final Future<void> Function(Set<String> bookIds, Set<String> enabledBookIds)
  onToggleGroup;

  /// 条目级开关的当前状态；缺省跟随世界书页。
  final Map<String, bool> entryStates;

  /// 为空时条目只读（和助手级面板一样）。
  final Future<void> Function(String entryId, bool enabled)? onToggleEntry;
}

class WorldBookSheet extends StatefulWidget {
  const WorldBookSheet({
    super.key,
    required this.assistantId,
    this.conversationId,
    this.selectionScope,
  });

  final String? assistantId;
  final String? conversationId;

  /// 传了就走外部选择，不传走主对话的注入选择。
  final WorldBookSelectionScope? selectionScope;

  @override
  State<WorldBookSheet> createState() => _WorldBookSheetState();
}

class _WorldBookSheetState extends State<WorldBookSheet> {
  /// 展开了条目的书。默认全收起：面板是拿来勾选的，不是拿来翻内容的。
  /// 分组折叠状态不在这里——它跟世界书页共用 WorldBookGroupProvider，持久化。
  final Set<String> _expandedBooks = <String>{};

  /// 外部选择模式下的本地副本：面板自己刷新，调用方负责落盘。
  Set<String>? _scopeBookIds;
  Map<String, bool>? _scopeEntryStates;

  Set<String> get _scopeSelected =>
      _scopeBookIds ??= widget.selectionScope!.selectedIds.toSet();

  Map<String, bool> get _scopeEntries => _scopeEntryStates ??=
      Map<String, bool>.from(widget.selectionScope!.entryStates);

  Future<void> _toggleScopeBook(String id) async {
    setState(() {
      final next = Set<String>.from(_scopeSelected);
      if (!next.remove(id)) next.add(id);
      _scopeBookIds = next;
    });
    await widget.selectionScope!.onToggleBook(id);
  }

  Future<void> _toggleScopeGroup(
    Set<String> bookIds,
    Set<String> enabledIds,
  ) async {
    setState(() {
      final next = Set<String>.from(_scopeSelected);
      if (next.containsAll(enabledIds)) {
        next.removeAll(bookIds);
      } else {
        next.addAll(enabledIds);
      }
      _scopeBookIds = next;
    });
    await widget.selectionScope!.onToggleGroup(bookIds, enabledIds);
  }

  Future<void> _toggleScopeEntry(String entryId, bool enabled) async {
    setState(() => _scopeEntries[entryId] = enabled);
    await widget.selectionScope!.onToggleEntry?.call(entryId, enabled);
  }

  void _toggleBookExpanded(String id) {
    setState(() {
      if (!_expandedBooks.remove(id)) _expandedBooks.add(id);
    });
  }

  /// 条目开关只作用于本对话：写进 conversation.extras，世界书页那边不动。
  Future<void> _toggleEntry(String entryId, bool enabled) async {
    final conversationId = widget.conversationId;
    if (conversationId == null) return;
    Haptics.light();
    try {
      await setConversationWorldBookEntryState(
        context,
        conversationId,
        entryId: entryId,
        enabled: enabled,
      );
    } catch (_) {
      _showSaveError();
    }
  }

  void _showSaveError() {
    if (!mounted) return;
    showAppSnackBar(
      context,
      message: AppLocalizations.of(context)!.worldBookGroupSaveFailed,
      type: NotificationType.error,
    );
  }

  Future<void> _createGroup(BuildContext anchorContext) async {
    final provider = context.read<WorldBookProvider>();
    final name = await promptWorldBookGroupName(anchorContext);
    if (name == null || !mounted) return;
    try {
      await provider.createGroup(name);
    } catch (_) {
      _showSaveError();
    }
  }

  /// 删除分组：组里的书全部落回「未分组」，一本书都不动。
  Future<void> _deleteGroup(
    BuildContext anchorContext,
    String id,
    String name,
  ) async {
    final l10n = AppLocalizations.of(anchorContext)!;
    final provider = context.read<WorldBookProvider>();
    final confirmed = await showAdaptiveForm<bool>(
      anchorContext,
      desktop: false,
      builder: (dialogContext) => AdaptiveForm(
        desktop: false,
        title: l10n.worldBookGroupDelete,
        actions: FormSheetActions(
          cancelLabel: l10n.worldBookCancel,
          confirmLabel: l10n.worldBookDelete,
          destructive: true,
          onCancel: () => Navigator.of(dialogContext).pop(),
          onConfirm: () => Navigator.of(dialogContext).pop(true),
        ),
        children: [Text(l10n.worldBookGroupDeleteMessage(name))],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await provider.deleteGroup(id);
    } catch (_) {
      _showSaveError();
    }
  }

  Future<void> _renameGroup(String id) async {
    final provider = context.read<WorldBookProvider>();
    final name = await promptWorldBookGroupName(context, groupId: id);
    if (name == null || !mounted) return;
    try {
      await provider.renameGroup(id, name);
    } catch (_) {
      _showSaveError();
    }
  }

  /// 管理分组：**全部分组都列出来**（包括一本都没有的），可以新建 / 改名 / 删除。
  ///
  /// 主列表里空分组不占位置，要清理空组只能进这里——跟世界书页同一套。
  Future<void> _showManageGroups() {
    final l10n = AppLocalizations.of(context)!;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetCtx) {
        final cs = Theme.of(sheetCtx).colorScheme;
        final provider = sheetCtx.watch<WorldBookProvider>();
        final entries = provider.groups.entries.toList()
          ..sort((a, b) => compareWorldBookGroups(a.value, b.value));
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.8,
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
                  Center(
                    child: Text(
                      '管理分组',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: AppFontWeights.semibold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: SectionCard(
                        children: [
                          IosNavRow(
                            icon: Lucide.FolderPlus,
                            label: l10n.worldBookGroupNew,
                            onTap: () => _createGroup(sheetCtx),
                          ),
                          for (final entry in entries) ...[
                            _sheetDivider(sheetCtx),
                            IosNavRow(
                              icon: Lucide.Folder,
                              label: entry.value,
                              subtitle:
                                  '${provider.booksInGroup(entry.key).length} 本世界书',
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IosIconButton(
                                    icon: Lucide.Pencil,
                                    size: 15,
                                    minSize: 34,
                                    color: cs.onSurface.withValues(alpha: 0.55),
                                    tooltip: l10n.worldBookGroupRename,
                                    onTap: () => _renameGroup(entry.key),
                                  ),
                                  const SizedBox(width: 4),
                                  IosIconButton(
                                    icon: Lucide.Trash2,
                                    size: 15,
                                    minSize: 34,
                                    color: cs.error.withValues(alpha: 0.75),
                                    tooltip: l10n.worldBookGroupDelete,
                                    onTap: () => _deleteGroup(
                                      sheetCtx,
                                      entry.key,
                                      entry.value,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showGroupMenu(
    BuildContext anchorContext,
    String title, {
    String? groupId,
  }) {
    final l10n = AppLocalizations.of(anchorContext)!;
    final box = anchorContext.findRenderObject() as RenderBox;
    showAdaptiveActionMenu(
      anchorContext,
      anchor: box.localToGlobal(Offset(0, box.size.height)),
      title: title,
      items: [
        ActionSheetItem(
          icon: Lucide.FolderPlus,
          label: l10n.worldBookGroupNew,
          onTap: () => _createGroup(anchorContext),
        ),
        if (groupId != null)
          ActionSheetItem(
            icon: Lucide.Trash2,
            label: l10n.worldBookGroupDelete,
            destructive: true,
            onTap: () => _deleteGroup(anchorContext, groupId, title),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.85,
        minChildSize: 0.45,
        builder: (ctx, controller) {
          final cs = Theme.of(ctx).colorScheme;
          final provider = ctx.watch<WorldBookProvider>();
          final books = provider.books;
          final scope = widget.selectionScope;
          final activeIds = scope == null
              ? promptSelectionIds(
                  ctx,
                  kind: PromptSelectionKind.worldBook,
                  assistantId: widget.assistantId,
                  conversationId: widget.conversationId,
                ).toSet()
              : _scopeSelected;
          final groups = provider.groups;
          // 条目级开关只有对话里有；没有对话（助手级面板）就沿用世界书页的只读样式。
          final entryStates = scope != null
              ? _scopeEntries
              : widget.conversationId == null
              ? const <String, bool>{}
              : conversationWorldBookEntryStates(ctx, widget.conversationId!);

          // 一本书归哪个组，跟世界书页同一套归属表。
          final byGroup = <String?, List<WorldBook>>{};
          for (final book in books) {
            (byGroup[provider.groupIdForBook(book.id)] ??= <WorldBook>[]).add(
              book,
            );
          }
          // 分组顺序跟世界书页完全一致（provider.groupNames 那套）：
          // 「未分组」永远排第一，其余按名字升序（忽略大小写与首尾空格）。
          final namedGroups = groups.entries.toList()
            ..sort((a, b) => compareWorldBookGroups(a.value, b.value));
          final orderedGroups = <(String?, String)>[
            (null, l10n.worldBookGroupUngrouped),
            for (final entry in namedGroups) (entry.key, entry.value),
          ];

          final enabledSelected = books
              .where((book) => book.enabled && activeIds.contains(book.id))
              .length;

          return Column(
            children: [
              _SheetTopBar(
                title:
                    '${l10n.worldBookTitle} ($enabledSelected/${books.length})',
                onBack: () => Navigator.of(ctx).maybePop(),
                onManage: _showManageGroups,
              ),
              Expanded(
                child: books.isEmpty
                    ? _EmptyBody(message: l10n.worldBookEmptyMessage)
                    : ListView(
                        controller: controller,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        children: [
                          if (widget.conversationId != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                l10n.conversationPromptScope,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (groups.isEmpty)
                            // 一个分组都没有时，跟以前一样平铺，不硬造组头。
                            for (final book in books)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _bookCard(ctx, book, activeIds, entryStates),
                              )
                          else
                            // 空分组不占位置（跟世界书页主列表一致）；要清理空组
                            // 点右上角「…」进「管理分组」。
                            for (final entry in orderedGroups)
                              if ((byGroup[entry.$1] ?? const <WorldBook>[])
                                  .isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _groupSection(
                                    ctx,
                                    groupId: entry.$1,
                                    name: entry.$2,
                                    books:
                                        byGroup[entry.$1] ??
                                        const <WorldBook>[],
                                    activeIds: activeIds,
                                    entryStates: entryStates,
                                  ),
                                ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _groupSection(
    BuildContext ctx, {
    required String? groupId,
    required String name,
    required List<WorldBook> books,
    required Set<String> activeIds,
    required Map<String, bool> entryStates,
  }) {
    final l10n = AppLocalizations.of(ctx)!;
    final cs = Theme.of(ctx).colorScheme;
    // 折叠状态跟世界书页共用一份（WorldBookGroupProvider，按组名持久化）。
    // 未分组统一用空串当键，跟 provider.groupNames 里的 '' 对齐——直接用
    // 「未分组」这个本地化文案会跟世界书页对不上号。
    final collapseKey = groupId == null ? '' : name;
    final groupUi = ctx.watch<WorldBookGroupProvider>();
    final bookIds = {for (final book in books) book.id};
    final enabledIds = {
      for (final book in books)
        if (book.enabled) book.id,
    };
    final selectedCount = enabledIds.where(activeIds.contains).length;
    final canToggle = enabledIds.isNotEmpty || bookIds.any(activeIds.contains);
    final allSelected = canToggle && selectedCount == enabledIds.length;

    Future<void> toggleGroup() async {
      Haptics.light();
      try {
        final scope = widget.selectionScope;
        if (scope != null) {
          await _toggleScopeGroup(bookIds, enabledIds);
          return;
        }
        await toggleWorldBookGroupSelection(
          ctx,
          bookIds: bookIds,
          enabledBookIds: enabledIds,
          assistantId: widget.assistantId,
          conversationId: widget.conversationId,
        );
      } catch (_) {
        _showSaveError();
      }
    }

    return _GroupCard(
      title: name,
      count: '$selectedCount/${enabledIds.length}',
      collapsed: groupUi.isCollapsed(collapseKey),
      onToggle: () {
        Haptics.light();
        groupUi.toggleCollapsed(collapseKey);
      },
      actions: [
        IosIconButton(
          icon: allSelected ? Lucide.Check : Lucide.ListChecks,
          color: allSelected ? cs.primary : null,
          size: 16,
          minSize: 36,
          enabled: canToggle,
          tooltip: allSelected
              ? l10n.worldBookGroupClearSelection
              : l10n.worldBookGroupSelectAll,
          onTap: toggleGroup,
        ),
        Builder(
          builder: (anchor) => IosIconButton(
            icon: Lucide.Ellipsis,
            size: 16,
            minSize: 36,
            color: cs.onSurface.withValues(alpha: 0.45),
            tooltip: l10n.worldBookGroupActions,
            onTap: () => _showGroupMenu(anchor, name, groupId: groupId),
          ),
        ),
      ],
      children: [
        for (final book in books)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _bookCard(ctx, book, activeIds, entryStates),
          ),
      ],
    );
  }

  Widget _bookCard(
    BuildContext ctx,
    WorldBook book,
    Set<String> activeIds,
    Map<String, bool> entryStates,
  ) {
    final l10n = AppLocalizations.of(ctx)!;
    final selected = activeIds.contains(book.id);
    final disabled = !book.enabled;
    // 对话里改过条目开关时，副标题跟着显示本对话实际会注入几条。
    final enabledCount = book.entries
        .where((entry) => entryStates[entry.id] ?? entry.enabled)
        .length;
    return _BookCard(
      title: book.name.trim().isEmpty
          ? l10n.worldBookUnnamed
          : book.name.trim(),
      subtitle: [
        l10n.worldBookEnabledCount(enabledCount, book.entries.length),
        if (book.description.trim().isNotEmpty) book.description.trim(),
      ].join(' · '),
      selected: selected,
      disabled: disabled,
      expanded: _expandedBooks.contains(book.id),
      entries: book.entries,
      entryStates: entryStates,
      onToggleEntry: widget.selectionScope != null
          ? (widget.selectionScope!.onToggleEntry == null
                ? null
                : (entry) => _toggleScopeEntry(
                    entry.id,
                    !(entryStates[entry.id] ?? entry.enabled),
                  ))
          : widget.conversationId == null
          ? null
          : (entry) => _toggleEntry(
              entry.id,
              !(entryStates[entry.id] ?? entry.enabled),
            ),
      onToggleExpanded: () => _toggleBookExpanded(book.id),
      onTap: disabled && !selected
          ? null
          : () async {
              Haptics.light();
              if (widget.selectionScope != null) {
                await _toggleScopeBook(book.id);
                return;
              }
              await togglePromptSelection(
                ctx,
                book.id,
                kind: PromptSelectionKind.worldBook,
                assistantId: widget.assistantId,
                conversationId: widget.conversationId,
              );
            },
      groupButton: WorldBookGroupButton(
        key: ValueKey('world-book-assign-${book.id}'),
        desktop: false,
        onPressed: () => moveWorldBookToGroup(ctx, book.id, desktop: false),
      ),
    );
  }
}

/// 面板里的四层色阶：浮层底 → 分组容器 → 书卡 → 书卡标题带。
///
/// 跟世界书页（114）同一套算法，只是基准换成了浮层底色 [overlaySurface]：
/// 分组只当「容器」，书卡是唯一白面，标题带再压一层主色，靠明度差把
/// 分组 / 书卡 / 标题带 / 条目区分开，不再是四块相近的灰。
class _SheetSurfaces {
  const _SheetSurfaces({
    required this.groupCollapsed,
    required this.groupExpanded,
    required this.card,
    required this.cardBorder,
    required this.groupBorder,
    required this.headerBand,
    required this.divider,
    required this.cardShadow,
  });

  final Color groupCollapsed;
  final Color groupExpanded;
  final Color card;
  final Color cardBorder;
  final Color groupBorder;
  final Color headerBand;
  final Color divider;
  final List<BoxShadow>? cardShadow;

  factory _SheetSurfaces.of(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final page = context.overlaySurface;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color overPage(Color c, double a) =>
        Color.alphaBlend(c.withValues(alpha: a), page);

    if (dark) {
      // 深色：容器借主色抬亮（叠中性灰会发脏），书卡再叠白跳一级。
      final collapsed = overPage(cs.primary, 0.09);
      final expanded = overPage(cs.primary, 0.14);
      final card = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.12),
        expanded,
      );
      return _SheetSurfaces(
        groupCollapsed: collapsed,
        groupExpanded: expanded,
        card: card,
        cardBorder: Colors.white.withValues(alpha: 0.13),
        groupBorder: Colors.white.withValues(alpha: 0.075),
        headerBand: Color.alphaBlend(
          Colors.white.withValues(alpha: 0.06),
          card,
        ),
        divider: Colors.white.withValues(alpha: 0.10),
        cardShadow: null,
      );
    }

    // 浅色：先压一点黑再叠主色，容器才有重量；书卡保持近乎纯白并配描边，
    // 卡才真的浮在容器上。标题带用主色而不是中性灰，跟容器灰彻底分开。
    Color sunken(double neutral, double tint) => Color.alphaBlend(
      cs.primary.withValues(alpha: tint),
      Color.alphaBlend(Colors.black.withValues(alpha: neutral), page),
    );
    final collapsed = sunken(0.05, 0.04);
    final expanded = sunken(0.085, 0.075);
    final card = Color.alphaBlend(Colors.white.withValues(alpha: 0.92), page);
    return _SheetSurfaces(
      groupCollapsed: collapsed,
      groupExpanded: expanded,
      card: card,
      cardBorder: Colors.black.withValues(alpha: 0.07),
      groupBorder: Colors.black.withValues(alpha: 0.055),
      headerBand: Color.alphaBlend(cs.primary.withValues(alpha: 0.075), card),
      divider: Colors.black.withValues(alpha: 0.08),
      cardShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }
}

/// 分组容器：圆角底 + 组头（展开箭头 / 标题 / 计数 / 操作）+ 组内书卡。
///
/// 视觉照抄世界书页 `_WorldBookGroupCard`：展开那组底色亮一档，
/// 收起塌成一条，形状始终是同一个圆角容器。
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.title,
    required this.count,
    required this.collapsed,
    required this.onToggle,
    required this.children,
    this.actions = const <Widget>[],
  });

  final String title;
  final String count;
  final bool collapsed;
  final VoidCallback onToggle;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final surfaces = _SheetSurfaces.of(context);
    final tint = collapsed ? surfaces.groupCollapsed : surfaces.groupExpanded;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: surfaces.groupBorder, width: 0.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 9, 8, collapsed ? 9 : 6),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: collapsed ? 0.0 : 0.25,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Lucide.ChevronRight,
                      size: 15,
                      color: cs.onSurface.withValues(
                        alpha: collapsed ? 0.45 : 0.72,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        letterSpacing: 0.2,
                        fontWeight: collapsed
                            ? AppFontWeights.medium
                            : AppFontWeights.semibold,
                        color: cs.onSurface.withValues(
                          alpha: collapsed ? 0.62 : 1.0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    count,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: collapsed
                ? const SizedBox(width: double.infinity, height: 0)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 一本书一张卡：浅色标题条（展开箭头 / 书名 / 勾选 / 移到分组）+ 条目列表
/// （对话里每一条都能勾）。
///
/// 点书名那片是「勾选」，点左边小箭头才是「展开看条目」——面板里勾选是主
/// 动作，不能让它被展开抢走。
class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.disabled,
    required this.expanded,
    required this.entries,
    required this.entryStates,
    required this.onToggleEntry,
    required this.onToggleExpanded,
    required this.onTap,
    required this.groupButton,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool disabled;
  final bool expanded;
  final List<WorldBookEntry> entries;

  /// 本对话的条目开关；没有这个键的条目按世界书页的开关走。
  final Map<String, bool> entryStates;
  final ValueChanged<WorldBookEntry>? onToggleEntry;
  final VoidCallback onToggleExpanded;
  final VoidCallback? onTap;
  final Widget groupButton;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final surfaces = _SheetSurfaces.of(context);
    final opacity = disabled ? 0.55 : 1.0;
    final onColor = selected ? cs.primary : cs.onSurface;

    final header = ColoredBox(
      color: surfaces.headerBand,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
        child: Row(
          children: [
            IosIconButton(
              icon: Lucide.ChevronRight,
              size: 16,
              minSize: 32,
              color: cs.onSurface.withValues(alpha: 0.55),
              tooltip: expanded ? '收起' : '展开',
              onTap: entries.isEmpty ? null : onToggleExpanded,
            ),
            Expanded(
              child: IosCardPress(
                baseColor: Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                pressedBlendStrength: 0.04,
                pressedScale: 1.0,
                haptics: false,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: AppFontWeights.semibold,
                                color: onColor.withValues(alpha: opacity),
                              ),
                            ),
                          ),
                          if (disabled) ...[
                            const SizedBox(width: 6),
                            _DisabledTag(label: l10n.worldBookDisabledTag),
                          ],
                        ],
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurface.withValues(
                              alpha: 0.62 * opacity,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 22,
              child: selected
                  ? Icon(
                      Lucide.Check,
                      size: 18,
                      color: cs.primary.withValues(alpha: opacity),
                    )
                  : null,
            ),
            groupButton,
          ],
        ),
      ),
    );

    return SectionCard(
      color: surfaces.card,
      borderSide: BorderSide(color: surfaces.cardBorder, width: 0.6),
      shadow: surfaces.cardShadow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: !expanded || entries.isEmpty
                ? const SizedBox(width: double.infinity, height: 0)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(
                        height: 1,
                        thickness: 0.6,
                        indent: 12,
                        endIndent: 12,
                        color: surfaces.divider,
                      ),
                      for (var i = 0; i < entries.length; i++) ...[
                        _EntryRow(
                          entry: entries[i],
                          selected:
                              entryStates[entries[i].id] ??
                              entries[i].enabled,
                          onTap: onToggleEntry == null
                              ? null
                              : () => onToggleEntry!(entries[i]),
                        ),
                        if (i != entries.length - 1)
                          Divider(
                            height: 1,
                            thickness: 0.6,
                            indent: 30,
                            endIndent: 12,
                            color: surfaces.divider,
                          ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// 条目行：位置点 + 标题 + 本次对话的开关（未勾选画小 ×）+ 注入位置徽标。
///
/// 有对话时点整行切换，只影响这一条对话；助手级面板没有对话，保持只读。
/// 条目内容本身仍要去世界书页改。
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.selected,
    this.onTap,
  });

  final WorldBookEntry entry;

  /// 本次对话里这一条会不会注入。默认跟世界书页的开关一致。
  final bool selected;

  /// 空 = 助手级面板，只读；有对话时点整行切换。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final opacity = selected ? 1.0 : 0.45;
    final title = entry.name.trim().isEmpty
        ? l10n.worldBookUnnamedEntry
        : entry.name.trim();
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(30, 9, 12, 9),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: cs.onSurface.withValues(alpha: 0.32 * opacity),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: cs.onSurface.withValues(alpha: 0.82 * opacity),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // 勾选的条目不画勾，只给没勾的画一个小 ×。
          SizedBox(
            width: 16,
            child: selected
                ? null
                : Icon(
                    Lucide.X,
                    size: 13,
                    color: cs.error.withValues(alpha: 0.72),
                  ),
          ),
          const SizedBox(width: 4),
          WorldBookPositionBadge(
            position: entry.position,
            depth: entry.injectDepth,
            enabled: selected,
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}

class _DisabledTag extends StatelessWidget {
  const _DisabledTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: cs.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: AppFontWeights.medium,
          color: cs.error,
        ),
      ),
    );
  }
}

class _EmptyBody extends StatelessWidget {
  const _EmptyBody({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Text(
          message,
          style: TextStyle(color: cs.onSurface.withValues(alpha: 0.6)),
        ),
      ),
    );
  }
}

Widget _sheetDivider(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return Divider(
    height: 1,
    thickness: 0.6,
    indent: 48,
    endIndent: 12,
    color: cs.outlineVariant.withValues(alpha: 0.18),
  );
}

class _SheetTopBar extends StatelessWidget {
  const _SheetTopBar({
    required this.title,
    required this.onBack,
    this.onManage,
  });

  final String title;
  final VoidCallback onBack;

  /// 右上角「…」：进「管理分组」。空分组在主列表里不占位置，只能从那里清理。
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            _NavIconButton(icon: Lucide.ArrowLeft, onTap: onBack),
            Expanded(
              child: Center(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.emphasis,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            if (onManage == null)
              const SizedBox(width: 40)
            else
              _NavIconButton(icon: Lucide.Ellipsis, onTap: onManage!),
          ],
        ),
      ),
    );
  }
}

class _NavIconButton extends StatelessWidget {
  const _NavIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 40,
      height: 40,
      child: IosCardPress(
        borderRadius: BorderRadius.circular(12),
        baseColor: Colors.transparent,
        onTap: onTap,
        child: Center(child: Icon(icon, size: 20, color: cs.onSurface)),
      ),
    );
  }
}

Future<void> showWorldBookSheet(
  BuildContext context, {
  required String? assistantId,
  String? conversationId,
  WorldBookSelectionScope? selectionScope,
}) async {
  final provider = context.read<WorldBookProvider>();
  await provider.initialize();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => WorldBookSheet(
      assistantId: assistantId,
      conversationId: conversationId,
      selectionScope: selectionScope,
    ),
  );
}
