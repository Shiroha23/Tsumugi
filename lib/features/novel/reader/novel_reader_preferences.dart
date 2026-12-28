import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../l10n/l10n.dart';

part 'novel_reader_preferences.g.dart';

/// 阅读模式。
enum NovelReaderMode {
  /// 上下连续滚动。
  scroll,

  /// 左右翻页（按屏幕分页排版）。
  paged;

  String label(AppLocalizations l10n) => switch (this) {
    scroll => l10n.scrollVertically,
    paged => l10n.turnPages,
  };
}

/// 配色主题。
enum NovelReaderTheme {
  light,
  dark,

  /// 护眼（米黄底）。
  sepia,

  /// 浅绿底，只在安卓与 iOS 提供。
  green;

  /// Windows 提供的配色。
  static const standard = [light, dark, sepia];

  /// 安卓与 iOS 提供的纸张，按画板的顺序。
  static const papers = [light, sepia, green, dark];

  String label(AppLocalizations l10n) => switch (this) {
    light => l10n.paletteLight,
    dark => l10n.paletteDark,
    sepia => l10n.paletteEyeCare,
    green => l10n.paletteGreen,
  };

  /// 安卓与 iOS 纸张的名称。
  String paperLabel(AppLocalizations l10n) => switch (this) {
    light => l10n.paletteWhite,
    dark => l10n.darkTheme,
    sepia => l10n.paletteCream,
    green => l10n.paletteGreen,
  };

  Color get background => switch (this) {
    light => const Color(0xFFFAFAFA),
    dark => const Color(0xFF1B1B1D),
    sepia => const Color(0xFFF3E9D2),
    green => const Color(0xFFCFE3CF),
  };

  Color get foreground => switch (this) {
    light => const Color(0xFF222222),
    dark => const Color(0xFFBDBDBD),
    sepia => const Color(0xFF4A3B28),
    green => const Color(0xFF26332A),
  };

  Color get muted => foreground.withValues(alpha: 0.55);

  Brightness get brightness =>
      this == dark ? Brightness.dark : Brightness.light;

  NovelPaper get paper => NovelPaper(
    background: background,
    foreground: foreground,
    muted: muted,
    brightness: brightness,
  );

  /// 安卓的纸张（docs/design/android.md §5.10）。
  NovelPaper get materialPaper => NovelPaper(
    background: switch (this) {
      light => const Color(0xFFFFFFFF),
      dark => const Color(0xFF1D1B20),
      sepia => const Color(0xFFF5EFE0),
      green => background,
    },
    foreground: this == sepia ? const Color(0xFF3B352A) : foreground,
    muted: switch (this) {
      sepia => const Color(0xFF8A8170),
      // 对比度不低于 4.5 : 1（android.md §8）。
      light || dark => foreground.withValues(alpha: 0.65),
      green => foreground.withValues(alpha: 0.75),
    },
    brightness: brightness,
  );

  /// iOS 的纸张（docs/design/ios.md §5.22）。
  NovelPaper get cupertinoPaper {
    final (background, foreground, muted) = switch (this) {
      light => (const Color(0xFFFFFFFF), const Color(0xFF222222), null),
      sepia => (
        const Color(0xFFF5EFE0),
        const Color(0xFF3B352A),
        const Color(0xFF8A8170),
      ),
      green => (const Color(0xFFCFE3CF), const Color(0xFF222222), null),
      dark => (
        const Color(0xFF1C1C1E),
        const Color(0xFFD1CCC0),
        const Color(0xFF8E8A80),
      ),
    };
    return NovelPaper(
      background: background,
      foreground: foreground,
      muted: muted ?? foreground.withValues(alpha: 0.55),
      brightness: brightness,
    );
  }
}

/// 阅读背景与文字的颜色。
final class NovelPaper {
  const NovelPaper({
    required this.background,
    required this.foreground,
    required this.muted,
    required this.brightness,
  });

  final Color background;
  final Color foreground;

  /// 章节名、页码等次要文字。
  final Color muted;
  final Brightness brightness;
}

/// 字体（使用系统已安装的字体，按平台给出候选，找不到时回落到系统默认）。
enum NovelFont {
  system,
  serif,
  sans,
  mono;

  String label(AppLocalizations l10n) => switch (this) {
    system => l10n.fontSystemDefault,
    serif => l10n.fontSerifLong,
    sans => l10n.fontSansLong,
    mono => l10n.fontMonospace,
  };

  /// 芯片上的短名称。
  String shortLabel(AppLocalizations l10n) => switch (this) {
    system => l10n.fontSystem,
    serif => l10n.fontSerif,
    sans => l10n.fontSans,
    mono => l10n.fontMonospace,
  };

  List<String>? get families => switch (this) {
    system => null,
    serif => const [
      'Songti SC',
      'SimSun',
      'Noto Serif CJK SC',
      'Source Han Serif SC',
      'serif',
    ],
    sans => const [
      'PingFang SC',
      'Microsoft YaHei',
      'Noto Sans CJK SC',
      'Source Han Sans SC',
      'sans-serif',
    ],
    mono => const ['Menlo', 'Consolas', 'Roboto Mono', 'monospace'],
  };
}

/// 小说阅读器偏好（全局）。
final class NovelReaderPreferences {
  const NovelReaderPreferences({
    this.mode = NovelReaderMode.scroll,
    this.fontSize = 18,
    this.lineHeight = 1.8,
    this.paragraphSpacing = 0.6,
    this.margin = 20,
    this.font = NovelFont.system,
    this.theme = NovelReaderTheme.light,
  });

