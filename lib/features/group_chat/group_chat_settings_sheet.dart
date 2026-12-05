import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/business_preferences.dart';
import '../../core/models/world_book.dart';
import '../../core/models/model_spec.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/api/reasoning/reasoning_level_options.dart';
import '../../core/services/model_spec/model_spec_resolver.dart';
import '../../shared/widgets/snackbar.dart';
import '../chat/widgets/conversation_background_sheet.dart';
import '../chat/widgets/composer_symbol_bar_sheet.dart';
import '../chat/widgets/inner_voice_sheet.dart';
import '../chat/widgets/reasoning_level_sheet.dart';
import '../model/widgets/model_select_sheet.dart';
import '../../core/providers/world_book_provider.dart';
import '../../core/services/chat/chat_service.dart';
import '../../core/services/chat/conversation_color_mode.dart';
import '../../core/services/chat/inner_voice.dart';
import '../../core/utils/model_cost.dart';
import '../../icons/lucide_adapter.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/ios_switch.dart';
import '../../theme/app_font_weights.dart';
import '../../theme/app_semantic_colors.dart';
import '../../theme/app_theme_restore.dart';
import '../../utils/app_directories.dart';
import '../assistant/pages/avatar_crop_page.dart';
import '../chat/widgets/tools_sheet_row.dart';
import 'group_chat_models.dart';
import 'group_chat_role_library.dart';
import 'group_chat_role_library_page.dart';
import 'group_chat_runtime.dart';

/// 群聊头像图库目录（落在 avatars/group_chat，存储页里归「头像与背景」）。
Directory groupChatAvatarDirectory(String contentRoot) =>
    Directory(p.join(contentRoot, 'avatars', 'group_chat'));

/// 保存一张上传的群聊头像，返回本地路径。
Future<String?> saveGroupChatAvatar(String sourcePath) async {
  try {
    final root = (await AppDirectories.getContentDirectory()).path;
    final dir = groupChatAvatarDirectory(root);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final ext = p.extension(sourcePath).toLowerCase();
    final name =
        'group_avatar_${const Uuid().v4()}'
        '${ext.isEmpty ? '.jpg' : ext}';
    final target = p.join(dir.path, name);
    await File(sourcePath).copy(target);
    return target;
  } catch (_) {
    return null;
  }
}

/// 上传角色头像：先问裁不裁，再进图库选图。
/// 选「裁剪为正方形」时复用助手头像那套裁剪页（圆形只做预览，输出 1:1 方形），
/// 结果仍旧存进「群聊头像」图库（094）。压缩参数跟助手背景一致。
Future<String?> pickAndSaveGroupChatAvatar(BuildContext context) async {
  final crop = await _showAvatarCropChoice(context);
  if (crop == null || !context.mounted) return null;
  try {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (file == null) return null;
    var path = file.path;
    if (crop) {
      final cropped = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => AvatarCropPage(imagePath: file.path),
        ),
      );
      if (cropped == null) return null;
      path = cropped;
    }
    return saveGroupChatAvatar(path);
  } catch (_) {
    return null;
  }
}

/// 裁剪 / 不裁剪 二选一，文案和助手头像设置共用一套。
Future<bool?> _showAvatarCropChoice(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      Widget choice({
        required IconData icon,
        required String title,
        required String subtitle,
        required bool value,
      }) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ToolsSheetRow(
            icon: icon,
            label: title,
            subtitle: subtitle,
            trailing: ToolsSheetRow.chevron(ctx),
            onTap: () => Navigator.of(ctx).pop<bool>(value),
          ),
        );
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Center(child: _SheetHandle()),
              const SizedBox(height: 10),
              choice(
                icon: Lucide.Crop,
                title: l10n.assistantEditAvatarCropChoiceTitle,
                subtitle: l10n.assistantEditAvatarCropChoiceSubtitle,
                value: true,
              ),
              choice(
                icon: Lucide.Image,
                title: l10n.assistantEditAvatarNoCropChoiceTitle,
                subtitle: l10n.assistantEditAvatarNoCropChoiceSubtitle,
                value: false,
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      );
    },
  );
}

/// 拼图抽屉（092 起叫「扩展」）。
///
/// 1xx：群聊设置整套撤下进废案（存档见 02-自改日志/03_已删项目），抽屉和
/// 界面留着，卡片先当占位符用；下面的群聊设置/角色库代码没删，想重启时把
/// [GroupChatConfig.featureEnabled] 改回 true、这里换回 `_GroupChatEntrySheet`
/// 就能接上。
Future<void> showGroupChatSettingsSheet(
  BuildContext context, {
  required String? conversationId,
}) {
  final id = conversationId;
  if (id == null || id.isEmpty) {
    return Future.value();
  }
  return _showGroupChatSheet<void>(
    context,
    (_) => _ExtensionEntrySheet(conversationId: id),
  );
}

/// 群聊相关弹层统一走这里：同样的圆角、同样的底色。
///
/// 对话页可以单独切深浅（097），但这里弹出来的一切都必须是 Kelivo 全局
/// 样子：底色走 [overlaySurface]（它会跳过对话局部主题），内容再用
/// [AppThemeRestore] 记下的全局主题显式包一层，双保险。
Future<T?> _showGroupChatSheet<T>(BuildContext context, WidgetBuilder builder) {
  final globalTheme = AppThemeRestore.peek(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final content = _keyboardSafeSheet(ctx, builder(ctx));
      if (globalTheme == null) return content;
      return Theme(data: globalTheme, child: content);
    },
  );
}

/// 把整份群聊配置写回对话 extras（二级、三级页面共用）。
Future<void> _saveGroupChatConfig(
  BuildContext context,
  String conversationId,
  GroupChatConfig next,
) {
  return context.read<ChatService>().updateConversationExtras(conversationId, (
    current,
  ) {
    final extras = Map<String, dynamic>.from(current);
    extras[GroupChatConfig.extrasKey] = next.toJson();
    return extras;
  });
}

