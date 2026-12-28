import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/sources/manifest_file_picker.dart';
import 'package:tsumugi/l10n/generated/app_localizations.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/export/providers.dart';

import '../core/storage/test_database.dart';

/// 导出、选择文件要过一阵才取文字，这时创建它们的 provider 已自动释放，不能再经它的 `ref` 读。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = openTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialAppearanceProvider.overrideWithValue(
          const AppearancePreferences(language: AppLanguage.zhHant),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  for (final (name, read) in <(String, AppLocalizations Function() Function())>[
    ('导出任务', () => container.read(novelExporterProvider).l10n),
    (
      '保存导出文件',
      () => (container.read(exportSaverProvider) as FilePickerExportSaver).l10n,
    ),
    (
      '选择清单文件',
      () => (container.read(
        manifestFilePickerProvider,
      ) as PlatformManifestFilePicker).l10n,
    ),
  ]) {
    test('$name：provider 释放后仍能取到当前语言的文字', () async {
      final l10n = read();
      await container.pump();
      expect(l10n().cancel, lookupAppLocalizations(localeZhHant).cancel);
    });
  }
}
