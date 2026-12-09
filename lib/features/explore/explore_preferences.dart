import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/common.dart';

part 'explore_preferences.g.dart';

@immutable
final class ExploreRecent {
  const ExploreRecent({
    required this.sourceId,
    this.categoryId,
    this.tab,
    required this.openedAt,
  });

  factory ExploreRecent.fromJson(Map<String, dynamic> json) => ExploreRecent(
    sourceId: json['sourceId'] as String,
    categoryId: json['categoryId'] as String?,
    tab: json['tab'] is String ? json['tab'] as String : null,
    openedAt: json['openedAt'] as int,
  );

  final String sourceId;
  final String? categoryId;
  final String? tab;
  final int openedAt;

  Map<String, dynamic> toJson() => {
    'sourceId': sourceId,
    'categoryId': categoryId,
    'tab': ?tab,
    'openedAt': openedAt,
  };

  @override
  bool operator ==(Object other) =>
      other is ExploreRecent &&
      other.sourceId == sourceId &&
      other.categoryId == categoryId &&
      other.tab == tab &&
      other.openedAt == openedAt;

  @override
  int get hashCode => Object.hash(sourceId, categoryId, tab, openedAt);
}

/// 发现页类型过滤与每个源的打开时间、分类与标签选择。
@immutable
final class ExplorePreferences {
  ExplorePreferences({this.type, Iterable<ExploreRecent> recent = const []})
    : recent = _limitRecent(recent);

  const ExplorePreferences.empty() : type = null, recent = const [];

  factory ExplorePreferences.fromJson(Map<String, dynamic> json) {
    try {
      if (!json.containsKey('version')) {
        final sourceId = json['sourceId'] as String?;
        if (sourceId == null) {
          return const ExplorePreferences.empty();
        }
        return ExplorePreferences(
          recent: [
            ExploreRecent(
              sourceId: sourceId,
              categoryId: json['categoryId'] as String?,
              tab: json['tab'] is String ? json['tab'] as String : null,
              openedAt: 0,
            ),
          ],
        );
      }
      if (json['version'] == 2) {
        return ExplorePreferences(
          type: MediaType.values.asNameMap()[json['type'] as String?],
          recent: (json['recent'] as List<dynamic>).map(
            (entry) => ExploreRecent.fromJson(entry as Map<String, dynamic>),
          ),
        );
      }
    } on TypeError {
      // 字段无效时按空偏好处理。
    }
    return const ExplorePreferences.empty();
  }

  final MediaType? type;
  final List<ExploreRecent> recent;

  static List<ExploreRecent> _limitRecent(Iterable<ExploreRecent> entries) {
    final bySource = <String, ExploreRecent>{};
    for (final entry in entries) {
      bySource.putIfAbsent(entry.sourceId, () => entry);
    }
    const limit = 200;
    if (bySource.length > limit) {
      // 按时间淘汰最旧项；时间相同则优先保留靠前的记录。
      final ranked = bySource.values.indexed.toList()
        ..sort((a, b) {
          final byTime = b.$2.openedAt.compareTo(a.$2.openedAt);
          return byTime == 0 ? a.$1.compareTo(b.$1) : byTime;
        });
      for (final (_, entry) in ranked.skip(limit)) {
        bySource.remove(entry.sourceId);
      }
    }
    return List.unmodifiable(bySource.values);
  }

  Map<String, dynamic> toJson() => {
    'version': 2,
    'type': ?type?.name,
    'recent': [for (final entry in recent) entry.toJson()],
  };

  ExplorePreferences opened(String sourceId, int now) => ExplorePreferences(
    type: type,
    recent: [
      ExploreRecent(
        sourceId: sourceId,
        categoryId: categoryOf(sourceId),
        tab: tabOf(sourceId),
        openedAt: now,
      ),
      ...recent.where((entry) => entry.sourceId != sourceId),
    ],
  );

  /// 新建记录时使用 0；只有进入源主页才记录实际打开时间。
  ExplorePreferences withCategory(String sourceId, String? categoryId) {
    return _withSelection(sourceId, categoryId, tabOf(sourceId));
  }

