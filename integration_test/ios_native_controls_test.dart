// iOS 原生控件小样（#169 第 5 步，architecture §4.8.3）：在模拟器上核对第三方包给出的
// 标签栏、导航栏按钮、菜单、开关等是不是系统控件，以及读屏、降低透明度、滚动与旧系统回退。
//
// 只在 CI 的 macOS runner 上运行（device-tests.yml 手动触发时勾选 ios_native_controls）：
// 截图、点按、改系统设置都经 tool/ci/ios_sim_control.py。本文件不在 lib/ 里，不会进入发布产物。
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show OptionalMethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show Icons, MaterialApp, Scaffold;
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/features/common/cupertino_reader.dart';
import 'package:tsumugi/features/video/player/video_levels.dart';
import 'package:tsumugi/features/video/player/video_menu.dart';
import 'package:tsumugi/features/video/player/video_playback.dart';
import 'package:tsumugi/features/video/player/video_touch_controls.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import 'native_controls/page.dart';

const _control = String.fromEnvironment(
  'SIM_CONTROL',
  defaultValue: '127.0.0.1:8095',
);

/// 截图文件名前缀，区分设备：iphone26、ipad26、iphone18。
const _device = String.fromEnvironment('SHOT_PREFIX', defaultValue: 'ios');

final _report = <String, Object?>{};

Future<String> _host(String path, [Map<String, String>? query]) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.http(_control, path, query));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) throw HttpException('$path: $body');
    return body;
  } finally {
    client.close();
  }
}

Future<void> _wait(WidgetTester tester, [int milliseconds = 1500]) =>
    tester.pump(Duration(milliseconds: milliseconds));

Future<void> _shot(WidgetTester tester, String name) async {
  await _wait(tester);
  await tester.runAsync(() => _host('/shot', {'name': '$_device-$name'}));
}

/// 真实触摸：原生视图收不到 [WidgetTester] 的手势。
Future<void> _touch(WidgetTester tester, Finder finder, {double hold = 0.15}) =>
    _touchAt(tester, tester.getCenter(finder), hold: hold);

Future<void> _touchAt(
  WidgetTester tester,
  Offset point, {
  double hold = 0.15,
}) async {
  await tester.runAsync(
    () => _host('/tap', {
      'x': '${point.dx.round()}',
      'y': '${point.dy.round()}',
      'seconds': '$hold',
    }),
  );
  await _wait(tester);
}

/// 与旁白的触摸浏览同一种查询：手指放在 [finder] 中央时读到哪个元素。
Future<Object?> _elementAt(WidgetTester tester, Offset point) async =>
    tester.runAsync(() async {
      try {
        final raw = await _host('/element', {
          'x': '${point.dx.round()}',
          'y': '${point.dy.round()}',
        });
        final decoded = jsonDecode(raw);
        final node = decoded is List && decoded.isNotEmpty
            ? decoded.first
            : decoded;
        return node is Map
            ? {
                for (final key in ['type', 'role', 'AXLabel', 'AXValue'])
                  if (node[key] != null) key: node[key],
              }
            : raw;
      } on Object catch (error) {
        return 'error: $error';
      }
    });

Future<NativeControlsPageState> _open(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  bool native = true,
  bool controls = true,
}) async {
  final key = GlobalKey<NativeControlsPageState>();
  await tester.pumpWidget(
    NativeControlsPage(
      key: key,
      brightness: brightness,
      native: native,
      controls: controls,
    ),
  );
  await _wait(tester, 2500);
  return key.currentState!;
}

/// 惯性滚动时的帧耗时。模拟器只能跑 debug，数值只用来比较「有 / 没有原生视图」。
Future<Map<String, Object>> _scrollTimings(
  WidgetTester tester,
  NativeControlsPageState state,
) async {
  final timings = <FrameTiming>[];
  void collect(List<FrameTiming> frames) => timings.addAll(frames);
  state.scroll.jumpTo(0);
  await _wait(tester);
  WidgetsBinding.instance.addTimingsCallback(collect);
  for (final target in [1500.0, 0.0, 1500.0, 0.0]) {
    state.scroll.animateTo(
      target,
      duration: const Duration(seconds: 2),
      curve: Curves.linear,
    );
    await _wait(tester, 2200);
  }
  WidgetsBinding.instance.removeTimingsCallback(collect);
  double percentile(List<int> values, double p) =>
      (values..sort())[((values.length - 1) * p).round()] / 1000;
  final build = [for (final f in timings) f.buildDuration.inMicroseconds];
  final raster = [for (final f in timings) f.rasterDuration.inMicroseconds];
  return {
    'frames': timings.length,
    'build_p50_ms': percentile(build, 0.5),
    'build_p90_ms': percentile(build, 0.9),
    'raster_p50_ms': percentile(raster, 0.5),
    'raster_p90_ms': percentile(raster, 0.9),
    'raster_max_ms': percentile(raster, 1),
  };
}

