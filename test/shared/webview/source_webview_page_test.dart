import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/network/host_policy.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/webview/inappwebview_page.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

/// 测试里没有原生 WebView：用一块白底代替，只验证外围布局。
class _FakeWebViewPlatform extends iaw.InAppWebViewPlatform {
  @override
  iaw.PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    iaw.PlatformInAppWebViewWidgetCreationParams params,
  ) => _FakeWebView(params);
}

class _FakeWebView extends iaw.PlatformInAppWebViewWidget {
  _FakeWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Colors.white, child: SizedBox.expand());

  @override
  T controllerFromPlatform<T>(iaw.PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

void main() {
  setUp(() => iaw.InAppWebViewPlatform.instance = _FakeWebViewPlatform());
  testWidgets('Windows 验证页照画板 23：命令栏、信息 InfoBar、标题栏标题', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 760);
    addTearDown(tester.view.reset);
    final caption = WindowCaptionController();
    addTearDown(caption.dispose);
    caption.addListener(() {});
    final url = Uri.https('login.example.com', '/');
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.fluent,
        child: f.FluentApp(
          builder: (context, child) => WindowCaptionScope(
            hasBack: true,
            caption: caption,
            child: child!,
          ),
          home: SourceWebViewPage(
            request: VerificationRequest(
              sourceId: 'example',
              url: url,
              baseUrl: url,
              policy: HostPolicy(baseUrl: url),
            ),
            onComplete: (_, _) async => (cookies: 0, loginValues: 0),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(caption.value?.title, '验证 / 登录 · login.example.com');
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('验证 / 登录'), findsOneWidget);
    expect(find.text('login.example.com'), findsOneWidget);
    expect(find.widgetWithText(f.Button, '刷新'), findsOneWidget);
    expect(find.widgetWithText(f.FilledButton, '完成'), findsOneWidget);
    final info = find.byType(FluentInfoBar);
    expect(tester.widget<FluentInfoBar>(info).severity, f.InfoBarSeverity.info);
    expect(tester.getTopLeft(info), const Offset(16, 56 + 12));
    expect(tester.getSize(info).width, 1200 - 32);
    expect(find.textContaining('然后点「完成」'), findsOneWidget);
  });
}
