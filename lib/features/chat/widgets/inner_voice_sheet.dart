import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/model_spec.dart';
import '../../../core/models/reasoning_request.dart';
import '../../../core/providers/assistant_provider.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/api/reasoning/reasoning_level_options.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/chat/inner_voice.dart';
import '../../../core/services/haptics.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/utils/model_cost.dart';
import '../../../core/utils/token_estimator.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/ios_switch.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../theme/app_theme_restore.dart';
import '../../home/widgets/instruction_injection_sheet.dart';
import '../../home/widgets/world_book_sheet.dart';
import '../../instruction_injection/pages/instruction_injection_page.dart';
import '../../model/widgets/model_select_sheet.dart';
import '../../world_book/pages/world_book_page.dart';
import 'reasoning_level_sheet.dart';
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

  /// 心声自己的上下文（流水）。跟气泡上的正文字段是两份数据。
  late List<String> _memory = _readMemory();

  InnerVoiceConfig _read() {
    return InnerVoiceConfig.of(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
  }

  List<String> _readMemory() {
    return InnerVoiceContext.of(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
  }

  void _reload() {
    setState(() {
      _config = _read();
      _memory = _readMemory();
    });
  }

  /// 心声实际会用的模型规格（心声模型 → 助手 → 全局）。
  ModelSpec? _spec() {
    final settings = context.read<SettingsProvider>();
    final assistant = context.read<AssistantProvider>().currentAssistant;
    final providerKey =
        _config.providerId ??
        assistant?.chatModelProvider ??
        settings.currentModelProvider;
    final modelId =
        _config.modelId ?? assistant?.chatModelId ?? settings.currentModelId;
    if (providerKey == null || modelId == null) return null;
    return ModelSpecResolver.instance.spec(
      settings.getProviderConfig(providerKey),
      modelId,
    );
  }

  /// 心声模型（没选就跟随助手、再兜底全局）的上下文上限。
  int? _modelWindow() => _spec()?.contextWindow;

  /// 这个模型到底会不会思考；不会的话那一行就得灰掉。
  bool get _canReason => _spec()?.supportsReasoning ?? false;

  String _reasoningDetail() {
    final request = _config.reasoning;
    if (request == null || request.level == ReasoningLevel.off) return '关闭';
    if (request.budgetTokens != null) {
      return formatReasoningBudgetK(request.budgetTokens!);
    }
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return request.level.name;
    return reasoningLevelCompactLabel(l10n, request.level);
  }

  String _windowDetail() {
    final used = _formatTokens(InnerVoiceContext.tokens(_memory));
    final window = _modelWindow();
    if (window == null || window <= 0) return used;
    return '$used / ${_formatTokens(window)}';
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

  /// 长按进管理页：跟加号键那边一模一样——先收起本面板，再推到根导航。
  void _openManager(Widget page) {
    Haptics.light();
    final rootNav = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).maybePop();
    Future.microtask(() {
      if (!rootNav.mounted) return;
      rootNav.push(MaterialPageRoute(builder: (_) => page));
    });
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
                  _config.displayName,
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
            // 名字只影响界面：改叫旁白、弹幕、OS 都行，提示词一个字不动。
            ToolsSheetRow(
              key: const ValueKey('inner-voice-label'),
              icon: Lucide.Type,
              label: '名称',
              detail: _config.displayName,
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                await _editLabel(
                  context,
                  conversationId: widget.conversationId,
                  current: _config.label,
                );
                if (mounted) setState(() => _config = _read());
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-prompt'),
              icon: Lucide.Pencil,
              label: '${_config.displayName}生成词',
              detail: _config.prompt.trim().isEmpty ? '默认' : '已自定义',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                await _editPrompt(
                  context,
                  conversationId: widget.conversationId,
                  current: _config.prompt,
                  name: _config.displayName,
                );
                if (mounted) setState(() => _config = _read());
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-model'),
              icon: Lucide.Box,
              label: '${_config.displayName}生成模型',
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
              key: const ValueKey('inner-voice-injection'),
              icon: Lucide.Layers,
              label: '${_config.displayName}指令注入',
              detail: _config.injectionIds.isEmpty
                  ? '未选择'
                  : '${_config.injectionIds.length} 项',
              trailing: ToolsSheetRow.chevron(context),
              onLongPress: () => _openManager(const InstructionInjectionPage()),
              onTap: () async {
                await showInstructionInjectionSheet(
                  context,
                  assistantId: context
                      .read<AssistantProvider>()
                      .currentAssistant
                      ?.id,
                  selectionOverride: _config.injectionIds.toSet(),
                  onToggleOverride: (id) async {
                    final next = _config.injectionIds.toSet();
                    if (!next.remove(id)) next.add(id);
                    _apply(
                      _config.copyWith(
                        injectionIds: next.toList(growable: false),
                      ),
                    );
                  },
                );
                if (mounted) setState(() => _config = _read());
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-world-book'),
              icon: Lucide.BookOpen,
              label: '${_config.displayName}世界书',
              detail: _config.worldBookIds.isEmpty
                  ? '未选择'
                  : '${_config.worldBookIds.length} 本',
              trailing: ToolsSheetRow.chevron(context),
              onLongPress: () => _openManager(const WorldBookPage()),
              onTap: () async {
                // 界面和操作整个复用加号键那个面板，只是选中集合换成自己的。
                await showWorldBookSheet(
                  context,
                  assistantId: context
                      .read<AssistantProvider>()
                      .currentAssistant
                      ?.id,
                  selectionScope: WorldBookSelectionScope(
                    selectedIds: _config.worldBookIds.toSet(),
                    entryStates: _config.worldBookEntryStates,
                    onToggleBook: (id) async {
                      final next = _config.worldBookIds.toSet();
                      if (!next.remove(id)) next.add(id);
                      _apply(
                        _config.copyWith(
                          worldBookIds: next.toList(growable: false),
                        ),
                      );
                    },
                    onToggleGroup: (bookIds, enabledIds) async {
                      final next = _config.worldBookIds.toSet();
                      if (next.containsAll(enabledIds)) {
                        next.removeAll(bookIds);
                      } else {
                        next.addAll(enabledIds);
                      }
                      _apply(
                        _config.copyWith(
                          worldBookIds: next.toList(growable: false),
                        ),
                      );
                    },
                    onToggleEntry: (entryId, enabled) async {
                      final next = Map<String, bool>.from(
                        _config.worldBookEntryStates,
                      );
                      next[entryId] = enabled;
                      _apply(_config.copyWith(worldBookEntryStates: next));
                    },
                  ),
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
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-window'),
              icon: Lucide.Gauge,
              label: '上下文窗口',
              detail: _windowDetail(),
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                await _showContextWindow(
                  context,
                  conversationId: widget.conversationId,
                );
                if (mounted) _reload();
              },
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              key: const ValueKey('inner-voice-usage'),
              icon: Lucide.Activity,
              label: '${_config.displayName} tokens 统计',
              detail:
                  '${InnerVoiceUsageLog.of(widget.conversationId).length} 轮',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () => _showUsageSheet(
                context,
                conversationId: widget.conversationId,
                name: _config.displayName,
              ),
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
            // 深度思考走二级菜单：模型支持哪几档就列哪几档；不支持的模型
            // 这一行直接灰掉，点了也不会开。
            ToolsSheetRow(
              key: const ValueKey('inner-voice-reasoning'),
              icon: Lucide.Brain,
              label: '深度思考',
              detail: _canReason ? _reasoningDetail() : '关闭',
              enabled: _canReason,
              trailing: ToolsSheetRow.chevron(context),
              onTap: () async {
                final picked = await _pickReasoning(
                  context,
                  spec: _spec(),
                  current: _config.reasoning,
                );
                if (picked == null) return;
                _apply(
                  picked.level == ReasoningLevel.off
                      ? _config.copyWith(clearReasoning: true)
                      : _config.copyWith(reasoning: picked),
                );
              },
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

/// 心声自己的上下文窗口：上限、已用、清空。
///
/// 跟主对话的上下文窗口是两套账：主对话压缩/清空不会减少这里的数字，
/// 这里清空也不会影响主对话和气泡上已经显示的心声正文。
Future<void> _showContextWindow(
  BuildContext context, {
  required String conversationId,
}) {
  return _showSheet<void>(
    context,
    (_) => _ContextWindowSheet(conversationId: conversationId),
  );
}

class _ContextWindowSheet extends StatefulWidget {
  const _ContextWindowSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_ContextWindowSheet> createState() => _ContextWindowSheetState();
}

class _ContextWindowSheetState extends State<_ContextWindowSheet> {
  late List<String> _memory = _readMemory();
  late final int? _window = _readWindow();

  /// 这个对话里它叫什么，清空按钮跟着走。
  late final String _name = InnerVoiceConfig.of(
    context.read<ChatService>().getConversation(widget.conversationId),
  ).displayName;

  List<String> _readMemory() => InnerVoiceContext.of(
    context.read<ChatService>().getConversation(widget.conversationId),
  );

  int? _readWindow() {
    final config = InnerVoiceConfig.of(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
    final settings = context.read<SettingsProvider>();
    final assistant = context.read<AssistantProvider>().currentAssistant;
    final providerKey =
        config.providerId ??
        assistant?.chatModelProvider ??
        settings.currentModelProvider;
    final modelId =
        config.modelId ?? assistant?.chatModelId ?? settings.currentModelId;
    if (providerKey == null || modelId == null) return null;
    return ModelSpecResolver.instance
        .spec(settings.getProviderConfig(providerKey), modelId)
        .contextWindow;
  }

  Future<void> _clear() async {
    await InnerVoiceContext.save(
      context.read<ChatService>(),
      widget.conversationId,
      InnerVoiceContext.cleared,
    );
    if (!mounted) return;
    setState(() => _memory = _readMemory());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final used = InnerVoiceContext.tokens(_memory);
    final window = _window;
    final ratio = window == null || window <= 0
        ? 0.0
        : (used / window).clamp(0.0, 1.0);
    final empty = _memory.isEmpty;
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
                Icon(Lucide.Gauge, size: 20, color: cs.primary),
                const SizedBox(width: 10),
                Text(
                  '上下文窗口',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              decoration: BoxDecoration(
                color: sheetTileColor(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _formatTokens(used),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: AppFontWeights.semibold,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Text(
                        window == null || window <= 0
                            ? ' token'
                            : ' / ${_formatTokens(window)} token',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_memory.length} 条',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      backgroundColor: cs.onSurface.withValues(alpha: 0.08),
                      valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: IosCardPress(
                key: const ValueKey('inner-voice-window-clear'),
                baseColor: sheetTileColor(context),
                borderRadius: BorderRadius.circular(14),
                duration: const Duration(milliseconds: 260),
                onTap: empty ? null : _clear,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      Lucide.Eraser,
                      size: 20,
                      color: empty
                          ? cs.onSurface.withValues(alpha: 0.3)
                          : cs.error,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '清空上下文（$_name）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: AppFontWeights.medium,
                        color: empty
                            ? cs.onSurface.withValues(alpha: 0.3)
                            : cs.error,
                      ),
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
}

/// 附言 tokens 统计：最近 20 轮，纯内存临时数据（自加）。
///
/// 不读写对话 extras、不进账本、不落盘，重启应用就没了。
Future<void> _showUsageSheet(
  BuildContext context, {
  required String conversationId,
  required String name,
}) {
  return _showSheet<void>(
    context,
    (_) => _VoiceUsageSheet(conversationId: conversationId, name: name),
  );
}

class _VoiceUsageSheet extends StatelessWidget {
  const _VoiceUsageSheet({required this.conversationId, required this.name});

  final String conversationId;
  final String name;

  static String _clock(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  static String _rate(InnerVoiceUsageRecord record) {
    final rate = record.cacheRate;
    if (rate == null) return '—';
    return '${(rate * 100).toStringAsFixed(2)}%';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final records = InnerVoiceUsageLog.of(conversationId);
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
                Icon(Lucide.Activity, size: 20, color: cs.primary),
                const SizedBox(width: 10),
                Text(
                  '$name tokens 统计',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    '还没有记录',
                    style: TextStyle(
                      fontSize: 14,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              )
            else
              for (final record in records) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: sheetTileColor(context),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            _clock(record.time),
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              record.modelId,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                          if (record.estimated)
                            Text(
                              '估算',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withValues(alpha: 0.5),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '↑${_formatTokens(record.usage.promptTokens)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: AppFontWeights.medium,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '↓${_formatTokens(record.usage.completionTokens)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: AppFontWeights.medium,
                              color: cs.onSurface,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '命中 ${_rate(record)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: cs.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            record.cost == null
                                ? '计费 —'
                                : '计费 ${formatModelCost(record.cost!)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: cs.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

/// 数字压短：3400 → 3.4k，省出右侧空间。
String _formatTokens(int tokens) {
  if (tokens < 1000) return '$tokens';
  if (tokens < 1000000) {
    final k = tokens / 1000;
    return '${k >= 100 ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}k';
  }
  return '${(tokens / 1000000).toStringAsFixed(1)}M';
}

/// 心声生成词：留空就用内置默认。
Future<void> _editPrompt(
  BuildContext context, {
  required String conversationId,
  required String current,
  required String name,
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
                '$name生成词',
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
                minLines: 8,
                maxLines: 20,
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

/// 名称：只改显示，不碰提示词。留空就回落「附言」。
Future<void> _editLabel(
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
                '名称',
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
                maxLength: 6,
                textInputAction: TextInputAction.done,
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: InnerVoiceConfig.defaultLabel,
                  counterText: '',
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
                        config.copyWith(label: controller.text.trim()),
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

/// 深度思考档位：模型支持哪几档就列哪几档，选「关闭」就是整段不发。
///
/// 返回 null 表示用户取消（点外面 / 下滑），与「关闭」是两件事。
Future<ReasoningRequest?> _pickReasoning(
  BuildContext context, {
  required ModelSpec? spec,
  required ReasoningRequest? current,
}) {
  final cs = Theme.of(context).colorScheme;
  final l10n = AppLocalizations.of(context);
  final levels = spec?.reasoning.levels ?? const <ReasoningLevel>[];
  final effective = current?.level ?? ReasoningLevel.off;

  return showModalBottomSheet<ReasoningRequest>(
    context: context,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      Widget row(ReasoningRequest request, String label, IconData icon) {
        final selected = effective == request.level;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ToolsSheetRow(
            icon: icon,
            label: label,
            selected: selected,
            trailing: selected
                ? Icon(Lucide.Check, size: 18, color: cs.primary)
                : const SizedBox(width: 18),
            onTap: () => Navigator.of(ctx).pop(request),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
          ),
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
                const SizedBox(height: 14),
                Text(
                  '深度思考',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                row(
                  const ReasoningRequest(ReasoningLevel.off),
                  '关闭',
                  Lucide.Ban,
                ),
                row(ReasoningRequest.auto, '自动', Lucide.WandSparkles),
                for (final level in levels)
                  row(
                    ReasoningRequest(level),
                    l10n == null
                        ? level.name
                        : reasoningLevelCompactLabel(l10n, level),
                    Lucide.Gauge,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
