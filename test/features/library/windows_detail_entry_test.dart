import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/comic/detail/comic_routes.dart';
import 'package:tsumugi/features/comic/reader/comic_reader_page.dart';
import 'package:tsumugi/features/comic/reader/reader_preferences.dart';
import 'package:tsumugi/features/comic/reader/reader_route.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/novel/novel_routes.dart';
import 'package:tsumugi/features/novel/reader/novel_reader_page.dart';
import 'package:tsumugi/features/video/player/fluent_player_error.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/video/media_proxy_providers.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/shared/video/video_settings.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';

const _source = 'com.example.stories';
const _item = 'https://example.com/作品/7?q=%25';
const _title = '砂糖城的纸船';
const _unit = '卷/一?x=%';
const _unitTitle = '纸船启程';
const _missing = '失效的一集';
const _detail = Detail(
  id: _item,
  title: _title,
  units: [Unit(id: _unit, title: _unitTitle)],
);
const _video = VideoContent(
  streams: [StreamRef(url: 'https://example.com/paper.mp4')],
);

class _Player extends PlatformPlayer {
  _Player() : super(configuration: const PlayerConfiguration());

  final starts = <Duration>[];
  int pauses = 0;
  Completer<void>? pauseGate;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final start = (playable as Media).start ?? Duration.zero;
    starts.add(start);
    state = state.copyWith(playing: play, duration: const Duration(minutes: 4));
    durationController.add(state.duration);
    setPosition(start + const Duration(milliseconds: 1));
  }

  void setPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  @override
  Future<void> pause() async {
    pauses++;
    await pauseGate?.future;
    state = state.copyWith(playing: false);
    setPosition(Duration.zero);
    playingController.add(false);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {}
}

class _VideoController extends Fake implements VideoController {
  _VideoController(this.player);

  @override
  final Player player;
  @override
  final id = ValueNotifier<int?>(1);
  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);

  void dispose() {
    id.dispose();
    notifier.dispose();
  }
}