// 三个二级入口的图标，三级页标题复用同一套。
const _roleMessageIcon = Lucide.MessagesSquare;
const _promptIcon = Lucide.Settings2;
const _roleIcon = Lucide.NotebookTabs;

/// 键盘避让：输入框聚焦时把面板整体顶到键盘上方，并限高让内容可滚（096）。
Widget _keyboardSafeSheet(BuildContext ctx, Widget child) {
  final insets = MediaQuery.viewInsetsOf(ctx).bottom;
  return AnimatedPadding(
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOutCubic,
    padding: EdgeInsets.only(bottom: insets),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height - insets - 24,
      ),
      child: child,
    ),
  );
}

/// 弹层把手。
class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

/// 弹层标题行：图标 + 名称，右边可以挂开关或按钮。
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.icon, required this.title, this.trailing});

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 20, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

InputDecoration _sheetFieldDecoration(BuildContext context, String hint) {
  final cs = Theme.of(context).colorScheme;
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: cs.onSurface.withValues(alpha: 0.04),
    hintStyle: TextStyle(
      color: cs.onSurface.withValues(alpha: 0.4),
      fontSize: 13,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
    hintText: hint,
  );
}

Widget _sheetFieldLabel(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    text,
    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  ),
);

// ============================================================================
// 一级：拼图抽屉「扩展」
// ============================================================================

