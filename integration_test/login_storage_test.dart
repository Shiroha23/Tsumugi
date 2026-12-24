import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/host_policy.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/webview/inappwebview_cookie_store.dart';
import 'package:tsumugi/shared/webview/inappwebview_page.dart';
import 'package:tsumugi/shared/webview/source_verifier.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';
import 'package:tsumugi/sources/declarative/declarative_source_factory.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/manifest_import.dart';
import 'package:tsumugi/sources/source.dart';

import '../test/core/network/mock_support.dart' show mockLoginToken;
import 'test_mock.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late TestMock mock;
  late String fixture;
  late GlobalKey<NavigatorState> navigator;
  late SourceVerifier verifier;

  setUp(() async {
    mock = await TestMock.start();
    addTearDown(mock.close);
    expect(InternetAddress(mock.origin.host).isLoopback, isTrue);
    fixture = (await mock.fixture('sources/mock_login_storage.json'))
        .replaceAll('http://example.com', mock.origin.origin);
    navigator = GlobalKey<NavigatorState>();
    final environment = InAppWebViewEnvironment();
    verifier = SourceVerifier(
      launcher: InAppWebViewLauncher(
        navigatorKey: navigator,
        environment: environment,
      ),
      cookies: InAppWebCookieStore(environment),
      webData: const InAppWebDataStore(),
    );
  });

  Future<void> until(WidgetTester tester, bool Function() done) async {
    final watch = Stopwatch()..start();
    while (!done() && watch.elapsed < const Duration(seconds: 45)) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    expect(done(), isTrue, reason: '等待 WebView 或登录同步超时');
  }

  VerificationRequest request(String id, String page) {
    final manifest = parseManifest(fixture).manifest
        .copyWith(id: id, loginUrl: page);
    return VerificationRequest.fromConfig(
      networkConfigFromManifest(manifest),
      url: manifest.loginUri!,
    );
  }

  Future<void> openAndFinish(
    WidgetTester tester,
    VerificationRequest request,
    SourceSession session,
    String loadedTitle,
  ) async {
    bool? completed;
    Object? error;
    unawaited(
      verifier
          .verify(request, session, userInitiated: true)
          .then<void>(
            (result) {
              completed = result;
            },
            onError: (Object e) {
              error = e;
            },
          ),
    );
    final complete = find.widgetWithText(AppButton, '完成');
    await until(
      tester,
      () =>
          error != null ||
          (find.text(loadedTitle).evaluate().isNotEmpty &&
              complete.evaluate().isNotEmpty &&
              tester.widget<AppButton>(complete).onPressed != null),
    );
    expect(error, isNull);
    await tester.tap(complete);
    await until(tester, () => completed != null || error != null);
    expect(error, isNull);
    expect(completed, isTrue);
  }

  Future<void> mount(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      home: const Scaffold(body: Text('登录测试')),
    ),
  );

  testWidgets('真实 WebView 保存令牌并通过声明式请求访问受保护接口', (tester) async {
    await mount(tester);
    final session = SourceSession();
    final m = parseManifest(fixture).manifest;
    final factory = DeclarativeSourceFactory(
      httpClientFor: (manifest) => DioSourceHttpClient(
        networkConfigFromManifest(manifest),
        session: session,
        adapter: mock.adapter(),
      ),
    );
    final source = (await factory.create(m)) as ManagedDeclarativeSource;
    addTearDown(source.dispose);
    await tester.runAsync(() async {
      await expectLater(
        source.search('', 1),
        throwsA(isA<SourceException>().having((e) => e.status, 'status', 401)),
      );
    });

    await openAndFinish(
      tester,
      request(m.id, '/token/login'),
      session,
      '令牌写入完成',
    );
    expect(session.loginValues, {'access_token': mockLoginToken});
    expect(find.text('已保存 1 个登录令牌'), findsOneWidget);
    final result = await tester.runAsync(() => source.search('', 1));
    expect(result?.items.single.title, '已登录');
  });

  testWidgets('同主机不同源打开空白页时读不到上一个源的令牌', (tester) async {
    await mount(tester);
    final a = SourceSession();
    final b = SourceSession();
    await openAndFinish(
      tester,
      request('com.example.a', '/token/login'),
      a,
      '令牌写入完成',
    );
    expect(a.loginValues['access_token'], mockLoginToken);
    await openAndFinish(
      tester,
      request('com.example.b', '/token/blank'),
      b,
      '空白登录页已加载',
    );
    expect(b.loginValues, isEmpty);
    expect(a.loginValues['access_token'], mockLoginToken);
  });

  testWidgets('网页自行跳转到白名单外时取消导航并提示，不发出请求', (tester) async {
    final outside = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => outside.close(force: true));
    var outsideRequests = 0;
    outside.listen((request) {
      outsideRequests++;
      unawaited(request.response.close());
    });
    final inside = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => inside.close(force: true));
    inside.listen((request) {
      request.response
        ..headers.contentType = ContentType.html
        ..write(
          '<title>起始页</title><h1>起始页</h1><script>setTimeout(() => '
          '{ location.href = "http://localhost:${outside.port}/"; }, 500);'
          '</script>',
        );
      unawaited(request.response.close());
    });
    await mount(tester);
    final url = Uri.parse('http://127.0.0.1:${inside.port}/');
    bool? completed;
    unawaited(
      verifier
          .verify(
            VerificationRequest(
              sourceId: 'com.example.blocked',
              url: url,
              baseUrl: url,
              policy: HostPolicy(baseUrl: url),
            ),
            SourceSession(),
            userInitiated: true,
          )
          .then<void>((result) => completed = result),
    );
    final notice = find.textContaining('localhost');
    await until(tester, () => notice.evaluate().isNotEmpty);
    expect(find.text('起始页'), findsOneWidget);
    expect(find.text('返回起始页'), findsNothing);
    expect(outsideRequests, 0);
    await tester.tap(find.text('知道了'));
    await tester.pump();
    expect(notice, findsNothing);
    await tester.tap(
      find.byWidgetPredicate((w) => w is AppIconButton && w.label == '取消'),
    );
    await until(tester, () => completed != null);
    expect(completed, isFalse);
    expect(outsideRequests, 0);
  });
}
