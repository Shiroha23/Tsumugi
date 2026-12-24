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
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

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

class _Spike extends StatefulWidget {
  const _Spike({
    super.key,
    required this.brightness,
    this.native = true,
    this.controls = true,
  });
  final Brightness brightness;

  /// 浮在内容上的原生标签栏与导航按钮。
  final bool native;

  /// 随列表滚动的原生控件。
  final bool controls;

  @override
  State<_Spike> createState() => _SpikeState();
}

class _SpikeState extends State<_Spike> {
  int tab = 0;
  int segment = 1;
  bool enabled = true;
  double value = 0.4;
  final events = <String>[];

  /// Flutter 收到的指针事件，用来区分「触摸没到」与「到了但原生控件没反应」。
  final pointers = <String>[];
  final scroll = ScrollController();
  final navigator = GlobalKey<NavigatorState>();
  final observer = CNTabBarRouteObserver();

  @override
  Widget build(BuildContext context) => CupertinoApp(
    navigatorKey: navigator,
    navigatorObservers: [observer],
    debugShowCheckedModeBanner: false,
    theme: CupertinoThemeData(brightness: widget.brightness),
    home: Builder(builder: _home),
  );

  Widget _home(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => pointers.add('down ${event.position}'),
      onPointerUp: (event) => pointers.add('up ${event.position}'),
      onPointerCancel: (event) => pointers.add('cancel ${event.position}'),
      child: CupertinoPageScaffold(
        child: Stack(
          children: [
            CustomScrollView(
              controller: scroll,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, padding.top + 60, 16, 12),
                  sliver: SliverToBoxAdapter(child: _controls(context)),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.62,
                        ),
                    itemCount: 60,
                    itemBuilder: (context, index) => index == 0
                        ? CNContextMenu(
                            key: const Key('context'),
                            showsPreview: true,
                            previewCornerRadius: 10,
                            items: const [
                              CNPopupMenuItem(
                                label: '继续阅读',
                                icon: CNSymbol('book'),
                              ),
                              CNPopupMenuItem(
                                label: '复制链接',
                                icon: CNSymbol('link'),
                              ),
                              CNPopupMenuDivider(),
                              CNPopupMenuItem(
                                label: '取消收藏',
                                icon: CNSymbol('bookmark.slash'),
                                isDestructive: true,
                              ),
                            ],
                            onSelected: (path) => events.add('context $path'),
                            child: _cover(context, index),
                          )
                        : _cover(context, index),
                  ),
                ),
                const SliverPadding(padding: EdgeInsets.only(bottom: 130)),
              ],
            ),
            if (widget.native) ...[
              Positioned(top: padding.top, left: 16, child: _back()),
              Positioned(top: padding.top, right: 16, child: _actions()),
              Positioned(left: 0, right: 0, bottom: 0, child: _tabBar()),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cover(BuildContext context, int index) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                HSVColor.fromAHSV(1, index * 47 % 360, 0.75, 0.95).toColor(),
                HSVColor.fromAHSV(1, index * 83 % 360, 0.85, 0.5).toColor(),
              ],
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        '示例作品 $index',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: CupertinoTheme.of(context).textTheme.textStyle
            .copyWith(fontSize: 13),
      ),
    ],
  );

  Widget _back() => SizedBox.square(
    dimension: 44,
    child: CNButton.icon(
      key: const Key('back'),
      icon: const CNSymbol('chevron.backward', size: 17),
      semanticLabel: '返回',
      onPressed: () => events.add('back'),
    ),
  );

  Widget _actions() => Row(
    children: [
      CNPopupMenuButton.icon(
        key: const Key('menu'),
        buttonIcon: const CNSymbol('ellipsis', size: 17),
        semanticLabel: '更多',
        items: const [
          CNPopupMenuItem(
            label: '全部暂停',
            icon: CNSymbol('pause'),
            checked: true,
          ),
          CNPopupMenuItem(
            label: '清空',
            icon: CNSymbol('trash'),
            isDestructive: true,
          ),
        ],
        onSelected: (index) => events.add('menu $index'),
      ),
      const SizedBox(width: 8),
      CNGlassButtonGroup(
        key: const Key('group'),
        spacing: 0,
        buttons: [
          CNButtonData.icon(
            icon: const CNSymbol('shippingbox', size: 17),
            onPressed: () => events.add('group 0'),
          ),
          CNButtonData.icon(
            icon: const CNSymbol('plus', size: 17),
            onPressed: () => events.add('group 1'),
          ),
        ],
      ),
    ],
  );

  Widget _tabBar() => CNTabBar(
    key: const Key('tabs'),
    currentIndex: tab,
    onTap: (index) => setState(() {
      tab = index;
      events.add('tab $index');
    }),
    items: const [
      CNTabBarItem(
        label: '收藏',
        icon: CNSymbol('bookmark'),
        activeIcon: CNSymbol('bookmark.fill'),
      ),
      CNTabBarItem(
        label: '源',
        icon: CNSymbol('square.grid.2x2'),
        activeIcon: CNSymbol('square.grid.2x2.fill'),
      ),
      CNTabBarItem(
        label: '我的',
        icon: CNSymbol('person'),
        activeIcon: CNSymbol('person.fill'),
      ),
    ],
    searchItem: CNTabBarSearchItem(
      placeholder: '搜索收藏和所有源',
      automaticallyActivatesSearch: false,
      onSearchActiveChanged: (active) => events.add('search $active'),
    ),
  );

  Widget _controls(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      Text(
        '收藏',
        style: CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle,
      ),
      // 对照：同一种触摸在 Flutter 按钮上有没有反应。
      CupertinoButton(
        key: const Key('flutter'),
        onPressed: () => events.add('flutter'),
        child: const Text('Flutter 按钮'),
      ),
      if (widget.controls) ...[
        CNSegmentedControl(
          key: const Key('segments'),
          labels: const ['全部', '漫画', '小说', '视频', '已下载'],
          selectedIndex: segment,
          semanticLabel: '类型',
          onValueChanged: (index) => setState(() {
            segment = index;
            events.add('segment $index');
          }),
        ),
        Row(
          children: [
            const Expanded(child: Text('自动同步')),
            CNSwitch(
              key: const Key('switch'),
              value: enabled,
              semanticLabel: '自动同步',
              onChanged: (next) => setState(() {
                enabled = next;
                events.add('switch $next');
              }),
            ),
          ],
        ),
        CNSlider(
          key: const Key('slider'),
          value: value,
          semanticLabel: '页码',
          onChanged: (next) => setState(() => value = next),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: CNButton(
                key: const Key('primary'),
                label: '继续阅读 · 第 12 话',
                config: const CNButtonConfig(
                  style: CNButtonStyle.borderedProminent,
                  minHeight: 50,
                ),
                onPressed: () => events.add('primary'),
              ),
            ),
            SizedBox.square(
              dimension: 50,
              child: CNButton.icon(
                icon: const CNSymbol('bookmark.fill', size: 20),
                semanticLabel: '收藏',
                config: const CNButtonConfig(style: CNButtonStyle.tinted),
                onPressed: () => events.add('bookmark'),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}

Future<_SpikeState> _open(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  bool native = true,
  bool controls = true,
}) async {
  final key = GlobalKey<_SpikeState>();
  await tester.pumpWidget(
    _Spike(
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
  _SpikeState state,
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
      title: '删除 WebDAV 配置？',
      message: '服务器地址、用户名和保存在钥匙串中的密码都会删除。',
      actions: const [
        CNAlertAction(label: '取消', value: false, isCancel: true),
        CNAlertAction(label: '删除', value: true, isDestructive: true),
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

/// 按标签点系统弹窗里的按钮：先在无障碍树里找到它的位置。
Future<void> _tapLabel(WidgetTester tester, String label) async {
  await tester.runAsync(() => _host('/tap_label', {'label': label}));
  await _wait(tester);
}
