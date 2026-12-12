import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/image/image_cache.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/session/source_sessions.dart';

import '../test/core/storage/test_database.dart';
import '../test/sources/runtime/runtime_support.dart';
import 'test_mock.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS 页面浅色与深色截图', (tester) async {
    final server = await TestMock.start(nativeAppleControls: true);
    addTearDown(server.close);
    final db = openTestDatabase();
    addTearDown(db.close);

    final registry = SourceRegistry(db);
    for (final name in ['mock_comic_declarative', 'mock_novel_declarative']) {
      await registry.importText(await server.fixture('sources/$name.json'));
    }
    final library = LibraryRepository(db);
    final titles = ['星之栖处', '山城小札', '云端邮局'];
    for (final (index, title) in titles.indexed) {
      final number = index + 1;
      final item = LibraryItem(
        sourceId: 'com.example.mock.comic.declarative',
        itemId: '/comic/book/$number',
        title: title,
        mediaType: MediaType.comic,
        cover: 'http://img.example.com/covers/$number.png',
      );
      await library.add(item);
      if (index == 0) {
        await HistoryRepository(db).recordProgress(
          item,
          unitId: '/comic/chapter/1/1',
          unitTitle: '第 1 话',
          page: 1,
          pageCount: 3,
        );
      }
    }

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sessionPersistenceProvider.overrideWithValue(null),
        appearancePreferencesStoreProvider.overrideWithValue(
          MemoryAppearancePreferencesStore(),
        ),
        explorePreferencesStoreProvider.overrideWithValue(
          MemoryExplorePreferencesStore(),
        ),
        sourceFactoriesProvider.overrideWith(
          (ref) => adapterFactories(
            server.adapter,
            session: ref.read(sourceSessionsProvider).of,
          ),
        ),
        imageHttpClientsProvider.overrideWith((ref) {
          final clients = RegistryImageHttpClients(
            ref.watch(sourceRegistryProvider),
            clientFor: (manifest) => DioSourceHttpClient(
              networkConfigFromManifest(manifest),
              adapter: server.adapter(),
              session: ref.read(sourceSessionsProvider).of(manifest.id),
            ),
          );
          ref.onDispose(clients.dispose);
          return clients;
        }),
        diskImageCacheProvider.overrideWithValue(const NoDiskImageCache()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TsumugiApp(),
      ),
    );

    const pages = [
      ('/library', 'library', '星之栖处'),
      ('/sources', 'sources', 'Mock 漫画（声明式）'),
      ('/me', 'me', 'WebDAV 同步'),
      ('/me/appearance', 'appearance', '强调色'),
      ('/sources/manage', 'sources-manage', 'Mock 小说（声明式）'),
    ];
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      await container
          .read(appearanceSettingsProvider.notifier)
          .setThemeMode(mode);
      for (final (path, name, expectedText) in pages) {
        container.read(routerProvider).go(path);
        final ready = find.text(expectedText);
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        do {
          await tester.pump(const Duration(milliseconds: 100));
          if (DateTime.now().isAfter(deadline)) fail('页面未就绪：$path');
        } while (ready.evaluate().isEmpty);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
        await binding.takeScreenshot('$name-${mode.name}');
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isIOS);
}
