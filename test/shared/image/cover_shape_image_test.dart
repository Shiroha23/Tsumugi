import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/shared/image/image_providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/theme/app_tokens.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/skeleton.dart';
import 'package:tsumugi/sources/model/cover_shape.dart';

import 'cover_shape_support.dart';

const _source = 'com.example.comic';

void main() {
  late SizedImageLoader loader;
  setUp(() => loader = SizedImageLoader());
  tearDown(
    () => PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages(),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    AppPlatformStyle style = AppPlatformStyle.fluent,
  }) {
    final home = Center(
      child: Material(type: MaterialType.transparency, child: child),
    );
    return tester.pumpWidget(
      ProviderScope(
        overrides: [sourceImageLoaderProvider.overrideWithValue(loader)],
        child: AppPlatformStyleScope(
          style: style,
          child: style == AppPlatformStyle.fluent
              ? f.FluentApp(home: home)
              : MaterialApp(home: home),
        ),
      ),
    );
  }

  RawImage raw(WidgetTester tester) => tester.widget(find.byType(RawImage));
  Color? cellColor(WidgetTester tester) => tester
      .widget<Container>(
        find.descendant(
          of: find.byType(CoverImage),
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.foregroundDecoration != null,
          ),
        ),
      )
      .color;

  for (final (size, imageShape) in [
    ('300x400', CoverShape.portrait),
    ('400x400', CoverShape.square),
    ('640x360', CoverShape.landscape),
  ]) {
    for (final cell in CoverShape.values) {
      testWidgets('${imageShape.name} 图片在 ${cell.name} 格子里首帧就按类别取 fit', (
        tester,
      ) async {
        await pump(
          tester,
          CoverImage(
            sourceId: _source,
            url: coverUrl(size),
            blurFill: false,
            width: 120,
            aspectRatio: cell.aspectRatio,
          ),
        );
        final rect = tester.getRect(find.byType(CoverImage));
        // 逐帧推进，第一次出现图片的那一帧就必须是最终的 fit。
        for (
          var i = 0;
          i < 200 && find.byType(SkeletonBox).evaluate().isNotEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        final same = imageShape == cell;
        expect(find.byType(SkeletonBox), findsNothing);
        expect(raw(tester).fit, same ? BoxFit.cover : BoxFit.contain);
        expect(raw(tester).alignment, Alignment.center);
        expect(tester.getRect(find.byType(RawImage)), rect);
        expect(rect.size, Size(120, 120 / cell.aspectRatio));
        expect(
          cellColor(tester),
          same
              ? isNull
              : f.FluentTheme.of(tester.element(find.byType(CoverImage)))
                    .resources
                    .subtleFillColorSecondary,
        );
        expect(loader.loads, 1);
      });
    }
  }

  testWidgets('完整显示时空处的底色：Android 为 card，iOS 为 tertiarySystemFill', (
    tester,
  ) async {
    for (final style in [
      AppPlatformStyle.material,
      AppPlatformStyle.cupertino,
    ]) {
      await pump(
        tester,
        CoverImage(
          sourceId: _source,
          url: coverUrl('640x360'),
          width: 90,
          blurFill: false,
        ),
        style: style,
      );
      await decodeImages(tester);
      expect(raw(tester).fit, BoxFit.contain);
      expect(
        cellColor(tester),
        style == AppPlatformStyle.material
            ? AppColors.of(tester.element(find.byType(CoverImage))).card
            : CupertinoColors.tertiarySystemFill.resolveFrom(
                tester.element(find.byType(CoverImage)),
              ),
      );
    }
  });

  testWidgets('完整显示时只有格子有圆角', (tester) async {
    Widget cover(String size) => CoverImage(
      sourceId: _source,
      url: coverUrl(size),
      blurFill: false,
      width: 160,
      borderRadius: BorderRadius.circular(8),
    );
    List<BorderRadiusGeometry> clips() => [
      for (final clip in tester.widgetList<ClipRRect>(
        find.descendant(
          of: find.byType(CoverImage),
          matching: find.byType(ClipRRect),
        ),
      ))
        clip.borderRadius,
    ];
    await pump(tester, cover('640x360'));
    await decodeImages(tester);
    expect(clips(), [BorderRadius.circular(8)]);
    await pump(tester, cover('300x400'));
    await decodeImages(tester);
    expect(clips(), [BorderRadius.circular(4), BorderRadius.circular(8)]);
  });

  testWidgets('内存缓存里的图片第一帧就显示且比例正确', (tester) async {
    await pump(
      tester,
      CoverImage(
        sourceId: _source,
        url: coverUrl('640x360'),
        width: 90,
        blurFill: false,
      ),
    );
    await decodeImages(tester);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      CoverImage(
        sourceId: _source,
        url: coverUrl('640x360'),
        width: 90,
        blurFill: false,
      ),
    );
    expect(find.byType(SkeletonBox), findsNothing);
    expect(raw(tester).fit, BoxFit.contain);
    expect(loader.loads, 1);
  });

  testWidgets('换图后按新图片的比例显示', (tester) async {
    for (final (size, fit) in [
      ('300x400', BoxFit.cover),
      ('640x360', BoxFit.contain),
      ('300x420', BoxFit.cover),
    ]) {
      await pump(
        tester,
        CoverImage(
          sourceId: _source,
          url: coverUrl(size),
          width: 90,
          blurFill: false,
        ),
      );
      await decodeImages(tester);
      expect(raw(tester).fit, fit, reason: size);
    }
    expect(loader.loads, 3);
  });

  testWidgets('失败后重试成功，仍按图片比例完整显示', (tester) async {
    loader.fail = true;
    await pump(
      tester,
      CoverImage(
        sourceId: _source,
        url: coverUrl('640x360'),
        width: 90,
        blurFill: false,
      ),
    );
    await decodeImages(tester);
    expect(find.byType(ImageErrorPlaceholder), findsOneWidget);
    loader.fail = false;
    await tester.tap(find.byType(ImageErrorPlaceholder));
    await tester.pump();
    await decodeImages(tester);
    expect(find.byType(ImageErrorPlaceholder), findsNothing);
    expect(raw(tester).fit, BoxFit.contain);
    // 封面与图片共用一次下载：失败一次、重试一次。
    expect(loader.loads, 2);
  });

  testWidgets('expand 按竖版格子判断，alwaysFill 始终铺满', (tester) async {
    Widget cell({required bool fill}) => SizedBox(
      width: 200,
      height: 100,
      child: CoverImage(
        sourceId: _source,
        url: coverUrl('640x360'),
        blurFill: false,
        expand: true,
        alwaysFill: fill,
      ),
    );
    await pump(tester, cell(fill: false));
    await decodeImages(tester);
    expect(raw(tester).fit, BoxFit.contain);
    await pump(tester, cell(fill: true));
    await tester.pump();
    expect(raw(tester).fit, BoxFit.cover);
  });

  testWidgets('blurFill：完整显示时空处是模糊的同一张图，方图不加', (tester) async {
    Widget cell(String size) => CoverImage(
      sourceId: _source,
      url: coverUrl(size),
      width: 56,
      aspectRatio: 1,
    );
    final blur = find.byType(ImageFiltered);
    for (final size in ['300x400', '640x360']) {
      await pump(tester, cell(size), style: AppPlatformStyle.material);
      await decodeImages(tester);
      expect(tester.getSize(find.byType(CoverImage)), const Size.square(56));
      expect(blur, findsOneWidget);
      final images = tester.widgetList<RawImage>(find.byType(RawImage));
      expect(images.map((i) => i.fit), [BoxFit.cover, BoxFit.contain]);
    }
    expect(loader.loads, 2);
    await pump(tester, cell('400x400'), style: AppPlatformStyle.material);
    await decodeImages(tester);
    expect(blur, findsNothing);
    expect(raw(tester).fit, BoxFit.cover);
  });

  testWidgets('sizeOf 在 IntrinsicHeight 里随图片取尺寸，超出限值时完整显示', (tester) async {
    final ratios = <double?>[];
    Widget cover(String size) => IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoverImage(
            sourceId: _source,
            url: coverUrl(size),
            blurFill: false,
            sizeOf: (ratio) {
              ratios.add(ratio);
              final limited = (ratio ?? 1).clamp(.5, 2.4);
              return Size(120, (120 / limited).roundToDouble());
            },
          ),
        ],
      ),
    );
    await pump(tester, cover('640x360'));
    expect(ratios.toSet(), {null});
    expect(tester.getSize(find.byType(CoverImage)), const Size(120, 120));
    await decodeImages(tester);
    expect(tester.getSize(find.byType(CoverImage)), const Size(120, 68));
    expect(raw(tester).fit, BoxFit.cover);
    await pump(tester, cover('800x100'));
    await decodeImages(tester);
    expect(tester.getSize(find.byType(CoverImage)), const Size(120, 50));
    expect(raw(tester).fit, BoxFit.contain);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cachedImageAspectRatio 只读内存缓存', (tester) async {
    final provider = loader.provider(_source, coverUrl('640x360'));
    expect(cachedImageAspectRatio(provider), isNull);
    expect(loader.loads, 0);
    await pump(
      tester,
      CoverImage(sourceId: _source, url: coverUrl('640x360'), width: 90),
    );
    expect(cachedImageAspectRatio(provider), isNull);
    await decodeImages(tester);
    expect(cachedImageAspectRatio(provider), closeTo(16 / 9, 1e-9));
    expect(loader.loads, 1);
  });
}
