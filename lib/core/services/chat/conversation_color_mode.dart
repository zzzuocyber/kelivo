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
  /// 「跟随」不给键（保持和老对话一样的形态），浅色/深色直接写死这个键—
  /// 之后就是这个对话自己的值，改全局默认不会再动它。
  static Map<String, dynamic> extrasForNewConversation(
    ConversationColorMode mode,
  ) {
    switch (mode) {
      case ConversationColorMode.light:
        return const {extrasKey: _valueLight};
      case ConversationColorMode.dark:
        return const {extrasKey: _valueDark};
      case ConversationColorMode.follow:
        return const {};
    }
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
  static Future<void> set(
    ChatService chat,
    String conversationId,
    ConversationColorMode mode,
  ) {
    return chat.updateConversationExtras(conversationId, (current) {
      final next = Map<String, dynamic>.of(current);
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
    });
  }
}