/// 单个用例的上限。以前弹窗没关掉时一直等，任务超时后截图全丢。
const _limit = Timeout(Duration(minutes: 8));

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // 默认会丢掉设备上的触摸，嵌在 Flutter 里的原生视图也就收不到。
  binding.shouldPropagateDevicePointerEvents = true;

  tearDownAll(() async {
    // 日志里原样留一份，供下载不到产物时查看。
    debugPrint('SPIKE_REPORT ${jsonEncode(_report)}', wrapWidth: 900);
  });

  testWidgets('外观：浅色与深色', (tester) async {
    _report['native_glass'] = PlatformVersion.shouldUseNativeGlass;
    _report['os'] = Platform.operatingSystemVersion;
    for (final brightness in Brightness.values.reversed) {
      final name = brightness.name;
      await tester.runAsync(
        () => _host('/ui', {'key': 'appearance', 'value': name}),
      );
      final state = await _open(tester, brightness: brightness);
      await _shot(tester, 'home-$name');
      state.scroll.jumpTo(330);
      await _shot(tester, 'scrolled-$name');
    }
    await tester.runAsync(
      () => _host('/ui', {'key': 'appearance', 'value': 'light'}),
    );
  }, timeout: _limit);

  testWidgets('真实触摸：回调与状态', (tester) async {
    final state = await _open(tester);
    for (final name in ['flutter', 'switch', 'segments', 'primary', 'back']) {
      state.pointers.add(name);
      await _touch(tester, find.byKey(Key(name)));
    }
    state.pointers.add('tabs');
    final tabs = tester.getRect(find.byKey(const Key('tabs')));
    await _touchAt(tester, Offset(tabs.center.dx - 30, tabs.top + 28));
    _report['touch_pointers'] = [...state.pointers];
    await _shot(tester, 'after-touch');
    _report['touch_events'] = [...state.events];
    _report['switch_after_touch'] = state.enabled;
    expect(state.events, containsAll(<String>['switch false', 'primary']));
  }, timeout: _limit);

  testWidgets('Flutter 页面转场与弹出层盖在原生视图上', (tester) async {
    final state = await _open(tester);
    state.scroll.jumpTo(330);
    await _wait(tester);
    await tester.runAsync(
      () => _host('/record', {'name': '$_device-transition'}),
    );
    final navigator = state.navigator.currentState!;
    navigator
        .push(
          CupertinoPageRoute<void>(
            builder: (context) => const CupertinoPageScaffold(
              navigationBar: CupertinoNavigationBar(middle: Text('详情')),
              child: Center(child: Text('下级页面')),
            ),
          ),
        )
        .ignore();
    await _wait(tester);
    navigator.pop();
    await _wait(tester);
    showCupertinoModalPopup<void>(
      context: state.navigator.currentContext!,
      builder: (context) => Container(
        height: 420,
        width: double.infinity,
        color: CupertinoColors.systemBackground.resolveFrom(context),
        alignment: Alignment.center,
        child: const Text('Flutter 绘制的底部表单'),
      ),
    ).ignore();
    await _shot(tester, 'flutter-sheet');
    navigator.pop();
    await _wait(tester);
    await tester.runAsync(() => _host('/record_stop'));
    await _shot(tester, 'after-sheet');
  }, timeout: _limit);

  testWidgets('底部表单的玻璃按钮', (tester) async {
    await _formSheet(tester, Brightness.light);
    await _formSheet(tester, Brightness.dark);
  }, timeout: _limit);

  testWidgets('阅读器的玻璃控件', _readers, timeout: _limit);

  testWidgets('播放器的玻璃控件与手势提示', _players, timeout: _limit);

  testWidgets('读屏：无障碍树与触摸浏览', (tester) async {
    final state = await _open(tester);
    await tester.runAsync(() => _host('/tree', {'name': '$_device-home'}));
    final hits = <String, Object?>{};
    for (final name in [
      'back',
      'menu',
      'group',
      'segments',
      'switch',
      'slider',
      'primary',
    ]) {
      hits[name] = await _elementAt(
        tester,
        tester.getCenter(find.byKey(Key(name))),
      );
    }
    // 标签栏浮在可滚动内容上：分别在顶部与滚动后查询。
    for (final offset in [0.0, 330.0]) {
      state.scroll.jumpTo(offset);
      await _wait(tester);
      final tabs = tester.getRect(find.byKey(const Key('tabs')));
      for (final (label, fraction) in [
        ('first', 0.15),
        ('middle', 0.4),
        ('search', 0.9),
      ]) {
        hits['tab-$label@${offset.round()}'] = await _elementAt(
          tester,
          Offset(tabs.left + tabs.width * fraction, tabs.top + 28),
        );
      }
    }
    _report['accessibility_hits'] = hits;
  }, timeout: _limit);

  testWidgets('辅助功能设置：增强对比度、降低透明度、粗体、大字号', (tester) async {
    await CNAccessibility.ensureInitialized();
    final state = await _open(tester);
    state.scroll.jumpTo(330);

    await tester.runAsync(
      () => _host('/ui', {'key': 'increase_contrast', 'value': 'enabled'}),
    );
    await _shot(tester, 'contrast');
    await tester.runAsync(
      () => _host('/ui', {'key': 'increase_contrast', 'value': 'disabled'}),
    );

    await tester.runAsync(
      () => _host('/access', {'key': 'reduce_transparency', 'value': '1'}),
    );
    await _shot(tester, 'reduce-transparency');
    _report['reduce_transparency_seen'] =
        CNAccessibility.reduceTransparency.value;
    await tester.runAsync(
      () => _host('/access', {'key': 'reduce_transparency', 'value': '0'}),
    );

    state.scroll.jumpTo(0);
    await tester.runAsync(
      () => _host('/access', {'key': 'bold_text', 'value': '1'}),
    );
    await _shot(tester, 'bold-text');
    _report['bold_text_seen'] =
        tester.platformDispatcher.accessibilityFeatures.boldText;
    await tester.runAsync(
      () => _host('/access', {'key': 'bold_text', 'value': '0'}),
    );

    await tester.runAsync(
      () => _host('/ui', {
        'key': 'content_size',
        'value': 'accessibility-extra-extra-extra-large',
      }),
    );
    await _shot(tester, 'ax5');
    _report['text_scale_seen'] = tester.platformDispatcher.textScaleFactor;
    await tester.runAsync(
      () => _host('/ui', {'key': 'content_size', 'value': 'large'}),
    );
  }, timeout: _limit);

  testWidgets('滚动帧耗时：有与没有原生视图', (tester) async {
    final plain = await _open(tester, native: false, controls: false);
    _report['scroll_plain'] = await _scrollTimings(tester, plain);
    final bars = await _open(tester, controls: false);
    _report['scroll_bars'] = await _scrollTimings(tester, bars);
    final native = await _open(tester);
    _report['scroll_native'] = await _scrollTimings(tester, native);
  }, timeout: _limit);

  testWidgets('菜单、上下文菜单、警告框、操作表', (tester) async {
    final state = await _open(tester);
    await _touch(tester, find.byKey(const Key('menu')));
    await _shot(tester, 'menu');
    // 点菜单以外的地方关闭。
    await _touchAt(tester, const Offset(60, 600));

    state.scroll.jumpTo(200);
    await _wait(tester);
    await _touch(tester, find.byKey(const Key('context')), hold: 1);
    await _shot(tester, 'context-menu');
    await _touchAt(tester, const Offset(200, 90));

    final context = state.navigator.currentContext!;
    if (!context.mounted) return;
    final alert = CNAlert.show<bool>(
      context: context,
      title: '删除源',
      message: '确定删除「示例源」吗？此操作不可撤销。保留的下载仍可离线阅读。',
      actions: const [
        CNAlertAction(label: '删除源，保留下载', value: true, isDestructive: true),
        CNAlertAction(label: '删除源和下载', value: true, isDestructive: true),
        CNAlertAction(label: '取消', value: false, isCancel: true),
      ],
    );
    await _shot(tester, 'alert');
    await tester.runAsync(() => _host('/tree', {'name': '$_device-alert'}));
    await _tapLabel(tester, '取消');
    // 没点到时不能一直等下去。
    _report['alert_result'] = await alert
        .then((result) => '${result?.value}')
        .timeout(const Duration(seconds: 10), onTimeout: () => 'timeout');

    if (!context.mounted) return;
    CNActionSheet.show<bool>(
      context: context,
      title: '清除全部历史记录？',
      message: '阅读进度会一起清除，此操作不可撤销。',
      cancelLabel: '取消',
      anchorRect: tester.getRect(find.byKey(const Key('menu'))),
      actions: const [
        CNActionSheetAction(label: '清除', value: true, isDestructive: true),
      ],
    ).ignore();
    await _shot(tester, 'action-sheet');
    await _touchAt(tester, const Offset(60, 600));
    _report['menu_events'] = [...state.events];
  }, timeout: _limit);
}