class _Proxy implements ProxiedStream {
  @override
  Uri get url => Uri.parse('https://example.com/paper.mp4');
  @override
  List<HlsSubtitleRendition> get subtitleTracks => const [];
  @override
  bool get isLocal => false;
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VideoDownloads implements DownloadLibrary {
  _VideoDownloads(this.lookup);

  final Future<DownloadedVideo?> Function(String) lookup;

  @override
  Future<DownloadedVideo?> video(
    String sourceId,
    String itemId,
    String unitId,
  ) => lookup(unitId);

  static final local = DownloadedVideo(
    dir: Directory('.'),
    manifest: const VideoManifest.file(
      sourceKey: 'paper',
      label: '高清',
      file: VideoFileState(),
    ),
    layout: const LocalVideoLayout(root: 'media.bin', playlists: {}, files: {}),
    subtitles: const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _detailLocation(MediaType type) => switch (type) {
  MediaType.comic => ComicRoutes.detail(_source, _item),
  MediaType.novel => NovelRoutes.detail(_source, _item),
  _ => VideoRoutes.detail(_source, _item),
};

String _readerLocation(MediaType type) => switch (type) {
  MediaType.comic => comicReaderLocation(_source, _item, _unit),
  MediaType.novel => NovelRoutes.reader(_source, _item, _unit),
  _ => VideoRoutes.player(_source, _item, _unit),
};

Future<AppHarness> _open(
  WidgetTester tester,
  MediaType type, {
  AppPlatformStyle style = AppPlatformStyle.fluent,
  String origin = MeRoutes.history,
  String unit = _unit,
  int? position,
  Future<Detail> Function(String)? detail,
  Future<MediaContent> Function(String)? content,
  List<_Player>? players,
  bool local = false,
  DownloadLibrary? downloads,
  bool nativeCaption = false,
  bool videoControls = false,
}) async {
  final app = AppHarness(
    FakeFactory(
      (manifest) => FakeSource(
        manifest,
        onDetail: detail ?? (_) async => _detail,
        onContent:
            content ??
            (_) async => switch (type) {
              MediaType.comic => ComicContent(
                images: [
                  for (var i = 0; i < 10; i++)
                    ImageRef(url: 'https://example.com/page$i.png'),
                ],
              ),
              MediaType.novel => NovelContent(
                text: List.filled(80, '纸船绕过了七扇门，继续沿着月光漂流。' * 5).join('\n'),
              ),
              _ => _video,
            },
      ),
    ),
    style: style,
    readerPreferences: MemoryReaderPreferencesStore(
      const ReaderPreferences(mode: ReaderMode.leftToRight),
    ),
    overrides: [
      videoPlayerFactoryProvider.overrideWithValue(() {
        final platform = _Player();
        players?.add(platform);
        final player = Player(platformPlayer: platform);
        final controller = videoControls ? _VideoController(player) : null;
        if (controller != null) addTearDown(controller.dispose);
        return (player: player, controller: controller);
      }),
      subtitlePreferencesStoreProvider.overrideWithValue(
        MemorySubtitlePreferencesStore(),
      ),
      videoSettingsStoreProvider.overrideWithValue(MemoryVideoSettingsStore()),
      openProxiedStreamProvider.overrideWithValue((_, _) async => _Proxy()),
      openLocalVideoProvider.overrideWithValue((_) async => _Proxy()),
      if (downloads != null)
        downloadLibraryProvider.overrideWithValue(downloads)
      else if (local)
        downloadLibraryProvider.overrideWithValue(
          _VideoDownloads((_) async => _VideoDownloads.local),
        ),
    ],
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
          unitId: unit,
          unitTitle: _unitTitle,
          page: type == MediaType.comic ? 2 : null,
          pageCount: type == MediaType.comic ? 10 : null,
          position:
              position ??
              switch (type) {
                MediaType.novel => 120,
                MediaType.video => 43210,
                _ => null,
              },
          markRead: position == 0 && type == MediaType.video,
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
  for (final (type, menu, menuItem) in [
    (MediaType.video, '倍速', '1.5×'),
    (MediaType.comic, '翻页方式', '自动进入下一章'),
  ]) {
    testWidgets('$menu 菜单保留标题，点详情先关闭菜单', (tester) async {
      final players = <_Player>[];
      final app = await _open(
        tester,
        type,
        nativeCaption: true,
        players: players,
        videoControls: type == MediaType.video,
      );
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
        if (type == MediaType.video) expect(players.single.pauses, 0);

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

  for (final type in [MediaType.comic, MediaType.novel, MediaType.video]) {
    for (final origin in [MeRoutes.history, Routes.library]) {
      testWidgets('${type.name} 从 $origin 续看使用记录位置', (tester) async {
        final players = <_Player>[];
        final nativeCaption = origin == Routes.library;
        final app = await _open(
          tester,
          type,
          origin: origin,
          players: players,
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
              final page = tester.widget<VideoPlayerPage>(
                find.byType(VideoPlayerPage),
              );
              expect(
                (page.itemId, page.unitId, page.resume),
                (_item, _unit, true),
              );
              expect(players.single.starts, [
                const Duration(milliseconds: 43210),
              ]);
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
      final players = <_Player>[];
      final app = await _open(tester, type, players: players);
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
            players.single.setPosition(const Duration(milliseconds: 64000));
            players.single.pauseGate = Completer<void>();
          case MediaType.music:
            fail('测试媒体类型有误');
        }
        await tester.pump();
        await tester.tap(_detailButton);
        await tester.tap(_detailButton);
        await tester.pump();
        if (type == MediaType.video) {
          expect(find.byType(VideoPlayerPage), findsOneWidget);
          expect(players.single.pauses, 1);
          players.single.pauseGate!.complete();
          await tester.pump();
          expect(players.single.state.playing, isFalse);
        }
        final saved = await _saved(tester, app);
        switch (type) {
          case MediaType.comic:
            expect(saved?.page, 4);
          case MediaType.novel:
            expect(saved?.position, greaterThan(120));
          case MediaType.video:
            expect(saved?.position, 64000);
          case MediaType.music:
            fail('测试媒体类型有误');
        }
        await tester.pumpAndSettle();
        expect(app.router.state.uri.toString(), _detailLocation(type));
        if (type == MediaType.video) {
          expect((await _saved(tester, app))?.position, 64000);
        }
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

  for (final style in [AppPlatformStyle.material, AppPlatformStyle.cupertino]) {
    testWidgets('${style.name} 视频历史仍进入详情', (tester) async {
      final players = <_Player>[];
      final app = await _open(
        tester,
        MediaType.video,
        style: style,
        players: players,
      );
      try {
        await tester.tap(find.text(_title));
        await tester.pumpAndSettle();
        expect(
          app.router.state.uri.toString(),
          _detailLocation(MediaType.video),
        );
        expect(players, isEmpty);
      } finally {
        await app.dispose(tester);
      }
    });
  }

  for (final style in [AppPlatformStyle.material, AppPlatformStyle.cupertino]) {
    for (final origin in [MeRoutes.history, Routes.library]) {
      testWidgets('${style.name} 从 $origin 进播放页有返回按钮，点了回到详情', (tester) async {
        final app = await _open(
          tester,
          MediaType.video,
          style: style,
          origin: origin,
        );
        try {
          // 手机上收藏与历史都先进详情，再点剧集播放。
          await tester.tap(find.text(_title).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(_unitTitle).last);
          await tester.pumpAndSettle();
          expect(find.byType(VideoPlayerPage), findsOneWidget);
          final back = find.byType(BackButton).hitTestable();
          expect(back, findsOneWidget);
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(find.byType(VideoPlayerPage), findsNothing);
          expect(
            app.router.state.uri.toString(),
            _detailLocation(MediaType.video),
          );
        } finally {
          await app.dispose(tester);
          await tester.pump(const Duration(seconds: 1));
        }
      });
    }
  }

  testWidgets('封面鼠标、键盘和右键菜单进入详情，且只入栈一次', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _open(tester, MediaType.comic);
    try {
      final cover = find.byType(CoverImage);
      final button = find.bySemanticsLabel('查看详情：$_title');
      expect(tester.getSize(cover), const Size(36, 48));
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
      expect(tester.getRect(hover).size, const Size(36, 48));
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

  testWidgets('已看完的位置为 0，从同一集开头播放', (tester) async {
    final players = <_Player>[];
    final app = await _open(
      tester,
      MediaType.video,
      position: 0,
      players: players,
    );
    try {
      await tester.tap(find.text(_title));
      await tester.pumpAndSettle();
      final page = tester.widget<VideoPlayerPage>(find.byType(VideoPlayerPage));
      expect((page.unitId, page.start), (_unit, null));
      expect(players.single.starts, [Duration.zero]);
    } finally {
      await app.dispose(tester);
      await tester.pump(const Duration(seconds: 1));
    }
  });

  for (final scenario in ['已移除', '已下载', '详情失败', '普通打开']) {
    testWidgets('不存在的剧集：$scenario', (tester) async {
      final players = <_Player>[];
      final app = await _open(
        tester,
        MediaType.video,
        unit: _missing,
        players: players,
        local: scenario == '已下载',
        detail: scenario == '详情失败'
            ? (_) async => throw const SourceException(SourceErrorCode.network)
            : null,
        content: (_) async =>
            throw const SourceException(SourceErrorCode.parse),
      );
      try {
        if (scenario == '普通打开') {
          app.router.push(_detailLocation(MediaType.video));
          await tester.pumpAndSettle();
          app.router.push(VideoRoutes.player(_source, _item, _missing));
        } else {
          await tester.tap(find.text(_title));
        }
        if (scenario == '详情失败') {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        } else {
          await tester.pumpAndSettle();
        }
        if (scenario == '已移除') {
          expect(
            app.router.state.uri.toString(),
            _detailLocation(MediaType.video),
          );
          expect(players.single.pauses, 1);
          expect((await _saved(tester, app))?.position, 43210);
          app.router.pop();
          await tester.pumpAndSettle();
          expect(app.router.state.uri.path, MeRoutes.history);
        } else {
          final page = tester.widget<VideoPlayerPage>(
            find.byType(VideoPlayerPage),
          );
          expect(page.unitId, _missing);
          expect(players.single.pauses, 0);
          if (scenario == '已下载') {
            expect(players.single.starts, [
              const Duration(milliseconds: 43210),
            ]);
          } else if (scenario == '详情失败') {
            expect(find.byType(FluentPlayerError), findsOneWidget);
          }
        }
      } finally {
        await app.dispose(tester);
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }

  for (final leave in [false, true]) {
    testWidgets('查询下载期间${leave ? '离开页面' : '换集'}，旧集不触发替换', (tester) async {
      final players = <_Player>[];
      final lookup = Completer<DownloadedVideo?>();
      var checked = false;
      final app = await _open(
        tester,
        MediaType.video,
        unit: _missing,
        players: players,
        downloads: _VideoDownloads((id) {
          if (id != _missing) return Future.value();
          checked = true;
          return lookup.future;
        }),
      );
      try {
        await tester.tap(find.text(_title));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(checked, isTrue);
        if (leave) {
          app.router.pop();
          await tester.pumpAndSettle();
        } else {
          await tester.tap(
            find.descendant(
              of: find.byType(VideoEpisodePanel),
              matching: find.text(_unitTitle),
            ),
          );
        }
        lookup.complete(null);
        await tester.pumpAndSettle();
        if (leave) {
          expect(app.router.state.uri.path, MeRoutes.history);
          expect(players.single.starts, isEmpty);
        } else {
          expect(find.byType(VideoPlayerPage), findsOneWidget);
          expect((await _saved(tester, app))?.unitId, _unit);
        }
        expect(players.single.pauses, 0);
      } finally {
        await app.dispose(tester);
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }

  testWidgets('加载中的视频点详情后，迟到的媒体不会播放或改写进度', (tester) async {
    final players = <_Player>[];
    final loading = Completer<MediaContent>();
    var requested = false;
    final app = await _open(
      tester,
      MediaType.video,
      players: players,
      content: (_) {
        requested = true;
        return loading.future;
      },
    );
    try {
      await tester.tap(find.text(_title));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(requested, isTrue);
      await tester.tap(_detailButton);
      await tester.pump();
      loading.complete(_video);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.video));
      expect(players.single.pauses, 1);
      expect(players.single.starts, isEmpty);
      expect((await _saved(tester, app))?.position, 43210);
    } finally {
      await app.dispose(tester);
    }
  });

  // 倍速、音量等 Fluent 浮出菜单都是推到播放页上方的弹出路由。
  Future<void> openPopup(WidgetTester tester) async {
    showDialog<void>(
      context: tester.element(find.byType(VideoPlayerPage)),
      builder: (_) => const Center(child: Text('弹层')),
    ).ignore();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('弹层'), findsOneWidget);
  }

  Future<void> closePopup(WidgetTester tester) async {
    Navigator.of(tester.element(find.text('弹层'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('弹层'), findsNothing);
  }

  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('详情在弹层打开时才加载完，播放进度照常保存', (tester) async {
    final players = <_Player>[];
    final detail = Completer<Detail>();
    final app = await _open(
      tester,
      MediaType.video,
      players: players,
      detail: (_) => detail.future,
    );
    try {
      await tester.tap(find.text(_title));
      await pumpFrames(tester);
      expect(players.single.starts, [const Duration(milliseconds: 43210)]);
      await openPopup(tester);
      detail.complete(_detail);
      await pumpFrames(tester);
      await closePopup(tester);
      players.single.setPosition(const Duration(milliseconds: 64000));
      await tester.pump();
      app.router.pop();
      await tester.pumpAndSettle();
      expect((await _saved(tester, app))?.position, 64000);
    } finally {
      await app.dispose(tester);
      await tester.pump(const Duration(seconds: 1));
    }
  });

  for (final duringLookup in [false, true]) {
    testWidgets('${duringLookup ? '查询下载' : '详情加载完'}时有弹层，关闭后才改开详情', (
      tester,
    ) async {
      final players = <_Player>[];
      final detail = Completer<Detail>();
      final lookup = Completer<DownloadedVideo?>();
      var lookups = 0;
      final app = await _open(
        tester,
        MediaType.video,
        unit: _missing,
        players: players,
        detail: (_) => detail.future,
        downloads: _VideoDownloads((_) {
          lookups++;
          return detail.isCompleted && duringLookup
              ? lookup.future
              : Future.value();
        }),
      );
      try {
        await tester.tap(find.text(_title));
        await pumpFrames(tester);
        final before = lookups;
        if (duringLookup) {
          detail.complete(_detail);
          await pumpFrames(tester);
          expect(lookups, greaterThan(before));
          await openPopup(tester);
          lookup.complete(null);
        } else {
          await openPopup(tester);
          detail.complete(_detail);
        }
        await pumpFrames(tester);
        expect(find.byType(VideoPlayerPage), findsOneWidget);
        expect(find.text('弹层'), findsOneWidget);
        await closePopup(tester);
        expect(
          app.router.state.uri.toString(),
          _detailLocation(MediaType.video),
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

  testWidgets('点详情后被弹层打断，关闭后停在原位置并可再次离开', (tester) async {
    final players = <_Player>[];
    final app = await _open(tester, MediaType.video, players: players);
    try {
      await tester.tap(find.text(_title));
      await tester.pumpAndSettle();
      final player = players.single;
      player
        ..setPosition(const Duration(milliseconds: 64000))
        ..pauseGate = Completer<void>();
      await tester.tap(_detailButton);
      await tester.pump();
      await openPopup(tester);
      player.pauseGate!.complete();
      await pumpFrames(tester);
      await closePopup(tester);
      expect(find.byType(VideoPlayerPage), findsOneWidget);
      expect(player.starts.last, const Duration(milliseconds: 64000));
      expect(player.state.playing, isFalse);

      await tester.tap(_detailButton);
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), _detailLocation(MediaType.video));
    } finally {
      await app.dispose(tester);
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
