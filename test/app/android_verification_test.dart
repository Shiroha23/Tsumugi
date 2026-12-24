// 安卓「验证 / 登录」页（docs/design/android.md §5.6，画板 A1-8）。
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/network/host_policy.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/webview/inappwebview_page.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';

import '../tooltip_finder.dart';
import 'android_test_host.dart';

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

class _FakeController extends Fake implements iaw.InAppWebViewController {}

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
  Widget build(BuildContext context) =>
      const ColoredBox(color: Colors.white, child: SizedBox.expand());
}

void main() {
  setUp(() {
    iaw.InAppWebViewPlatform.instance = _FakePlatform();
    _created = 0;
  });

  final url = Uri.https('example.com', '/');

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 914),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    String? doneWhen,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      // 与应用里一样是独立的一页，键盘高度由页面自己的 Scaffold 处理。
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: androidTheme(brightness),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: child!,
        ),
        home: RepaintBoundary(
          key: const ValueKey('page'),
          child: SourceWebViewPage(
            request: VerificationRequest(
              sourceId: 'com.example.source',
              url: url,
              baseUrl: url,
              policy: HostPolicy(baseUrl: url),
              doneWhenUrlMatches: doneWhen,
            ),
            onComplete: (_, _) async => (cookies: 0, loginValues: 0),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  for (final brightness in Brightness.values) {
    testWidgets('布局照画板 A1-8（${brightness.name}）', (tester) async {
      await pump(tester, brightness: brightness);
      _params.onProgressChanged!(_FakeController(), 45);
      await tester.pump();
      final scheme = schemeOf(tester);

      expect(findTooltip('取消'), findsOneWidget);
      expect(findTooltip('刷新'), findsOneWidget);
      expect(find.text('验证 / 登录'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      expect(
        tester.widget<AppButton>(find.widgetWithText(AppButton, '完成')).variant,
        AppButtonVariant.primary,
      );
      final bar = find.byType(LinearProgressIndicator);
      expect(tester.getRect(bar), const Rect.fromLTWH(0, 64, 411, 4));
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.45);

      final card = tester.getRect(find.byType(AppInfoCard));
      expect(card.topLeft, const Offset(16, 80));
      expect(card.right, 395);
      final page = tester.getRect(find.byType(_Page));
      expect(page, Rect.fromLTRB(16, card.bottom + 12, 395, 914 - 16));
      expect(
        tester
            .widgetList<DecoratedBox>(
              find.ancestor(
                of: find.byType(_Page),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration),
        contains(
          BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
        ),
      );
      await shot(
        tester,
        find.byKey(const ValueKey('page')),
        'verification-${brightness.name}',
      );

      // 加载完后进度条隐藏，页面不跳动。
      _params.onProgressChanged!(_FakeController(), 100);
      await tester.pump();
      expect(bar, findsNothing);
      expect(tester.getRect(find.byType(_Page)), page);
      expect(_created, 1);
    });
  }

  testWidgets('网页地址匹配后自动完成时，说明不再要求点「完成」', (tester) async {
    await pump(tester, doneWhen: r'/done$');
    expect(find.textContaining('完成后将自动关闭'), findsOneWidget);
    expect(find.textContaining('然后点「完成」'), findsNothing);
  });

  testWidgets('横屏、两倍字号时网页至少占一半高度；弹出键盘后收起说明，网页不重建', (tester) async {
    const size = Size(914, 411);
    await pump(tester, size: size, textScale: 2);
    expect(find.byType(AppInfoCard), findsOneWidget);
    expect(
      tester.getSize(find.byType(_Page)).height,
      greaterThanOrEqualTo((411 - 68) / 2 - 28),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    expect(find.byType(AppInfoCard), findsNothing);
    expect(tester.getSize(find.byType(_Page)).height, 411 - 200 - 68 - 28);
    expect(_created, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '跳转到白名单外：显示出错卡片与返回起始页，网页不重建',
    (tester) async {
      await pump(tester);
      _params.onLoadStart!(
        _FakeController(),
        iaw.WebUri('https://other.example.org/'),
      );
      await tester.pump();
      expect(find.textContaining('other.example.org'), findsOneWidget);
      expect(find.text('返回起始页'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pump();
      expect(find.textContaining('other.example.org'), findsNothing);
      expect(_created, 1);
    },
    // Windows 上要先清空网页存储才算就绪，测试里没有真实控制器。
    skip: Platform.isWindows,
  );

  testWidgets('拦截没有主机名的超长地址：只显示协议，卡片不撑满', (tester) async {
    await pump(tester);
    _params.onLoadStart!(
      _FakeController(),
      iaw.WebUri('mailto:a@example.com?body=${'x' * 200000}'),
    );
    await tester.pump();
    expect(find.text('已阻止跳转到白名单外的地址：mailto:'), findsOneWidget);
    expect(find.text('知道了').hitTestable(), findsOneWidget);
  }, skip: Platform.isWindows);

  testWidgets('横屏、两倍字号时出错卡片排在说明前面，能直接看到', (tester) async {
    await pump(tester, size: const Size(914, 411), textScale: 2);
    _params.onLoadStart!(
      _FakeController(),
      iaw.WebUri('https://other.example.org/'),
    );
    await tester.pump();
    final cards = tester
        .widgetList<AppInfoCard>(find.byType(AppInfoCard))
        .toList();
    expect(cards.map((card) => card.error), [true, false]);
    expect(find.textContaining('已阻止跳转').hitTestable(), findsOneWidget);
  }, skip: Platform.isWindows);

  testWidgets('网页标题为空时用默认标题', (tester) async {
    await pump(tester);
    _params.onTitleChanged!(_FakeController(), '网页');
    await tester.pump();
    expect(find.text('网页'), findsOneWidget);
    _params.onTitleChanged!(_FakeController(), '');
    await tester.pump();
    expect(find.text('验证 / 登录'), findsOneWidget);
  });
}
