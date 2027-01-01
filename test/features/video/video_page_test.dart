// 视频页：打开即播、续播、换集、详情面板与离开（architecture §5.2「视频详情与播放合并为一页」）。
import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChrome;
import 'package:flutter/rendering.dart'
    show RenderOpacity, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/sidebar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/features/video/player/video_detail_sheet.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_page_info.dart';
import 'package:tsumugi/features/video/player/material_video_controls.dart';
import 'package:tsumugi/features/video/player/video_player_layout.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/features/video/player/video_player_page.dart';
import 'package:tsumugi/features/common/search_item_tile.dart';
import 'package:tsumugi/features/library/library_page.dart';
import 'package:tsumugi/features/video/detail/video_detail_page.dart';
import 'package:tsumugi/features/video/video_page.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart' show CoverImage;
import 'package:tsumugi/shared/library/providers.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_motion.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/source_error_view.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/source.dart';

import '../../app/android_test_host.dart' show shot, springAt;
import '../../shared/image/cover_shape_support.dart';
import '../../shot_fonts.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import 'video_page_app.dart';
import 'video_page_host.dart';

const _phones = [AppPlatformStyle.material, AppPlatformStyle.cupertino];
const _seen = Duration(milliseconds: 43210);

void main() {
  setUpAll(loadShotFonts);

  setUpAll(loadShotFonts);

  Size sizeOf(AppPlatformStyle style) => style == AppPlatformStyle.fluent
      ? const Size(1200, 800)
      : const Size(390, 844);

  void openItem(AppHarness app) =>
      app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();

  String playing(WidgetTester tester) => tester
      .widget<VideoEpisodePanel>(find.byType(VideoEpisodePanel))
      .playlist!
      .unitAt(
        tester
            .widget<VideoEpisodePanel>(find.byType(VideoEpisodePanel))
            .current!,
      )!
      .title;

  Future<ItemProgress?> saved(WidgetTester tester, AppHarness app) =>
      tester.runAsync<ItemProgress?>(
        () => app.container
            .read(historyRepositoryProvider)
            .latestProgress(videoSource, videoItem),
      );

  group('地址', () {
    test('剧集与位置放在查询参数里，特殊字符能还原', () {
      final uri = Uri.parse(
        VideoRoutes.episode(videoSource, videoItem, unitId(1, 3), position: 9),
      );
      expect(uri.pathSegments, ['video', videoSource, videoItem, 'play']);
      expect(uri.queryParameters, {'ep': unitId(1, 3), 'pos': '9'});
      expect(
        VideoRoutes.episode('s', 'i', 'u', position: 0),
        '/video/s/i/play?ep=u',
      );
    });

    test('旧播放地址转到新地址，保留剧集与位置', () {
      final old =
          '/video/s/${Uri.encodeComponent(videoItem)}/play/'
          '${Uri.encodeComponent(unitId(1, 3))}';
      expect(
        legacyRedirect(Uri.parse('$old?pos=1200')),
        VideoRoutes.episode('s', videoItem, unitId(1, 3), position: 1200),
      );
      expect(
        legacyRedirect(Uri.parse(old)),
        VideoRoutes.episode('s', videoItem, unitId(1, 3)),
      );
      expect(legacyRedirect(Uri.parse('/video/s/i/play?ep=u')), isNull);
    });
  });

  for (final style in AppPlatformStyle.values) {
    group(style.name, () {
      for (final origin in [MeRoutes.history, Routes.library]) {
        testWidgets('从 $origin 打开直接从记录处播放，返回回到原处并停播', (tester) async {
          final (app, players) = await videoApp(
            tester,
            style: style,
            size: sizeOf(style),
            progress: (unit: unitId(1, 3), position: _seen.inMilliseconds),
          );
          app.router.go(origin);
          await tester.pumpAndSettle();
          await tester.tap(find.text(videoTitle).first);
          await pumpFrames(tester);
          expect(find.byType(VideoPage), findsOneWidget);
          expect(players.single.starts, [_seen]);
          expect(playing(tester), '第3集');
          players.single.setPosition(const Duration(seconds: 64));
          await tester.pump();
          app.router.pop();
          await pumpFrames(tester, 20);
          expect(app.router.state.uri.path, origin);
          expect(find.byType(VideoPlayerPage), findsNothing);
          final progress = await saved(tester, app);
          expect((progress?.unitId, progress?.position), (unitId(1, 3), 64000));
          await closeVideoApp(tester, app);
        });
      }

      testWidgets('没收藏也没看过时先到详情页，点「开始观看」才播放；看过后直接播放', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          app: styledVideoApp(style, Brightness.light, 1),
        );
        await pumpFrames(tester, 20);
        void openItem() => openSearchItem(
          tester.element(find.byType(LibraryPage)),
          sourceId: videoSource,
          type: MediaType.video,
          item: const SearchItem(id: videoItem, title: videoTitle),
        );
        // 连点两下只打开一页。
        openItem();
        openItem();
        await pumpFrames(tester, 20);
        expect(find.byType(VideoDetailPage), findsOneWidget);
        expect(
          app.router.state.uri.toString(),
          VideoRoutes.detail(videoSource, videoItem),
        );
        expect(players, isEmpty);
        expect(find.textContaining('阅读'), findsNothing);
        expect(find.textContaining('章节'), findsNothing);
        await shot(
          tester,
          find.byKey(videoShotBoundary),
          '${style.name}-detail',
        );

        await tester.tap(find.text('开始观看'));
        await pumpFrames(tester, 20);
        expect(find.byType(VideoPage), findsOneWidget);
        expect(players.single.starts, [Duration.zero]);
        expect(playing(tester), '第1集');
        players.single.setPosition(const Duration(seconds: 64));
        await tester.pump();
        app.router.pop();
        await pumpFrames(tester, 20);
        expect(find.byType(VideoDetailPage), findsOneWidget);
        expect(find.textContaining('继续观看'), findsOneWidget);
        expect(find.textContaining('1:04'), findsWidgets);
        await shot(
          tester,
          find.byKey(videoShotBoundary),
          '${style.name}-detail-seen',
        );

        app.router.pop();
        await pumpFrames(tester, 20);
        expect(app.router.state.uri.path, Routes.library);
        openItem();
        await pumpFrames(tester, 20);
        expect(find.byType(VideoDetailPage), findsNothing);
        expect(players.last.starts, [const Duration(seconds: 64)]);
        app.router.pop();
        await pumpFrames(tester, 20);
        expect(app.router.state.uri.path, Routes.library);
        await closeVideoApp(tester, app);
      });

      testWidgets('收藏过但没看过：从收藏、搜索打开都直接播放', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          shelved: true,
        );
        await pumpFrames(tester, 20);
        await tester.tap(find.text(videoTitle).first);
        await pumpFrames(tester, 20);
        expect(find.byType(VideoPage), findsOneWidget);
        expect(players.single.starts, [Duration.zero]);
        app.router.pop();
        await pumpFrames(tester, 20);
        expect(app.router.state.uri.path, Routes.library);

        openSearchItem(
          tester.element(find.byType(LibraryPage)),
          sourceId: videoSource,
          type: MediaType.video,
          item: const SearchItem(id: videoItem, title: videoTitle),
        );
        await pumpFrames(tester, 20);
        expect(find.byType(VideoPage), findsOneWidget);
        expect(find.byType(VideoDetailPage), findsNothing);
        await closeVideoApp(tester, app);
      });

      testWidgets('详情页点某一集就播这一集', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
        );
        app.router.push(VideoRoutes.detail(videoSource, videoItem)).ignore();
        await pumpFrames(tester, 20);
        final episode = find.text('第2集');
        await tester.ensureVisible(episode);
        await pumpFrames(tester);
        await tester.tap(episode);
        await pumpFrames(tester, 20);
        expect(playing(tester), '第2集');
        expect(players, hasLength(1));
        await closeVideoApp(tester, app);
      });

      testWidgets('没看过时从第一集开头播放；页内换集不改地址', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
        );
        openItem(app);
        await pumpFrames(tester);
        expect(players.single.starts, [Duration.zero]);
        expect(playing(tester), '第1集');
        final location = app.router.state.uri.toString();
        await tester.tap(find.text('第5集'));
        await pumpFrames(tester);
        expect(playing(tester), '第5集');
        expect(players.single.starts, hasLength(2));
        expect(app.router.state.uri.toString(), location);
        await closeVideoApp(tester, app);
      });

      testWidgets('详情到达前先显示标题与骨架，之后才创建播放器', (tester) async {
        final detail = Completer<Detail>();
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          onDetail: (_) => detail.future,
        );
        app.router
            .push(
              VideoRoutes.play(videoSource, videoItem),
              extra: const SearchItem(id: videoItem, title: '入口标题'),
            )
            .ignore();
        await pumpFrames(tester);
        expect(players, isEmpty);
        expect(find.text('入口标题'), findsWidgets);
        expect(find.byType(VideoPlayerLoading), findsOneWidget);
        detail.complete(videoDetail());
        await pumpFrames(tester);
        expect(players, hasLength(1));
        expect(find.text(videoTitle), findsWidgets);
        await closeVideoApp(tester, app);
      });

      testWidgets('详情取不到：整页说明，重试后播放', (tester) async {
        var fail = true;
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          onDetail: (_) async => fail
              ? throw const SourceException(SourceErrorCode.network)
              : videoDetail(),
        );
        openItem(app);
        await pumpFrames(tester);
        expect(find.byType(SourceErrorView), findsOneWidget);
        expect(players, isEmpty);
        fail = false;
        await tester.tap(find.text('重试'));
        await pumpFrames(tester);
        expect(players.single.starts, [Duration.zero]);
        await closeVideoApp(tester, app);
      });

      testWidgets('剧集已不存在：不播放，另选一集后播放', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          onContent: (id) async => id == '没有了'
              ? throw const SourceException(SourceErrorCode.parse)
              : videoContent,
        );
        app.router
            .push(VideoRoutes.episode(videoSource, videoItem, '没有了'))
            .ignore();
        await pumpFrames(tester);
        expect(find.text('找不到这一集'), findsOneWidget);
        expect(players.single.starts, isEmpty);
        await tester.tap(find.text('第2集'));
        await pumpFrames(tester);
        expect(find.text('找不到这一集'), findsNothing);
        expect(players.single.starts, [Duration.zero]);
        await closeVideoApp(tester, app);
      });

      testWidgets('没有剧集：画面处说明，仍可收藏', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          onDetail: (_) async => videoDetail(lines: 1, episodes: 0),
        );
        openItem(app);
        await pumpFrames(tester);
        expect(
          find.descendant(
            of: find.byType(VideoPlayerNotice),
            matching: find.text('没有剧集'),
          ),
          findsOneWidget,
        );
        expect(players, isEmpty);
        await tester.tap(findAction('收藏'));
        await pumpFrames(tester);
        expect(
          await tester.runAsync(
            () => app.container.read(
              isInLibraryProvider(videoSource, videoItem).future,
            ),
          ),
          isTrue,
        );
        await closeVideoApp(tester, app);
      });

      testWidgets('点源名先暂停并保存，打开源主页；返回后不自动继续', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
        );
        openItem(app);
        await pumpFrames(tester);
        final player = players.single;
        player.setPosition(const Duration(seconds: 64));
        await tester.pump();
        if (style != AppPlatformStyle.fluent) {
          await tester.tap(find.text('详情 ›'));
          await pumpFrames(tester, 20);
        }
        await tester.tap(find.textContaining('示例影视').hitTestable().last);
        await pumpFrames(tester, 20);
        expect(tester.takeException(), isNull);
        expect(app.router.state.uri.path, SourceHomeRoutes.path(videoSource));
        expect(player.state.playing, isFalse);
        expect((await saved(tester, app))?.position, 64000);
        app.router.pop();
        await pumpFrames(tester, 20);
        expect(tester.takeException(), isNull);
        expect(find.byType(VideoPlayerPage).hitTestable(), findsOneWidget);
        expect(player.state.playing, isFalse);
        expect(players, hasLength(1));
        // 回来后换集照常播放。
        if (style != AppPlatformStyle.fluent) {
          await tester.tap(findTooltip('关闭'));
          await pumpFrames(tester, 20);
        }
        await tester.tap(find.text('第2集'));
        await pumpFrames(tester);
        expect(player.state.playing, isTrue);
        await closeVideoApp(tester, app);
      });

      testWidgets('倒序只影响显示', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
        );
        openItem(app);
        await pumpFrames(tester);
        Offset at(String title) => tester.getTopLeft(find.text(title));
        final before = at('第1集');
        await tester.tap(find.text('倒序'));
        await tester.pump();
        expect(find.text('正序'), findsOneWidget);
        expect(at('第12集').dy, before.dy);
        expect(playing(tester), '第1集');
        expect(players.single.starts, hasLength(1));
        await tester.tap(find.text('第12集'));
        await pumpFrames(tester);
        expect(playing(tester), '第12集');
        await closeVideoApp(tester, app);
      });
    });
  }

  for (final style in _phones) {
    for (final loading in [false, true]) {
      testWidgets('${style.name}：浅色主题下状态栏也是黑底白字${loading ? '（加载中）' : ''}', (
        tester,
      ) async {
        tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
        final (app, _) = await videoApp(
          tester,
          style: style,
          size: sizeOf(style),
          onDetail: (_) => loading
              ? Completer<Detail>().future
              : Future.value(videoDetail()),
        );
        openItem(app);
        await pumpFrames(tester);
        final bar = find.byKey(const ValueKey('video-status-bar'));
        expect(tester.getRect(bar), const Rect.fromLTWH(0, 0, 390, 32));
        expect(tester.widget<Container>(bar).color, Colors.black);
        final shown = SystemChrome.latestStyle!;
        expect(shown.statusBarIconBrightness, Brightness.light);
        expect(shown.statusBarBrightness, Brightness.dark);
        await closeVideoApp(tester, app);
      });
    }
  }

  testWidgets('地址里的剧集与位置优先于记录', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      progress: (unit: unitId(1, 3), position: _seen.inMilliseconds),
    );
    app.router
        .push(
          VideoRoutes.episode(
            videoSource,
            videoItem,
            unitId(2, 4),
            position: 5000,
          ),
        )
        .ignore();
    await pumpFrames(tester);
    expect(players.single.starts, [const Duration(seconds: 5)]);
    expect(playing(tester), '第4集');
    expect(find.text('线路 2'), findsOneWidget);
    await closeVideoApp(tester, app);
  });

  testWidgets('看完的一集（记录位置为 0）从头播放', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      progress: (unit: unitId(1, 3), position: 0),
    );
    app.router.go(MeRoutes.history);
    await tester.pumpAndSettle();
    await tester.tap(find.text(videoTitle).first);
    await pumpFrames(tester);
    expect(playing(tester), '第3集');
    expect(players.single.starts, [Duration.zero]);
    await closeVideoApp(tester, app);
  });

  testWidgets('记录的剧集已移除时，从第一集开始', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      progress: (unit: '没有了', position: 5000),
    );
    openItem(app);
    await pumpFrames(tester);
    expect(playing(tester), '第1集');
    expect(players.single.starts, [Duration.zero]);
    await closeVideoApp(tester, app);
  });

  testWidgets('离线：用下载时的详情，播放已下载的剧集', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      onDetail: (_) async =>
          throw const SourceException(SourceErrorCode.network),
      onContent: (_) async =>
          throw const SourceException(SourceErrorCode.network),
      downloads: FakeVideoDownloads(
        (id) async => id == unitId(1, 2) ? FakeVideoDownloads.local : null,
        snapshot: videoDetail(),
      ),
      progress: (unit: unitId(1, 2), position: _seen.inMilliseconds),
    );
    openItem(app);
    await pumpFrames(tester);
    expect(playing(tester), '第2集');
    expect(players.single.starts, [_seen]);
    await closeVideoApp(tester, app);
  });

  for (final style in AppPlatformStyle.values) {
    testWidgets('${style.name}：播放不在剧集列表里的下载，离开时保存进度并关闭播放器', (tester) async {
      const removed = '已移除的一集';
      final (app, players) = await videoApp(
        tester,
        style: style,
        size: sizeOf(style),
        downloads: FakeVideoDownloads(
          (id) async => id == removed ? FakeVideoDownloads.local : null,
          snapshot: videoDetail(),
        ),
        downloaded: [downloadedUnit(removed, '旧的第3集')],
      );
      app.router
          .push(VideoRoutes.episode(videoSource, videoItem, removed))
          .ignore();
      await pumpFrames(tester);
      expect(players.single.starts, [Duration.zero]);
      players.single.setPosition(_seen);
      app.router.pop();
      await pumpFrames(tester, 20);
      expect(tester.takeException(), isNull);
      expect(players.single.disposed, isTrue);
      final progress = await saved(tester, app);
      expect(progress?.unitId, removed);
      expect(progress?.unitTitle, '旧的第3集');
      expect(progress?.position, _seen.inMilliseconds);
      await closeVideoApp(tester, app);
    });
  }

  testWidgets('加载中点源名离开，迟到的视频打开后保持暂停', (tester) async {
    final content = Completer<MediaContent>();
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.fluent,
      size: const Size(1200, 800),
      onContent: (_) => content.future,
    );
    openItem(app);
    await pumpFrames(tester);
    await tester.tap(find.text('示例影视').hitTestable().last);
    await pumpFrames(tester, 20);
    content.complete(videoContent);
    await pumpFrames(tester);
    expect(players.single.state.playing, isFalse);
    await closeVideoApp(tester, app);
  });

  testWidgets('平板竖屏与 Windows：画面与信息一起滚动，点剧集后回到画面', (tester) async {
    // 画面高随宽度，都放不下整块信息。
    const sizes = {
      AppPlatformStyle.fluent: [Size(1301, 714), Size(720, 600)],
      AppPlatformStyle.material: [Size(820, 576)],
      AppPlatformStyle.cupertino: [Size(820, 584)],
    };
    for (final MapEntry(key: style, value: windows) in sizes.entries) {
      for (final size in windows) {
        final reason = '${style.name} $size';
        final (app, players) = await videoApp(tester, style: style, size: size);
        openItem(app);
        // 等进入页面的转场完全结束，再量位置。
        await pumpFrames(tester, 60);
        final info = find.byType(VideoWideInfo);
        final player = find.byKey(const ValueKey('video-picture'));
        final before = tester.getRect(player);
        final infoTop = tester.getRect(info).top;
        expect(
          before.height,
          closeTo(before.width * 9 / 16, .1),
          reason: reason,
        );
        expect(infoTop, closeTo(before.bottom, .1), reason: reason);
        expect(infoTop, lessThan(size.height), reason: reason);

        Future<void> wheel(Offset at, double by) async {
          final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
          await tester.sendEventToBinding(mouse.scroll(Offset(0, by)));
          await pumpFrames(tester, 60);
        }

        await wheel(before.topCenter + const Offset(0, 60), 60);
        expect(tester.getRect(player).top, before.top - 60, reason: reason);
        expect(tester.getRect(info).top, infoTop - 60, reason: reason);
        if (size.width >= 900) {
          // 右栏的剧集单独滚动。
          await wheel(Offset(size.width - 100, size.height - 60), 80);
          expect(tester.getRect(info).top, infoTop - 60, reason: reason);
        } else {
          // 剧集接在信息下面，跟着一起滚动。
          await wheel(before.topCenter + const Offset(0, 60), 400);
        }
        await tester.tap(find.text('第5集').hitTestable());
        await pumpFrames(tester, 60);
        expect(tester.getRect(info).top, infoTop, reason: reason);
        expect(players.single.starts, hasLength(2), reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
        await closeVideoApp(tester, app);
      }
    }
  });

  testWidgets('Windows：整页是窗口的底色，不叠半透明底色，窗格没有边线', (tester) async {
    final (app, _) = await videoApp(
      tester,
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 800),
      app: styledVideoApp(AppPlatformStyle.fluent, Brightness.light, 1),
    );
    openItem(app);
    await pumpFrames(tester, 60);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(videoShotBoundary),
    );
    final row = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData();
      final width = image.width;
      image.dispose();
      // 信息的右边距到窗格的左边距（宽 1280 时窗格从 980 开始），这一段没有文字。
      return [
        for (var x = 960; x < 990; x++) data!.getUint32((790 * width + x) * 4),
      ];
    }))!;
    expect(row.toSet(), {0xf3f3f3ff});
    await closeVideoApp(tester, app);
  });

  testWidgets('Windows：画面四角为 8 的圆角，平板与全屏为直角', (tester) async {
    for (final style in AppPlatformStyle.values) {
      final fluent = style == AppPlatformStyle.fluent;
      final (app, _) = await videoApp(
        tester,
        style: style,
        size: const Size(1280, 800),
        videoControls: true,
        app: styledVideoApp(style, Brightness.light, 1),
      );
      openItem(app);
      await pumpFrames(tester, 60);
      final picture = find.byKey(const ValueKey('video-picture'));
      final rect = tester.getRect(picture);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(videoShotBoundary),
      );
      final corners = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        final width = image.width;
        image.dispose();
        int at(double x, double y) =>
            data!.getUint32((y.floor() * width + x.floor()) * 4);
        return [
          for (final x in [rect.left + 1, rect.right - 2])
            for (final y in [rect.top + 1, rect.bottom - 2]) at(x, y),
        ];
      }))!;
      expect(corners.toSet(), {
        fluent ? 0xf3f3f3ff : 0x000000ff,
      }, reason: style.name);
      if (fluent) {
        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await pumpFrames(tester, 30);
        expect(picture, findsNothing);
      }
      await closeVideoApp(tester, app);
    }
  });

  testWidgets('Windows：打开与返回时，旧页面的窗格和底色一起淡出，不残留', (tester) async {
    final (app, _) = await videoApp(
      tester,
      style: AppPlatformStyle.fluent,
      size: const Size(1280, 800),
      app: styledVideoApp(AppPlatformStyle.fluent, Brightness.light, 1),
    );
    await pumpFrames(tester, 60);
    final pane = find.byType(AppSidebar, skipOffstage: false);
    final page = find.byType(VideoWideInfo, skipOffstage: false);
    double opacity(Finder finder) {
      if (finder.evaluate().isEmpty) return 0;
      var value = 1.0;
      for (
        RenderObject? node = tester.renderObject(finder.first);
        node != null;
        node = node.parent
      ) {
        if (node is RenderOpacity) value *= node.opacity;
      }
      return value;
    }

    Future<List<(int, double, double)>> film(
      String name,
      List<int> times,
    ) async {
      final frames = <(int, double, double)>[];
      var now = 0;
      for (final at in times) {
        await tester.pump(Duration(milliseconds: at - now));
        now = at;
        frames.add((at, opacity(pane), opacity(page)));
        await shot(tester, find.byKey(videoShotBoundary), '$name-$at');
      }
      return frames;
    }

    expect(opacity(pane), 1);
    openItem(app);
    await tester.pump();
    final opening = await film('open', const [0, 50, 100, 200, 400, 700, 800]);
    expect(opening[0].$2, 1);
    expect(opening[1].$2, allOf(greaterThan(0), lessThan(1)));
    for (final (at, pane, _) in opening.skip(2)) {
      expect(pane, 0, reason: '打开 $at ms');
    }

    await pumpFrames(tester, 60);
    app.router.pop();
    await tester.pump();
    final closing = await film('back', const [0, 50, 100, 200, 340]);
    expect(closing[1].$2, allOf(greaterThan(0), lessThan(1)));
    for (final (at, _, page) in closing.skip(2)) {
      expect(page, 0, reason: '返回 $at ms');
    }
    expect(closing.last.$2, 1);
    await closeVideoApp(tester, app);
  });

  testWidgets(
    'Windows：画面左右各留 12，滚动条在空处，封面与画面对齐',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      for (final size in const [Size(1301, 714), Size(720, 600)]) {
        final (app, _) = await videoApp(
          tester,
          style: AppPlatformStyle.fluent,
          size: size,
          app: styledVideoApp(AppPlatformStyle.fluent, Brightness.light, 1),
        );
        openItem(app);
        await pumpFrames(tester, 60);
        final info = find.byType(VideoWideInfo);
        final bar = find.ancestor(of: info, matching: find.byType(f.Scrollbar));
        final area = tester.getRect(bar);
        final picture = tester.getRect(
          find.byKey(const ValueKey('video-picture')),
        );
        expect(
          (area.left, area.right),
          (picture.left - 12, picture.right + 12),
          reason: '$size',
        );
        final cover = find.descendant(
          of: info,
          matching: find.byType(CoverImage),
        );
        expect(tester.getRect(cover).left, picture.left);
        await closeVideoApp(tester, app);
      }
    },
  );

  testWidgets('Windows：窗口特别矮时画面不超出窗口，下面露出作品名', (tester) async {
    final (app, _) = await videoApp(
      tester,
      style: AppPlatformStyle.fluent,
      size: const Size(1100, 480),
    );
    openItem(app);
    await pumpFrames(tester, 60);
    final info = find.byType(VideoWideInfo);
    expect(tester.getRect(info).left, 0);
    expect(480 - tester.getRect(info).top, closeTo(56, .1));
    final cover = find.descendant(of: info, matching: find.byType(CoverImage));
    expect(tester.getSize(cover), const Size(160, 213));
    await closeVideoApp(tester, app);
  });

  testWidgets('平板竖屏与 Windows：没有封面时文字从左边开始，不留空位', (tester) async {
    for (final style in AppPlatformStyle.values) {
      final (app, _) = await videoApp(
        tester,
        style: style,
        size: style == AppPlatformStyle.fluent
            ? const Size(1280, 900)
            : const Size(800, 1280),
        onDetail: (_) async => videoDetail(rich: false),
      );
      openItem(app);
      await pumpFrames(tester, 60);
      final info = find.byType(VideoWideInfo);
      final title = find.descendant(of: info, matching: find.text(videoTitle));
      expect(
        find.descendant(of: info, matching: find.byType(CoverImage)),
        findsNothing,
      );
      expect(
        tester.getRect(title).left,
        style == AppPlatformStyle.fluent ? 12 : 24,
        reason: style.name,
      );
      await closeVideoApp(tester, app);
    }
  });

  testWidgets('手机：横着就是全屏，转回竖屏退出；分屏与平板不自动全屏', (tester) async {
    for (final style in _phones) {
      final (app, players) = await videoApp(tester, style: style);
      final display = tester.view.display;
      addTearDown(display.reset);
      bool fullscreen() => tester
          .widget<VideoPlayerLayout>(find.byType(VideoPlayerLayout))
          .fullscreen;
      Future<void> turn(Size size, {Size? screen}) async {
        display.size = screen ?? size;
        tester.view.physicalSize = size;
        await pumpFrames(tester);
        expect(tester.takeException(), isNull, reason: style.name);
      }

      const portrait = Size(390, 844);
      const landscape = Size(844, 390);
      await turn(portrait);
      openItem(app);
      await pumpFrames(tester);
      expect(fullscreen(), isFalse);

      await turn(landscape);
      expect(fullscreen(), isTrue, reason: style.name);
      await turn(portrait);
      expect(fullscreen(), isFalse, reason: style.name);

      // 返回先退出全屏、锁回竖屏，不离开页面；转过来之前画面仍铺满，不会闪出别的排列。
      await turn(landscape);
      await tester.binding.handlePopRoute();
      await pumpFrames(tester);
      expect(fullscreen(), isTrue, reason: style.name);
      expect(find.byType(VideoPlayerPage), findsOneWidget);
      await turn(portrait);
      expect(fullscreen(), isFalse, reason: style.name);
      await turn(landscape);
      expect(fullscreen(), isTrue, reason: style.name);
      await turn(portrait);

      // 分屏：窗口宽大于高，但屏幕没有横过来。
      await turn(const Size(390, 380), screen: portrait);
      expect(fullscreen(), isFalse, reason: style.name);
      // 平板。
      await turn(const Size(1280, 800));
      expect(fullscreen(), isFalse, reason: style.name);
      // 全程是同一个播放器，没有重新加载。
      expect(players.single.starts, hasLength(1));
      await closeVideoApp(tester, app);

      // 打开时已经横着。
      final (again, _) = await videoApp(tester, style: style, size: landscape);
      display.size = landscape;
      openItem(again);
      await pumpFrames(tester);
      expect(fullscreen(), isTrue, reason: style.name);
      await closeVideoApp(tester, again);
    }
  });

  testWidgets('手机横着：加载中、出错、没有剧集时也铺满整屏，都能返回', (tester) async {
    const landscape = Size(844, 390);
    const network = SourceException(SourceErrorCode.network);
    final never = Completer<Never>();
    final cases =
        <
          String,
          ({
            Future<Detail> Function(String)? detail,
            Future<MediaContent> Function(String)? content,
          })
        >{
          '正在取详情': (detail: (_) => never.future, content: null),
          '详情取不到': (detail: (_) async => throw network, content: null),
          '没有剧集': (
            detail: (_) async => const Detail(id: videoItem, title: videoTitle),
            content: null,
          ),
          '正在取视频': (detail: null, content: (_) => never.future),
          '播放出错': (detail: null, content: (_) async => throw network),
        };
    for (final style in _phones) {
      for (final MapEntry(key: name, value: value) in cases.entries) {
        final (app, _) = await videoApp(
          tester,
          style: style,
          size: landscape,
          onDetail: value.detail,
          onContent: value.content,
          app: styledVideoApp(style, Brightness.light, 1),
        );
        tester.view.display.size = landscape;
        addTearDown(tester.view.display.reset);
        final from = app.router.state.uri.path;
        openItem(app);
        await pumpFrames(tester, 20);
        final reason = '${style.name} $name';
        expect(tester.takeException(), isNull, reason: reason);
        expect(
          tester
              .widget<VideoPlayerLayout>(find.byType(VideoPlayerLayout))
              .fullscreen,
          isTrue,
          reason: reason,
        );
        await shot(
          tester,
          find.byKey(videoShotBoundary),
          'land-${style.name}-${cases.keys.toList().indexOf(name)}',
        );
        // 左上角的返回按钮：转动进入的先退出全屏，其余直接离开。
        await tester.tap(findTooltip('退出全屏').hitTestable());
        await pumpFrames(tester, 20);
        if (find.byType(VideoPage).evaluate().isNotEmpty) {
          app.router.pop();
          await pumpFrames(tester, 20);
        }
        expect(app.router.state.uri.path, from, reason: reason);
        await closeVideoApp(tester, app);
      }
    }
  });

  for (final style in _phones) {
    for (final (device, size) in const [
      ('手机', Size(390, 844)),
      ('平板横屏', Size(1280, 800)),
      ('平板竖屏', Size(800, 1280)),
    ]) {
      testWidgets('${style.name} $device：没有顶栏；加载中、出错、没有剧集时返回一直在画面上', (
        tester,
      ) async {
        const network = SourceException(SourceErrorCode.network);
        final never = Completer<Never>();
        final cases =
            <
              (
                Future<Detail> Function(String)?,
                Future<MediaContent> Function(String)?,
              )
            >[
              ((_) => never.future, null),
              ((_) async => throw network, null),
              (
                (_) async => const Detail(id: videoItem, title: videoTitle),
                null,
              ),
              (null, (_) => never.future),
              (null, (_) async => throw network),
            ];
        for (final (index, (detail, content)) in cases.indexed) {
          tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
          final (app, _) = await videoApp(
            tester,
            style: style,
            size: size,
            onDetail: detail,
            onContent: content,
            app: styledVideoApp(style, Brightness.light, 1),
          );
          tester.view.display.size = size;
          addTearDown(tester.view.display.reset);
          final from = app.router.state.uri.path;
          openItem(app);
          await pumpFrames(tester, 20);
          await tester.pump(const Duration(seconds: 5));
          await pumpFrames(tester, 20);
          expect(tester.takeException(), isNull, reason: '$index');
          await shot(
            tester,
            find.byKey(videoShotBoundary),
            'bar-${style.name}-${size.width.toInt()}-$index',
          );
          final back = findTooltip('返回').hitTestable();
          expect(back, findsOneWidget, reason: '$index');
          // 详情取不到时整页没有画面，仍是普通的顶栏。
          if (index != 1) {
            expect(
              tester.getRect(back),
              style == AppPlatformStyle.cupertino
                  ? const Rect.fromLTWH(12, 58, 44, 44)
                  // 量到的是图标，触控区四边各多 12。
                  : const Rect.fromLTWH(4, 58, 48, 48).deflate(12),
              reason: '$index',
            );
            expect(find.byType(AppBar), findsNothing, reason: '$index');
          }
          await tester.tap(back);
          await pumpFrames(tester, 20);
          expect(app.router.state.uri.path, from, reason: '$index');
          await closeVideoApp(tester, app);
        }
      });
    }
  }

  testWidgets('手机：播放出错时横过来也全屏，重试后接着播', (tester) async {
    var fail = true;
    final (app, _) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      onContent: (_) async => fail
          ? throw const SourceException(SourceErrorCode.network)
          : videoContent,
    );
    addTearDown(tester.view.display.reset);
    openItem(app);
    await pumpFrames(tester);
    tester.view.display.size = const Size(844, 390);
    tester.view.physicalSize = const Size(844, 390);
    await pumpFrames(tester);
    bool fullscreen() => tester
        .widget<VideoPlayerLayout>(find.byType(VideoPlayerLayout))
        .fullscreen;
    expect(fullscreen(), isTrue);
    fail = false;
    await tester.tap(find.text('重试'));
    await pumpFrames(tester);
    expect(fullscreen(), isTrue);
    expect(find.byType(VideoPlayerError), findsNothing);
    await closeVideoApp(tester, app);
  });

  testWidgets('手机分屏、窗口较矮：画面、作品名与选集一起滚动，面板能打开', (tester) async {
    for (final style in _phones) {
      final (app, _) = await videoApp(
        tester,
        style: style,
        size: const Size(390, 344),
        app: styledVideoApp(style, Brightness.light, 1),
      );
      tester.view.display.size = const Size(390, 844);
      addTearDown(tester.view.display.reset);
      openItem(app);
      await pumpFrames(tester, 20);
      expect(tester.takeException(), isNull, reason: style.name);
      final layout = tester.widget<VideoPlayerLayout>(
        find.byType(VideoPlayerLayout),
      );
      expect(layout.fullscreen, isFalse);
      final player = find.byType(VideoTouchControls);
      expect(tester.getSize(player).width, 390);
      final top = tester.getTopLeft(player).dy;
      await shot(tester, find.byKey(videoShotBoundary), 'split-${style.name}');
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      await shot(
        tester,
        find.byKey(videoShotBoundary),
        'split-${style.name}-sheet',
      );
      await tester.tap(findTooltip('关闭'));
      await pumpFrames(tester, 20);
      await tester.dragFrom(const Offset(200, 330), const Offset(0, -150));
      await pumpFrames(tester, 20);
      expect(tester.getTopLeft(player).dy, lessThan(top - 100));
      await closeVideoApp(tester, app);
    }
  });

  testWidgets('手机：选集多时打开就滚到正在播放的一集，作品名与标题不动', (tester) async {
    for (final style in _phones) {
      final (app, _) = await videoApp(
        tester,
        style: style,
        onDetail: (_) async => videoDetail(episodes: 200),
        progress: (unit: unitId(1, 150), position: 1000),
      );
      openItem(app);
      await pumpFrames(tester);
      final cell = tester.getRect(find.text('第150集'));
      expect(cell.top, greaterThan(400));
      expect(cell.bottom, lessThan(844));
      expect(find.text('详情 ›').hitTestable(), findsOneWidget);
      expect(find.text('倒序').hitTestable(), findsOneWidget);
      await closeVideoApp(tester, app);
    }
  });

  testWidgets('手机：只有一集时没有选集与「详情」，直接显示简介', (tester) async {
    for (final style in _phones) {
      final (app, _) = await videoApp(
        tester,
        style: style,
        onDetail: (_) async => videoDetail(lines: 1, episodes: 1),
      );
      openItem(app);
      await pumpFrames(tester);
      expect(find.byType(VideoEpisodePanel), findsNothing);
      expect(find.text('详情 ›'), findsNothing);
      expect(find.byType(VideoInlineDetail), findsOneWidget);
      await closeVideoApp(tester, app);
    }
  });

  // 横版图片在详情里仍是横版，竖版与方形用 96×128 的竖版格子。
  for (final style in _phones) {
    for (final (image, size) in const [
      ('640x360', Size(160, 90)),
      ('300x400', Size(96, 128)),
      ('400x400', Size(96, 128)),
    ]) {
      for (final single in [false, true]) {
        final where = single ? '页面内详情' : '详情面板';
        testWidgets('${style.name}：$where的封面 $image', (tester) async {
          final (app, _) = await videoApp(
            tester,
            style: style,
            app: styledVideoApp(style, Brightness.light, 1),
            images: SizedImageLoader(patterned: true),
            onDetail: (_) async => videoDetail(
              lines: single ? 1 : 2,
              episodes: single ? 1 : 12,
              cover: coverUrl(image),
            ),
          );
          openItem(app);
          await pumpFrames(tester);
          if (!single) {
            await tester.tap(find.text('详情 ›'));
            await pumpFrames(tester, 20);
          }
          await decodeImages(tester);
          final cover = find.descendant(
            of: find.byType(single ? VideoInlineDetail : VideoDetailContent),
            matching: find.byType(CoverImage),
          );
          expect(tester.getSize(cover), size);
          expect(tester.takeException(), isNull);
          await shot(
            tester,
            find.byKey(videoShotBoundary),
            'cover-${style.name}-$image-${single ? 'inline' : 'sheet'}',
          );
          await closeVideoApp(tester, app);
        });
      }
    }
  }

  testWidgets('视频没有「查看详情」', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.fluent,
      size: const Size(1200, 800),
      progress: (unit: unitId(1, 3), position: 1000),
    );
    app.router.go(MeRoutes.history);
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(find.text(videoTitle)),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('删除记录'), findsWidgets);
    expect(find.text('查看详情'), findsNothing);
    await closeVideoApp(tester, app);

    final (phone, _) = await videoApp(
      tester,
      style: AppPlatformStyle.material,
      progress: (unit: unitId(1, 3), position: 1000),
    );
    for (final origin in [MeRoutes.history, Routes.library]) {
      phone.router.go(origin);
      await tester.pumpAndSettle();
      await tester.longPress(find.text(videoTitle).first);
      await tester.pumpAndSettle();
      expect(find.text('详情'), findsNothing, reason: origin);
      expect(find.text('查看详情'), findsNothing, reason: origin);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(players, isEmpty);
    await closeVideoApp(tester, phone);
  });

  group('平板横屏', () {
    for (final style in _phones) {
      final material = style == AppPlatformStyle.material;
      testWidgets('${style.name}：画面居中，信息在右栏，详情盖住右栏', (tester) async {
        final (app, players) = await videoApp(
          tester,
          style: style,
          size: const Size(1280, 800),
        );
        openItem(app);
        await pumpFrames(tester, 60);
        final picture = find.byKey(const ValueKey('video-picture'));
        final column = tester.getRect(find.byType(VideoDetailSheet));
        expect(column.left, 960);
        expect(column.right, 1280);
        expect(column.bottom, 800);
        final rect = tester.getRect(picture);
        // 播放器占满左侧，画面在里面按比例居中。
        expect(rect, Rect.fromLTRB(0, column.top, 960, 800));
        expect(find.byType(VideoWideInfo), findsNothing);

        // 收藏与下载在作品名右侧，下面一行占满宽。
        final title = tester.getRect(find.text(videoTitle));
        final details = tester.getRect(find.text('详情 ›'));
        final download = tester.getRect(
          material ? findTooltip('下载') : find.byType(CupertinoRoundButton).last,
        );
        expect(title.left, 976);
        expect(title.center.dy, closeTo(download.center.dy, 1));
        // 按钮外观高 40 / 44。
        expect(details.top, greaterThan(download.center.dy + 20));
        expect(download.center.dx, closeTo(material ? 1244 : 1242, .5));

        // 点作品名也能打开；画面不动，播放不中断。
        await tester.tap(find.text(videoTitle));
        await pumpFrames(tester, 20);
        final sheet = find.byKey(const ValueKey('video-detail-sheet'));
        expect(tester.getRect(sheet), column);
        expect(tester.getRect(picture), rect);
        expect(find.text('第2集').hitTestable(), findsNothing);
        final next = find
            .byIcon(material ? Icons.skip_next : Icons.skip_next_rounded)
            .hitTestable();
        if (next.evaluate().isEmpty) {
          // 控件已自动隐藏，点画面唤出。
          await tester.tapAt(rect.topLeft + const Offset(100, 100));
          await pumpFrames(tester, 10);
        }
        await tester.tap(next);
        await pumpFrames(tester);
        expect(sheet, findsOneWidget);
        expect(players.single.starts, hasLength(2));
        expect(players.single.pauses, 0);
        if (material) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(findTooltip('关闭'));
        }
        await pumpFrames(tester, 20);
        expect(sheet, findsNothing);
        expect(find.byType(VideoPage), findsOneWidget);
        expect(find.text('第2集').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await closeVideoApp(tester, app);
      });

      testWidgets('${style.name}：窗口很矮时也放得下；只有一集时直接显示详情', (tester) async {
        final (app, _) = await videoApp(
          tester,
          style: style,
          size: const Size(1280, 480),
          onDetail: (_) async => videoDetail(lines: 1, episodes: 1),
        );
        openItem(app);
        await pumpFrames(tester, 60);
        final picture = tester.getRect(
          find.byKey(const ValueKey('video-picture')),
        );
        expect(picture.bottom, 480);
        expect(find.byType(VideoInlineDetail), findsOneWidget);
        expect(find.text('详情 ›'), findsNothing);
        expect(tester.takeException(), isNull);
        await closeVideoApp(tester, app);
      });
    }
  });

  group('详情面板', () {
    Rect area(WidgetTester tester) =>
        tester.getRect(find.byType(VideoDetailSheet));
    final sheet = find.byKey(const ValueKey('video-detail-sheet'));

    for (final style in _phones) {
      testWidgets('${style.name}：铺满画面下方，用关闭按钮关闭，播放不中断', (tester) async {
        final (app, players) = await videoApp(tester, style: style);
        openItem(app);
        await pumpFrames(tester);
        await tester.tap(find.text('详情 ›'));
        await pumpFrames(tester, 20);
        expect(tester.getRect(sheet), area(tester));
        if (style == AppPlatformStyle.cupertino) {
          // 浮动卡片：四周各留 8，标题栏距上边 16，关闭在左。
          final card = area(tester).deflate(8);
          expect(
            tester.getRect(
              find
                  .descendant(
                    of: sheet,
                    matching: find.byType(ClipRSuperellipse),
                  )
                  .first,
            ),
            card,
          );
          expect(
            tester.getRect(findTooltip('关闭')),
            Rect.fromLTWH(card.left + 16, card.top + 16, 44, 44),
          );
        }
        expect(find.text('第2集').hitTestable(), findsNothing);
        if (style == AppPlatformStyle.material) {
          // 往下拖不会关闭。
          await tester.dragFrom(
            tester.getTopLeft(sheet) + const Offset(80, 24),
            const Offset(0, 300),
          );
          await pumpFrames(tester, 20);
          expect(tester.getRect(sheet), area(tester));
        }
        await tester.tap(findTooltip('关闭'));
        await pumpFrames(tester, 20);
        expect(sheet, findsNothing);
        expect(find.text('第2集').hitTestable(), findsOneWidget);
        expect(players.single.pauses, 0);
        await closeVideoApp(tester, app);
      });

      for (final (reduce, side) in const [
        (false, false),
        (true, false),
        (false, true),
        (true, true),
      ]) {
        final from = side ? '平板从右边' : '手机从底部';
        testWidgets('${style.name}：$from弹出与收起逐帧，减弱动态 $reduce', (tester) async {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: reduce);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          final material = style == AppPlatformStyle.material;
          final (app, _) = await videoApp(
            tester,
            style: style,
            size: side ? const Size(1280, 800) : const Size(390, 844),
          );
          openItem(app);
          await pumpFrames(tester);
          final boundary = find
              .ancestor(
                of: find.byType(VideoPage),
                matching: find.byType(RepaintBoundary),
              )
              .first;

          Future<void> run({required bool open}) async {
            await tester.tap(open ? find.text('详情 ›') : findTooltip('关闭'));
            await tester.pump();
            for (var ms = 0; ms <= 320; ms += 40) {
              final from = open ? 0.0 : 1.0;
              final to = 1 - from;
              final double expected;
              if (reduce) {
                expected = material
                    ? to
                    : from + (to - from) * (ms / 250).clamp(0, 1);
              } else if (material) {
                expected = springAt(
                  open
                      ? Springs.expressiveDefaultSpatial
                      : Springs.expressiveFastEffects,
                  from,
                  to,
                  ms,
                );
              } else {
                expected = CupertinoMotion.modal
                    .simulation(from: from, to: to, velocity: 0)
                    .x(ms / 1000);
              }
              final visible = sheet.evaluate().isNotEmpty;
              final box = area(tester);
              if (reduce && !material) {
                final opacity = !visible
                    ? 0.0
                    : tester
                          .widget<Opacity>(
                            find
                                .ancestor(
                                  of: sheet,
                                  matching: find.byType(Opacity),
                                )
                                .first,
                          )
                          .opacity;
                expect(opacity, closeTo(expected, .01), reason: '$ms ms');
                if (visible) expect(tester.getRect(sheet), box);
              } else {
                final at = visible ? tester.getRect(sheet) : null;
                final shown = switch (at) {
                  null => 0.0,
                  _ when side => 1 - (at.left - box.left) / box.width,
                  _ => 1 - (at.top - box.top) / box.height,
                };
                // 只朝一个方向移动。
                if (at != null) {
                  expect(side ? at.top : at.left, side ? box.top : box.left);
                }
                // 弹簧越过终点的部分截掉，面板底下不露缝。
                expect(
                  shown,
                  closeTo(expected.clamp(0, 1), .01),
                  reason: '$ms ms',
                );
              }
              await shot(
                tester,
                boundary,
                'sheet-${side ? 'side-' : ''}${style.name}-'
                '${reduce ? 'reduce' : 'full'}-'
                '${open ? 'open' : 'close'}-${'$ms'.padLeft(3, '0')}',
              );
              await tester.pump(const Duration(milliseconds: 40));
            }
            await pumpFrames(tester, 20);
          }

          await run(open: true);
          await run(open: false);
          await closeVideoApp(tester, app);
        });
      }
    }

    for (final (side, reduce) in const [
      (false, false),
      (false, true),
      (true, false),
      (true, true),
    ]) {
      final way = side ? 'iPad 向右滑' : 'iPhone 往下拉';
      testWidgets('$way关闭：跟手，松手后回位或关闭，减弱动态 $reduce', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduce);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final (app, players) = await videoApp(
          tester,
          style: AppPlatformStyle.cupertino,
          size: side ? const Size(1280, 800) : const Size(390, 844),
        );
        openItem(app);
        await pumpFrames(tester);
        final boundary = find
            .ancestor(
              of: find.byType(VideoPage),
              matching: find.byType(RepaintBoundary),
            )
            .first;
        await tester.tap(find.text('详情 ›'));
        await pumpFrames(tester, 20);
        final box = area(tester);
        final extent = side ? box.width : box.height;
        Offset along(double d) => side ? Offset(d, 0) : Offset(0, d);
        double moved() {
          final rect = tester.getRect(sheet);
          return side ? rect.left - box.left : rect.top - box.top;
        }

        // 慢慢拖到 [distance] 再停住松手，速度为 0。
        Future<void> pull(double distance) async {
          final hand = await tester.startGesture(
            box.topLeft + const Offset(90, 40),
          );
          await hand.moveBy(along(kTouchSlop + 1));
          await tester.pump();
          final start = moved();
          for (var i = 1; i <= 10; i++) {
            await hand.moveBy(
              along(distance / 10),
              timeStamp: Duration(milliseconds: 40 * i),
            );
            await tester.pump(const Duration(milliseconds: 40));
            expect(moved(), closeTo(start + distance / 10 * i, .5));
          }
          await hand.moveBy(
            Offset.zero,
            timeStamp: const Duration(milliseconds: 900),
          );
          await hand.up(timeStamp: const Duration(milliseconds: 900));
          await tester.pump();
        }

        Future<void> frames(String name) async {
          for (var ms = 0; ms <= 240; ms += 40) {
            await shot(
              tester,
              boundary,
              'swipe-${side ? 'side' : 'phone'}-${reduce ? 'reduce' : 'full'}-'
              '$name-${'$ms'.padLeft(3, '0')}',
            );
            await tester.pump(const Duration(milliseconds: 40));
          }
          await pumpFrames(tester, 20);
        }

        // 没过一半：弹回。
        await pull(extent * .3);
        final from = moved() / extent;
        if (reduce) {
          expect(from, 0);
        } else {
          await tester.pump(const Duration(milliseconds: 80));
          expect(
            moved() / extent,
            closeTo(
              CupertinoMotion.modal
                  .simulation(from: from, to: 0, velocity: 0)
                  .x(.08),
              .01,
            ),
          );
        }
        await frames('back');
        expect(tester.getRect(sheet), box);

        // 过了一半：关闭，途中不回头。
        await pull(extent * .6);
        final released = moved();
        await tester.pump(const Duration(milliseconds: 80));
        if (reduce) {
          expect(moved(), released);
          expect(
            tester
                .widget<Opacity>(
                  find
                      .ancestor(of: sheet, matching: find.byType(Opacity))
                      .first,
                )
                .opacity,
            closeTo(1 - 80 / 250, .01),
          );
        } else {
          expect(moved(), greaterThan(released));
        }
        await frames('close');
        expect(sheet, findsNothing);
        expect(find.text('第2集').hitTestable(), findsOneWidget);
        expect(players.single.pauses, 0);

        // 再打开时在原位；快速一划，距离不到一半也关闭。
        await tester.tap(find.text('详情 ›'));
        await pumpFrames(tester, 20);
        expect(tester.getRect(sheet), box);
        await tester.flingFrom(
          box.topLeft + const Offset(90, 40),
          along(extent * .25),
          1500,
        );
        await pumpFrames(tester, 20);
        expect(sheet, findsNothing);
        expect(tester.takeException(), isNull);
        await closeVideoApp(tester, app);
      });
    }

    testWidgets('iPhone 从简介往下拉：到顶时移动面板，没到顶时只滚动', (tester) async {
      final (app, _) = await videoApp(
        tester,
        style: AppPlatformStyle.cupertino,
        // 矮屏，简介放不下。
        size: const Size(390, 480),
      );
      openItem(app);
      await pumpFrames(tester);
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      final box = area(tester);
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: sheet, matching: find.byType(Scrollable)).first,
      );
      expect(scroll.position.maxScrollExtent, greaterThan(20));
      final content = box.center + const Offset(0, 20);

      // 到顶：拉开面板；同一次拖动推回原位后接着滚动内容。
      var hand = await tester.startGesture(content);
      await hand.moveBy(const Offset(0, 30));
      await hand.moveBy(const Offset(0, 50));
      await tester.pump();
      expect(tester.getRect(sheet).top, greaterThan(box.top + 40));
      expect(scroll.position.pixels, 0);
      await hand.moveBy(const Offset(0, -95));
      await tester.pump();
      expect(tester.getRect(sheet), box);
      expect(scroll.position.pixels, greaterThan(0));
      await hand.up();
      await pumpFrames(tester, 20);

      // 没到顶：只滚动。
      scroll.position.jumpTo(20);
      hand = await tester.startGesture(content);
      await hand.moveBy(const Offset(0, 30));
      await hand.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(tester.getRect(sheet), box);
      await hand.up();
      await pumpFrames(tester, 20);
      expect(tester.getRect(sheet), box);
      expect(scroll.position.pixels, 0);

      // 到顶后往下一甩：关闭。
      await tester.flingFrom(content, const Offset(0, 80), 1500);
      await pumpFrames(tester, 20);
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
      await closeVideoApp(tester, app);
    });

    testWidgets('安卓系统返回先关面板，再离开；换集时面板不关', (tester) async {
      final (app, _) = await videoApp(tester, style: AppPlatformStyle.material);
      openItem(app);
      await pumpFrames(tester);
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      await tester.tap(find.byIcon(Icons.skip_next));
      await pumpFrames(tester);
      expect(sheet, findsOneWidget);
      expect(playing(tester), '第2集');
      await tester.binding.handlePopRoute();
      await pumpFrames(tester, 20);
      expect(sheet, findsNothing);
      expect(find.byType(VideoPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await pumpFrames(tester, 20);
      expect(find.byType(VideoPage), findsNothing);
      await closeVideoApp(tester, app);
    });

    testWidgets('iOS 面板开着也能返回上一页', (tester) async {
      final (app, _) = await videoApp(
        tester,
        style: AppPlatformStyle.cupertino,
      );
      openItem(app);
      await pumpFrames(tester);
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      await tester.binding.handlePopRoute();
      await pumpFrames(tester, 20);
      expect(find.byType(VideoPage), findsNothing);
      await closeVideoApp(tester, app);
    });

    testWidgets('变成平板横屏时还在，变成平板竖屏时关闭，变回手机后不再打开', (tester) async {
      final (app, _) = await videoApp(tester, style: AppPlatformStyle.material);
      openItem(app);
      await pumpFrames(tester);
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      tester.view.physicalSize = const Size(1280, 800);
      await pumpFrames(tester);
      expect(tester.getRect(sheet).width, 320);
      tester.view.physicalSize = const Size(800, 1280);
      await pumpFrames(tester);
      expect(sheet, findsNothing);
      tester.view.physicalSize = const Size(390, 844);
      await pumpFrames(tester);
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
      await closeVideoApp(tester, app);
    });

    testWidgets('读屏：打开后读不到下面的选集', (tester) async {
      final handle = tester.ensureSemantics();
      final (app, _) = await videoApp(tester, style: AppPlatformStyle.material);
      openItem(app);
      await pumpFrames(tester);
      expect(find.semantics.byLabel('第2集'), findsOne);
      await tester.tap(find.text('详情 ›'));
      await pumpFrames(tester, 20);
      expect(find.semantics.byLabel('第2集'), findsNothing);
      expect(find.semantics.byLabel('关闭'), findsOne);
      handle.dispose();
      await closeVideoApp(tester, app);
    });
  });
}
