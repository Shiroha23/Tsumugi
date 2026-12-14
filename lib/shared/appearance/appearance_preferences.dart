import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:path_provider/path_provider.dart';

/// 强调色预设（architecture §4.8）。深色下用提亮的同色相，文字对背景对比度 ≥ 4.5:1。
enum AccentColor {
  blue('蓝', Color(0xFF2F6BFF), Color(0xFF6B98FF)),
  red('红', Color(0xFFE5484D), Color(0xFFFF6B70)),
  teal('青绿', Color(0xFF12A594), Color(0xFF2EC4AE)),
  orange('橙', Color(0xFFF76B15), Color(0xFFFF8A47));

  const AccentColor(this.label, this.light, this.dark);

  final String label;
  final Color light;
  final Color dark;
}

/// 「外观」设置：主题模式与强调色。
final class AppearancePreferences {
  const AppearancePreferences({
    this.themeMode = ThemeMode.system,
    this.accent = AccentColor.blue,
    this.followSystemAccent = false,
  });

  factory AppearancePreferences.fromJson(Map<String, dynamic> json) =>
      AppearancePreferences(
        themeMode:
            ThemeMode.values.asNameMap()[json['themeMode']] ?? ThemeMode.system,
        accent:
            AccentColor.values.asNameMap()[json['accent']] ?? AccentColor.blue,
        followSystemAccent: json.containsKey('followSystemAccent')
            ? json['followSystemAccent'] == true
            : defaultTargetPlatform == TargetPlatform.android,
      );

  final ThemeMode themeMode;
  final AccentColor accent;
  final bool followSystemAccent;

  AppearancePreferences copyWith({
    ThemeMode? themeMode,
    AccentColor? accent,
    bool? followSystemAccent,
  }) => AppearancePreferences(
    themeMode: themeMode ?? this.themeMode,
    accent: accent ?? this.accent,
    followSystemAccent: followSystemAccent ?? this.followSystemAccent,
  );

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'accent': accent.name,
    'followSystemAccent': followSystemAccent,
  };

  @override
  bool operator ==(Object other) =>
      other is AppearancePreferences &&
      other.themeMode == themeMode &&
      other.accent == accent &&
      other.followSystemAccent == followSystemAccent;

  @override
  int get hashCode => Object.hash(themeMode, accent, followSystemAccent);
}

abstract interface class AppearancePreferencesStore {
  Future<AppearancePreferences> load();
  Future<void> save(AppearancePreferences preferences);
}

/// 内存实现（测试用）。
class MemoryAppearancePreferencesStore implements AppearancePreferencesStore {
  MemoryAppearancePreferencesStore([
    this.value = const AppearancePreferences(),
  ]);

  AppearancePreferences value;

  @override
  Future<AppearancePreferences> load() async => value;

  @override
  Future<void> save(AppearancePreferences preferences) async =>
      value = preferences;
}

/// 应用支持目录下的 `appearance.json`。读取失败时回落到默认值。
class FileAppearancePreferencesStore implements AppearancePreferencesStore {
  FileAppearancePreferencesStore([Future<File> Function()? file])
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;
  Future<void> _last = Future.value();

  static Future<File> _defaultFile() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}appearance.json',
  );

  @override
  Future<AppearancePreferences> load() async {
    await _last;
    try {
      final f = await _file();
      if (!await f.exists()) return AppearancePreferences.fromJson(const {});
      return AppearancePreferences.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return AppearancePreferences.fromJson(const {});
    }
  }

  // 串行写入，临时文件写完后再替换旧文件；写入失败不影响界面。
  @override
  Future<void> save(AppearancePreferences preferences) {
    final next = _last.then((_) async {
      try {
        final f = await _file();
        await f.parent.create(recursive: true);
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode(preferences.toJson()), flush: true);
        await tmp.rename(f.path);
      } on FileSystemException {
        // 忽略：下次启动回到上次成功保存的值。
      }
    });
    _last = next;
    return next;
  }
}

final appearancePreferencesStoreProvider = Provider<AppearancePreferencesStore>(
  (ref) => FileAppearancePreferencesStore(),
);

/// 启动时读到的外观设置；`main` 在 `runApp` 前读取并覆盖它，首帧即用正确的主题。
final initialAppearanceProvider = Provider<AppearancePreferences>(
  (ref) => const AppearancePreferences(),
);

/// 当前外观设置；修改立即生效并写入 [appearancePreferencesStoreProvider]。
class AppearanceSettings extends Notifier<AppearancePreferences> {
  @override
  AppearancePreferences build() => ref.watch(initialAppearanceProvider);

  Future<void> change(
    AppearancePreferences Function(AppearancePreferences) apply,
  ) {
    final next = apply(state);
    if (next == state) return Future.value();
    state = next;
    return ref.read(appearancePreferencesStoreProvider).save(next);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      change((p) => p.copyWith(themeMode: mode));

  Future<void> setAccent(AccentColor accent) =>
      change((p) => p.copyWith(accent: accent));

  Future<void> setFollowSystemAccent(bool follow) =>
      change((p) => p.copyWith(followSystemAccent: follow));
}

final appearanceSettingsProvider =
    NotifierProvider<AppearanceSettings, AppearancePreferences>(
      AppearanceSettings.new,
    );
