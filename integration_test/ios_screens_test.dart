// iOS 逐页截图：在应用内用 tester 点按、长按，走到目标页面后停住，请电脑用 simctl 截整屏
// （tool/ci/ios_sim_control.py），所以截图里有系统合成的标签栏、导航栏与液态玻璃。
// 由 tool/ci/run_ios_native_controls.sh 运行；每项单独一个测试，一项失败不影响其他。
//
// tester 的手势到不了原生控件：标签栏与导航栏按钮直接调用交给它们的回调，
// 必须真实触摸的几步见 tool/ci/ios_native_controls_probe.py。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/cover_action.dart';
import 'package:tsumugi/features/source_app/source_app_page.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/webview/inappwebview_cookie_store.dart';
import 'package:tsumugi/shared/webview/inappwebview_page.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/manifest_import.dart';

import '../test/features/app_harness.dart';
import 'native_controls/sample_app.dart';
import 'test_mock.dart';

const _control = int.fromEnvironment(
  'TSUMUGI_SIM_CONTROL_PORT',
  defaultValue: 8095,
);

/// 请电脑操作模拟器；失败时抛出电脑给出的原因。
Future<String> _host(String path, [Map<String, String>? query]) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: _control,
        path: path,
        queryParameters: query,
      ),
    );
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) throw HttpException('$path：$body');
    return body;
  } finally {
    client.close(force: true);
  }
}

Size _size(WidgetTester tester) =>
    tester.view.physicalSize / tester.view.devicePixelRatio;

bool _isPad(WidgetTester tester) => _size(tester).shortestSide >= 600;

bool _native(WidgetTester tester) =>
    AppNativeControls.of(tester.element(find.byType(Navigator).last));

/// 让界面停稳：真实时间里推进，不用 pumpAndSettle（光标、网页会一直出帧）。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _until(
  WidgetTester tester,
  bool Function() done,
  String what,
) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 45)) fail('等不到$what');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _untilFound(WidgetTester tester, Finder finder) =>
    _until(tester, () => finder.evaluate().isNotEmpty, '$finder');

Future<void> _shot(WidgetTester tester, String name) async {
  await _settle(tester);
  await _host('/shot', {'name': name});
}

