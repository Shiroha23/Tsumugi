// 核对 iOS 界面用的示例应用：main.dart（普通应用，从外部点按）与
// ../ios_screens_test.dart（集成测试，在应用内点按）共用。不在 lib/ 里，不会进入发布产物。
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/app.dart';
import 'package:tsumugi/shared/history/history_repository.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image_loader.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/library/library_repository.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/app_structure.dart' show BannerItem;
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/source.dart';

import '../../test/features/app_harness.dart';
import '../../test/fixtures/sources/screenshot_source.dart';
import '../../test/sources/runtime/runtime_support.dart';

const sampleSourceId = 'com.example.comic';

/// [covers] 为 true 时收藏都有封面（程序画的渐变色），否则显示占位。
Future<AppHarness> createSampleApp({bool covers = false}) async {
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
    overrides: [
      if (covers)
        sourceImageLoaderProvider.overrideWithValue(_GradientImageLoader()),
    ],
  );
  await app.registry.importText(screenshotSource(sampleSourceId, fluent: true));
  LibraryItem item(int i) => LibraryItem(
    sourceId: sampleSourceId,
    itemId: '$i',
    title: '示例作品 $i',
    cover: covers ? 'https://example.com/cover/$i.bmp' : null,
    mediaType: MediaType.comic,
  );
  final library = LibraryRepository(app.db);
  // 够多才能滚动，列表从标签栏下面经过。
  for (var i = 24; i >= 1; i--) {
    await library.add(item(i));
  }
  await HistoryRepository(app.db).recordProgress(
    item(1),
    unitId: 'c12',
    unitTitle: '第 12 话',
    page: 8,
    pageCount: 20,
  );
  return app;
}

Widget sampleAppWidget(AppHarness app) => UncontrolledProviderScope(
  container: app.container,
  child: const TsumugiApp(),
);

/// 不联网：按地址画一张 3:4 的渐变图，每个地址颜色不同。
class _GradientImageLoader extends SourceImageLoader {
  _GradientImageLoader()
    : super(httpClientFor: (_) => throw StateError('示例应用不联网'));

  @override
  Future<Uint8List> load(
    String sourceId,
    ImageRef ref, {
    void Function(ImageLoadProgress)? onProgress,
  }) async {
    final number = int.tryParse(
      RegExp(r'(\d+)\.bmp').firstMatch(ref.url)?[1] ?? '',
    );
    return _gradient(((number ?? 0) * 47) % 360);
  }
}

Uint8List _gradient(int hue) {
  const width = 300, height = 400, offset = 54;
  const length = width * 3 * height;
  final data = ByteData(offset + length)
    ..setUint16(0, 0x424d)
    ..setUint32(2, offset + length, Endian.little)
    ..setUint32(10, offset, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little);
  final bytes = data.buffer.asUint8List();
  for (var y = 0; y < height; y++) {
    final color = HSVColor.fromAHSV(
      1,
      hue.toDouble(),
      .55,
      .35 + .6 * y / height,
    ).toColor();
    final bgr = [
      (color.b * 255).round(),
      (color.g * 255).round(),
      (color.r * 255).round(),
    ];
    for (var x = 0; x < width; x++) {
      bytes.setAll(offset + (y * width + x) * 3, bgr);
    }
  }
  return bytes;
}
