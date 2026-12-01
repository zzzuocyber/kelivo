import '../../models/conversation.dart';
import 'chat_service.dart';

/// 对话页颜色模式（097 自加）。
///
/// 只管「对话页本身」用亮还是暗：消息区、输入栏、顶部标题栏都按这里选。
/// 从对话页点开的任何浮层（+ 面板、扩展抽屉、模型选择、对话框……）仍然
/// 跟随 Kelivo 全局主题，不受这里影响。
///
/// 存在对话的扩展字段里：
///   conversation.colorMode = light / dark
///
/// 没有这个键就是「跟随 Kelivo」，所以老对话天然是跟随，不需要迁移。
enum ConversationColorMode {
  /// 这个对话强制用浅色。
  light,

  /// 这个对话强制用深色。
  dark,

  /// 跟随 Kelivo 全局设置（默认）。
  follow;

  static const String extrasKey = 'conversation.colorMode';

  /// 用户在这个对话上**按过**三个选项（含「跟随」）的标记。
  ///
  /// 为什么需要它：新对话草稿（composer new entry）是常驻复用的，里面存的是
  /// 创建那一刻的颜色。光看 [extrasKey] 在不在，分不清「从没设置过、可以按
  /// 全局默认刷新」和「用户自己选了跟随」这两种情况；有了这个标记，前者可以
  /// 随默认值刷新，后者一律不动。
  static const String pinnedKey = 'conversation.colorModePinned';

  static const String _valueLight = 'light';
  static const String _valueDark = 'dark';

  bool get isFollow => this == ConversationColorMode.follow;

  /// 全局设置里存的字符串形态（Preferences 用），"follow" 也要能存。
  String get prefValue {
    switch (this) {
      case ConversationColorMode.light:
        return _valueLight;
      case ConversationColorMode.dark:
        return _valueDark;
      case ConversationColorMode.follow:
        return 'follow';
    }
  }

  /// 解析全局设置里的字符串；认不出来就当跟随。
  static ConversationColorMode parse(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'light':
        return ConversationColorMode.light;
      case 'dark':
        return ConversationColorMode.dark;
      default:
        return ConversationColorMode.follow;
    }
  }

  /// 新建对话时要预置的扩展字段。
  ///
  /// 「跟随」不给颜色键（保持和老对话一样的形态），浅色/深色直接写死这个键—
  /// 之后就是这个对话自己的值，改全局默认不会再动它。
  /// 一律带上 `colorModePinned: false`：这是「默认值填进来的」，不是用户选的，
  /// 草稿被复用时允许按最新默认刷新。
  static Map<String, dynamic> extrasForNewConversation(
    ConversationColorMode mode,
  ) {
    return {...applyTo(const {}, mode), pinnedKey: false};
  }

  /// 把 [mode] 写进一份扩展字段（不改入参）。
  static Map<String, dynamic> applyTo(
    Map<String, dynamic> extras,
    ConversationColorMode mode,
  ) {
    final next = Map<String, dynamic>.of(extras);
    switch (mode) {
      case ConversationColorMode.light:
        next[extrasKey] = _valueLight;
        break;
      case ConversationColorMode.dark:
        next[extrasKey] = _valueDark;
        break;
      case ConversationColorMode.follow:
        next.remove(extrasKey);
        break;
    }
    return next;
  }

  /// 用户是否在这个对话上亲手选过（含选「跟随」）。
  static bool isPinned(Map<String, dynamic>? extras) =>
      extras?[pinnedKey] == true;

  /// 分支 / 复制对话：颜色状态照抄源对话（源是跟随，目标也是跟随）。
  static Map<String, dynamic> carryOver(
    Map<String, dynamic> source,
    Map<String, dynamic> target,
  ) {
    final next = Map<String, dynamic>.of(target);
    final mode = source[extrasKey];
    if (mode is String) {
      next[extrasKey] = mode;
    } else {
      next.remove(extrasKey);
    }
    if (source[pinnedKey] == true) {
      next[pinnedKey] = true;
    } else {
      next.remove(pinnedKey);
    }
    return next;
  }

  static ConversationColorMode fromExtras(Map<String, dynamic>? extras) {
    if (extras == null) return ConversationColorMode.follow;
    final raw = extras[extrasKey];
    if (raw is! String) return ConversationColorMode.follow;
    return parse(raw);
  }

  static ConversationColorMode of(Conversation? conversation) =>
      fromExtras(conversation?.extras);

  /// 写回对话扩展字段。「跟随」时直接删键，保持老对话的形态。
  /// 同时打上 [pinnedKey]，之后全局默认怎么改都不会覆盖这个对话。
  static Future<void> set(
    ChatService chat,
    String conversationId,
    ConversationColorMode mode,
  ) {
    return chat.updateConversationExtras(
      conversationId,
      (current) => applyTo(current, mode)..[pinnedKey] = true,
    );
  }
}
