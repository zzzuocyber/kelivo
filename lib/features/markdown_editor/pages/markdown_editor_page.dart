import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markstream/markstream.dart';
import 'package:provider/provider.dart';

import '../../../core/database/business_preferences.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/markdown/markdown_with_code_highlight.dart';
import '../../../shared/widgets/custom_bottom_sheet.dart';
import '../../../shared/widgets/prompt_insert_kit.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../settings/widgets/custom_theme_widgets.dart';
import '../markdown_editor_store.dart';

/// 侧边栏「MD 编辑器」页面：按块渲染、点块即改的 Markdown 编辑器。
///
/// 全文是唯一真相（`_source`），块只是渲染与编辑的窗口：
/// 解析出的每个块都带源码区间，编辑某块就替换那段区间再重新解析，
/// 所以代码块 / 折叠块 / `:::scroll` / `==高亮==` 这类自家语法
/// 与对话里由同一套渲染器渲染，观感一致。
///
/// 内容会落本机偏好库：改一点存一点（防抖），退出或重启再进来还在。
/// 右上角另有几个方案槽位，手动把当前全文存成快照，随时取回来。
class MarkdownEditorPage extends StatefulWidget {
  const MarkdownEditorPage({super.key});

  @override
  State<MarkdownEditorPage> createState() => _MarkdownEditorPageState();
}

class _MarkdownEditorPageState extends State<MarkdownEditorPage> {
  static const MarkdownParser _parser = MarkdownParser();

  final TextEditingController _editController = TextEditingController();
  final FocusNode _editFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  /// 槽位内容（空串 = 空的）。页面与弹层共用一个 notifier，弹层里改了立刻回显。
  final ValueNotifier<List<String>> _slots = ValueNotifier<List<String>>(
    List<String>.filled(MarkdownEditorStore.slotCount, ''),
  );

  MarkdownEditorStore? _store;
  bool _storeAttached = false;
  Timer? _draftTimer;

  String _source = '';
  List<_MdBlock> _blocks = const <_MdBlock>[];

  /// 用户自选的编辑区底色（ARGB），`null` = 跟随主题。浅/深各存一份。
  int? _bgLightArgb;
  int? _bgDarkArgb;

