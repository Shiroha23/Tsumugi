import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/comic/reader/comic_reader_page.dart';
import 'package:tsumugi/features/comic/reader/reader_preferences.dart';
import 'package:tsumugi/features/comic/reader/reader_route.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_page.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _source = 'com.example.stories';
const _item = 'https://example.com/作品/7?q=%25';
const _title = '砂糖城的纸船';
const _unit = '卷/一?x=%';
const _unitTitle = '纸船启程';
const _detail = Detail(
  id: _item,
  title: _title,
  units: [Unit(id: _unit, title: _unitTitle)],
);
String _detailLocation(MediaType type) => switch (type) {
  MediaType.comic => ComicRoutes.detail(_source, _item),
  MediaType.novel => NovelRoutes.detail(_source, _item),
  _ => throw ArgumentError(type),
};

String _readerLocation(MediaType type) => switch (type) {
  MediaType.comic => comicReaderLocation(_source, _item, _unit),
  MediaType.novel => NovelRoutes.reader(_source, _item, _unit),
  _ => throw ArgumentError(type),
};

Future<AppHarness> _open(
  WidgetTester tester,
  MediaType type, {
  AppPlatformStyle style = AppPlatformStyle.fluent,
  String origin = MeRoutes.history,
  bool nativeCaption = false,
}) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onDetail: (_) async => _detail,
        onContent: (_) async => switch (type) {
          MediaType.comic => ComicContent(
            images: [
              for (var i = 0; i < 10; i++)
                ImageRef(url: 'https://example.com/page$i.png'),
            ],
          ),
          MediaType.novel => NovelContent(
            text: List.filled(80, '纸船绕过了七扇门，继续沿着月光漂流。' * 5).join('\n'),
          ),
          _ => throw ArgumentError(type),
        },
      ),
    ),
    style: style,
    readerPreferences: MemoryReaderPreferencesStore(
      const ReaderPreferences(mode: ReaderMode.leftToRight),
    ),
  );
  await app.install(tester, [fakeManifestJson(_source, type: type)]);
  await tester.runAsync(() async {
    final item = LibraryItem(
      sourceId: _source,
      itemId: _item,
      title: _title,
      mediaType: type,
    );
    await app.container.read(libraryRepositoryProvider).add(item);
    await app.container
        .read(historyRepositoryProvider)
        .recordProgress(
          item,
          unitId: _unit,
          unitTitle: _unitTitle,
          page: type == MediaType.comic ? 2 : null,
          pageCount: type == MediaType.comic ? 10 : null,
          position: type == MediaType.novel ? 120 : null,
        );
  });
  if (nativeCaption) {
    const channel = MethodChannel('tsumugi/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'backdrop' ? 'mica' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
  await app.pump(
    tester,
    size: const Size(900, 750),
    app: nativeCaption
        ? f.FluentApp.router(
            routerConfig: app.router,
            builder: (_, child) => ScaffoldMessenger(
              child: WindowFrame(router: app.router, child: child!),
            ),
          )
        : null,
  );
  app.router.go(origin);
  await tester.pumpAndSettle();
  return app;
}

Future<ItemProgress?> _saved(WidgetTester tester, AppHarness app) =>
    tester.runAsync<ItemProgress?>(
      () => app.container
          .read(historyRepositoryProvider)
          .latestProgress(_source, _item),
    );

Finder get _detailButton => find.widgetWithText(WindowCaptionButton, '详情');

void main() {
  for (final (type, menu, menuItem) in [(MediaType.comic, '翻页方式', '自动进入下一章')]) {
    testWidgets('$menu 菜单保留标题，点详情先关闭菜单', (tester) async {
      final app = await _open(tester, type, nativeCaption: true);
      try {
        await tester.tap(find.text(_title));
        await tester.pumpAndSettle();
        final title = find.text('$_title · $_unitTitle');
        final captionDetail = find
            .widgetWithText(WindowCaptionButton, '详情')
            .hitTestable();
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(captionDetail).dy, 0);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(395, 250));
        addTearDown(mouse.removePointer);
        await mouse.moveTo(const Offset(400, 250));
        await tester.pumpAndSettle();
        final menuPosition = tester.getCenter(findTooltip(menu));
        await mouse.moveTo(menuPosition);
        await mouse.down(menuPosition);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(find.text(menuItem), findsOneWidget);
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(captionDetail).dy, 0);

        await tester.tap(captionDetail);
        await tester.pumpAndSettle();
        expect(find.text(menuItem), findsNothing);
        expect(
          app.router.state.uri.path,
          Uri.parse(_readerLocation(type)).path,
        );

        await tester.tap(captionDetail);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.toString(), _detailLocation(type));
      } finally {
        await app.dispose(tester);
        await tester.pump(const Duration(seconds: 1));
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('不可轻触关闭的对话框拦截标题栏详情动作', (tester) async {
    final app = await _open(tester, MediaType.novel, nativeCaption: true);
    try {
      await tester.tap(find.text(_title));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(NovelReaderPage));
      final navigator = Navigator.of(context);
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: Text('等待确认')),
      ).ignore();
      await tester.pumpAndSettle();
      expect(find.text('$_title · $_unitTitle'), findsOneWidget);
      await tester.tap(_detailButton);
      await tester.pumpAndSettle();
      expect(find.text('等待确认'), findsOneWidget);
      expect(find.byType(NovelReaderPage), findsOneWidget);

      navigator.pop();
      await tester.pumpAndSettle();
      await tester.tap(_detailButton);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.novel));
    } finally {
      await app.dispose(tester);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final type in [MediaType.comic, MediaType.novel]) {
    for (final origin in [MeRoutes.history, Routes.library]) {
      testWidgets('${type.name} 从 $origin 续看使用记录位置', (tester) async {
        final nativeCaption = origin == Routes.library;
        final app = await _open(
          tester,
          type,
          origin: origin,
          nativeCaption: nativeCaption,
        );
        try {
          final card = origin == Routes.library
              ? find.text(_title).first
              : find.text(_title);
          await tester.tap(card);
          await tester.pumpAndSettle();
          expect(
            app.router.state.uri.path,
            Uri.parse(_readerLocation(type)).path,
          );
          switch (type) {
            case MediaType.comic:
              final page = tester.widget<ComicReaderPage>(
                find.byType(ComicReaderPage),
              );
              expect(
                (page.itemId, page.unitId, page.initialPage),
                (_item, _unit, 2),
              );
            case MediaType.novel:
              final page = tester.widget<NovelReaderPage>(
                find.byType(NovelReaderPage),
              );
              expect(
                (page.itemId, page.unitId, page.initialPosition),
                (_item, _unit, 120),
              );
            case MediaType.video:
            case MediaType.music:
              fail('测试媒体类型有误');
          }
          if (nativeCaption) {
            final rect = tester.getRect(_detailButton);
            expect((rect.top, rect.height), (0, 32));
            await tester.tap(_detailButton);
            await tester.pumpAndSettle();
            expect(app.router.state.uri.toString(), _detailLocation(type));
            app.router.pop();
            await tester.pumpAndSettle();
            expect(app.router.state.uri.path, Routes.library);
          }
        } finally {
          await app.dispose(tester);
          // 播放器的诊断日志延迟一秒。
          await tester.pump(const Duration(seconds: 1));
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }

    testWidgets('${type.name} 旧标题行详情按来源替换或返回', (tester) async {
      final app = await _open(tester, type);
      try {
        await tester.tap(find.text(_title));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(400, 750);
        await tester.pumpAndSettle();
        expect(tester.getSize(_detailButton).height, 32);
        expect(tester.getRect(_detailButton).right, lessThanOrEqualTo(400));
        if (type == MediaType.novel) {
          expect(
            tester.getRect(find.text('Aa 阅读设置')).left,
            greaterThan(tester.getRect(_detailButton).right),
          );
        }
        expect(tester.takeException(), isNull);

        switch (type) {
          case MediaType.comic:
            tester
                .widget<PageView>(find.byType(PageView))
                .controller!
                .jumpToPage(4);
          case MediaType.novel:
            final scroll = find.descendant(
              of: find.byType(NovelReaderPage),
              matching: find.byType(SingleChildScrollView),
            );
            tester
                .widget<SingleChildScrollView>(scroll.first)
                .controller!
                .jumpTo(900);
          case MediaType.video:
          case MediaType.music:
            fail('测试媒体类型有误');
        }
        await tester.pump();
        await tester.tap(_detailButton);
        await tester.tap(_detailButton);
        await tester.pump();
        final saved = await _saved(tester, app);
        switch (type) {
          case MediaType.comic:
            expect(saved?.page, 4);
          case MediaType.novel:
            expect(saved?.position, greaterThan(120));
          case MediaType.video:
          case MediaType.music:
            fail('测试媒体类型有误');
        }
        await tester.pumpAndSettle();
        expect(app.router.state.uri.toString(), _detailLocation(type));
        app.router.pop();
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, MeRoutes.history);

        app.router.push(_detailLocation(type));
        await tester.pumpAndSettle();
        final originalKey =
            app.router.routerDelegate.currentConfiguration.last.pageKey;
        app.router.push(_readerLocation(type));
        await tester.pumpAndSettle();
        await tester.tap(_detailButton);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.toString(), _detailLocation(type));
        expect(
          app.router.routerDelegate.currentConfiguration.last.pageKey,
          originalKey,
        );
        app.router.pop();
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, MeRoutes.history);
      } finally {
        await app.dispose(tester);
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }

  testWidgets('封面鼠标、键盘和右键菜单进入详情，且只入栈一次', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _open(tester, MediaType.comic);
    try {
      final cover = find.byType(CoverImage);
      final button = find.bySemanticsLabel('查看详情：$_title');
      expect(tester.getSize(cover), const Size.square(48));
      await tester.tapAt(
        tester.getCenter(cover),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.comic));
      app.router.pop();
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.history);

      final hover = find
          .ancestor(of: cover, matching: find.byType(f.HoverButton))
          .first;
      final focus = Focus.of(tester.element(cover));
      focus.requestFocus();
      await tester.pump();
      expect(button, findsOneWidget);
      expect(tester.getRect(hover).size, const Size.square(48));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.comic));
      app.router.pop();
      await tester.pumpAndSettle();

      await tester.tapAt(
        tester.getCenter(find.text(_title)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看详情'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.comic));
      app.router.pop();
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.history);
    } finally {
      semantics.dispose();
      await app.dispose(tester);
    }
  });
}