/// 应用自己的底部表单（docs/design/ios.md §4.7）。
/// 漫画与小说阅读器的控件盖在黑、白、彩色画面与各种阅读背景上（ios.md §5.21、§5.22）。
class _Playback extends ValueNotifier<VideoPlaybackState>
    implements VideoPlayback {
  _Playback()
    : super(
        const VideoPlaybackState(
          position: Duration(minutes: 6),
          duration: Duration(minutes: 24),
          playing: true,
        ),
      );

  @override
  Future<void> play() async => value = value.copyWith(playing: true);
  @override
  Future<void> pause() async => value = value.copyWith(playing: false);
  @override
  Future<void> seek(Duration position) async =>
      value = value.copyWith(position: position);
  @override
  Future<void> setRate(double rate) async => value = value.copyWith(rate: rate);
}

class _Levels implements VideoLevels {
  @override
  Future<double?> read(VideoLevel level) async => .5;
  @override
  Future<void> write(VideoLevel level, double value) async {}
  @override
  Future<void> reset() async {}
}

/// 不同明暗的画面上，控件与手势提示的白色图标都要看得清（ios.md §5.20「材质」）。
Future<void> _players(WidgetTester tester) async {
  for (final (name, background) in [
    ('white', const ColoredBox(color: Color(0xFFFFFFFF))),
    ('gray', const ColoredBox(color: Color(0xFFE6E6E6))),
    ('black', const ColoredBox(color: Color(0xFF000000))),
    (
      'color',
      Column(
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: ColoredBox(
                color: HSVColor.fromAHSV(1, i * 67 % 360, .6, .95).toColor(),
                child: const SizedBox.expand(),
              ),
            ),
        ],
      ),
    ),
  ]) {
    final playback = _Playback();
    addTearDown(playback.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, style: AppPlatformStyle.cupertino),
        home: AppPlatformStyleScope(
          style: AppPlatformStyle.cupertino,
          child: Stack(
            key: ValueKey(name),
            fit: StackFit.expand,
            children: [
              background,
              VideoTouchControls(
                playback: playback,
                levels: _Levels(),
                fullscreen: true,
                title: '第七个夏天',
                subtitle: '第 2 集',
                onBack: () {},
                onToggleFullscreen: () {},
                menus: const [
                  VideoMenu(
                    label: '倍速',
                    icon: Icons.speed_rounded,
                    text: '1.0×',
                    items: [],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await _shot(tester, 'player-$name');
    final size = tester.getSize(find.byType(VideoTouchControls));
    final start = Offset(size.width * .25, size.height * .7);
    for (final (hint, move, hold) in [
      ('level', const Offset(0, -60), Duration.zero),
      ('seek', const Offset(60, 0), Duration.zero),
      ('boost', Offset.zero, const Duration(milliseconds: 700)),
    ]) {
      final gesture = await tester.startGesture(start);
      await tester.pump(hold);
      if (move != Offset.zero) {
        await gesture.moveBy(move / 2);
        await gesture.moveBy(move / 2);
      }
      await tester.pump();
      await _shot(tester, 'player-$name-$hint');
      await gesture.up();
      await _wait(tester);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }
}

Future<void> _readers(WidgetTester tester) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  Widget lines(Color color) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Text(
      '海风把灯塔的门吹得吱呀作响，她踩着旋转楼梯往上走。' * 40,
      style: TextStyle(fontSize: 19, height: 1.85, color: color),
    ),
  );
  const dark = CupertinoGlassStyle.dark;
  const light = CupertinoGlassStyle.light;
  for (final (name, style, background, body) in [
    ('comic-black', dark, const Color(0xFF000000), const SizedBox.expand()),
    ('comic-white', dark, const Color(0xFFFFFFFF), const SizedBox.expand()),
    (
      'comic-color',
      dark,
      const Color(0xFF000000),
      Column(
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: ColoredBox(
                color: HSVColor.fromAHSV(1, i * 67 % 360, .6, .95).toColor(),
                child: const SizedBox.expand(),
              ),
            ),
        ],
      ),
    ),
    (
      'novel-white',
      light,
      const Color(0xFFFFFFFF),
      lines(const Color(0xFF222222)),
    ),
    (
      'novel-beige',
      light,
      const Color(0xFFF5EFE0),
      lines(const Color(0xFF3B352A)),
    ),
    (
      'novel-dark',
      dark,
      const Color(0xFF1C1C1E),
      lines(const Color(0xFFD1CCC0)),
    ),
  ]) {
    Widget reader({required bool visible}) => MaterialApp(
      // 应用取相反的外观，核对玻璃只跟着阅读背景。
      theme: buildTheme(
        style == light ? Brightness.dark : Brightness.light,
        style: AppPlatformStyle.cupertino,
      ),
      home: AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        child: CupertinoReaderFrame(
          key: ValueKey(name),
          background: background,
          pageTheme: buildTheme(
            style == light ? Brightness.light : Brightness.dark,
            style: AppPlatformStyle.cupertino,
          ),
          glass: style,
          dim: name.startsWith('comic'),
          focusNode: focus,
          onKeyEvent: (_, _) => KeyEventResult.ignored,
          body: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: name.startsWith('novel') ? double.infinity : null,
              child: body,
            ),
          ),
          showControls: visible,
          title: '示例作品',
          subtitle: '第 12 话',
          settingsIcon: Icons.tune_rounded,
          onContents: () {},
          onSettings: () {},
          controls: CupertinoReaderBar(
            glass: style,
            value: 8,
            max: 19,
            divisions: 19,
            sliderLabel: '页码',
            start: '9',
            startOf: (v) => '${v.round() + 1}',
            end: '20',
            widest: '20',
            captionOf: (v) => '${v.round() + 1} / 20',
            onSeek: (_) {},
            onPrevious: () {},
            onNext: null,
          ),
        ),
      ),
    );
    await tester.pumpWidget(reader(visible: false));
    await _shot(tester, 'reader-$name-hidden');
    await tester.pumpWidget(reader(visible: true));
    await _shot(tester, 'reader-$name');
  }
}