  ExplorePreferences withTab(String sourceId, String? tab) =>
      _withSelection(sourceId, categoryOf(sourceId), tab);

  ExplorePreferences _withSelection(
    String sourceId,
    String? categoryId,
    String? tab,
  ) {
    final existing = _recentFor(sourceId);
    final updated = ExploreRecent(
      sourceId: sourceId,
      categoryId: categoryId,
      tab: tab,
      openedAt: existing?.openedAt ?? 0,
    );
    return ExplorePreferences(
      type: type,
      recent: [
        for (final entry in recent)
          entry.sourceId == sourceId ? updated : entry,
        if (existing == null) updated,
      ],
    );
  }

  ExploreRecent? _recentFor(String sourceId) =>
      recent.where((entry) => entry.sourceId == sourceId).firstOrNull;

  String? categoryOf(String sourceId) => _recentFor(sourceId)?.categoryId;

  String? tabOf(String sourceId) => _recentFor(sourceId)?.tab;

  ExplorePreferences withType(MediaType? type) =>
      ExplorePreferences(type: type, recent: recent);

  @override
  bool operator ==(Object other) =>
      other is ExplorePreferences &&
      other.type == type &&
      listEquals(other.recent, recent);

  @override
  int get hashCode => Object.hash(type, Object.hashAll(recent));
}

/// [ExplorePreferences] 的持久化。
abstract interface class ExplorePreferencesStore {
  Future<ExplorePreferences> load();
  Future<void> save(ExplorePreferences preferences);
}

/// 内存实现（测试用）。
class MemoryExplorePreferencesStore implements ExplorePreferencesStore {
  MemoryExplorePreferencesStore([
    this.value = const ExplorePreferences.empty(),
  ]);

  ExplorePreferences value;

  @override
  Future<ExplorePreferences> load() async => value;

  @override
  Future<void> save(ExplorePreferences preferences) async =>
      value = preferences;
}

/// 应用支持目录下的 `explore.json`。读写失败时回落到“未选择”，不影响浏览。
class FileExplorePreferencesStore implements ExplorePreferencesStore {
  FileExplorePreferencesStore([Future<File> Function()? file])
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;

  static Future<File> _defaultFile() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}explore.json',
  );

  @override
  Future<ExplorePreferences> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) {
        return const ExplorePreferences.empty();
      }
      return ExplorePreferences.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return const ExplorePreferences.empty();
    }
  }

  @override
  Future<void> save(ExplorePreferences preferences) async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(preferences.toJson()), flush: true);
    } on Object {
      // 写入失败只是下次不能恢复选择。
    }
  }
}

@Riverpod(keepAlive: true)
ExplorePreferencesStore explorePreferencesStore(Ref ref) =>
    FileExplorePreferencesStore();

@Riverpod(keepAlive: true)
DateTime Function() exploreNow(Ref ref) => DateTime.now;

/// 发现页与源主页共用的偏好；先恢复磁盘记录，再应用更新。
@Riverpod(keepAlive: true)
class ExploreSettings extends _$ExploreSettings {
  Future<void> _saving = Future.value();

  @override
  Future<ExplorePreferences> build() async {
    try {
      return await ref.watch(explorePreferencesStoreProvider).load();
    } on Object {
      return const ExplorePreferences.empty();
    }
  }

  Future<void> change(
    ExplorePreferences Function(ExplorePreferences) apply,
  ) async {
    final loaded = state.value ?? await future;
    if (!ref.mounted) {
      return;
    }
    final next = apply(state.value ?? loaded);
    final store = ref.read(explorePreferencesStoreProvider);
    // 依次保存完整快照，避免较慢的旧写入覆盖新写入。
    final saving = _saving.then((_) async {
      try {
        await store.save(next);
      } on Object {
        // 写入失败时仍保留内存里的修改。
      }
    });
    _saving = saving;
    state = AsyncData(next);
    await saving;
  }
}
