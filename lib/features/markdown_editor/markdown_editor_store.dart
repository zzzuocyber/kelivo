import 'dart:convert';

import '../../core/database/business_preferences.dart';
import '../../core/database/business_settings_router.dart';

/// MD 编辑器的本机存储：一份自动保存的草稿 + 固定几个方案槽位。
///
/// 都写进偏好库（SQLite），所以退出页面、重启 App 再进来还在。
/// 草稿每次改动都会被覆盖；槽位是手动点「存入」才写的快照。
class MarkdownEditorStore {
  MarkdownEditorStore(this._preferences);

  final BusinessPreferences _preferences;

  /// 槽位数量。界面按这个数铺格子，改这里就一起变。
  static const int slotCount = 4;

  static const String _draftKey = BusinessKeyRegistry.markdownEditorDraftKey;
  static const String _slotsKey = BusinessKeyRegistry.markdownEditorSlotsKey;
  static const String _bgLightKey = BusinessKeyRegistry.markdownEditorBgLightKey;
  static const String _bgDarkKey = BusinessKeyRegistry.markdownEditorBgDarkKey;

  Future<void> load() => _preferences.load();

  String readDraft() => _preferences.getString(_draftKey) ?? '';

  /// 写草稿；空串等于把这一条删掉，别留一条空记录。
  Future<void> writeDraft(String text) async {
    if (text.isEmpty) {
      await _preferences.remove(_draftKey);
      return;
    }
    await _preferences.setString(_draftKey, text);
  }

  /// 四个槽位的内容，按顺序；空的是空串。
  List<String> readSlots() {
    final slots = List<String>.filled(slotCount, '');
    final raw = _preferences.getString(_slotsKey);
    if (raw == null || raw.isEmpty) return slots;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return slots;
      for (var i = 0; i < slotCount; i++) {
        final value = decoded['$i'];
        if (value is String) slots[i] = value;
      }
    } catch (_) {
      // 坏档当空的处理，别让页面打不开。
    }
    return slots;
  }

  /// 存第 [index] 个槽位；[text] 为空表示清掉这一格。
  Future<void> writeSlot(int index, String text) {
    if (index < 0 || index >= slotCount) return Future<void>.value();
    return _preferences.runExclusiveMutation(() async {
      final slots = readSlots();
      slots[index] = text;
      final filled = <String, String>{
        for (var i = 0; i < slotCount; i++)
          if (slots[i].isNotEmpty) '$i': slots[i],
      };
      if (filled.isEmpty) {
        await _preferences.remove(_slotsKey);
      } else {
        await _preferences.setString(_slotsKey, jsonEncode(filled));
      }
    });
  }

  /// 用户自选的编辑区底色（ARGB），`null` 表示跟随主题。
  int? readBackground({required bool dark}) =>
      _preferences.getInt(dark ? _bgDarkKey : _bgLightKey);

  /// 写编辑区底色；传 `null` 等于恢复跟随主题。
  Future<void> writeBackground({required bool dark, int? argb}) {
    final key = dark ? _bgDarkKey : _bgLightKey;
    if (argb == null) return _preferences.remove(key);
    return _preferences.setInt(key, argb);
  }
}