/// 按下标签为 [label] 的控件，等到它出现并可以点。
Future<void> _press(WidgetTester tester, String label) async {
  final watch = Stopwatch()..start();
  while (!await _tryPress(tester, label)) {
    if (watch.elapsed > const Duration(seconds: 30)) fail('点不到「$label」');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

/// 系统控件收不到 tester 的手势，直接调用它的回调。
Future<bool> _tryPress(WidgetTester tester, String label) async {
  for (final bar in tester.widgetList<CNToolbar>(find.byType(CNToolbar))) {
    for (final item in bar.items.whereType<CNToolbarButton>()) {
      if (item.label == label && item.enabled && item.onPressed != null) {
        item.onPressed!();
        return true;
      }
    }
  }
  for (final bar in tester.widgetList<CNTabBar>(find.byType(CNTabBar))) {
    if (bar.searchItem case final search? when search.label == label) {
      search.onSearchActiveChanged!(true);
      return true;
    }
    final index = bar.items.indexWhere((item) => item.label == label);
    if (index >= 0) {
      bar.onTap(index);
      return true;
    }
  }
  final text = find.text(label).hitTestable();
  final target = text.evaluate().isNotEmpty
      ? text
      : find
            .byWidgetPredicate(
              (w) =>
                  (w is Semantics && w.properties.label == label) ||
                  (w is Tooltip && w.message == label),
            )
            .hitTestable();
  if (target.evaluate().isEmpty) return false;
  // 标签与页面标题同名时，iPhone 的标签在最下面，iPad 的在最上面。
  await tester.tap(_isPad(tester) ? target.first : target.last);
  return true;
}

Future<AppHarness> _open(WidgetTester tester, {bool covers = false}) async {
  final app = await createSampleApp(covers: covers);
  addTearDown(() async {
    timeDilation = 1;
    await app.dispose(tester);
  });
  await tester.pumpWidget(sampleAppWidget(app));
  await _untilFound(tester, find.text('示例作品 1'));
  await _settle(tester);
  return app;
}

/// 深色与浅色各跑一次。
void _both(
  String name,
  Future<void> Function(WidgetTester tester, String suffix) body,
) {
  for (final dark in [false, true]) {
    testWidgets('$name（${dark ? '深色' : '浅色'}）', (tester) async {
      await _host('/ui', {
        'key': 'appearance',
        'value': dark ? 'dark' : 'light',
      });
      addTearDown(() => _host('/ui', {'key': 'appearance', 'value': 'light'}));
      await _until(
        tester,
        () =>
            tester.platformDispatcher.platformBrightness ==
            (dark ? Brightness.dark : Brightness.light),
        '系统外观切换',
      );
      await body(tester, dark ? '-dark' : '');
    });
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // 没有点按时动画也要照常走。
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  _both('搜索', (tester, suffix) async {
    await _open(tester);
    await _press(tester, '搜索');
    final field = find.byType(EditableText);
    await _untilFound(tester, field);
    await _shot(tester, 'app-search$suffix');
    await tester.enterText(field.first, '星');
    await _shot(tester, 'app-search-text$suffix');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _untilFound(tester, find.text('星空列车'));
    await _shot(tester, 'app-search-results$suffix');
  });

  _both('验证 / 登录', (tester, suffix) async {
    final mock = await TestMock.start();
    addTearDown(mock.close);
    // 只访问本机的 mock 页面。
    expect(InternetAddress(mock.origin.host).isLoopback, isTrue);
    final app = await _open(tester);
    final manifest = parseManifest(
      (await mock.fixture('sources/mock_login_storage.json'))
          .replaceAll('http://example.com', mock.origin.origin),
    ).manifest;
    WebViewOutcome? outcome;
    Object? error;
    unawaited(
      InAppWebViewLauncher(
            navigatorKey: app.router.routerDelegate.navigatorKey,
            environment: InAppWebViewEnvironment(),
          )
          .open(
            VerificationRequest.fromConfig(
              networkConfigFromManifest(manifest),
              url: mock.origin.resolve('/login'),
            ),
            onComplete: (_, _) async => (cookies: 0, loginValues: 0),
          )
          .then<void>(
            (value) => outcome = value,
            onError: (Object e) => error = e,
          ),
    );
    // 网页标题出现后「完成」才可以点。
    await _until(
      tester,
      () => error != null || find.text('登录').evaluate().isNotEmpty,
      '验证页加载',
    );
    expect(error, isNull);
    await _shot(tester, 'app-verify$suffix');
    await _press(tester, '完成');
    await _until(tester, () => outcome != null || error != null, '验证页关闭');
    expect(error, isNull);
    expect(outcome!.completed, isTrue);
    await _shot(tester, 'app-verify-closed$suffix');
  });

  testWidgets('推入与返回（iPhone）', (tester) async {
    if (_isPad(tester)) return markTestSkipped('只在 iPhone 上看标签栏');
    await _open(tester);
    await _press(tester, '源');
    final tile = find.text('示例漫画').hitTestable();
    await _untilFound(tester, tile);
    await _settle(tester);

    // 放慢后外部截图才赶得上；每张前后各记一次页面进度。
    Future<void> film(String name, bool Function(double value) done) async {
      double value() {
        final page = find.byType(SourceEntryPage, skipOffstage: false);
        if (page.evaluate().isEmpty) return 0;
        return ModalRoute.of(tester.element(page.first))!.animation!.value;
      }

      final watch = Stopwatch()..start();
      double? last;
      var index = 0;
      while (watch.elapsed < const Duration(minutes: 1)) {
        final before = value();
        final finished = done(before);
        if (last == null || finished || (before - last).abs() > .06) {
          last = before;
          index++;
          await _host('/shot', {'name': 'app-$name-$index'});
          debugPrint(
            '$name $index: ${before.toStringAsFixed(3)}'
            ' → ${value().toStringAsFixed(3)}',
          );
        }
        if (finished) return;
        await tester.pump(const Duration(milliseconds: 50));
      }
      fail('$name 没有结束');
    }

    timeDilation = 25;
    await tester.tap(tile.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await film('push', (value) => value > .999);
    timeDilation = 1;
    await _untilFound(tester, find.text('本周热门').hitTestable());
    await _shot(tester, 'app-source');
    timeDilation = 25;
    await _press(tester, '返回');
    await tester.pump(const Duration(milliseconds: 100));
    await film('pop', (value) => value < .001);
    timeDilation = 1;
    await _shot(tester, 'app-sources');
  });

  _both('从「源」标签进源应用（iPad 横竖屏）', (tester, suffix) async {
    if (!_isPad(tester)) return markTestSkipped('只在 iPad 上看横竖屏');
    addTearDown(() => SystemChrome.setPreferredOrientations([]));
    await _open(tester);
    await _press(tester, '源');
    await _untilFound(tester, find.text('示例漫画').hitTestable());
    await _shot(tester, 'app-sources$suffix');
    await tester.tap(find.text('示例漫画').hitTestable().last);
    await _untilFound(tester, find.text('本周热门').hitTestable());
    await _shot(tester, 'app-source$suffix');

    bool wide() => _size(tester).aspectRatio > 1;
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
    ]);
    for (var i = 0; i < 30 && !wide(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 支持分屏的 iPad 应用可能不理会这个请求，改为转动模拟器。
    if (!wide()) {
      debugPrint('应用内没有转成横屏，转动模拟器');
      await SystemChrome.setPreferredOrientations([]);
      await _host('/rotate', {'to': 'left'});
      addTearDown(() => _host('/rotate', {'to': 'right'}));
    }
    await _until(tester, wide, '横屏');
    await _shot(tester, 'app-source-landscape$suffix');
    await _press(tester, '返回');
    await _untilFound(tester, find.text('示例漫画').hitTestable());
    await _shot(tester, 'app-sources-landscape$suffix');
  });

  // iOS 26 的封面菜单由系统接收长按，见 tool/ci/ios_native_controls_probe.py。
  for (final covers in [false, true]) {
    final kind = covers ? 'image' : 'plain';
    _both('封面长按菜单，${covers ? '有图' : '无图'}（iOS 18）', (tester, suffix) async {
      await _open(tester, covers: covers);
      if (_native(tester)) return markTestSkipped('系统菜单需要真实触摸');
      // 「继续」一栏的名称以「继续：」开头，不会选中。
      final cover = find
          .byWidgetPredicate(
            (w) => w is CoverAction && w.label.startsWith('示例作品'),
          )
          .hitTestable();
      final gesture = await tester.startGesture(tester.getCenter(cover.first));
      await _settle(tester);
      await gesture.up();
      await _untilFound(tester, find.text('取消收藏'));
      await _shot(tester, 'app-cover-menu-$kind$suffix');
    });
  }
}
