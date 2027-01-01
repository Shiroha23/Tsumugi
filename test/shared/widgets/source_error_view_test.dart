import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/webview/providers.dart';
import 'package:tsumugi/shared/widgets/source_error_view.dart';
import 'package:tsumugi/sources/source.dart';
import 'package:tsumugi/sources/source_call.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

import '../webview/webview_fakes.dart';

void main() {
  late FakeSourceVerification verification;
  late int retries;

  setUp(() {
    verification = FakeSourceVerification();
    retries = 0;
  });

  testWidgets('Fluent InfoBar 撑满内容宽，没有最大宽', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(
            home: SourceErrorView(
              error: SourceException(SourceErrorCode.network),
            ),
          ),
        ),
      ),
    );
    final infoBar = find.byType(FluentInfoBar);
    expect(tester.getTopLeft(infoBar).dx, 0);
    expect(tester.getSize(infoBar).width, 1280);
  });

  testWidgets('Fluent InfoBar 在窄列里上下排列，按钮完整可点', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceVerificationProvider.overrideWithValue(verification)],
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 260,
                child: SourceErrorView(
                  error: const SourceException(SourceErrorCode.challenge),
                  sourceId: 'com.example.a',
                  onRetry: () => retries++,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(FluentInfoBar));
    final verify = find.text('打开验证页');
    final retry = find.text('重试');
    expect(bar.contains(tester.getCenter(verify)), isTrue);
    expect(bar.contains(tester.getCenter(retry)), isTrue);
    expect(
      tester.getTopLeft(verify).dy,
      greaterThan(tester.getBottomLeft(find.text('需要验证')).dy),
    );
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  Future<void> pump(
    WidgetTester tester,
    Object error, {
    String? sourceId = 'com.example.a',
    bool compact = false,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [sourceVerificationProvider.overrideWithValue(verification)],
      child: MaterialApp(
        home: Scaffold(
          body: SourceErrorView(
            error: error,
            sourceId: sourceId,
            compact: compact,
            onRetry: () => retries++,
          ),
        ),
      ),
    ),
  );

  for (final code in [
    SourceErrorCode.challenge,
    SourceErrorCode.loginRequired,
  ]) {
    testWidgets('${code.wire}: verify then retry', (tester) async {
      await pump(tester, SourceException(code));
      await tester.tap(find.text('打开验证页'));
      await tester.pumpAndSettle();
      expect(verification.calls, ['com.example.a']);
      expect(retries, 1);
    });
  }

  testWidgets('cancelled verification does not retry', (tester) async {
    verification.result = false;
    await pump(
      tester,
      const SourceException(SourceErrorCode.challenge),
      compact: true,
    );
    await tester.tap(find.text('打开验证页'));
    await tester.pumpAndSettle();
    expect(verification.calls, hasLength(1));
    expect(retries, 0);
  });

  testWidgets('no retry when the view is gone before verification ends', (
    tester,
  ) async {
    final pending = verification.pending = Completer<bool>();
    await pump(tester, const SourceException(SourceErrorCode.challenge));
    await tester.tap(find.text('打开验证页'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(retries, 0);
  });

  testWidgets('no retry when the view now shows another source', (
    tester,
  ) async {
    final pending = verification.pending = Completer<bool>();
    await pump(tester, const SourceException(SourceErrorCode.challenge));
    await tester.tap(find.text('打开验证页'));
    await tester.pump();
    await pump(
      tester,
      const SourceException(SourceErrorCode.challenge),
      sourceId: 'com.example.b',
    );
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(retries, 0);
  });

  testWidgets('failure to open is reported, no retry', (tester) async {
    verification.error = const SourceException(
      SourceErrorCode.unsupported,
      '未安装 WebView2',
    );
    await pump(tester, const SourceException(SourceErrorCode.challenge));
    await tester.tap(find.text('打开验证页'));
    await tester.pump();
    expect(find.text('无法打开验证页：未安装 WebView2'), findsOneWidget);
    expect(retries, 0);
  });

  testWidgets('no verify button for other errors or without a source', (
    tester,
  ) async {
    await pump(tester, const SourceException(SourceErrorCode.network));
    expect(find.text('打开验证页'), findsNothing);
    expect(find.text('重试'), findsOneWidget);

    await pump(
      tester,
      const SourceException(SourceErrorCode.challenge),
      sourceId: null,
    );
    expect(find.text('需要验证'), findsOneWidget);
    expect(find.text('打开验证页'), findsNothing);
  });

  testWidgets('timeout after a verification wait offers verification (#65)', (
    tester,
  ) async {
    await pump(
      tester,
      SourceCallTimeoutException(
        const Duration(seconds: 30),
        awaitedUser: true,
      ),
      compact: true,
    );
    expect(find.text('验证后仍然超时'), findsOneWidget);
    await tester.tap(find.text('打开验证页'));
    await tester.pumpAndSettle();
    expect(verification.calls, ['com.example.a']);
    expect(retries, 1);

    await pump(tester, SourceCallTimeoutException(const Duration(seconds: 30)));
    expect(find.textContaining('请求超时'), findsOneWidget);
    expect(find.text('打开验证页'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('suspended source shows a clear message (#29)', (tester) async {
    await pump(tester, const SourceSuspendedException('示例源'));
    expect(find.textContaining('「示例源」暂时不可用'), findsOneWidget);
    expect(find.text('打开验证页'), findsNothing);
  });
}
