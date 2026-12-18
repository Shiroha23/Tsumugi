import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/downloads/downloads_page.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/me/me_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/search/search_page.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../features/app_harness.dart';
import '../../sources/runtime/runtime_support.dart';

const _windowSize = Size(1280, 800);
const _sourceId = 'com.example.books';

LibraryItem _book(int index) => LibraryItem(
  sourceId: _sourceId,
  itemId: 'book-$index',
  title: 'Book $index',
  mediaType: MediaType.comic,
);

void _expectLayerEdges(
  WidgetTester tester, {
  required Finder page,
  required Finder firstContent,
  bool scrolls = true,
}) {
  final layer = tester
      .element(page)
      .findAncestorWidgetOfExactType<WindowLayer>();
  expect(layer, isNotNull);
  final layerRect = tester.getRect(find.byWidget(layer!));
  final scrollable = find.ancestor(
    of: firstContent,
    matching: find.byType(Scrollable),
  );
  expect(scrollable, findsOneWidget);
  expect(tester.getRect(scrollable).right, layerRect.right);
  expect(tester.getTopLeft(firstContent).dx, layerRect.left + 36);
  if (scrolls) {
    expect(
      tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
      greaterThan(0),
    );
  }
}

void main() {
  testWidgets('Fluent settings viewport reaches the WindowLayer edge', (
    tester,
  ) async {
    final app = AppHarness(FakeFactory(), style: AppPlatformStyle.fluent);
    await app.pump(tester, size: _windowSize);
    app.router.go(MeRoutes.root);
    await tester.pumpAndSettle();

    final firstRow = find.widgetWithText(AppListTile, '外观');
    _expectLayerEdges(
      tester,
      page: find.byType(MePage),
      firstContent: firstRow,
      scrolls: false,
    );
    expect(tester.getSize(firstRow).width, 900);
    await app.dispose(tester);
  });

  testWidgets('Fluent downloads viewport reaches the WindowLayer edge', (
    tester,
  ) async {
    final now = DateTime(2026);
    final items = [
      for (var i = 0; i < 24; i++)
        DownloadItem(
          item: _book(i),
          detail: null,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.fluent,
      overrides: [
        downloadItemsProvider.overrideWith((ref) => Stream.value(items)),
        allDownloadUnitsProvider.overrideWith((ref) => Stream.value([])),
        downloadTotalBytesProvider.overrideWith((ref) async => 0),
        downloadFreeBytesProvider.overrideWith((ref) async => 1024),
      ],
    );
    await app.pump(tester, size: _windowSize);
    app.router.go(MeRoutes.downloads);
    await tester.pumpAndSettle();

    final firstRow = find.widgetWithText(FluentCardRow, 'Book 0');
    _expectLayerEdges(
      tester,
      page: find.byType(DownloadsPage),
      firstContent: firstRow,
    );
    expect(tester.getSize(firstRow).width, 900);
    final usage = find.byType(DownloadUsageTile);
    expect(tester.getSize(usage).width, 900);
    expect(tester.getTopLeft(usage).dx, tester.getTopLeft(firstRow).dx);
    await app.dispose(tester);
  });

  testWidgets('Fluent library viewport reaches the WindowLayer edge', (
    tester,
  ) async {
    final now = DateTime(2026);
    final entries = [
      for (var i = 0; i < 48; i++)
        LibraryEntry(item: _book(i), addedAt: now, updatedAt: now),
    ];
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.fluent,
      overrides: [
        libraryEntriesProvider().overrideWith((ref) => Stream.value(entries)),
        recentHistoryProvider(limit: 10)
            .overrideWith((ref) => Stream.value([])),
      ],
    );
    await app.pump(tester, size: _windowSize);
    app.router.go(Routes.library);
    await tester.pumpAndSettle();

    _expectLayerEdges(
      tester,
      page: find.byType(LibraryPage),
      firstContent: find.byKey(const ValueKey('shelf-$_sourceId-book-0')),
    );
    await app.dispose(tester);
  });

  testWidgets('Fluent search results viewport reaches the WindowLayer edge', (
    tester,
  ) async {
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onSearch: (_, _) async => const PageResult(
            items: [SearchItem(id: '/book', title: 'Search result')],
            hasMore: false,
          ),
        ),
      ),
      style: AppPlatformStyle.fluent,
    );
    await app.install(tester, [
      for (var i = 0; i < 6; i++)
        fakeManifestJson('com.example.source$i', name: 'Source $i'),
    ]);
    await app.pump(tester, size: _windowSize);
    app.router.go(SearchRoutes.location('book'));
    await tester.pumpAndSettle();

    final firstGroup = find.byType(FluentSectionHeading).first;
    expect(find.text('Search result'), findsWidgets);
    _expectLayerEdges(
      tester,
      page: find.byType(SearchPage),
      firstContent: firstGroup,
    );
    await app.dispose(tester);
  });
}
