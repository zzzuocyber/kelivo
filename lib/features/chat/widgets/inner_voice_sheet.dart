import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/world_book_provider.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/chat/inner_voice.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../shared/widgets/ios_switch.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../theme/app_theme_restore.dart';
import '../../model/widgets/model_select_sheet.dart';
import 'tools_sheet_row.dart';

/// 心声二级面板（自加）。
///
/// 从「扩展」抽屉最底下那行点进来。只作用于当前对话，全部写进对话扩展
/// 字段。界面上不放任何说明小字：每一行就是一个开关或一个值。
Future<void> showInnerVoiceSheet(
  BuildContext context, {
  required String conversationId,
}) {
  return _showSheet<void>(
    context,
    (_) => _InnerVoiceSheet(conversationId: conversationId),
  );
}

/// 面板外观跟「扩展」里其它二级页一致：底色走全局 [overlaySurface]，
/// 内容再用 [AppThemeRestore] 记下的全局主题包一层。对话页单独切深浅时
/// 这里仍然按 Kelivo 全局样子显示，不会出现白底浅字。
Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final globalTheme = AppThemeRestore.peek(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final insets = MediaQuery.viewInsetsOf(ctx).bottom;
      final content = AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: insets),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height - insets - 24,
          ),
          child: builder(ctx),
        ),
      );
      if (globalTheme == null) return content;
      return Theme(data: globalTheme, child: content);
    },
  );
}

class _InnerVoiceSheet extends StatefulWidget {
  const _InnerVoiceSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_InnerVoiceSheet> createState() => _InnerVoiceSheetState();
}

class _InnerVoiceSheetState extends State<_InnerVoiceSheet> {
  late InnerVoiceConfig _config = _read();