  /// 正在编辑的块下标；等于 `_blocks.length` 表示文末的新块。
  int? _editing;
  bool _allSelected = false;
  String? _undoSource;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_storeAttached) return;
    _storeAttached = true;
    final store = MarkdownEditorStore(context.read<BusinessPreferences>());
    _store = store;
    unawaited(_restoreFromStore(store));
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    final store = _store;
    if (store != null) unawaited(_writeDraftQuietly(store, _composedSource()));
    _slots.dispose();
    _editController.dispose();
    _editFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- 存取

  Future<void> _restoreFromStore(MarkdownEditorStore store) async {
    try {
      await store.load();
    } catch (_) {}
    if (!mounted) return;
    _slots.value = store.readSlots();
    final draft = store.readDraft();
    final bgLight = store.readBackground(dark: false);
    final bgDark = store.readBackground(dark: true);
    setState(() {
      _bgLightArgb = bgLight;
      _bgDarkArgb = bgDark;
    });
    if (draft.isEmpty) return;
    // 读完之前用户已经动手了，就别拿旧草稿盖掉。
    if (_source.isNotEmpty || _editing != null) return;
    setState(() {
      _source = draft;
      _blocks = _parseBlocks(draft);
    });
  }

  Future<void> _writeDraftQuietly(MarkdownEditorStore store, String text) async {
    try {
      await store.writeDraft(text);
    } catch (_) {
      // 存不进去不影响继续写，静默。
    }
  }

  /// 每次改动都排一次延迟存，连续打字只在停手后写一次。
  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), _saveDraftNow);
  }

  void _saveDraftNow() {
    _draftTimer?.cancel();
    _draftTimer = null;
    final store = _store;
    if (store == null) return;
    unawaited(_writeDraftQuietly(store, _composedSource()));
  }

  // ---------------------------------------------------------------- 解析

  List<_MdBlock> _parseBlocks(String source) {
    if (source.trim().isEmpty) return const <_MdBlock>[];
    final document = _parser.parse(source);
    final blocks = <_MdBlock>[];
    for (final node in document.children) {
      final start = node.span.start.clamp(0, source.length).toInt();
      final end = node.span.end.clamp(0, source.length).toInt();
      if (end <= start) continue;
      blocks.add(
        _MdBlock(start: start, end: end, text: source.substring(start, end)),
      );
    }
    return blocks;
  }

  // ---------------------------------------------------------------- 编辑

  void _beginEdit(int index) {
    if (_editing == index) return;
    Haptics.light();
    final previousEditing = _editing;
    final previousCount = _blocks.length;
    final text = index < _blocks.length ? _blocks[index].text : '';
    _commitEdit();
    // 提交可能把一块拆成几块：若刚提交的块在目标块之前，目标下标要顺移。
    if (previousEditing != null && previousEditing < index) {
      index += _blocks.length - previousCount;
    }
    if (_editing == index) return;
    setState(() {
      _editing = index;
      _allSelected = false;
    });
    _editController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusEditorSoon();
    _scrollToEditorSoon();
  }

  void _focusEditorSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _editFocus.requestFocus();
    });
  }

  void _scrollToEditorSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// 把编辑框里的文本写回全文；空的新块直接丢掉。
  void _commitEdit() {
    if (_editing == null) return;
    _source = _composedSource();
    _editing = null;
    _blocks = _parseBlocks(_source);
    _saveDraftNow();
    if (mounted) setState(() {});
  }

  /// 「当前真实内容」= 已提交的全文 + 编辑框里还没提交的那一块。
  String _composedSource() {
    final index = _editing;
    if (index == null) return _source;
    final text = _editController.text;
    if (index >= _blocks.length) {
      return text.trim().isEmpty ? _source : _appendBlock(_source, text);
    }
    final block = _blocks[index];
    if (text == block.text) return _source;
    // 原文块尾带换行时补回去，免得下一块被粘成同一段。
    final replacement = block.text.endsWith('\n') && !text.endsWith('\n')
        ? '$text\n'
        : text;
    return _source.replaceRange(block.start, block.end, replacement);
  }

  String _appendBlock(String source, String text) {
    if (source.isEmpty) return text;
    if (source.endsWith('\n\n')) return '$source$text';
    if (source.endsWith('\n')) return '$source\n$text';
    return '$source\n\n$text';
  }

  // ---------------------------------------------------------------- 工具条

  void _toggleSelectAll() {
    _commitEdit();
    if (_blocks.isEmpty && _editing == null) return;
    Haptics.light();
    setState(() => _allSelected = !_allSelected);
  }

  Future<void> _copyAll() async {
    _commitEdit();
    final l10n = AppLocalizations.of(context)!;
    await Clipboard.setData(ClipboardData(text: _source));
    if (!mounted) return;
    Haptics.light();
    _toast(l10n.markdownEditorCopied);
  }

  void _clearAll() {
    _commitEdit();
    if (_source.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    Haptics.medium();
    _undoSource = _source;
    setState(() {
      _source = '';
      _blocks = const <_MdBlock>[];
      _editing = null;
      _allSelected = false;
    });
    _editController.value = const TextEditingValue(text: '');
    _saveDraftNow();
    _toast(
      l10n.markdownEditorCleared,
      action: SnackBarAction(
        label: l10n.markdownEditorUndo,
        onPressed: _undoClear,
      ),
    );
  }

  void _undoClear() {
    final source = _undoSource;
    if (source == null || source.isEmpty) return;
    Haptics.light();
    setState(() {
      _source = source;
      _blocks = _parseBlocks(source);
      _allSelected = false;
    });
    _saveDraftNow();
    _undoSource = null;
  }

  void _toast(String message, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  // ---------------------------------------------------------------- 插入栏

  /// 底部插入栏点下去时，若没有编辑中的块，就在文末开一块当落点。
  void _ensureInsertTarget() {
    if (_editing != null) return;
    setState(() => _editing = _blocks.length);
    _editController.value = const TextEditingValue(text: '');
    _focusEditorSoon();
    _scrollToEditorSoon();
  }

  // ---------------------------------------------------------------- 主题与底色

  /// 按当前实际亮度切到另一边；markdown 的颜色体系跟着全局主题走。
  Future<void> _toggleBrightness() async {
    final settings = context.read<SettingsProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Haptics.light();
    await settings.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  /// 当前的编辑区自选底色；`null` = 跟随主题。
  Color? _customBackground() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final argb = isDark ? _bgDarkArgb : _bgLightArgb;
    return argb == null ? null : Color(argb);
  }

  /// 输入块 / 预览块的填充色：自选底色上提一点亮度，免得跟页面糊成一片。
  Color _contentFill(ColorScheme cs) {
    final custom = _customBackground();
    if (custom == null) return context.appColors.surfaceFill;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Color.alphaBlend(
      cs.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
      custom,
    );
  }

  Future<void> _applyBackground({required bool dark, int? argb}) async {
    Haptics.light();
    if (mounted) {
      setState(() {
        if (dark) {
          _bgDarkArgb = argb;
        } else {
          _bgLightArgb = argb;
        }
      });
    }
    final store = _store;
    if (store == null) return;
    try {
      await store.writeBackground(dark: dark, argb: argb);
    } catch (_) {}
  }

  Future<void> _openBackgroundSheet() async {
    _commitEdit();
    final l10n = AppLocalizations.of(context)!;
    Haptics.light();
    await showCustomBottomSheet<void>(
      context: context,
      title: l10n.markdownEditorBackground,
      partialHeightFactor: 0.4,
      expandedHeightFactor: 0.58,
      builder: (sheetContext, scrollController) => StatefulBuilder(
        builder: (builderContext, sheetSetState) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: [
            _buildBackgroundRow(
              builderContext,
              l10n,
              dark: false,
              argb: _bgLightArgb,
              onChanged: (value) {
                unawaited(_applyBackground(dark: false, argb: value));
                sheetSetState(() {});
              },
            ),
            const SizedBox(height: 8),
            _buildBackgroundRow(
              builderContext,
              l10n,
              dark: true,
              argb: _bgDarkArgb,
              onChanged: (value) {
                unawaited(_applyBackground(dark: true, argb: value));
                sheetSetState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackgroundRow(
    BuildContext context,
    AppLocalizations l10n, {
    required bool dark,
    required int? argb,
    required ValueChanged<int?> onChanged,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fallback = dark ? const Color(0xFF121213) : const Color(0xFFF7F7F7);
    final current = argb == null ? fallback : Color(argb);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      decoration: BoxDecoration(
        color: context.appColors.surfaceFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  dark
                      ? l10n.markdownEditorBackgroundDark
                      : l10n.markdownEditorBackgroundLight,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  argb == null
                      ? l10n.markdownEditorBackgroundFollowTheme
                      : '#${argb.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.68),
                  ),
                ),
              ],
            ),
          ),
          if (argb != null)
            TextButton(
              onPressed: () => onChanged(null),
              child: Text(
                l10n.markdownEditorBackgroundFollowTheme,
                style: TextStyle(fontSize: 12.5, color: cs.primary),
              ),
            ),
          const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () async {
              final picked = await showAppColorPicker(
                context,
                title: dark
                    ? l10n.markdownEditorBackgroundDark
                    : l10n.markdownEditorBackgroundLight,
                initial: current,
              );
              if (picked == null) return;
              onChanged(picked.withValues(alpha: 1).toARGB32());
            },
            child: Container(
              width: 44,
              height: 30,
              decoration: BoxDecoration(
                color: current,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: cs.onSurface.withValues(alpha: 0.18),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 槽位

  /// 右上角那个按钮：拉出方案槽位面板。
  Future<void> _openSlots() async {
    _commitEdit();
    final l10n = AppLocalizations.of(context)!;
    final hasContent = _source.trim().isNotEmpty;
    Haptics.light();
    await showCustomBottomSheet<void>(
      context: context,
      title: l10n.markdownEditorSlotsTitle,
      partialHeightFactor: 0.46,
      expandedHeightFactor: 0.68,
      builder: (sheetContext, scrollController) =>
          ValueListenableBuilder<List<String>>(
            valueListenable: _slots,
            builder: (context, slots, _) => ListView.separated(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              itemCount: MarkdownEditorStore.slotCount,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) => _buildSlotRow(
                context,
                l10n,
                index,
                slots[index],
                canSaveCurrent: hasContent,
              ),
            ),
          ),
    );
  }

  Widget _buildSlotRow(
    BuildContext context,
    AppLocalizations l10n,
    int index,
    String text, {
    required bool canSaveCurrent,
  }) {
    final cs = Theme.of(context).colorScheme;
    final filled = text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: context.appColors.surfaceFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.markdownEditorSlotName(index + 1),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  filled ? _slotPreview(text) : l10n.markdownEditorSlotEmpty,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: cs.onSurfaceVariant.withValues(
                      alpha: filled ? 0.72 : 0.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          _SlotAction(
            label: l10n.markdownEditorSlotSave,
            onTap: canSaveCurrent
                ? () => unawaited(_saveToSlot(index))
                : null,
          ),
          _SlotAction(
            label: l10n.markdownEditorSlotLoad,
            onTap: filled
                ? () => unawaited(_loadSlot(index, context))
                : null,
          ),
          _SlotAction(
            label: l10n.markdownEditorSlotClear,
            onTap: filled ? () => unawaited(_clearSlot(index)) : null,
          ),
        ],
      ),
    );
  }

  /// 槽位里第一行有字的，压成一行给小字预览用。
  String _slotPreview(String text) {
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      return trimmed.length > 40 ? '${trimmed.substring(0, 40)}…' : trimmed;
    }
    return '';
  }

  Future<void> _saveToSlot(int index) async {
    final store = _store;
    if (store == null) return;
    _commitEdit();
    if (_source.trim().isEmpty) return;
    final slots = List<String>.of(_slots.value);
    slots[index] = _source;
    _slots.value = slots;
    Haptics.light();
    try {
      await store.writeSlot(index, _source);
    } catch (_) {}
    if (!mounted) return;
    _toast(AppLocalizations.of(context)!.markdownEditorSlotSaved(index + 1));
  }

  Future<void> _loadSlot(int index, BuildContext sheetContext) async {
    final text = _slots.value[index];
    if (text.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    _commitEdit();
    if (_source.trim().isNotEmpty && _source != text) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          content: Text(l10n.markdownEditorSlotLoadConfirm(index + 1)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.markdownEditorSlotCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.markdownEditorSlotLoad),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    Haptics.light();
    setState(() {
      _source = text;
      _blocks = _parseBlocks(text);
      _editing = null;
      _allSelected = false;
    });
    _editController.value = const TextEditingValue(text: '');
    _saveDraftNow();
    Navigator.of(sheetContext).pop();
    _toast(l10n.markdownEditorSlotLoaded(index + 1));
  }

  Future<void> _clearSlot(int index) async {
    final store = _store;
    if (store == null) return;
    final slots = List<String>.of(_slots.value);
    slots[index] = '';
    _slots.value = slots;
    Haptics.light();
    try {
      await store.writeSlot(index, '');
    } catch (_) {}
    if (!mounted) return;
    _toast(AppLocalizations.of(context)!.markdownEditorSlotCleared(index + 1));
  }

  // ---------------------------------------------------------------- 构建

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final customBg = _customBackground();
    return Scaffold(
      backgroundColor: customBg ?? Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(l10n.markdownEditorTitle),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            tooltip: l10n.markdownEditorSlotsTitle,
            icon: Icon(
              Lucide.Layers,
              size: 20,
              color: cs.onSurface.withValues(alpha: 0.72),
            ),
            onPressed: () => unawaited(_openSlots()),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _buildToolbar(context, l10n, cs),
            Expanded(child: _buildContent(context, l10n, cs)),
            _buildInsertBar(context, cs),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.18)),
        ),
      ),
      child: Row(
        children: [
          _ToolButton(
            icon: Lucide.ListChecks,
            label: l10n.markdownEditorSelectAll,
            active: _allSelected,
            onTap: _toggleSelectAll,
          ),
          _ToolButton(
            icon: Lucide.Copy,
            label: l10n.markdownEditorCopy,
            onTap: () => unawaited(_copyAll()),
          ),
          _ToolButton(
            icon: Lucide.Trash2,
            label: l10n.markdownEditorDelete,
            onTap: _clearAll,
          ),
          const Spacer(),
          _ToolIconButton(
            icon: isDark ? Lucide.Sun : Lucide.Moon,
            tooltip: isDark
                ? l10n.markdownEditorSwitchToLight
                : l10n.markdownEditorSwitchToDark,
            onTap: () => unawaited(_toggleBrightness()),
          ),
          _ToolIconButton(
            icon: Lucide.Palette,
            tooltip: l10n.markdownEditorBackground,
            active: _customBackground() != null,
            onTap: () => unawaited(_openBackgroundSheet()),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
  ) {
    final trailingEditor = _editing != null && _editing! >= _blocks.length
        ? 1
        : 0;
    final itemCount = _blocks.length + trailingEditor;
    if (itemCount == 0) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _beginEdit(0),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              l10n.markdownEditorEmptyHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: cs.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: itemCount,
      itemBuilder: (context, index) => _buildBlock(context, l10n, cs, index),
    );
  }

  Widget _buildBlock(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
    int index,
  ) {
    if (_editing == index) return _buildEditorBlock(context, l10n, cs);
    if (index >= _blocks.length) return const SizedBox.shrink();
    final block = _blocks[index];
    return Padding(
      key: ValueKey<String>('md-block-$index-${block.start}-${block.end}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _beginEdit(index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: _allSelected
              ? BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: MarkdownWithCodeHighlight(
            text: block.text,
            detailsStateKey: 'md-editor-${block.start}-${block.end}',
            baseStyle: TextStyle(
              fontSize: 15,
              height: 1.55,
              color: cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorBlock(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: _contentFill(cs),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _editController,
            focusNode: _editFocus,
            minLines: 3,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textAlignVertical: TextAlignVertical.top,
            scrollPadding: const EdgeInsets.only(bottom: 160),
            onChanged: (_) => _scheduleDraftSave(),
            style: TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Roboto Mono', 'Menlo', 'Courier'],
              fontSize: 14,
              height: 1.55,
              color: cs.onSurface,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: l10n.markdownEditorEmptyHint,
              hintStyle: TextStyle(
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _commitEdit,
              icon: Icon(Lucide.Check, size: 16, color: cs.primary),
              label: Text(
                l10n.markdownEditorDone,
                style: TextStyle(fontSize: 13, color: cs.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInsertBar(BuildContext context, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.18)),
        ),
      ),
      child: Listener(
        onPointerDown: (_) => _ensureInsertTarget(),
        child: PromptInsertBar(
          controller: _editController,
          focusNode: _editFocus,
          enablePathInsert: true,
        ),
      ),
    );
  }
}

class _MdBlock {
  const _MdBlock({required this.start, required this.end, required this.text});

  final int start;
  final int end;
  final String text;
}

class _SlotAction extends StatelessWidget {
  const _SlotAction({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: enabled
                ? cs.primary
                : cs.onSurfaceVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = active ? cs.primary : cs.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: color,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 工具条右侧的纯图标按钮（日夜切换、编辑区底色）。
class _ToolIconButton extends StatelessWidget {
  const _ToolIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = active ? cs.primary : cs.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}
