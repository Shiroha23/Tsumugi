// iOS「验证 / 登录」页（docs/design/ios.md §5.23，画板 iOS-Final-1 / 2 第 23 页）。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/network/host_policy.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/webview/inappwebview_page.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';

import '../native_tree.dart';
import '../tooltip_finder.dart';

/// 非空时把各状态写成 PNG，供人工对照画板；`SHOT_FONT`、`SHOT_ICONS` 是截图用的中文与图标字体文件。
const _shotDir = String.fromEnvironment('SHOT_DIR');
const _shotFont = String.fromEnvironment('SHOT_FONT');
const _shotIcons = String.fromEnvironment('SHOT_ICONS');

late iaw.PlatformInAppWebViewWidgetCreationParams _params;
var _created = 0;

class _FakePlatform extends iaw.InAppWebViewPlatform {
  @override
  iaw.PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    iaw.PlatformInAppWebViewWidgetCreationParams params,
  ) {
    _params = params;
    return _FakeWebView(params);
  }
}

class _FakeController extends Fake implements iaw.InAppWebViewController {
  final loaded = <String>[];
  var reloads = 0;

  @override
  Future<void> loadUrl({
    required iaw.URLRequest urlRequest,
    @Deprecated('') Uri? iosAllowingReadAccessTo,
    iaw.WebUri? allowingReadAccessTo,
  }) async => loaded.add('${urlRequest.url}');

  @override
  Future<void> reload() async => reloads++;

  @override
  Future<void> stopLoading() async {}

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    iaw.ContentWorld? contentWorld,
  }) async => source.contains('localStorage') ? storage : null;

  /// 读取 localStorage 的结果；null 为读取失败。
  String? storage;

  @override
  Future<iaw.WebUri?> getUrl() async => iaw.WebUri('https://example.com/login');
}

class _FakeWebView extends iaw.PlatformInAppWebViewWidget {
  _FakeWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const _Page();

  @override
  T controllerFromPlatform<T>(iaw.PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

/// 记录被创建的次数：重建意味着真实网页会重新加载。
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    _created++;
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Colors.white,
    child: SizedBox.expand(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text('（网页内容）', style: TextStyle(color: Colors.black54)),
      ),
    ),
  );
}