  InnerVoiceConfig _read() {
    return InnerVoiceConfig.of(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
  }

  void _apply(InnerVoiceConfig next) {
    setState(() => _config = next);
    unawaited(
      InnerVoiceConfig.save(
        context.read<ChatService>(),
        widget.conversationId,
        next,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Lucide.Heart, size: 20, color: cs.primary),
                const SizedBox(width: 10),
                Text(
                  '心声',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _switchRow(
              key: const ValueKey('inner-voice-enabled'),
              icon: Lucide.Heart,
              label: '开启',
              value: _config.enabled,
              onChanged: (v) => _apply(_config.copyWith(enabled: v)),
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-prompt'),
              icon: Lucide.Pencil,
              label: '心声生成词',
              detail: _config.prompt.trim().isEmpty ? '默认' : '已自定义',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                await _editPrompt(
                  context,
                  conversationId: widget.conversationId,
                  current: _config.prompt,
                );
                if (mounted) setState(() => _config = _read());
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-model'),
              icon: Lucide.Box,
              label: '心声生成模型',
              detail: _config.modelId ?? '跟随助手',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                final picked = await showModelSelector(
                  context,
                  initialProviderKey: _config.providerId,
                  initialModelId: _config.modelId,
                  allowInherit: true,
                  inheritLabel: '跟随助手模型',
                );
                if (picked == null) return;
                _apply(
                  picked.isInherit
                      ? _config.copyWith(clearModel: true)
                      : _config.copyWith(
                          providerId: picked.providerKey,
                          modelId: picked.modelId,
                        ),
                );
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-world-book'),
              icon: Lucide.BookOpen,
              label: '心声世界书',
              detail: _config.worldBookIds.isEmpty
                  ? '未选择'
                  : '${_config.worldBookIds.length} 本',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                await _pickWorldBooks(
                  context,
                  conversationId: widget.conversationId,
                  selected: _config.worldBookIds,
                );
                if (mounted) setState(() => _config = _read());
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-context'),
              icon: Lucide.MessagesSquare,
              label: '上下文范围',
              detail: _config.fullContext ? '全部上下文' : '仅当前消息',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                final picked = await _pickContextScope(
                  context,
                  fullContext: _config.fullContext,
                );
                if (picked == null) return;
                _apply(_config.copyWith(fullContext: picked));
              },
            ),
            const SizedBox(height: 12),
            _switchRow(
              key: const ValueKey('inner-voice-always'),
              icon: Lucide.RefreshCw,
              label: '始终生成',
              value: _config.trigger == InnerVoiceTrigger.always,
              onChanged: (v) => _apply(
                _config.copyWith(
                  trigger: v
                      ? InnerVoiceTrigger.always
                      : InnerVoiceTrigger.manual,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _switchRow(
              key: const ValueKey('inner-voice-thinking'),
              icon: Lucide.Brain,
              label: '深度思考',
              value: _config.thinking,
              onChanged: (v) => _apply(_config.copyWith(thinking: v)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    Key? key,
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ToolsSheetRow(
      key: key,
      label: label,
      icon: icon,
      onTap: () => onChanged(!value),
      trailing: IosSwitch(
        value: value,
        semanticLabel: label,
        onChanged: onChanged,
      ),
    );
  }
}

/// 上下文范围：只给这一条回复，还是带上整段对话。
Future<bool?> _pickContextScope(
  BuildContext context, {
  required bool fullContext,
}) {
  final cs = Theme.of(context).colorScheme;
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => SafeArea(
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
            const SizedBox(height: 14),
            Text(
              '上下文范围',
              style: TextStyle(
                fontSize: 16,
                fontWeight: AppFontWeights.semibold,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-context-current'),
              icon: Lucide.MessageSquare,
              label: '仅当前消息',
              selected: !fullContext,
              trailing: !fullContext
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-context-full'),
              icon: Lucide.MessagesSquare,
              label: '全部上下文',
              selected: fullContext,
              trailing: fullContext
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 心声生成词：留空就用内置默认。
Future<void> _editPrompt(
  BuildContext context, {
  required String conversationId,
  required String current,
}) async {
  final controller = TextEditingController(text: current);
  final cs = Theme.of(context).colorScheme;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      final insets = MediaQuery.viewInsetsOf(ctx).bottom;
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: insets + 16,
          ),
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
              const SizedBox(height: 14),
              Text(
                '心声生成词',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: AppFontWeights.semibold,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 4,
                maxLines: 10,
                style: const TextStyle(fontSize: 14, height: 1.4),
                decoration: InputDecoration(
                  hintText: InnerVoiceConfig.defaultPrompt,
                  hintStyle: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: cs.onSurface.withValues(alpha: 0.35),
                  ),
                  filled: true,
                  fillColor: cs.onSurface.withValues(alpha: 0.04),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('取消'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () async {
                      final chat = ctx.read<ChatService>();
                      final config = InnerVoiceConfig.of(
                        chat.getConversation(conversationId),
                      );
                      await InnerVoiceConfig.save(
                        chat,
                        conversationId,
                        config.copyWith(prompt: controller.text.trim()),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _pickWorldBooks(
  BuildContext context, {
  required String conversationId,
  required List<String> selected,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) =>
        _WorldBookPickSheet(conversationId: conversationId, initial: selected),
  );
}

class _WorldBookPickSheet extends StatefulWidget {
  const _WorldBookPickSheet({
    required this.conversationId,
    required this.initial,
  });

  final String conversationId;
  final List<String> initial;

  @override
  State<_WorldBookPickSheet> createState() => _WorldBookPickSheetState();
}

class _WorldBookPickSheetState extends State<_WorldBookPickSheet> {
  late final Set<String> _selected = widget.initial.toSet();

  @override
  void initState() {
    super.initState();
    // 世界书可能还没在本次会话里加载过，先拉一次。
    unawaited(context.read<WorldBookProvider>().initialize());
  }

  Future<void> _save(BuildContext context) async {
    final chat = context.read<ChatService>();
    final config = InnerVoiceConfig.of(
      chat.getConversation(widget.conversationId),
    );
    await InnerVoiceConfig.save(
      chat,
      widget.conversationId,
      config.copyWith(worldBookIds: _selected.toList(growable: false)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final books = context
        .watch<WorldBookProvider>()
        .books
        .where((b) => b.enabled)
        .toList(growable: false);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurface.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Lucide.BookOpen, size: 20, color: cs.primary),
                  const SizedBox(width: 10),
                  Text(
                    '心声世界书',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: AppFontWeights.semibold,
                      color: cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: books.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '还没有世界书',
                        style: TextStyle(
                          fontSize: 14,
                          color: cs.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: books.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final book = books[index];
                        final on = _selected.contains(book.id);
                        return ToolsSheetRow(
                          key: ValueKey('inner-voice-book-${book.id}'),
                          icon: Lucide.BookOpen,
                          label: book.name,
                          selected: on,
                          onTap: () {
                            setState(() {
                              if (on) {
                                _selected.remove(book.id);
                              } else {
                                _selected.add(book.id);
                              }
                            });
                            unawaited(_save(context));
                          },
                          trailing: Icon(
                            on ? Lucide.Check : Lucide.Circle,
                            size: 18,
                            color: on
                                ? cs.primary
                                : cs.onSurface.withValues(alpha: 0.3),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
