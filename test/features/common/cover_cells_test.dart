// 源应用之外，列表与卡片里的小封面都是竖版格子，横版与方形图片完整显示、空处模糊。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/search/search_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../app/android_test_host.dart' show shot;
import '../../shared/image/cover_shape_support.dart';
import '../../shot_fonts.dart';
import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';
import '../video/video_page_app.dart';

const _source = 'com.example.comic';
const _covers = ['640x360', '400x400', '300x400'];

void main() {
  setUpAll(loadShotFonts);
  tearDown(
    () => PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages(),
  );

  for (final (style, size) in const [
    (AppPlatformStyle.material, Size(390, 844)),
    (AppPlatformStyle.cupertino, Size(390, 844)),
    (AppPlatformStyle.fluent, Size(1280, 800)),
  ]) {
    testWidgets('${style.name} 的小封面尺寸，空处模糊', (tester) async {
      final now = DateTime(2026, 12, 16, 9, 5);
      final loader = SizedImageLoader(patterned: true);
      final library = [
        for (final (i, cover) in _covers.indexed)
          LibraryItem(
            sourceId: _source,
            itemId: '$i',
            title: '虚构作品 $i',
            cover: coverUrl(cover),
            mediaType: MediaType.comic,
          ),
      ];
      final app = AppHarness(
        FakeFactory(
          (m) => FakeSource(
            m,
            onSearch: (_, _) async => PageResult(
              items: [
                for (final item in library)
                  SearchItem(
                    id: item.itemId,
                    title: item.title,
                    cover: item.cover,
                  ),
              ],
              hasMore: false,
            ),
          ),
        ),
        style: style,
        overrides: [
          sourceImageLoaderProvider.overrideWithValue(loader),
          downloadItemsProvider.overrideWith(
            (ref) => Stream.value([
              for (final item in library)
                DownloadItem(
                  item: item,
                  detail: null,
                  createdAt: now,
                  updatedAt: now,
                ),
            ]),
          ),
          allDownloadUnitsProvider.overrideWith(
            (ref) => Stream.value([
              for (final item in library)
                DownloadUnit(
                  sourceId: _source,
                  itemId: item.itemId,
                  unitId: 'c1',
                  title: '第一话',
                  groupName: '',
                  index: 0,
                  status: DownloadStatus.done,
                  completedFiles: 2,
                  totalFiles: 2,
                  bytes: 1024,
                  errorCode: null,
                  queueOrder: 0,
                  updatedAt: now,
                ),
            ]),
          ),
          downloadTotalBytesProvider.overrideWith((ref) async => 1024),
          downloadFreeBytesProvider.overrideWith((ref) async => 3072),
        ],
      );
      await app.install(tester, [fakeManifestJson(_source, name: '虚构源')]);
      await tester.runAsync(() async {
        for (final item in library) {
          await app.container.read(libraryRepositoryProvider).add(item);
          await app.container
              .read(historyRepositoryProvider)
              .recordProgress(item, unitId: 'c1', unitTitle: '第一话');
        }
      });
      // 先放进内存缓存：打开页面时没有骨架动画，才能等到界面静止。
      for (final cover in _covers) {
        loader
            .provider(_source, coverUrl(cover))
            .resolve(ImageConfiguration.empty)
            .addListener(ImageStreamListener((_, _) {}));
      }
      await decodeImages(tester);
      await app.pump(
        tester,
        size: size,
        app: styledVideoApp(style, Brightness.light, 1),
      );

      Future<void> check(String name, Finder within, Size expected) async {
        // 图片在真实异步里解码，骨架动画期间不能等界面静止。
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 200));
          await decodeImages(tester);
        }
        await tester.pumpAndSettle();
        final covers = find.descendant(
          of: within,
          matching: find.byType(CoverImage),
        );
        expect(covers, findsWidgets, reason: name);
        for (final element in covers.evaluate()) {
          expect(element.size, expected, reason: name);
        }
        expect(find.byKey(const ValueKey('cover-blur')), findsWidgets);
        await shot(
          tester,
          find.byKey(videoShotBoundary),
          'cells-${style.name}-$name',
        );
      }

      final list = style == AppPlatformStyle.fluent
          ? const Size.square(48)
          : const Size.square(56);
      await check(
        'library',
        find.byWidgetPredicate(
          (w) => switch (w.key) {
            ValueKey<String>(:final value) => value.startsWith('continue-'),
            _ => false,
          },
        ),
        style == AppPlatformStyle.material
            ? const Size(48, 64)
            : const Size.square(56),
      );
      app.router.go(MeRoutes.history);
      await check('history', find.byType(Scaffold), list);
      app.router.go(MeRoutes.downloads);
      await check('downloads', find.byType(Scaffold), list);
      app.router.go(SearchRoutes.location('虚构'));
      await check(
        'search',
        find.byKey(const ValueKey('search-shelf')),
        style == AppPlatformStyle.material
            ? Size(40, 40 / 3 * 4)
            : const Size.square(56),
      );
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });
  }
}
