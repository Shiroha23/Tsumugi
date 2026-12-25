// 带示例数据的完整应用，当作普通应用启动，由 tool/ci/ios_native_controls_probe.py 从外部点按、
// 截图、读无障碍树，核对 iOS 26 的系统控件与旧系统的回退（docs/design/ios.md §3、§4.7、§8）。
//
// 不能写成集成测试：测试绑定不把 Flutter 的语义树交给系统
// （TestWidgetsFlutterBinding.updateSemantics 是空实现），手势也到不了原生视图。
// 本文件不在 lib/ 里，不会进入发布产物。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/app_structure.dart' show BannerItem;
import 'package:tsumugi/sources/source.dart';

import '../../test/features/app_harness.dart';
import '../../test/fixtures/sources/screenshot_source.dart';
import '../../test/sources/runtime/runtime_support.dart';

const _source = 'com.example.comic';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const results = [
    SearchItem(id: '1', title: '星之栖处'),
    SearchItem(id: '2', title: '星空列车'),
    SearchItem(id: '3', title: '星海拾光'),
  ];
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onSearch: (_, _) async =>
            const PageResult(items: results, hasMore: false),
        onAppData: (request) async => request.output == AppDataOutput.banners
            ? AppBannersResult([
                BannerItem(
                  image: 'https://example.com/banner.png',
                  title: '星之栖处 · 新章上线',
                ),
              ])
            : AppSearchItemsResult(results, false),
        onDetail: (id) async => Detail(
          id: id,
          title: '星之栖处',
          author: '示例作者',
          units: [
            for (var i = 1; i <= 16; i++) Unit(id: 'c$i', title: '第 $i 话'),
          ],
        ),
      ),
    ),
    style: AppPlatformStyle.cupertino,
  );
  await app.registry.importText(screenshotSource(_source, fluent: true));
  final library = LibraryRepository(app.db);
  // 够多才能滚动，列表从标签栏下面经过。
  for (var i = 24; i >= 1; i--) {
    await library.add(
      LibraryItem(
        sourceId: _source,
        itemId: '$i',
        title: '示例作品 $i',
        mediaType: MediaType.comic,
      ),
    );
  }
  await HistoryRepository(app.db).recordProgress(
    const LibraryItem(
      sourceId: _source,
      itemId: '1',
      title: '示例作品 1',
      mediaType: MediaType.comic,
    ),
    unitId: 'c12',
    unitTitle: '第 12 话',
    page: 8,
    pageCount: 20,
  );
  runApp(
    UncontrolledProviderScope(
      container: app.container,
      child: const TsumugiApp(),
    ),
  );
}
