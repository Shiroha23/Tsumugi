import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/video/player/video_episode_panel.dart';
import 'package:tsumugi/features/video/player/video_playlist.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/sources/model/common.dart';

void main() {
  final playlist = VideoPlaylist(
    const Detail(
      id: 'x',
      title: 't',
      groups: [
        UnitGroup(
          name: '线路 A',
          units: [
            Unit(id: 'a1', title: '第 1 集'),
            Unit(id: 'a2', title: '第 2 集'),
          ],
        ),
        UnitGroup(
          name: '线路 B',
          units: [Unit(id: 'b1', title: '第 1 集')],
        ),
      ],
    ),
  );

  Future<(List<EpisodeLocation>, List<int>)> pump(
    WidgetTester tester,
    VideoPlaylist playlist,
    EpisodeLocation? current, {
    Set<String> read = const {},
  }) async {
    final opened = <EpisodeLocation>[];
    final lines = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        // 安卓的面板见 test/app/android_video_test.dart。
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: VideoEpisodePanel(
            playlist: playlist,
            current: current,
            readUnitIds: read,
            onOpen: opened.add,
            onSwitchLine: lines.add,
          ),
        ),
      ),
    );
    return (opened, lines);
  }

  testWidgets('列出当前线路的剧集，标出正在播放与已看', (tester) async {
    await pump(tester, playlist, (line: 0, index: 0), read: {'a2'});
    expect(find.text('剧集 2'), findsOneWidget);
    expect(find.text('线路 A'), findsOneWidget);
    expect(find.text('线路 B'), findsOneWidget);
    expect(find.bySemanticsLabel('第 1 集，正在播放'), findsOneWidget);
    expect(find.bySemanticsLabel('第 2 集，已看'), findsOneWidget);
  });

  testWidgets('点击剧集、切换线路', (tester) async {
    final (opened, lines) = await pump(tester, playlist, (line: 0, index: 0));
    await tester.tap(find.text('第 2 集'));
    // 正在播放的剧集与当前线路不可点。
    await tester.tap(find.text('第 1 集'));
    await tester.tap(find.text('线路 A'));
    await tester.tap(find.text('线路 B'));
    expect(opened, [(line: 0, index: 1)]);
    expect(lines, [1]);
  });

  testWidgets('第二条线路：列出该线路的剧集', (tester) async {
    await pump(tester, playlist, (line: 1, index: 0));
    expect(find.text('第 1 集'), findsOneWidget);
    expect(find.text('第 2 集'), findsNothing);
  });

  testWidgets('多于 5 条线路时从菜单里选', (tester) async {
    final many = VideoPlaylist(
      Detail(
        id: 'x',
        title: 't',
        groups: [
          for (var i = 1; i <= 6; i++)
            UnitGroup(
              name: '源 $i',
              units: [Unit(id: '$i', title: '第 1 集')],
            ),
        ],
      ),
    );
    final (_, lines) = await pump(tester, many, (line: 0, index: 0));
    expect(find.text('源 6'), findsNothing);
    await tester.tap(find.text('源 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('源 6'));
    await tester.pumpAndSettle();
    expect(lines, [5]);
  });

  testWidgets('单条线路时不显示线路选择', (tester) async {
    final single = VideoPlaylist(
      const Detail(
        id: 'x',
        title: 't',
        units: [Unit(id: '1', title: 'only')],
      ),
    );
    await pump(tester, single, null);
    expect(find.byType(AppSegmented<int>), findsNothing);
    expect(find.text('only'), findsOneWidget);
  });
}
