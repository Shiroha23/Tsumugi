import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/video/player/native_video_controls.dart';
import 'package:tsumugi/features/video/video_routes.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../../native_tree.dart';
import '../app_harness.dart';
import 'video_page_host.dart';

/// iPhone 的视频页（docs/design/ios.md §13）。
void main() {
  Future<(AppHarness, FakeVideoPlayer)> open(
    WidgetTester tester, {
    Size size = const Size(402, 874),
    Detail? detail,
    ({String unit, int position})? progress,
  }) async {
    tester.view.display.size = size;
    addTearDown(tester.view.display.reset);
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.cupertino,
      size: size,
      videoControls: true,
      nativeShell: true,
      progress: progress,
      onDetail: (_) async => detail ?? videoDetail(),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
    await pumpFrames(tester, 20);
    return (app, players.last);
  }

  bool has(WidgetTester tester, String type, String label) =>
      findNative(tester, type, (p) => p['label'] == label) != null;

  bool hasText(WidgetTester tester, String text) =>
      findNative(tester, 'text', (p) => p['text'] == text) != null;

  /// 播放控件都显示着；手势的提示平时不显示，不算。
  bool controlsVisible(WidgetTester tester) => tester
      .widgetList<CupertinoControlsFade>(find.byType(CupertinoControlsFade))
      .where((fade) => fade.child is! Align)
      .every((fade) => fade.visible);

  testWidgets('竖屏：控件、作品名与选集都是系统的', (tester) async {
    final (app, player) = await open(tester);
    expect(hasText(tester, videoTitle), isTrue);
    expect(find.text(videoTitle), findsNothing);
    expect(has(tester, 'button', '返回'), isTrue);

    await sendNativeTo(tester, 'button', '暂停', 'press');
    expect(player.state.playing, isFalse);

    // 拖动时画面不跳，松手才跳。
    final before = player.state.position;
    await sendNativeTo(tester, 'slider', '播放进度', 'editing', true);
    await sendNativeTo(tester, 'slider', '播放进度', 'change', 600.0);
    expect(player.state.position, before);
    expect(hasText(tester, '10:00'), isTrue);

    // 菜单里直接选倍速。
    await sendNativeTo(tester, 'button', '1.5×', 'press');
    expect(player.state.rate, 1.5);

    expect(has(tester, 'button', '第1集，正在播放'), isTrue);
    await sendNativeTo(tester, 'button', '第3集', 'press');
    await pumpFrames(tester, 20);
    expect(has(tester, 'button', '第3集，正在播放'), isTrue);
    await closeVideoApp(tester, app);
  });

  testWidgets('详情在系统表单里，简介与标签都有', (tester) async {
    final (app, _) = await open(tester);
    expect(hasText(tester, '奇幻'), isFalse);
    await sendNativeTo(tester, 'button', '详情', 'press');
    expect(hasText(tester, '奇幻'), isTrue);
    expect(hasText(tester, '白鹭工作室'), isTrue);
    await sendNativeTo(tester, 'button', '关闭', 'press');
    await pumpFrames(tester, 20);
    expect(hasText(tester, '奇幻'), isFalse);
    await closeVideoApp(tester, app);
  });

  testWidgets('集数很多时打开就滚到正在播放的一集，滚动后不再拉回', (tester) async {
    final (app, _) = await open(
      tester,
      detail: videoDetail(lines: 1, episodes: 400),
      progress: (unit: unitId(1, 300), position: 1000),
    );
    ({dynamic tree, Map<String, Object?> node}) scroll() =>
        findNative(tester, 'scroll', (p) => p['anchor'] == 'center')!;
    Object? target() => (scroll().node['props']! as Map)['targetId'];
    expect(target(), isNotNull);
    expect(has(tester, 'button', '第300集，正在播放'), isTrue);
    expect(has(tester, 'button', '第400集'), isTrue);
    scroll().tree.dispatch({
      'id': scroll().node['id'],
      'name': 'target',
      'value': 'episodes-2',
    });
    await sendNativeTo(tester, 'button', '倒序', 'press');
    expect(target(), isNull);
    await closeVideoApp(tester, app);
  });

  testWidgets('只有一集：没有选集与「详情」，直接显示简介', (tester) async {
    final (app, _) = await open(
      tester,
      detail: videoDetail(lines: 1, episodes: 1),
    );
    expect(has(tester, 'button', '详情'), isFalse);
    expect(hasText(tester, '奇幻'), isTrue);
    await closeVideoApp(tester, app);
  });

  testWidgets('横屏：点了菜单按钮控件先不隐藏，选中或过一会儿后恢复计时', (tester) async {
    final (app, player) = await open(tester, size: const Size(874, 402));
    expect(has(tester, 'button', '退出全屏'), isTrue);
    // 右上角最右边是倍速。
    final bar = tester.getRect(find.byType(NativeVideoTopBar));
    await tester.tapAt(bar.centerRight - const Offset(22, 0));
    await tester.pump(const Duration(seconds: 5));
    await pumpFrames(tester);
    expect(controlsVisible(tester), isTrue);

    await sendNativeTo(tester, 'button', '2.0×', 'press');
    expect(player.state.rate, 2);
    await tester.pump(const Duration(seconds: 4));
    await pumpFrames(tester, 20);
    expect(controlsVisible(tester), isFalse);
    await closeVideoApp(tester, app);
  });

  testWidgets('详情取不到：系统的导航栏与出错说明，重试后播放', (tester) async {
    var fail = true;
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.cupertino,
      size: const Size(402, 874),
      videoControls: true,
      nativeShell: true,
      onDetail: (_) async => fail
          ? throw const SourceException(SourceErrorCode.network)
          : videoDetail(),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
    await pumpFrames(tester, 20);
    expect(findNative(tester, 'navigation', (_) => true), isNotNull);
    expect(
      findNative(tester, 'contentUnavailable', (p) => p['title'] == '加载失败'),
      isNotNull,
    );
    expect(has(tester, 'button', '返回'), isTrue);
    fail = false;
    await sendNativeTo(tester, 'button', '重试', 'press');
    await pumpFrames(tester, 20);
    expect(players.single.starts, [Duration.zero]);
    await closeVideoApp(tester, app);
  });

  testWidgets('没有剧集：画面位置的说明由系统画', (tester) async {
    final (app, players) = await videoApp(
      tester,
      style: AppPlatformStyle.cupertino,
      size: const Size(402, 874),
      videoControls: true,
      nativeShell: true,
      onDetail: (_) async => videoDetail(lines: 0),
    );
    app.router.push(VideoRoutes.play(videoSource, videoItem)).ignore();
    await pumpFrames(tester, 20);
    expect(players, isEmpty);
    expect(hasText(tester, '没有剧集'), isTrue);
    await closeVideoApp(tester, app);
  });
}