  /// 还没有保存过设置时的偏好；安卓按画板 A1-23，iOS 按 ios.md §5.22。
  static NovelReaderPreferences initial({TargetPlatform? platform}) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.android => const NovelReaderPreferences(
          margin: 24,
          font: NovelFont.serif,
        ),
        TargetPlatform.iOS => const NovelReaderPreferences(
          fontSize: 19,
          lineHeight: 1.85,
          paragraphSpacing: 0.75,
          margin: 24,
          font: NovelFont.serif,
        ),
        _ => const NovelReaderPreferences(),
      };

  factory NovelReaderPreferences.fromJson(Map<String, dynamic> json) {
    double num_(String key, double fallback, double min, double max) =>
        ((json[key] as num?)?.toDouble() ?? fallback).clamp(min, max);
    return NovelReaderPreferences(
      mode:
          NovelReaderMode.values.asNameMap()[json['mode']] ??
          NovelReaderMode.scroll,
      fontSize: num_('fontSize', 18, minFontSize, maxFontSize),
      lineHeight: num_('lineHeight', 1.8, 1.2, 2.6),
      paragraphSpacing: num_('paragraphSpacing', 0.6, 0, 2),
      margin: num_('margin', 20, 4, 64),
      font: NovelFont.values.asNameMap()[json['font']] ?? NovelFont.system,
      theme:
          NovelReaderTheme.values.asNameMap()[json['theme']] ??
          NovelReaderTheme.light,
    );
  }

  static const minFontSize = 12.0;
  static const maxFontSize = 40.0;

  final NovelReaderMode mode;

  /// 正文字号（逻辑像素）。
  final double fontSize;

  /// 行高（字号的倍数）。
  final double lineHeight;

  /// 段落间距（字号的倍数）。
  final double paragraphSpacing;

  /// 左右页边距（逻辑像素）；上下边距按它推算。
  final double margin;
  final NovelFont font;
  final NovelReaderTheme theme;

  NovelReaderPreferences copyWith({
    NovelReaderMode? mode,
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? margin,
    NovelFont? font,
    NovelReaderTheme? theme,
  }) => NovelReaderPreferences(
    mode: mode ?? this.mode,
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    margin: margin ?? this.margin,
    font: font ?? this.font,
    theme: theme ?? this.theme,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'paragraphSpacing': paragraphSpacing,
    'margin': margin,
    'font': font.name,
    'theme': theme.name,
  };

  /// 影响排版（分页）的部分是否相同。
  bool sameLayout(NovelReaderPreferences o) =>
      o.fontSize == fontSize &&
      o.lineHeight == lineHeight &&
      o.paragraphSpacing == paragraphSpacing &&
      o.margin == margin &&
      o.font == font;

  @override
  bool operator ==(Object other) =>
      other is NovelReaderPreferences &&
      other.mode == mode &&
      other.theme == theme &&
      sameLayout(other);

  @override
  int get hashCode => Object.hash(
    mode,
    fontSize,
    lineHeight,
    paragraphSpacing,
    margin,
    font,
    theme,
  );
}

/// 偏好的持久化。
abstract interface class NovelReaderPreferencesStore {
  Future<NovelReaderPreferences> load();
  Future<void> save(NovelReaderPreferences preferences);
}

/// 内存实现（测试用）。
class MemoryNovelReaderPreferencesStore implements NovelReaderPreferencesStore {
  MemoryNovelReaderPreferencesStore([
    this.value = const NovelReaderPreferences(),
  ]);

  NovelReaderPreferences value;

  @override
  Future<NovelReaderPreferences> load() async => value;

  @override
  Future<void> save(NovelReaderPreferences preferences) async =>
      value = preferences;
}

/// 应用支持目录下的 `novel_reader.json`。读取失败时回落到默认值。
class FileNovelReaderPreferencesStore implements NovelReaderPreferencesStore {
  FileNovelReaderPreferencesStore([Future<File> Function()? file])
    : _file = file ?? _defaultFile;

  final Future<File> Function() _file;

  static Future<File> _defaultFile() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}novel_reader.json',
  );

  @override
  Future<NovelReaderPreferences> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return NovelReaderPreferences.initial();
      return NovelReaderPreferences.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return NovelReaderPreferences.initial();
    }
  }

  @override
  Future<void> save(NovelReaderPreferences preferences) async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(preferences.toJson()), flush: true);
    } on FileSystemException {
      // 偏好写入失败不影响阅读。
    }
  }
}

@Riverpod(keepAlive: true)
NovelReaderPreferencesStore novelReaderPreferencesStore(Ref ref) =>
    FileNovelReaderPreferencesStore();

/// 当前小说阅读器偏好；修改会立即生效并写入 [novelReaderPreferencesStoreProvider]。
@Riverpod(keepAlive: true)
class NovelReaderSettings extends _$NovelReaderSettings {
  @override
  Future<NovelReaderPreferences> build() =>
      ref.watch(novelReaderPreferencesStoreProvider).load();

  Future<void> change(
    NovelReaderPreferences Function(NovelReaderPreferences) apply,
  ) {
    final next = apply(state.value ?? const NovelReaderPreferences());
    state = AsyncData(next);
    return ref.read(novelReaderPreferencesStoreProvider).save(next);
  }
}