Future<void> _formSheet(WidgetTester tester, Brightness brightness) async {
  // 距屏幕边 8 处的同心圆角：iPhone 17e 的屏幕圆角为 47.33，应为 39.33。
  _report['concentric_radius'] = await tester.runAsync<double?>(
    () =>
        const OptionalMethodChannel('io.github.tsumugi/display')
            .invokeMethod<double>('concentricRadius', 8.0),
  );
  debugPrint('concentric_radius: ${_report['concentric_radius']}');
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      theme: buildTheme(brightness, style: AppPlatformStyle.cupertino),
      home: const AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        child: Scaffold(body: SizedBox.expand()),
      ),
      builder: (_, child) => AppPlatformStyleScope(
        style: AppPlatformStyle.cupertino,
        // 与 TsumugiApp 的根部相同，文字上下居中。
        child: DefaultTextHeightBehavior(
          textHeightBehavior: const TextHeightBehavior(
            leadingDistribution: TextLeadingDistribution.even,
          ),
          child: child!,
        ),
      ),
    ),
  );
  for (final enabled in [true, false]) {
    showAppDialog<void>(
      context: navigator.currentContext!,
      form: true,
      builder: (_) => AppDialog<void>(
        title: const Text('源设置'),
        content: const SizedBox(height: 160, child: Text('内容')),
        actions: [
          AppDialogAction<void>(label: '取消', onPressed: () {}),
          AppDialogAction<void>(
            label: '保存',
            isDefault: true,
            onPressed: enabled ? () {} : null,
          ),
        ],
      ),
    ).ignore();
    await _shot(
      tester,
      'form-sheet-${brightness.name}${enabled ? '' : '-disabled'}',
    );
    // 带屏幕圆角，核对卡片下面两角与它同心。
    await tester.runAsync(
      () => _host('/shot', {
        'name': '$_device-form-sheet-${brightness.name}-mask',
        'mask': 'black',
      }),
    );
    navigator.currentState!.pop();
    await _wait(tester);
  }
}

/// 按标签点系统弹窗里的按钮：先在无障碍树里找到它的位置。
Future<void> _tapLabel(WidgetTester tester, String label) async {
  await tester.runAsync(() => _host('/tap_label', {'label': label}));
  await _wait(tester);
}
