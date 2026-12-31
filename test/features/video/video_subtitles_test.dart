import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/subtitle/subtitle_parser.dart' show parseSubtitle;
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_subtitles.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/video/subtitle_providers.dart';
import 'package:tsumugi/sources/model/content.dart';

import '../../native_tree.dart';

const _subs = [
  SubtitleRef(url: '/zh.srt', lang: '简体中文'),
  SubtitleRef(url: '/en.vtt', lang: 'English'),
  SubtitleRef(url: '/x.ass'),
];

const _embedded = [
  EmbeddedSubtitle('1', title: 'HLS Chinese', language: 'zh'),
  EmbeddedSubtitle('2', language: 'ja'),
  EmbeddedSubtitle('3'),
];

SubtitleDocument _doc() => SubtitleDocument(SubtitleFormat.srt, const [
  SubtitleCue(Duration(seconds: 1), Duration(seconds: 2), '第一条'),
  SubtitleCue(Duration(seconds: 3), Duration(seconds: 4), '第二条'),
]);

void main() {
  group('标签', () {
    test('外挂字幕：lang，缺省为“字幕 n”', () {
      expect(externalSubtitleLabel(_subs, 0), '简体中文');
      expect(externalSubtitleLabel(_subs, 2), '字幕 3');
      expect(
        externalSubtitleLabel(const [SubtitleRef(url: '/a', lang: '  ')], 0),
        '字幕 1',
      );
    });

    test('内嵌轨：名称 → 语言 → “内嵌字幕 n”', () {
      expect(embeddedSubtitleLabel(_embedded, 0), 'HLS Chinese');
      expect(embeddedSubtitleLabel(_embedded, 1), 'ja');
      expect(embeddedSubtitleLabel(_embedded, 2), '内嵌字幕 3');
    });

    test('按标签、名称或语言匹配内嵌轨（不区分大小写）', () {
      expect(matchEmbeddedSubtitle(_embedded, 'hls chinese'), 0);
      expect(matchEmbeddedSubtitle(_embedded, 'ZH'), 0);
      expect(matchEmbeddedSubtitle(_embedded, 'ja'), 1);
      expect(matchEmbeddedSubtitle(_embedded, '内嵌字幕 3'), 2);
      expect(matchEmbeddedSubtitle(_embedded, 'fr'), -1);
    });
  });

  test('同名内嵌轨附上序号，可分别匹配', () {
    const dup = [
      EmbeddedSubtitle('1', language: 'zh'),
      EmbeddedSubtitle('2', language: 'zh'),
      EmbeddedSubtitle('3', language: 'ja'),
      EmbeddedSubtitle('4', language: 'ZH'),
    ];
    expect(
      [for (var i = 0; i < dup.length; i++) embeddedSubtitleLabel(dup, i)],
      ['zh', 'zh 2', 'ja', 'ZH 3'],
    );
    expect(matchEmbeddedSubtitle(dup, 'zh'), 0);
    expect(matchEmbeddedSubtitle(dup, 'zh 2'), 1);
    expect(matchEmbeddedSubtitle(dup, 'zh 3'), 3);
    expect(
      pickSubtitle(
        preference: const SubtitleLabel('zh 2'),
        external: const [],
        embedded: dup,
      ),
      const SubtitleChoiceEmbedded('zh 2'),
    );
  });

  group('pickSubtitle（按源记住的选择）', () {
    SubtitleChoice pick(
      SubtitlePreference? p, {
      List<SubtitleRef> external = _subs,
      List<EmbeddedSubtitle> embedded = _embedded,
      Set<int> failed = const {},
    }) => pickSubtitle(
      preference: p,
      external: external,
      embedded: embedded,
      failed: failed,
    );

    test('没有记录：第一条外挂字幕；没有外挂字幕则关闭（内嵌轨不自动选）', () {
      expect(pick(null), const SubtitleChoiceExternal(0));
      expect(pick(null, external: const []), const SubtitleChoiceOff());
    });

    test('记录为关闭', () {
      expect(pick(const SubtitleOff()), const SubtitleChoiceOff());
    });

    test('记录为标签：先外挂字幕，再内嵌轨', () {
      expect(
        pick(const SubtitleLabel('english')),
        const SubtitleChoiceExternal(1),
      );
      expect(
        pick(const SubtitleLabel('字幕 3')),
        const SubtitleChoiceExternal(2),
      );
      expect(
        pick(const SubtitleLabel('HLS Chinese')),
        const SubtitleChoiceEmbedded('HLS Chinese'),
      );
      expect(
        pick(const SubtitleLabel('zh')),
        const SubtitleChoiceEmbedded('HLS Chinese'),
      );
    });

    test('记住的标签不是外挂字幕、轨道列表未确定：先关闭，不去取外挂字幕', () {
      SubtitleChoice early(String label) => pickSubtitle(
        preference: SubtitleLabel(label),
        external: _subs,
        embedded: const [],
        embeddedKnown: false,
      );
      expect(early('zh'), const SubtitleChoiceOff());
      expect(early('English'), const SubtitleChoiceExternal(1));
      expect(
        pickSubtitle(
          preference: null,
          external: _subs,
          embedded: const [],
          embeddedKnown: false,
        ),
        const SubtitleChoiceExternal(0),
      );
    });

    test('标签找不到：回到默认规则', () {
      expect(
        pick(const SubtitleLabel('Français')),
        const SubtitleChoiceExternal(0),
      );
      expect(
        pick(const SubtitleLabel('Français'), external: const []),
        const SubtitleChoiceOff(),
      );
    });

    test('跳过加载失败的外挂字幕', () {
      expect(pick(null, failed: {0}), const SubtitleChoiceExternal(1));
      expect(
        pick(const SubtitleLabel('简体中文'), failed: {0}),
        const SubtitleChoiceExternal(1),
      );
      expect(pick(null, failed: {0, 1, 2}), const SubtitleChoiceOff());
    });

    test('选择 → 记住的偏好', () {
      expect(
        subtitlePreferenceFor(const SubtitleChoiceOff(), _subs),
        const SubtitleOff(),
      );
      expect(
        subtitlePreferenceFor(const SubtitleChoiceExternal(2), _subs),
        const SubtitleLabel('字幕 3'),
      );
      expect(
        subtitlePreferenceFor(const SubtitleChoiceEmbedded('ja'), _subs),
        const SubtitleLabel('ja'),
      );
    });
  });

  group('偏好存储', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tsumugi_subs'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('按源保存与读取；文件损坏时视为没有记录', () async {
      final file = File('${dir.path}/sub/video_subtitles.json');
      final store = FileSubtitlePreferencesStore(() async => file);
      expect(await store.load('a'), isNull);
      await store.save('a', const SubtitleLabel('简体中文'));
      await store.save('b', const SubtitleOff());
      final reopened = FileSubtitlePreferencesStore(() async => file);
      expect(await reopened.load('a'), const SubtitleLabel('简体中文'));
      expect(await reopened.load('b'), const SubtitleOff());
      expect(await reopened.load('c'), isNull);

      file.writeAsStringSync('{not json');
      expect(await reopened.load('a'), isNull);
      await reopened.save('a', const SubtitleOff());
      expect(await reopened.load('a'), const SubtitleOff());
    });

    test('连续快速保存：按调用顺序生效，文件始终是合法 JSON', () async {
      final file = File('${dir.path}/video_subtitles.json');
      final store = FileSubtitlePreferencesStore(() async => file);
      await Future.wait([
        for (var i = 0; i < 20; i++)
          store.save(i.isEven ? 'a' : 'b', SubtitleLabel('l$i')),
      ]);
      final reopened = FileSubtitlePreferencesStore(() async => file);
      expect(await reopened.load('a'), const SubtitleLabel('l18'));
      expect(await reopened.load('b'), const SubtitleLabel('l19'));
      expect(File('${file.path}.tmp').existsSync(), isFalse);
    });

    test('未知的记录形状被忽略', () {
      expect(SubtitlePreference.fromJson({'label': 3}), isNull);
      expect(SubtitlePreference.fromJson('x'), isNull);
      expect(SubtitlePreference.fromJson({'off': false}), isNull);
    });
  });

  group('VideoSubtitleController', () {
    late ValueNotifier<VideoPlaybackState> playback;
    late StreamController<List<String>> embedded;
    late VideoSubtitleController controller;

    setUp(() {
      playback = ValueNotifier(const VideoPlaybackState());
      embedded = StreamController<List<String>>.broadcast(sync: true);
      controller = VideoSubtitleController(
        playback: playback,
        embeddedText: embedded.stream,
      );
    });
    tearDown(() {
      controller.dispose();
      embedded.close();
      playback.dispose();
    });

    void at(int ms) => playback.value = VideoPlaybackState(
      position: Duration(milliseconds: ms),
    );

    testWidgets('加载失败的说明占用字幕的位置，5 s 后消失，改选字幕时立即消失', (tester) async {
      controller.showNotice('字幕“中文”加载失败：超时');
      at(1500);
      expect(controller.value.single.text, '字幕“中文”加载失败：超时');
      await tester.pump(const Duration(milliseconds: 4900));
      expect(controller.value, isNotEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, isEmpty);

      controller.showNotice('失败');
      controller.showDocument(_doc());
      expect(controller.value.single.text, '第一条');
    });

    test('外挂字幕随播放位置变化', () {
      controller.showDocument(_doc());
      expect(controller.value, isEmpty);
      at(1500);
      expect(controller.value.single.text, '第一条');
      at(2500);
      expect(controller.value, isEmpty);
      at(3000);
      expect(controller.value.single.text, '第二条');
      controller.hide();
      expect(controller.value, isEmpty);
    });

    test('内嵌轨显示播放器报告的文字；不显示时忽略', () {
      embedded.add(['ignored', '']);
      expect(controller.value, isEmpty);
      controller.showEmbedded();
      expect(controller.value.single.text, 'ignored');
      embedded.add(['  HLS subtitle 1\n', '']);
      final cue = controller.value.single;
      expect(cue.text, 'HLS subtitle 1');
      expect(cue.position, SubtitlePosition.bottom);
      expect(cue.spans, const [SubtitleSpan('HLS subtitle 1')]);
      // 换回外挂字幕：不再显示内嵌文字。
      at(1200);
      controller.showDocument(_doc());
      expect(controller.value.single.text, '第一条');
      embedded.add(['HLS subtitle 2', '']);
      expect(controller.value.single.text, '第一条');
    });

    test('文字相同时位置或样式变动仍会通知', () {
      const heading = 'WEBVTT\n\n00:00.000 --> 00:01.000';
      controller.showDocument(parseSubtitle('$heading\n<i>灯亮了</i>'));
      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.showDocument(parseSubtitle('$heading line:0\n<b>灯亮了</b>'));
      expect(notifications, 1);
      expect(controller.value.single.position, SubtitlePosition.top);
      expect(controller.value.single.spans, const [
        SubtitleSpan('灯亮了', bold: true),
      ]);
      at(500);
      expect(notifications, 1);
    });
  });

  testWidgets('VideoSubtitleOverlay：显示文字、不拦截手势', (tester) async {
    final cues = ValueNotifier<List<SubtitleCue>>(const []);
    addTearDown(cues.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
              ),
            ),
            Positioned.fill(child: VideoSubtitleOverlay(cues: cues)),
          ],
        ),
      ),
    );
    expect(find.byKey(const ValueKey('video-subtitle-text')), findsNothing);
    cues.value = const [
      SubtitleCue(Duration.zero, Duration(seconds: 1), '第一行\n第二行'),
    ];
    await tester.pump();
    final shown = tester.widget<Text>(
      find.byKey(const ValueKey('video-subtitle-text')),
    );
    expect(shown.textSpan!.toPlainText(), '第一行\n第二行');
    // 字幕层是 IgnorePointer：点击落到下面的手势上。
    await tester.tap(
      find.byKey(const ValueKey('video-subtitle-text')),
      warnIfMissed: false,
    );
    expect(taps, 1);
    cues.value = const [];
    await tester.pump();
    expect(find.byKey(const ValueKey('video-subtitle-text')), findsNothing);
  });

  testWidgets('VideoSubtitleOverlay：iOS 26 起由系统画，描边在白字下面', (tester) async {
    final cues = ValueNotifier([
      const SubtitleCue(Duration.zero, Duration(seconds: 1), '第一行\n第二行'),
    ]);
    addTearDown(cues.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nativeShellProvider.overrideWithValue(true)],
        child: MaterialApp(
          home: Material(child: VideoSubtitleOverlay(cues: cues)),
        ),
      ),
    );
    final canvas = findNative(tester, 'canvas', (_) => true)!;
    final commands = [
      for (final command in (canvas.node['props']! as Map)['commands']! as List)
        command as Map,
    ];
    // 每行 8 份黑字、1 份白字，白字最后画。
    expect(commands, hasLength(18));
    expect(commands.take(16).map((c) => c['color']).toSet(), {0xFF000000});
    expect(commands.skip(16).map((c) => c['text']), ['第一行', '第二行']);
    expect(
      commands[17]['y'] as double,
      greaterThan(commands[16]['y'] as double),
    );
    expect(find.byKey(const ValueKey('video-subtitle-text')), findsOneWidget);
  });

  testWidgets('VideoSubtitleOverlay：小画面里底部字幕也不压到控件', (tester) async {
    final cues = ValueNotifier([
      const SubtitleCue(Duration.zero, Duration(seconds: 1), '字幕'),
    ]);
    addTearDown(cues.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 640,
            height: 360,
            child: VideoSubtitleOverlay(cues: cues, minBottom: 88),
          ),
        ),
      ),
    );
    final area = tester.getRect(find.byType(VideoSubtitleOverlay));
    final text = tester.getRect(
      find.byKey(const ValueKey('video-subtitle-text')),
    );
    expect(area.bottom - text.bottom, 88);
  });

  testWidgets('VideoSubtitleOverlay：三组位置、组内顺序与描边填充样式', (tester) async {
    final doc = parseSubtitle('''
WEBVTT

00:00.000 --> 00:04.000 line:0
<b>甲</b><i>乙</i><u>丙</u>

00:00.000 --> 00:04.000 line:50%
中间

00:00.000 --> 00:04.000
底部

00:01.000 --> 00:04.000 line:0
后来
''');
    final cues = ValueNotifier(doc.cuesAt(const Duration(seconds: 2)));
    addTearDown(cues.dispose);
    await tester.pumpWidget(
      MaterialApp(home: VideoSubtitleOverlay(cues: cues)),
    );
    final top = find.byKey(const ValueKey('video-subtitle-top-text'));
    final middle = find.byKey(const ValueKey('video-subtitle-middle-text'));
    final bottom = find.byKey(const ValueKey('video-subtitle-text'));
    expect(top, findsOneWidget);
    expect(middle, findsOneWidget);
    expect(bottom, findsOneWidget);
    expect(tester.getTopLeft(top).dy, greaterThanOrEqualTo(40));
    expect(tester.getCenter(top).dy, lessThan(tester.getCenter(middle).dy));
    expect(tester.getCenter(middle).dy, lessThan(tester.getCenter(bottom).dy));
    expect(
      tester.getCenter(middle).dy,
      closeTo(tester.getSize(find.byType(VideoSubtitleOverlay)).height / 2, 1),
    );

    final fill = tester.widget<Text>(top).textSpan! as TextSpan;
    expect(fill.toPlainText(), '甲乙丙\n后来');
    final children = fill.children!.cast<TextSpan>();
    expect(children[0].style!.fontWeight, FontWeight.bold);
    expect(children[1].style!.fontStyle, FontStyle.italic);
    expect(children[2].style!.decoration, TextDecoration.underline);
    final stroke = tester
        .widgetList<Text>(find.byType(Text))
        .singleWhere(
          (text) =>
              text.style?.foreground?.style == PaintingStyle.stroke &&
              text.textSpan?.toPlainText() == fill.toPlainText(),
        );
    expect((stroke.textSpan! as TextSpan).children, children);

    cues.value = const [];
    await tester.pump();
    expect(top, findsNothing);
    expect(middle, findsNothing);
    expect(bottom, findsNothing);
    expect(find.byType(Text), findsNothing);
  });
}