void main() {
  final url = Uri.https('example.com', '/');
  late _FakeController controller;
  WebViewOutcome? result;

  setUpAll(() async {
    if (_shotFont.isEmpty) return;
    for (final (family, path) in [
      ('Roboto', _shotFont),
      ('.AppleSystemUIFont', _shotFont),
      ('CupertinoSystemText', _shotFont),
      (Icons.close.fontFamily!, _shotIcons),
    ]) {
      final bytes = File(path).readAsBytesSync();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

  setUp(() {
    iaw.InAppWebViewPlatform.instance = _FakePlatform();
    controller = _FakeController();
    _created = 0;
    result = null;
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double top = 54,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    String? doneWhen,
    List<String> loginStorageKeys = const [],
    bool native = false,
    bool swiftUi = false,
    CompletionHandler? onComplete,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = FakeViewPadding(top: top);
    tester.view.viewPadding = FakeViewPadding(top: top);
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nativeShellProvider.overrideWithValue(swiftUi)],
        child: RepaintBoundary(
          key: const ValueKey('shot'),
          child: AppNativeControlsScope(
            enabled: native,
            child: MaterialApp(
              navigatorKey: navigator,
              debugShowCheckedModeBanner: false,
              theme: buildTheme(
                brightness,
                style: AppPlatformStyle.cupertino,
              ).copyWith(platform: TargetPlatform.iOS),
              builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: textScale,
                child: child!,
              ),
              home: const Scaffold(),
            ),
          ),
        ),
      ),
    );
    navigator.currentState!
        .push<WebViewOutcome>(
          PageRouteBuilder(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => SourceWebViewPage(
              request: VerificationRequest(
                sourceId: 'com.example.source',
                url: url,
                baseUrl: url,
                policy: HostPolicy(baseUrl: url),
                doneWhenUrlMatches: doneWhen,
                loginStorageKeys: loginStorageKeys,
              ),
              onComplete:
                  onComplete ?? (_, _) async => (cookies: 1, loginValues: 0),
            ),
          ),
        )
        .then((outcome) => result = outcome);
    await tester.pump();
    await tester.pump();
    // Windows 上要先清空真实网页存储才算就绪；测试里没有原生控制器，只在其他平台接上。
    if (!Platform.isWindows) _params.onWebViewCreated!(controller);
    await tester.pump();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shotDir.isEmpty) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_shotDir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  iaw.WebResourceRequest request(String url) =>
      iaw.WebResourceRequest(url: iaw.WebUri(url));

  void fail(iaw.WebResourceErrorType type, String description) =>
      _params.onReceivedError!(
        controller,
        request('https://example.com/login'),
        iaw.WebResourceError(type: type, description: description),
      );

  Rect cardOf(WidgetTester tester, String text) => tester.getRect(
    find
        .ancestor(
          of: find.textContaining(text),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );

  for (final (name, size, top) in const [
    ('手机', Size(390, 844), 54.0),
    ('iPad横屏', Size(1180, 820), 24.0),
    ('iPad竖屏', Size(820, 1180), 24.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('布局照画板 23（$name，${brightness.name}）', (tester) async {
        await pump(tester, size: size, top: top, brightness: brightness);
        _params.onProgressChanged!(controller, 45);
        await tester.pump();

        final title = tester.getRect(find.text('验证 / 登录'));
        final host = tester.getRect(find.text('example.com'));
        expect(title.center.dx, moreOrLessEquals(size.width / 2, epsilon: 1));
        expect(host.center.dx, moreOrLessEquals(size.width / 2, epsilon: 1));
        expect(host.bottom, lessThanOrEqualTo(top + 56));
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('完成'))
              .text
              .style
              ?.fontWeight,
          FontWeight.w600,
        );

        final inset = size.width < 600 ? 16.0 : (size.width - 648) / 2;
        final card = cardOf(tester, '手动完成验证');
        expect(card.topLeft, Offset(inset, top + 56 + 4));
        expect(card.right, size.width - inset);
        final page = Rect.fromLTRB(0, card.bottom + 8, size.width, size.height);
        expect(tester.getRect(find.byType(_Page)), page);
        final bar = find.byType(LinearProgressIndicator);
        expect(
          tester.getRect(bar),
          Rect.fromLTRB(0, page.top - 4, size.width, page.top),
        );
        expect(tester.widget<LinearProgressIndicator>(bar).value, .45);
        final dark = brightness == Brightness.dark;
        expect(
          tester
              .widget<Material>(
                find
                    .descendant(
                      of: find.byType(AppBar),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color
              ?.toARGB32(),
          dark ? 0xFF000000 : 0xFFF2F2F7,
        );
        await shot(tester, '$name-${brightness.name}');

        // 加载完后进度条隐藏，网页不移动、不重建。
        _params.onProgressChanged!(controller, 100);
        await tester.pump();
        expect(bar, findsNothing);
        expect(tester.getRect(find.byType(_Page)), page);
        expect(_created, 1);
      });
    }
  }

  testWidgets('iOS 26：取消与完成是系统玻璃按钮，完成是主操作', (tester) async {
    await pump(tester, native: true);
    final [cancel, done] = tester
        .widgetList<CNButton>(find.byType(CNButton))
        .toList();
    expect(
      (cancel.icon?.name, cancel.config.style),
      ('xmark', CNButtonStyle.glass),
    );
    expect(
      (done.label, done.config.style),
      ('完成', CNButtonStyle.prominentGlass),
    );
    expect(done.tint?.toARGB32(), 0xFF0088FF);
    cancel.onPressed!();
    await tester.pumpAndSettle();
    // 控件包在路由变化后用定时器恢复原生视图。
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SourceWebViewPage), findsNothing);
    expect(result?.completed, isFalse);
  });

  group('SwiftUI（docs/design/ios.md §13）', () {
    bool hasText(WidgetTester tester, String text) =>
        findNative(tester, 'text', (p) => '${p['text']}'.contains(text)) !=
        null;

    testWidgets('导航栏、说明与进度由系统画，网页不移动、不重建', (tester) async {
      await pump(tester, swiftUi: true);
      final bar = findNative(tester, 'navigation', (_) => true)!.node;
      expect(nativeProp(bar, 'title'), '验证 / 登录');
      expect(nativeProp(bar, 'subtitle'), 'example.com');
      expect(hasText(tester, '手动完成验证'), isTrue);
      expect(find.byType(AppBar), findsNothing);

      final page = tester.getRect(find.byType(_Page));
      expect((page.left, page.right, page.bottom), (0, 390, 844));
      expect(page.top, greaterThan(54 + 54 + 4 + 44));
      _params.onProgressChanged!(controller, 45);
      await tester.pump();
      expect(
        findNative(tester, 'frame', (p) => p['width'] == 390 * .45),
        isNotNull,
      );
      _params.onProgressChanged!(controller, 100);
      await tester.pump();
      expect(find.bySemanticsLabel('页面加载进度'), findsNothing);
      expect(tester.getRect(find.byType(_Page)), page);
      expect(_created, 1);
    });

    testWidgets('加载失败：说明原因，可以重试', (tester) async {
      await pump(tester, swiftUi: true);
      fail(iaw.WebResourceErrorType.TIMEOUT, '连接超时');
      await tester.pump();
      expect(
        findNative(
          tester,
          'contentUnavailable',
          (p) => p['title'] == '加载失败' && p['description'] == '连接超时',
        ),
        isNotNull,
      );
      expect(
        findNative(tester, 'button', (p) => p['label'] == '重试'),
        isNotNull,
      );
      expect(_created, 1);
    });

    testWidgets('点取消：关闭页面', (tester) async {
      await pump(tester, swiftUi: true);
      await sendNativeTo(tester, 'button', '取消', 'press');
      await tester.pumpAndSettle();
      expect(find.byType(SourceWebViewPage), findsNothing);
      expect(result?.completed, isFalse);
    });
  });

  testWidgets('点取消：关闭页面，不保存任何内容', (tester) async {
    var saved = 0;
    await pump(
      tester,
      onComplete: (_, _) async {
        saved++;
        return (cookies: 1, loginValues: 0);
      },
    );
    await tester.tap(findTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceWebViewPage), findsNothing);
    expect((result?.completed, saved), (false, 0));
  });

  testWidgets('点完成：保存期间不能取消或重复点，保存后关闭', (tester) async {
    final gate = Future<void>.delayed(const Duration(seconds: 1));
    var saved = 0;
    await pump(
      tester,
      onComplete: (_, _) async {
        saved++;
        await gate;
        return (cookies: 1, loginValues: 0);
      },
    );
    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.pump();
    expect(find.text('同步中…'), findsOneWidget);
    await tester.tap(find.text('同步中…'), warnIfMissed: false);
    await tester.tap(findTooltip('取消'), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(SourceWebViewPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(SourceWebViewPage), findsNothing);
    expect((result?.completed, saved), (true, 1));
    expect(find.byType(SnackBar), findsNothing);
  }, skip: Platform.isWindows);

  testWidgets('保存失败：在页面里写明原因，可以再点「完成」', (tester) async {
    var attempts = 0;
    await pump(
      tester,
      onComplete: (_, _) async => ++attempts == 1
          ? throw StateError('写入失败')
          : (cookies: 1, loginValues: 0),
    );
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.textContaining('同步 Cookie 失败'), findsOneWidget);
    expect(_created, 1);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceWebViewPage), findsNothing);
    expect((result?.completed, attempts), (true, 2));
  }, skip: Platform.isWindows);

  testWidgets('没有读到任何内容：在页面里说明一次，再点「完成」关闭；全程没有提示条', (tester) async {
    await pump(
      tester,
      onComplete: (_, _) async => (cookies: 0, loginValues: 0),
    );
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有读取到任何 Cookie'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(_created, 1);
    await shot(tester, '没有读到内容');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceWebViewPage), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(result?.completed, isTrue);
  }, skip: Platform.isWindows);

  for (final recovered in [true, false]) {
    testWidgets('登录令牌先读取失败，点「完成」时${recovered ? '已读全：直接关闭' : '仍失败：说明一次'}', (
      tester,
    ) async {
      await pump(tester, loginStorageKeys: ['token']);
      final url = iaw.WebUri('https://example.com/login');
      _params.onLoadStart!(controller, url);
      _params.onLoadStop!(controller, url);
      await tester.pumpAndSettle();
      expect(find.textContaining('读取网页存储失败'), findsOneWidget);
      if (recovered) controller.storage = '{"token":"abc"}';
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      if (!recovered) {
        expect(find.textContaining('登录令牌没有完整读取'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(SourceWebViewPage), findsNothing);
      expect(result?.completed, isTrue);
    }, skip: Platform.isWindows);
  }

  testWidgets('刷新重新加载网页；系统的返回等于取消', (tester) async {
    await pump(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is CupertinoGlyphButton && w.label == '刷新',
      ),
    );
    expect(controller.reloads, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(result?.completed, isFalse);
  }, skip: Platform.isWindows);

  testWidgets('加载失败：写明原因，网页不重建；重新加载后消失', (tester) async {
    await pump(tester);
    fail(iaw.WebResourceErrorType.CANNOT_CONNECT_TO_HOST, '未能连接到服务器。');
    await tester.pump();
    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('未能连接到服务器。'), findsOneWidget);
    expect(find.text('重试').hitTestable(), findsOneWidget);
    final icon = tester.getRect(find.byIcon(Icons.error_outline_rounded));
    // 整块在屏幕里居中（ios.md §4.6）。
    final retry = tester.getRect(find.text('重试'));
    final middle = (icon.top + retry.bottom) / 2;
    expect(middle, moreOrLessEquals(844 / 2, epsilon: 12));
    await shot(tester, '加载失败');
    _params.onLoadStart!(controller, iaw.WebUri('https://example.com/login'));
    await tester.pump();
    expect(find.text('加载失败'), findsNothing);
    expect(_created, 1);
  });

  for (final (description, reason) in const [
    ('domain=WebKitErrorDomain, code=101, 无法显示此网址', '无法显示此网址'),
    ('domain=WebKitErrorDomain, code=1020, 内容被阻止', '内容被阻止'),
    ('domain=NSURLErrorDomain, code=-1009, 似乎已断开与互联网的连接。', '似乎已断开与互联网的连接。'),
    ('domain=WebKitErrorDomain, code=101, ', '网页无法打开'),
    ('', '网页无法打开'),
  ]) {
    testWidgets('插件给出的说明「$description」：只显示原因', (tester) async {
      await pump(tester);
      fail(iaw.WebResourceErrorType.UNKNOWN, description);
      await tester.pump();
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text(reason), findsOneWidget);
      expect(find.text('重试').hitTestable(), findsOneWidget);
      expect(find.textContaining('domain='), findsNothing);
      expect(find.textContaining('code='), findsNothing);
    });
  }

  testWidgets('重试打开失败的地址', (tester) async {
    await pump(tester);
    fail(iaw.WebResourceErrorType.TIMEOUT, '请求超时。');
    await tester.pump();
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(controller.loaded, ['https://example.com/login']);
  }, skip: Platform.isWindows);

  testWidgets('取消的加载、被客户端阻止的跳转、子框架出错都不算失败', (tester) async {
    await pump(tester);
    for (final description in [
      'domain=WebKitErrorDomain, code=102, Frame load interrupted',
      'domain=NSURLErrorDomain, code=-999, 已取消',
    ]) {
      fail(iaw.WebResourceErrorType.UNKNOWN, description);
    }
    fail(iaw.WebResourceErrorType.CANCELLED, '已取消');
    _params.onReceivedError!(
      controller,
      iaw.WebResourceRequest(
        url: iaw.WebUri('https://example.com/frame'),
        isForMainFrame: false,
      ),
      iaw.WebResourceError(
        type: iaw.WebResourceErrorType.TIMEOUT,
        description: '请求超时。',
      ),
    );
    await tester.pump();
    expect(find.text('加载失败'), findsNothing);
  });

  testWidgets('网页的对话框：写明网站，按钮用中文，不代替用户回答', (tester) async {
    await pump(tester);
    final from = iaw.WebUri('https://example.com/login');
    final alert = await _params.onJsAlert!(
      controller,
      iaw.JsAlertRequest(url: from, message: '请先登录'),
    );
    expect(alert!.message, '「example.com」的网页显示：\n请先登录');
    expect((alert.confirmButtonTitle, alert.handledByClient), ('好', false));
    final confirm = await _params.onJsConfirm!(
      controller,
      iaw.JsConfirmRequest(url: from, message: 'x' * 200000),
    );
    expect(confirm!.message.length, lessThan(1100));
    expect(
      (
        confirm.confirmButtonTitle,
        confirm.cancelButtonTitle,
        confirm.handledByClient,
      ),
      ('好', '取消', false),
    );
    final prompt = await _params.onJsPrompt!(
      controller,
      iaw.JsPromptRequest(url: from, message: '验证码'),
    );
    expect(
      (prompt!.message, prompt.cancelButtonTitle, prompt.handledByClient),
      ('「example.com」的网页显示：\n验证码', '取消', false),
    );
    // 有值时插件会用它代替用户输入的内容。
    expect(prompt.value, isNull);
  });

  testWidgets('跳转到白名单外：提示排在说明上面，网页区停止，可以返回起始页', (tester) async {
    await pump(tester);
    _params.onLoadStart!(controller, iaw.WebUri('https://other.example.org/'));
    await tester.pump();
    expect(
      cardOf(tester, '已阻止跳转').bottom,
      lessThan(cardOf(tester, '手动完成验证').top),
    );
    expect(find.text('已停止加载'), findsOneWidget);
    await shot(tester, '白名单外');
    await tester.tap(find.text('返回起始页'));
    await tester.pump();
    expect(controller.loaded, ['https://example.com/']);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is CupertinoGlyphButton && w.label == '关闭提示',
      ),
    );
    await tester.pump();
    expect(find.textContaining('已阻止跳转'), findsNothing);
    expect(_created, 1);
  }, skip: Platform.isWindows);

  testWidgets('网页地址匹配后自动完成时，说明不再要求点「完成」', (tester) async {
    await pump(tester, doneWhen: r'/done$');
    expect(find.textContaining('完成后将自动关闭'), findsOneWidget);
    expect(find.textContaining('然后点「完成」'), findsNothing);
  });

  for (final size in const [Size(320, 568), Size(390, 844), Size(844, 390)]) {
    testWidgets('最大字号（AX5）不溢出，网页至少占一半 $size', (tester) async {
      await pump(tester, size: size, top: 20, textScale: 3.1);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(_Page)).height,
        greaterThanOrEqualTo((size.height - 76) / 2 - 8),
      );
      if (size.width == 390) await shot(tester, '最大字号');
      fail(iaw.WebResourceErrorType.TIMEOUT, '请求超时。');
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 弹出键盘后收起说明，网页不重建。
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * .45);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_created, 1);
    });
  }

  testWidgets('读屏：按钮都有名字，触控区不小于 44', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    for (final label in ['取消', '完成', '刷新']) {
      final node = tester.getSemantics(find.bySemanticsLabel(label).first);
      expect(node.rect.width, greaterThanOrEqualTo(44), reason: label);
      expect(node.rect.height, greaterThanOrEqualTo(44), reason: label);
    }
    semantics.dispose();
  });
}