class _ExtensionEntrySheet extends StatelessWidget {
  const _ExtensionEntrySheet({required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              child: Center(
                child: Text(
                  '扩展',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: AppFontWeights.emphasis,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-mirror-layout-entry'),
              icon: Lucide.FlipHorizontal2,
              label: '镜像布局输入框',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () => _showExtensionPlaceholderSheet(context),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-translate-input-entry'),
              icon: Lucide.Languages,
              label: '翻译输入框文本',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () => _showExtensionTranslateInputSheet(context),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-conversation-color-mode-entry'),
              icon: Lucide.SunMoon,
              label: '对话颜色模式',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () =>
                  _showConversationColorModeSheet(context, conversationId),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-conversation-background-entry'),
              icon: Lucide.Image,
              label: '对话背景图',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () => showConversationBackgroundSheet(
                context,
                conversationId: conversationId,
              ),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-composer-symbols-entry'),
              icon: Lucide.Type,
              label: '对话快捷符号',
              trailing: ToolsSheetRow.chevron(context),
              onTap: () => showComposerSymbolBarSheet(context),
            ),
            const SizedBox(height: 4),
            ToolsSheetRow(
              key: const ValueKey('extension-inner-voice-entry'),
              icon: Lucide.Heart,
              // 抽屉入口跟着对话里起的名字走（默认「附言」）。
              label: InnerVoiceConfig.of(
                context.read<ChatService>().getConversation(conversationId),
              ).displayName,
              // 右侧灰字（同「世界书 2/15」）：最新一条附言的输入 / 输出 / 命中 / 花费。
              detail: _voiceUsageDetail(conversationId),
              trailing: ToolsSheetRow.chevron(context),
              onTap: () =>
                  showInnerVoiceSheet(context, conversationId: conversationId),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

/// 扩展抽屉「附言」行右侧的灰字（同「世界书 2/15」）：最新一条附言的
/// ↑输入 ↓输出 命中 花费。数据取自纯内存统计表最新一条，没生成过返回 null。
String? _voiceUsageDetail(String conversationId) {
  final records = InnerVoiceUsageLog.of(conversationId);
  if (records.isEmpty) return null;
  final latest = records.first;
  final rate = latest.cacheRate;
  final rateText = rate == null ? '—' : '${(rate * 100).toStringAsFixed(2)}%';
  final cost = latest.cost == null ? '—' : formatModelCost(latest.cost!);
  String short(int n) {
    if (n < 1000) return '$n';
    if (n < 1000000) {
      final k = n / 1000;
      return '${k >= 100 ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}k';
    }
    return '${(n / 1000000).toStringAsFixed(1)}M';
  }

  return '↑${short(latest.usage.promptTokens)}  '
      '↓${short(latest.usage.completionTokens)}  '
      '命中 $rateText  $cost';
}

/// 镜像布局输入框开关：开 / 关二选一，界面不加任何说明文字。
Future<void> _showExtensionPlaceholderSheet(BuildContext context) {
  return _showGroupChatSheet<void>(context, (ctx) {
    final settings = ctx.watch<SettingsProvider>();
    final cs = Theme.of(ctx).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 14),
            const _SheetHeader(icon: Lucide.FlipHorizontal2, title: '镜像布局输入框'),
            const SizedBox(height: 10),
            ToolsSheetRow(
              icon: Lucide.toggleRight,
              label: '开启',
              selected: settings.composerMirrorLayout,
              trailing: settings.composerMirrorLayout
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => unawaited(settings.setComposerMirrorLayout(true)),
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              icon: Lucide.Power,
              label: '关闭',
              selected: !settings.composerMirrorLayout,
              trailing: !settings.composerMirrorLayout
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => unawaited(settings.setComposerMirrorLayout(false)),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  });
}

/// 翻译输入框文本：开 / 关二选一 + 发送时带原文开关。界面不加说明文字。
Future<void> _showExtensionTranslateInputSheet(BuildContext context) {
  return _showGroupChatSheet<void>(context, (ctx) {
    final settings = ctx.watch<SettingsProvider>();
    final cs = Theme.of(ctx).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 14),
            const _SheetHeader(icon: Lucide.Languages, title: '翻译输入框文本'),
            const SizedBox(height: 10),
            ToolsSheetRow(
              icon: Lucide.toggleRight,
              label: '开启',
              selected: settings.composerTranslateInput,
              trailing: settings.composerTranslateInput
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => unawaited(settings.setComposerTranslateInput(true)),
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              icon: Lucide.Power,
              label: '关闭',
              selected: !settings.composerTranslateInput,
              trailing: !settings.composerTranslateInput
                  ? Icon(Lucide.Check, size: 18, color: cs.primary)
                  : const SizedBox(width: 18),
              onTap: () => unawaited(settings.setComposerTranslateInput(false)),
            ),
            const SizedBox(height: 8),
            ToolsSheetRow(
              icon: Lucide.ListChecks,
              label: '发送带原文',
              trailing: IosSwitch(
                value: settings.composerTranslateIncludeOriginal,
                onChanged: (v) =>
                    unawaited(settings.setComposerTranslateIncludeOriginal(v)),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  });
}

/// 对话颜色模式：浅色 / 深色 / 跟随 Kelivo。
///
/// 一页两段，各管一段范围：
/// - 「这个对话」写进这个对话的扩展字段，点完立刻生效；
/// - 「以后新建的对话」是全局默认值，只在新建那一刻写进新对话，
///   **改它不动已有对话**。
Future<void> _showConversationColorModeSheet(
  BuildContext context,
  String conversationId,
) {
  return _showGroupChatSheet<void>(context, (ctx) {
    final chat = ctx.watch<ChatService>();
    final settings = ctx.watch<SettingsProvider>();
    final cs = Theme.of(ctx).colorScheme;
    final current = ConversationColorMode.fromExtras(
      chat.getConversation(conversationId)?.extras,
    );
    final defaultForNew = ConversationColorMode.parse(
      settings.newConversationColorMode,
    );

    Widget option({
      required IconData icon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return ToolsSheetRow(
        icon: icon,
        label: label,
        selected: selected,
        trailing: selected
            ? Icon(Lucide.Check, size: 18, color: cs.primary)
            : const SizedBox(width: 18),
        onTap: onTap,
      );
    }

    List<Widget> modeRows({
      required ConversationColorMode selectedMode,
      required ValueChanged<ConversationColorMode> onPick,
    }) {
      Widget row(IconData icon, String label, ConversationColorMode mode) =>
          option(
            icon: icon,
            label: label,
            selected: selectedMode == mode,
            onTap: () => onPick(mode),
          );
      return [
        row(Lucide.Sun, '浅色', ConversationColorMode.light),
        const SizedBox(height: 8),
        row(Lucide.Moon, '深色', ConversationColorMode.dark),
        const SizedBox(height: 8),
        row(Lucide.Smartphone, '跟随 Kelivo', ConversationColorMode.follow),
      ];
    }

    Widget sectionTitle(String text) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: AppFontWeights.emphasis,
            color: cs.onSurface.withValues(alpha: 0.5),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 14),
            const _SheetHeader(icon: Lucide.SunMoon, title: '对话颜色模式'),
            const SizedBox(height: 12),
            sectionTitle('这个对话'),
            ...modeRows(
              selectedMode: current,
              onPick: (mode) => unawaited(
                ConversationColorMode.set(chat, conversationId, mode),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Divider(
                height: 1,
                thickness: 1,
                color: cs.onSurface.withValues(alpha: 0.08),
              ),
            ),
            sectionTitle('以后新建的对话'),
            ...modeRows(
              selectedMode: defaultForNew,
              onPick: (mode) => unawaited(() async {
                await settings.setNewConversationColorMode(mode.prefValue);
                // 当前正停在新对话页的那条草稿是按旧默认建的，顺手同步；
                // 已经被单独选过颜色的草稿不受影响。
                await chat.refreshNewEntryColorModes();
              }()),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  });
}

// ============================================================================
// 以下是撤下的群聊设置（1xx 废案）：入口已换占位符，代码保留待重启。
// ============================================================================

// ============================================================================
// 二级：群聊设置（开关 + 三个入口卡片）
// ============================================================================

Future<void> _showGroupChatConfigSheet(
  BuildContext context, {
  required String conversationId,
}) {
  return _showGroupChatSheet<void>(
    context,
    (_) => _GroupChatConfigSheet(conversationId: conversationId),
  );
}

class _GroupChatConfigSheet extends StatefulWidget {
  const _GroupChatConfigSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_GroupChatConfigSheet> createState() => _GroupChatConfigSheetState();
}

class _GroupChatConfigSheetState extends State<_GroupChatConfigSheet> {
  GroupChatConfig _config = const GroupChatConfig();

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(_syncRoleLibrary());
  }

  /// 098：把老对话里存的角色搬进全局角色库，并补上 roleIds。
  Future<void> _syncRoleLibrary() async {
    final library = GroupChatRoleLibrary.instance;
    await library.ensureLoaded(context.read<BusinessPreferences>());
    final config = GroupChatConfig.fromConversation(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
    final ids = await library.adoptConversation(config);
    if (config.roleIds.isEmpty && ids.isNotEmpty) {
      await _saveGroupChatConfig(
        context,
        widget.conversationId,
        config.copyWith(roleIds: ids),
      );
    }
    if (!mounted) return;
    setState(_reload);
  }

  void _reload() {
    _config = GroupChatConfig.fromConversation(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
  }

  Future<void> _persist(GroupChatConfig next) async {
    setState(() => _config = next);
    await _saveGroupChatConfig(context, widget.conversationId, next);
  }

  /// 三级页回来可能改了角色或绑定，重新读一份快照。
  Future<void> _openChild(Future<void> child) async {
    await child;
    if (!mounted) return;
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: _SheetHandle()),
              const SizedBox(height: 14),
              _SheetHeader(
                icon: Lucide.User,
                title: '群聊设置',
                trailing: IosSwitch(
                  value: _config.enabled,
                  onChanged: (v) => _persist(_config.copyWith(enabled: v)),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '仅对当前对话生效',
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
              ),
              const SizedBox(height: 16),
              _buildPauseRow(cs),
              const SizedBox(height: 14),
              ToolsSheetRow(
                key: const ValueKey('group-chat-role-message'),
                icon: _roleMessageIcon,
                label: '角色消息设置',
                trailing: ToolsSheetRow.chevron(context),
                onTap: () => _openChild(
                  _showGroupChatRoleMessageSheet(
                    context,
                    conversationId: widget.conversationId,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ToolsSheetRow(
                key: const ValueKey('group-chat-prompts'),
                icon: _promptIcon,
                label: '群聊提示词设置',
                trailing: ToolsSheetRow.chevron(context),
                onTap: () => _openChild(
                  _showGroupChatPromptSheet(
                    context,
                    conversationId: widget.conversationId,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ToolsSheetRow(
                key: const ValueKey('group-chat-role-picker'),
                icon: _roleIcon,
                label: '参与角色（已选 ${resolveGroupChatRoles(_config).length}）',
                trailing: ToolsSheetRow.chevron(context),
                onTap: () => _openChild(
                  _showGroupChatRolePickerSheet(
                    context,
                    conversationId: widget.conversationId,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ToolsSheetRow(
                key: const ValueKey('group-chat-role-library'),
                icon: Lucide.NotebookTabs,
                label: '角色库（共 ${GroupChatRoleLibrary.instance.roles.length}）',
                trailing: ToolsSheetRow.chevron(context),
                onTap: () => _openChild(openGroupChatRoleLibraryPage(context)),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPauseRow(ColorScheme cs) {
    final active = GroupChatRuntime.isActive(widget.conversationId);
    final paused = GroupChatRuntime.isPaused(widget.conversationId);
    if (!active) {
      return Text(
        '当前没有进行中的接力',
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurface.withValues(alpha: 0.5),
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            paused ? '接力已暂停' : '接力进行中…',
            style: TextStyle(
              fontSize: 13,
              color: paused ? cs.primary : cs.onSurface.withValues(alpha: 0.7),
            ),
          ),
        ),
        TextButton(
          onPressed: () {
            setState(() {
              if (paused) {
                GroupChatRuntime.resume(widget.conversationId);
              } else {
                GroupChatRuntime.pause(widget.conversationId);
              }
            });
          },
          child: Text(paused ? '继续' : '暂停群聊'),
        ),
      ],
    );
  }
}

// ============================================================================
// 三级一：角色消息设置（接力上限 + 消息格式）
// ============================================================================

Future<void> _showGroupChatRoleMessageSheet(
  BuildContext context, {
  required String conversationId,
}) {
  return _showGroupChatSheet<void>(
    context,
    (_) => _GroupChatRoleMessageSheet(conversationId: conversationId),
  );
}

class _GroupChatRoleMessageSheet extends StatefulWidget {
  const _GroupChatRoleMessageSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_GroupChatRoleMessageSheet> createState() =>
      _GroupChatRoleMessageSheetState();
}

class _GroupChatRoleMessageSheetState
    extends State<_GroupChatRoleMessageSheet> {
  GroupChatConfig _config = const GroupChatConfig();
  late final TextEditingController _turns;
  late final TextEditingController _format;

  @override
  void initState() {
    super.initState();
    _config = GroupChatConfig.fromConversation(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
    _turns = TextEditingController(text: '${_config.maxTurns}');
    _format = TextEditingController(text: _config.messageFormat);
  }

  @override
  void dispose() {
    _turns.dispose();
    _format.dispose();
    super.dispose();
  }

  Future<void> _persist(GroupChatConfig next) async {
    setState(() => _config = next);
    await _saveGroupChatConfig(context, widget.conversationId, next);
  }

  /// 轮流方式的单选项（勾中的那行打勾）。
  Widget _relayModeRow({
    required IconData icon,
    required String label,
    required String hint,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return ToolsSheetRow(
      icon: icon,
      label: label,
      subtitle: hint,
      selected: selected,
      trailing: selected
          ? Icon(Lucide.Check, size: 18, color: cs.primary)
          : const SizedBox(width: 18),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: _SheetHandle()),
              const SizedBox(height: 14),
              const _SheetHeader(icon: _roleMessageIcon, title: '角色消息设置'),
              const SizedBox(height: 16),
              _sheetFieldLabel('接力上限（条，最多 ${GroupChatConfig.maxTurnsLimit}）'),
              TextField(
                controller: _turns,
                keyboardType: TextInputType.number,
                decoration: _sheetFieldDecoration(
                  context,
                  '默认 ${GroupChatConfig.defaultMaxTurns}',
                ),
                onChanged: (v) {
                  final parsed = int.tryParse(v.trim());
                  if (parsed == null) return;
                  _persist(
                    _config.copyWith(
                      maxTurns: parsed.clamp(1, GroupChatConfig.maxTurnsLimit),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              _sheetFieldLabel('消息格式（{角色名} {内容} 占位）'),
              TextField(
                controller: _format,
                decoration: _sheetFieldDecoration(
                  context,
                  GroupChatConfig.defaultMessageFormat,
                ),
                onChanged: (v) => _persist(_config.copyWith(messageFormat: v)),
              ),
              const SizedBox(height: 16),
              _sheetFieldLabel('轮流方式'),
              _relayModeRow(
                icon: Lucide.ListOrdered,
                label: '排队轮流',
                hint: 'A → B → C 依次接话',
                selected: _config.relayMode == GroupChatRelayMode.rotation,
                onTap: () => _persist(
                  _config.copyWith(relayMode: GroupChatRelayMode.rotation),
                ),
              ),
              const SizedBox(height: 8),
              _relayModeRow(
                icon: Lucide.Shuffle,
                label: '随机挑人',
                hint: '每轮打乱顺序，不连着同一个人说',
                selected: _config.relayMode == GroupChatRelayMode.random,
                onTap: () => _persist(
                  _config.copyWith(relayMode: GroupChatRelayMode.random),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 三级二：群聊提示词设置（话题 / 规则 / 世界观 / 绑定条目）
// ============================================================================

Future<void> _showGroupChatPromptSheet(
  BuildContext context, {
  required String conversationId,
}) {
  return _showGroupChatSheet<void>(
    context,
    (_) => _GroupChatPromptSheet(conversationId: conversationId),
  );
}

class _GroupChatPromptSheet extends StatefulWidget {
  const _GroupChatPromptSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_GroupChatPromptSheet> createState() => _GroupChatPromptSheetState();
}

class _GroupChatPromptSheetState extends State<_GroupChatPromptSheet> {
  GroupChatConfig _config = const GroupChatConfig();
  late final TextEditingController _topic;
  late final TextEditingController _rules;
  late final TextEditingController _world;

  @override
  void initState() {
    super.initState();
    _config = GroupChatConfig.fromConversation(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
    _topic = TextEditingController(text: _config.topic);
    _rules = TextEditingController(text: _config.rules);
    _world = TextEditingController(text: _config.worldPrompt);
  }

  @override
  void dispose() {
    _topic.dispose();
    _rules.dispose();
    _world.dispose();
    super.dispose();
  }

  Future<void> _persist(GroupChatConfig next) async {
    setState(() => _config = next);
    await _saveGroupChatConfig(context, widget.conversationId, next);
  }

  Future<void> _pickWorldEntries() async {
    final selected = await showWorldEntryPickerSheet(
      context,
      selectedIds: _config.worldEntryIds.toSet(),
      multiSelect: true,
      title: '绑定世界观条目',
    );
    if (selected == null || !mounted) return;
    await _persist(_config.copyWith(worldEntryIds: selected.toList()));
  }

  String _worldSummary() {
    if (_config.worldEntryIds.isEmpty) return '未绑定';
    return '已绑 ${_config.worldEntryIds.length} 条';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: _SheetHandle()),
              const SizedBox(height: 14),
              const _SheetHeader(icon: _promptIcon, title: '群聊提示词设置'),
              const SizedBox(height: 16),
              _sheetFieldLabel('当前话题'),
              TextField(
                controller: _topic,
                minLines: 1,
                maxLines: 4,
                decoration: _sheetFieldDecoration(context, '现在大家在聊什么'),
                onChanged: (v) => _persist(_config.copyWith(topic: v)),
              ),
              const SizedBox(height: 14),
              _sheetFieldLabel('群聊规则'),
              TextField(
                controller: _rules,
                minLines: 1,
                maxLines: 4,
                decoration: _sheetFieldDecoration(
                  context,
                  '怎么聊的约束，如：每次发言不超过三句',
                ),
                onChanged: (v) => _persist(_config.copyWith(rules: v)),
              ),
              const SizedBox(height: 14),
              _sheetFieldLabel('世界观'),
              TextField(
                controller: _world,
                minLines: 2,
                maxLines: 6,
                decoration: _sheetFieldDecoration(
                  context,
                  '群聊的世界观，可写字也可绑世界书条目',
                ),
                onChanged: (v) => _persist(_config.copyWith(worldPrompt: v)),
              ),
              const SizedBox(height: 8),
              _EntryPickerRow(
                icon: Lucide.BookOpen,
                label: '绑定世界观条目',
                summary: _worldSummary(),
                onTap: _pickWorldEntries,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 三级三：参与角色（从全局角色库里挑这场用谁）
// ============================================================================

Future<void> _showGroupChatRolePickerSheet(
  BuildContext context, {
  required String conversationId,
}) {
  return _showGroupChatSheet<void>(
    context,
    (_) => _GroupChatRolePickerSheet(conversationId: conversationId),
  );
}

class _GroupChatRolePickerSheet extends StatefulWidget {
  const _GroupChatRolePickerSheet({required this.conversationId});

  final String conversationId;

  @override
  State<_GroupChatRolePickerSheet> createState() =>
      _GroupChatRolePickerSheetState();
}

class _GroupChatRolePickerSheetState extends State<_GroupChatRolePickerSheet> {
  final GroupChatRoleLibrary _library = GroupChatRoleLibrary.instance;
  late GroupChatConfig _config;
  List<String> _selected = const <String>[];

  @override
  void initState() {
    super.initState();
    _config = GroupChatConfig.fromConversation(
      context.read<ChatService>().getConversation(widget.conversationId),
    );
    _selected = <String>[
      for (final role in resolveGroupChatRoles(_config)) role.id,
    ];
    _library.addListener(_onLibraryChanged);
    unawaited(_ensureLibrary());
  }

  @override
  void dispose() {
    _library.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _ensureLibrary() async {
    await _library.ensureLoaded(context.read<BusinessPreferences>());
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final roles = <GroupChatRole>[
      for (final id in _selected)
        if (_library.roleById(id) != null) _library.roleById(id)!,
    ];
    await _saveGroupChatConfig(
      context,
      widget.conversationId,
      _config.copyWith(
        roleIds: <String>[for (final role in roles) role.id],
        roles: roles,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final folders = _library.folders;
    final unclassified = _library.rolesInFolder('');
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '参与角色（已选 ${_selected.length}）',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(onPressed: _save, child: const Text('完成')),
              ],
            ),
            Flexible(
              child: _library.roles.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          '角色库还是空的，先去「角色库」里建角色',
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (unclassified.isNotEmpty) ...[
                            _groupHeader(cs, '未分类'),
                            for (final role in unclassified) _roleRow(cs, role),
                          ],
                          for (final folder in folders) ...[
                            if (_library
                                .rolesInFolder(folder.id)
                                .isNotEmpty) ...[
                              _groupHeader(cs, folder.name),
                              for (final role in _library.rolesInFolder(
                                folder.id,
                              ))
                                _roleRow(cs, role),
                            ],
                          ],
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _groupHeader(ColorScheme cs, String title) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 2),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: cs.onSurface.withValues(alpha: 0.55),
      ),
    ),
  );

  Widget _roleRow(ColorScheme cs, GroupChatRole role) {
    final selected = _selected.contains(role.id);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        setState(() {
          if (!_selected.remove(role.id)) _selected.add(role.id);
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            Icon(
              selected ? Lucide.CircleCheck : Lucide.Circle,
              size: 18,
              color: selected
                  ? cs.primary
                  : cs.onSurface.withValues(alpha: 0.35),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                role.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 角色管理
// ============================================================================

/// 角色管理页（设置弹层里点角色进来的二级页）。
/// 角色编辑页。[conversationId] 为空 = 从角色库进来的（只改库，不碰对话快照）。
Future<void> showGroupChatRoleManageSheet(
  BuildContext context, {
  String? conversationId,
  required GroupChatRole role,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _keyboardSafeSheet(
      ctx,
      _RoleManageSheet(conversationId: conversationId, role: role),
    ),
  );
}

class _RoleManageSheet extends StatefulWidget {
  const _RoleManageSheet({this.conversationId, required this.role});

  final String? conversationId;
  final GroupChatRole role;

  @override
  State<_RoleManageSheet> createState() => _RoleManageSheetState();
}

class _RoleManageSheetState extends State<_RoleManageSheet> {
  late TextEditingController _name;
  late GroupChatRole _role;

  @override
  void initState() {
    super.initState();
    _role = widget.role;
    _name = TextEditingController(text: _role.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _updateConfig(GroupChatRole Function(GroupChatRole) change) {
    final next = change(_role);
    setState(() => _role = next);
    // 098：角色实体落在全局库，改完直接落库；对话里的快照跟着同步。
    unawaited(GroupChatRoleLibrary.instance.upsertRole(next));
    final conversationId = widget.conversationId;
    if (conversationId == null) return;
    final chat = context.read<ChatService>();
    final conversation = chat.getConversation(conversationId);
    if (conversation == null) return;
    final config = GroupChatConfig.fromConversation(conversation);
    final current = resolveGroupChatRoles(config);
    final roles = <GroupChatRole>[
      for (final role in current)
        if (role.id == next.id) next else role,
    ];
    if (!roles.any((role) => role.id == next.id)) roles.add(next);
    chat.updateConversationExtras(conversationId, (extrasRaw) {
      final extras = Map<String, dynamic>.from(extrasRaw);
      extras[GroupChatConfig.extrasKey] = config
          .copyWith(
            roles: roles,
            roleIds: <String>[for (final r in roles) r.id],
          )
          .toJson();
      return extras;
    });
  }

  Future<void> _deleteRole() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.conversationId == null ? '从角色库删除' : '移出这场群聊'),
        content: Text(
          widget.conversationId == null
              ? '「${_role.name}」会从角色库消失。已经选过它的对话仍按上次的样子显示。'
              : '把「${_role.name}」从这场群聊里移除？\n角色还留在角色库，别的对话不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final conversationId = widget.conversationId;
    if (conversationId == null) {
      await GroupChatRoleLibrary.instance.removeRole(_role.id);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final chat = context.read<ChatService>();
    final conversation = chat.getConversation(conversationId);
    if (conversation != null) {
      final config = GroupChatConfig.fromConversation(conversation);
      final roles = resolveGroupChatRoles(
        config,
      ).where((role) => role.id != _role.id).toList(growable: false);
      await chat.updateConversationExtras(conversationId, (current) {
        final extras = Map<String, dynamic>.from(current);
        extras[GroupChatConfig.extrasKey] = config
            .copyWith(
              roles: roles,
              roleIds: <String>[for (final role in roles) role.id],
            )
            .toJson();
        return extras;
      });
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final worldBooks = context.watch<WorldBookProvider>();
    final entry = _findEntry(worldBooks.books);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
                  _buildAvatar(cs, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: const Text(
                      '管理角色',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _deleteRole,
                    child: Text('删除角色', style: TextStyle(color: cs.error)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _label('角色名'),
              TextField(
                controller: _name,
                decoration: _decoration('角色名'),
                onChanged: (v) =>
                    _updateConfig((role) => role.copyWith(name: v)),
              ),
              const SizedBox(height: 14),
              _EntryPickerRow(
                icon: Lucide.BookOpen,
                label: '绑定世界书条目',
                summary: entry == null ? '未绑定' : entry.name,
                onTap: _pickEntry,
              ),
              const SizedBox(height: 8),
              _EntryPickerRow(
                icon: Lucide.Image,
                label: '上传头像',
                summary: _role.avatar.isEmpty ? '未设置' : '已设置',
                onTap: _pickAvatar,
              ),
              if (_role.avatar.isNotEmpty)
                _EntryPickerRow(
                  icon: Lucide.X,
                  label: '清除头像',
                  summary: '',
                  onTap: () =>
                      _updateConfig((role) => role.copyWith(clearAvatar: true)),
                ),
              const SizedBox(height: 8),
              _EntryPickerRow(
                icon: Lucide.Brain,
                label: '模型',
                summary: _modelSummary(),
                onTap: _pickModel,
              ),
              const SizedBox(height: 8),
              _EntryPickerRow(
                icon: Lucide.Sparkles,
                label: '深度思考',
                summary: _reasoningSummary(),
                onTap: _pickReasoning,
              ),
              if (_role.modelProviderKey.isNotEmpty)
                _EntryPickerRow(
                  icon: Lucide.X,
                  label: '改回跟随对话模型',
                  summary: '',
                  onTap: () => _updateConfig(
                    (role) =>
                        role.copyWith(clearModel: true, clearReasoning: true),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  WorldBookEntry? _findEntry(List<WorldBook> books) {
    for (final book in books) {
      if (_role.bookId.isNotEmpty && book.id != _role.bookId) continue;
      for (final entry in book.entries) {
        if (entry.id == _role.entryId) return entry;
      }
    }
    return null;
  }

  Widget _buildAvatar(ColorScheme cs, {double size = 40}) {
    final avatar = _role.avatar.trim();
    if (avatar.isNotEmpty && File(avatar).existsSync()) {
      return ClipOval(
        child: Image.file(
          File(avatar),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _initialAvatar(cs, size),
        ),
      );
    }
    return _initialAvatar(cs, size);
  }

  Widget _initialAvatar(ColorScheme cs, double size) {
    final name = _role.name.trim();
    final ch = name.isEmpty ? '?' : name.characters.first;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        ch,
        style: TextStyle(
          color: cs.primary,
          fontSize: size * 0.45,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _pickEntry() async {
    final result = await showWorldEntryPickerSheet(
      context,
      selectedIds: _role.entryId.isEmpty ? const <String>{} : {_role.entryId},
      multiSelect: false,
      title: '绑定世界书条目',
    );
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      _updateConfig((role) => role.copyWith(entryId: '', bookId: ''));
      return;
    }
    final entryId = result.first;
    String bookId = '';
    String name = _role.name;
    for (final book in context.read<WorldBookProvider>().books) {
      for (final entry in book.entries) {
        if (entry.id == entryId) {
          bookId = book.id;
          // 角色名默认跟条目名走（用户改成过的就不再覆盖）。
          if (_name.text.trim().isEmpty ||
              _name.text.trim() == entry.name.trim() ||
              _name.text.trim().startsWith('角色')) {
            name = entry.name.trim();
            _name.text = name;
          }
        }
      }
    }
    _updateConfig(
      (role) => role.copyWith(entryId: entryId, bookId: bookId, name: name),
    );
  }

  Future<void> _pickAvatar() async {
    final path = await pickAndSaveGroupChatAvatar(context);
    if (path == null || !mounted) return;
    _updateConfig((role) => role.copyWith(avatar: path));
  }

  String _modelSummary() {
    final providerKey = _role.modelProviderKey.trim();
    final modelId = _role.modelId.trim();
    if (providerKey.isEmpty || modelId.isEmpty) return '跟随对话';
    final settings = context.read<SettingsProvider>();
    final override =
        settings.providerConfigs[providerKey]?.modelOverrides[modelId];
    if (override is Map) {
      final name = (override['name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) return name;
    }
    return modelId;
  }

  String _reasoningSummary() {
    if (_role.modelProviderKey.trim().isEmpty || _role.modelId.trim().isEmpty) {
      return '先选模型';
    }
    final name = _role.reasoningLevel.trim();
    if (name.isEmpty || name == 'auto') return '自动';
    final l10n = AppLocalizations.of(context)!;
    for (final level in ReasoningLevel.values) {
      if (level.name == name) return reasoningLevelLabel(l10n, level);
    }
    return '自动';
  }

  Future<void> _pickModel() async {
    final selection = await showModelSelector(
      context,
      initialProviderKey: _role.modelProviderKey.trim().isEmpty
          ? null
          : _role.modelProviderKey.trim(),
      initialModelId: _role.modelId.trim().isEmpty
          ? null
          : _role.modelId.trim(),
    );
    if (selection == null || !mounted) return;
    if (selection.providerKey.isEmpty || selection.modelId.isEmpty) return;
    _updateConfig(
      (role) => role.copyWith(
        modelProviderKey: selection.providerKey,
        modelId: selection.modelId,
        clearReasoning: true,
      ),
    );
  }

  Future<void> _pickReasoning() async {
    final providerKey = _role.modelProviderKey.trim();
    final modelId = _role.modelId.trim();
    if (providerKey.isEmpty || modelId.isEmpty) {
      showAppSnackBar(
        context,
        message: '先给这个角色选模型',
        type: NotificationType.info,
      );
      return;
    }
    final settings = context.read<SettingsProvider>();
    final config = settings.providerConfigs[providerKey];
    if (config == null) {
      showAppSnackBar(
        context,
        message: '找不到这个模型的服务商',
        type: NotificationType.error,
      );
      return;
    }
    final spec = ModelSpecResolver.instance.spec(config, modelId);
    if (!spec.supportsReasoning) {
      showAppSnackBar(
        context,
        message: '这个模型没有深度思考档位',
        type: NotificationType.info,
      );
      return;
    }
    final snapshot = buildReasoningLevelPickerSnapshot(
      settings: settings,
      config: config,
      modelId: modelId,
      spec: spec,
    );
    final l10n = AppLocalizations.of(context)!;
    final current = _role.reasoningLevel.trim();
    final picked = await showModalBottomSheet<ReasoningLevelRow>(
      context: context,
      backgroundColor: context.overlaySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: _SheetHandle()),
              const SizedBox(height: 12),
              for (final row in snapshot.sliderStops)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ToolsSheetRow(
                    icon: row.budget == null ? Lucide.Sparkles : Lucide.Hash,
                    label: reasoningLevelLabel(
                      l10n,
                      row.level ?? ReasoningLevel.auto,
                    ),
                    subtitle:
                        reasoningLevelStopSubtitle(l10n, snapshot, row) ?? '',
                    trailing:
                        (row.level?.name ?? 'auto') ==
                            (current.isEmpty ? 'auto' : current)
                        ? Icon(
                            Lucide.Check,
                            size: 18,
                            color: Theme.of(ctx).colorScheme.primary,
                          )
                        : const SizedBox(width: 18),
                    onTap: () => Navigator.of(ctx).pop(row),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _updateConfig(
      (role) => role.copyWith(
        reasoningLevel: picked.level?.name ?? 'auto',
        reasoningBudget: picked.budget ?? 0,
      ),
    );
  }

  InputDecoration _decoration(String hint) {
    final cs = Theme.of(context).colorScheme;
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: cs.onSurface.withValues(alpha: 0.04),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      hintText: hint,
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
}

// ============================================================================
// 通用小件
// ============================================================================

class _EntryPickerRow extends StatelessWidget {
  const _EntryPickerRow({
    required this.icon,
    required this.label,
    required this.summary,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: cs.onSurface.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: cs.onSurface.withValues(alpha: 0.7)),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
            if (summary.isNotEmpty)
              Text(
                summary,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
              ),
            const SizedBox(width: 4),
            Icon(
              Lucide.ChevronRight,
              size: 16,
              color: cs.onSurface.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({required this.role, this.onTap});

  final GroupChatRole role;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final avatar = role.avatar.trim();
    final Widget leading;
    if (avatar.isNotEmpty && File(avatar).existsSync()) {
      leading = ClipOval(
        child: Image.file(
          File(avatar),
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _initial(cs),
        ),
      );
    } else {
      leading = _initial(cs);
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Text(role.name, style: const TextStyle(fontSize: 14)),
            ),
            Icon(
              Lucide.ChevronRight,
              size: 16,
              color: cs.onSurface.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _initial(ColorScheme cs) {
    final name = role.name.trim();
    final ch = name.isEmpty ? '?' : name.characters.first;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        ch,
        style: TextStyle(
          color: cs.primary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 世界书条目选择器。multiSelect=true 用于世界观（多选），
/// false 用于角色人设（单选）。返回选中的条目 id；取消返回 null，
/// 清空选择返回空集合。
Future<Set<String>?> showWorldEntryPickerSheet(
  BuildContext context, {
  required Set<String> selectedIds,
  required bool multiSelect,
  String title = '选择世界书条目',
}) {
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _keyboardSafeSheet(
      ctx,
      _WorldEntryPickerSheet(
        initialSelected: selectedIds,
        multiSelect: multiSelect,
        title: title,
      ),
    ),
  );
}

class _WorldEntryPickerSheet extends StatefulWidget {
  const _WorldEntryPickerSheet({
    required this.initialSelected,
    required this.multiSelect,
    required this.title,
  });

  final Set<String> initialSelected;
  final bool multiSelect;
  final String title;

  @override
  State<_WorldEntryPickerSheet> createState() => _WorldEntryPickerSheetState();
}

class _WorldEntryPickerSheetState extends State<_WorldEntryPickerSheet> {
  late final Set<String> _selected = Set.of(widget.initialSelected);
  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// 当前在看的书；null = 第一层（选世界书）。
  String? _bookId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  WorldBook? _book(List<WorldBook> books) {
    for (final book in books) {
      if (book.id == _bookId) return book;
    }
    return null;
  }

  void _openBook(WorldBook book) {
    setState(() {
      _bookId = book.id;
      _query = '';
      _search.clear();
    });
  }

  void _backToBooks() {
    setState(() {
      _bookId = null;
      _query = '';
      _search.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final worldBooks = context.watch<WorldBookProvider>();
    final book = _book(worldBooks.books);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(child: _SheetHandle()),
            const SizedBox(height: 14),
            Row(
              children: [
                if (book != null)
                  IconButton(
                    onPressed: _backToBooks,
                    icon: const Icon(Lucide.ChevronLeft, size: 20),
                    tooltip: '返回世界书列表',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                  ),
                Expanded(
                  child: Text(
                    book?.name ?? widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(Set<String>.of(_selected)),
                  child: const Text('完成'),
                ),
              ],
            ),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Lucide.Search, size: 16),
                hintText: book == null ? '搜书名' : '搜条目名',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: cs.onSurface.withValues(alpha: 0.04),
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: book == null
                  ? _buildBookList(cs, worldBooks.books)
                  : _buildEntryList(cs, book),
            ),
          ],
        ),
      ),
    );
  }

  /// 第一层：世界书列表，右边显示这本书已经勾了几条。
  Widget _buildBookList(ColorScheme cs, List<WorldBook> books) {
    final items = [
      for (final book in books)
        if (_query.isEmpty || book.name.contains(_query)) book,
    ];
    if (items.isEmpty) return _emptyHint(cs, '没有世界书');
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final book in items)
            InkWell(
              onTap: () => _openBook(book),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      Lucide.BookOpen,
                      size: 18,
                      color: cs.onSurface.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        book.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    if (_selectedIn(book) > 0)
                      Text(
                        '已选 ${_selectedIn(book)} 条',
                        style: TextStyle(fontSize: 12, color: cs.primary),
                      ),
                    const SizedBox(width: 6),
                    Icon(
                      Lucide.ChevronRight,
                      size: 16,
                      color: cs.onSurface.withValues(alpha: 0.4),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// 第二层：这本书里的条目。
  Widget _buildEntryList(ColorScheme cs, WorldBook book) {
    final entries = [
      for (final entry in book.entries)
        if (_query.isEmpty || entry.name.contains(_query)) entry,
    ];
    if (entries.isEmpty) return _emptyHint(cs, '这本书没有条目');
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in entries)
            InkWell(
              onTap: () => _toggle(entry.id),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      _selected.contains(entry.id)
                          ? Lucide.CircleCheck
                          : Lucide.Circle,
                      size: 18,
                      color: _selected.contains(entry.id)
                          ? cs.primary
                          : cs.onSurface.withValues(alpha: 0.35),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        entry.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    if (!entry.enabled)
                      Text(
                        '已停用',
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  int _selectedIn(WorldBook book) =>
      book.entries.where((entry) => _selected.contains(entry.id)).length;

  Widget _emptyHint(ColorScheme cs, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Center(
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: cs.onSurface.withValues(alpha: 0.5),
        ),
      ),
    ),
  );

  void _toggle(String entryId) {
    setState(() {
      if (widget.multiSelect) {
        if (!_selected.remove(entryId)) _selected.add(entryId);
      } else {
        if (_selected.contains(entryId)) {
          _selected.clear();
        } else {
          _selected
            ..clear()
            ..add(entryId);
        }
      }
    });
  }
}
