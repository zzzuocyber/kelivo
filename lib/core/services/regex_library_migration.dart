import '../database/business_preferences.dart';
import '../models/regex_library.dart';
import '../providers/assistant_provider.dart';
import '../providers/regex_library_provider.dart';

/// 迁移标记。置位后不再搬运。
const String regexLibraryMigrationFlagKey = 'regex_library_migrated_v1';

/// 一次性迁移：把各助手原有的正则搬进全局正则库。
///
/// - 按助手名建组（同名助手会并到同一组里，规则不丢）。
/// - 规则原样进组，尽量保留原 id，助手侧只留下有序的 id 引用。
/// - 本地 `regexRules` 清空，所以规则只存一份，两端改的是同一份。
///
/// 「只搬一次」由三道闸一起保证，任何一道命中都不再搬：
/// 1. 全局标记 [regexLibraryMigrationFlagKey]（跟随备份/恢复走）；
/// 2. 库非空——库里的规则只可能来自上次迁移或手动新建，两种情况都不该再搬；
/// 3. 助手身上的 [Assistant.regexLibraryMigrated]，标记和清空是同一笔写入，
///    所以连着装几次新版本也不会把用户后来加的独立规则又扫进库里。
///
/// 幂等：已经搬空的助手不会再生成规则；崩在中途下次启动会接着搬，
/// 已存在的规则 id 不会重复插入。标记只在整批写完后置位。
Future<void> runRegexLibraryMigration({
  required RegexLibraryProvider regexLibrary,
  required AssistantProvider assistants,
  required BusinessPreferences preferences,
}) async {
  await preferences.load();
  // 不管迁没迁过，库都要先加载：运行时的正则替换靠这份快照。
  await regexLibrary.initialize();
  final flagged = preferences.getBool(regexLibraryMigrationFlagKey) == true;
  if (flagged) return;

  await assistants.loaded;

  // 全局标记丢了但库里有东西（备份恢复、库表重建、上个版本已迁过）：
  // 认定已经迁过，只把标记补回去，绝不二次归类。
  final libraryHasContent =
      regexLibrary.rules.isNotEmpty || regexLibrary.groups.isNotEmpty;
  if (libraryHasContent) {
    await preferences.setBool(regexLibraryMigrationFlagKey, true);
    await _backfillAssistantMarks(assistants);
    return;
  }

  final usedIds = <String>{for (final rule in regexLibrary.rules) rule.id};
  final pending = <RegexLibraryRule>[];
  final refsByAssistant = <String, List<String>>{};
  var stamp = DateTime.now().microsecondsSinceEpoch;

  for (final assistant in assistants.assistants) {
    if (assistant.regexRules.isEmpty) continue;
    // 这个助手的独立规则已经被归类过，不再动它。
    if (assistant.regexLibraryMigrated) continue;

    final rawName = assistant.name.trim();
    final groupName = rawName.isEmpty ? '未命名助手' : rawName;
    final group =
        regexLibrary.groupByName(groupName) ??
        await regexLibrary.createGroup(groupName);
    if (group == null) continue;

    final refs = <String>[];
    for (final rule in assistant.regexRules) {
      var id = rule.id.trim();
      if (id.isEmpty || usedIds.contains(id)) {
        id = 'rl_${stamp++}_${pending.length}';
      }
      usedIds.add(id);
      refs.add(id);
      if (!regexLibrary.rules.any((item) => item.id == id)) {
        pending.add(
          RegexLibraryRule.fromAssistantRegex(
            rule.copyWith(id: id),
            groupId: group.id,
          ),
        );
      }
    }

    final existing = assistant.regexLibraryRefs;
    refsByAssistant[assistant.id] = <String>[
      ...existing,
      for (final id in refs)
        if (!existing.contains(id)) id,
    ];
  }

  if (pending.isNotEmpty) {
    await regexLibrary.addRules(pending);
  }
  if (refsByAssistant.isNotEmpty) {
    // 引用、清空本地规则、打标记在同一次持久化里。
    await assistants.applyRegexLibraryMigration(refsByAssistant);
  }

  await preferences.setBool(regexLibraryMigrationFlagKey, true);
  // 兜底：至少把快照刷新到最新，避免本次启动仍然读到旧表。
  regexLibrary.loadAll();
}

/// 只补标记、不搬东西：库已经有内容时，把还没打标记的助手记上一笔，
/// 免得接下来全局标记再丢一次时它们被扫。
Future<void> _backfillAssistantMarks(AssistantProvider assistants) async {
  final pending = <String>{};
  for (final assistant in assistants.assistants) {
    if (assistant.regexLibraryMigrated) continue;
    if (assistant.regexRules.isEmpty) continue;
    pending.add(assistant.id);
  }
  if (pending.isEmpty) return;
  await assistants.markRegexLibraryMigrated(pending);
}

/// 助手名重复时给分组加序号，仅供页面新建分组时复用。
String uniqueRegexLibraryGroupName(
  RegexLibraryProvider regexLibrary,
  String base,
) {
  final name = base.trim();
  if (name.isEmpty) return name;
  if (regexLibrary.groupByName(name) == null) return name;
  var suffix = 2;
  while (regexLibrary.groupByName('$name $suffix') != null) {
    suffix++;
    if (suffix > 99) break;
  }
  return '$name $suffix';
}
