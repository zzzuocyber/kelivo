import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markstream/markstream.dart';

import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/markdown/markdown_with_code_highlight.dart';
import '../../../shared/widgets/prompt_insert_kit.dart';
import '../../../theme/app_semantic_colors.dart';

/// 侧边栏「MD 编辑器」页面：按块渲染、点块即改的 Markdown 编辑器。
///
/// 全文是唯一真相（`_source`），块只是渲染与编辑的窗口：
/// 解析出的每个块都带源码区间，编辑某块就替换那段区间再重新解析，
/// 所以代码块 / 折叠块 / `:::scroll` / `==高亮==` 这类自家语法
/// 与对话里由同一套渲染器渲染，观感一致。
///
/// 内容只存在窗口里：退出页面即丢，改完用工具条的「复制」取走。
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

  String _source = '';
  List<_MdBlock> _blocks = const <_MdBlock>[];

  /// 正在编辑的块下标；等于 `_blocks.length` 表示文末的新块。
  int? _editing;
  bool _allSelected = false;
  String? _undoSource;

  @override
  void dispose() {
    _editController.dispose();
    _editFocus.dispose();
    _scroll.dispose();
    super.dispose();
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
    final index = _editing;
    if (index == null) return;
    final text = _editController.text;
    if (index >= _blocks.length) {
      if (text.trim().isNotEmpty) _source = _appendBlock(_source, text);
    } else {
      final block = _blocks[index];
      if (text != block.text) {
        // 原文块尾带换行时补回去，免得下一块被粘成同一段。
        final replacement = block.text.endsWith('\n') && !text.endsWith('\n')
            ? '$text\n'
            : text;
        _source = _source.replaceRange(block.start, block.end, replacement);
      }
    }
    _editing = null;
    _blocks = _parseBlocks(_source);
    if (mounted) setState(() {});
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

  // ---------------------------------------------------------------- 构建

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(l10n.markdownEditorTitle),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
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
        color: context.appColors.surfaceFill,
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
