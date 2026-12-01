import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';
import '../../../theme/app_semantic_colors.dart';
import '../../model/widgets/ocr_prompt_sheet.dart';
import 'tools_sheet_row.dart';

/// Drawer for features that are used less often or do not fit a group.
/// Keeping them here leaves room in the main tools sheet.
///
/// 1xx：「对话背景图」已搬进拼图抽屉的「扩展」二级页，跟「对话颜色模式」
/// 挨着；这里只剩 OCR 一项，所以入口只在配过 OCR 模型时出现。
Future<void> showToolsDrawerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => const _ToolsDrawerSheet(),
  );
}

class _ToolsDrawerSheet extends StatelessWidget {
  const _ToolsDrawerSheet();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    final hasOcrModel =
        settings.ocrModelProvider != null && settings.ocrModelId != null;

    return SafeArea(
      top: false,
      child: Padding(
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
            Text(
              '抽屉',
              style: TextStyle(
                fontSize: 17,
                fontWeight: AppFontWeights.semibold,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            if (hasOcrModel)
              ToolsSheetRow(
                icon: Lucide.Eye,
                label: 'OCR 识别',
                selected: settings.ocrEnabled,
                onTap: () async {
                  Haptics.light();
                  await context.read<SettingsProvider>().setOcrEnabled(
                    !settings.ocrEnabled,
                  );
                  if (context.mounted) Navigator.of(context).maybePop();
                },
                onLongPress: () {
                  Haptics.light();
                  showOcrPromptSheet(context);
                },
              ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}
