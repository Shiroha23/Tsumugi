import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';

void main() {
  final defaults = AppearancePreferences(
    followSystemAccent: defaultTargetPlatform == TargetPlatform.android,
  );
  const custom = AppearancePreferences(
    themeMode: ThemeMode.dark,
    accent: AccentColor.teal,
    followSystemAccent: true,
  );

  test('appearance preferences round-trip through JSON', () {
    final json =
        jsonDecode(jsonEncode(custom.toJson())) as Map<String, dynamic>;
    expect(json, {
      'themeMode': 'dark',
      'accent': 'teal',
      'followSystemAccent': true,
      'language': 'system',
    });
    expect(AppearancePreferences.fromJson(json), custom);
  });

  test('unknown values fall back independently', () {
    expect(AppearancePreferences.fromJson({}), defaults);
    expect(
      AppearancePreferences.fromJson({'themeMode': 'future', 'accent': 'teal'}),
      defaults.copyWith(accent: AccentColor.teal),
    );
    expect(
      AppearancePreferences.fromJson({'themeMode': 'dark', 'accent': 'future'}),
      defaults.copyWith(themeMode: ThemeMode.dark),
    );
  });

  group('FileAppearancePreferencesStore', () {
    late File file;
    late FileAppearancePreferencesStore store;

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('tsumugi-appearance-');
      addTearDown(() => dir.delete(recursive: true));
      file = File.fromUri(dir.uri.resolve('settings/appearance.json'));
      store = FileAppearancePreferencesStore(() async => file);
    });

    test('saves and loads settings from disk', () async {
      await store.save(defaults);
      await store.save(custom);
      final reopenedStore = FileAppearancePreferencesStore(() async => file);
      expect(await reopenedStore.load(), custom);
    });

    test('returns defaults for a missing file', () async {
      expect(await store.load(), defaults);
    });

    test('loads older files with platform default', () async {
      await file.create(recursive: true);
      await file.writeAsString('{"themeMode":"dark","accent":"teal"}');
      expect(
        await store.load(),
        defaults.copyWith(themeMode: ThemeMode.dark, accent: AccentColor.teal),
      );
    });

    test('returns defaults for a corrupt file', () async {
      await file.create(recursive: true);
      await file.writeAsString('{broken JSON');
      expect(await store.load(), defaults);
    });
  });

  test('change updates the notifier state and persists it', () async {
    final store = MemoryAppearancePreferencesStore();
    final container = ProviderContainer.test(
      overrides: [appearancePreferencesStoreProvider.overrideWithValue(store)],
    );
    final saved = container
        .read(appearanceSettingsProvider.notifier)
        .change(
          (current) => current.copyWith(
            themeMode: ThemeMode.dark,
            accent: AccentColor.teal,
            followSystemAccent: true,
          ),
        );
    expect(container.read(appearanceSettingsProvider), custom);
    await saved;
    expect(await store.load(), custom);
  });

  test('initialAppearanceProvider supplies the initial notifier state', () {
    final container = ProviderContainer.test(
      overrides: [initialAppearanceProvider.overrideWithValue(custom)],
    );
    expect(container.read(appearanceSettingsProvider), custom);
  });
}
