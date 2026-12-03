import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../../theme/design_tokens.dart';

/// 对话扩展面板里的「对话快捷符号」二级菜单：一个开关 + 四格符号。
Future<void> showComposerSymbolBarSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const ComposerSymbolBarSheet(),
  );
}

class ComposerSymbolBarSheet extends StatefulWidget {
  const ComposerSymbolBarSheet({super.key});

  @override
  State<ComposerSymbolBarSheet> createState() => _ComposerSymbolBarSheetState();
}

class _ComposerSymbolBarSheetState extends State<ComposerSymbolBarSheet> {
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    final slots = context.read<SettingsProvider>().composerSymbolSlots;
    _controllers = [
      for (final slot in slots) TextEditingController(text: slot),
    ];
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  /// 一格最多四个字符，够放一对括号或一个 emoji。
  static String _clip(String value) {
    final runes = value.runes.toList();
    if (runes.length <= 4) return value;
    return String.fromCharCodes(runes.take(4));
  }

  void _onChanged(int index, String value) {
    final settings = context.read<SettingsProvider>();
    final clipped = _clip(value);
    if (clipped != value) {
      _controllers[index].value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
    }
    unawaited(settings.setComposerSymbolSlot(index, clipped));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final enabled = settings.composerSymbolBarEnabled;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: context.overlaySurface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.06),
              blurRadius: 20,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.composerSymbolBarTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: AppFontWeights.semibold,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: enabled,
                      onChanged: (value) => unawaited(
                        settings.setComposerSymbolBarEnabled(value),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                for (var i = 0; i < _controllers.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.xs),
                  _SymbolSlotField(
                    key: ValueKey<String>('composer-symbol-slot-$i'),
                    index: i,
                    controller: _controllers[i],
                    enabled: enabled,
                    hintText: l10n.composerSymbolBarSlotHint,
                    onChanged: (value) => _onChanged(i, value),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SymbolSlotField extends StatelessWidget {
  const _SymbolSlotField({
    super.key,
    required this.index,
    required this.controller,
    required this.enabled,
    required this.hintText,
    required this.onChanged,
  });

  final int index;
  final TextEditingController controller;
  final bool enabled;
  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(
            '${index + 1}',
            style: TextStyle(
              fontSize: 13,
              color: cs.onSurface.withValues(alpha: 0.45),
            ),
          ),
        ),
        Expanded(
          child: TextField(
            controller: controller,
            enabled: enabled,
            onChanged: onChanged,
            maxLines: 1,
            textAlignVertical: TextAlignVertical.center,
            style: TextStyle(fontSize: 15, color: cs.onSurface),
            decoration: InputDecoration(
              isDense: true,
              hintText: hintText,
              hintStyle: TextStyle(
                fontSize: 14,
                color: cs.onSurface.withValues(alpha: 0.32),
              ),
              filled: true,
              fillColor: cs.onSurface.withValues(alpha: 0.05),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
