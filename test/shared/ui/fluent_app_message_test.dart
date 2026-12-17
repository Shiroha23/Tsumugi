import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

const _layer = Key('content layer');
const _page = Key('message origin');
const _message = '已复制';
final _surface = find.byType(f.FlyoutContent);
final _close = find.byIcon(f.WindowsIcons.chrome_close);

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Fluent 临时提示复用浮出层表面并对齐内容区（${brightness.name}）', (tester) async {
      final theme = await _pumpHost(tester, brightness: brightness, pane: true);
      final layer = tester.getRect(find.byKey(_layer));
      expect(layer.left, greaterThan(0));

      _show(tester);
      await tester.pump();
      final surfaceRect = tester.getRect(_surface);
      expect(_fade(tester).value, 0);
      await tester.pump(theme.mediumAnimationDuration ~/ 2);
      const curve = Cubic(0, 0, 0, 1);
      expect(
        _fade(tester).value,
        closeTo(curve.transform(curve.transform(0.5)), 0.01),
      );
      expect(tester.getRect(_surface), surfaceRect);
      await tester.pumpAndSettle();
      expect(_fade(tester).value, 1);

      final surface = tester.widget<f.FlyoutContent>(_surface);
      expect(surface.useAcrylic, isTrue);
      expect(surface.color, isNull);
      final acrylic = tester.widget<f.Acrylic>(
        find.descendant(of: _surface, matching: find.byType(f.Acrylic)),
      );
      expect(acrylic.luminosityAlpha, theme.acrylicLuminosityOpacity);
      expect(acrylic.tint, isNull);
      expect(acrylic.tintAlpha, isNull);
      final tint = f.AcrylicHelper.getEffectiveTintColor(
        theme.acrylicBackgroundColor,
        theme.acrylicTintOpacity,
        luminosityOpacity: theme.acrylicLuminosityOpacity,
      );
      final backdrops = tester.widgetList<BackdropFilter>(
        find.descendant(of: _surface, matching: find.byType(BackdropFilter)),
      );
      if (brightness == Brightness.light) {
        expect(backdrops, hasLength(1));
      } else {
        expect(backdrops, hasLength(2));
        expect(backdrops.last.filter, ColorFilter.mode(tint, BlendMode.color));
      }
      expect(backdrops.first.filter, isNot(isA<ColorFilter>()));

      const radius = Radius.circular(8);
      expect(
        acrylic.shape,
        RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(radius),
          side: BorderSide(color: theme.resources.surfaceStrokeColorFlyout),
        ),
      );
      final paint = tester.renderObject<RenderCustomPaint>(_surface);
      final canvas = TestRecordingCanvas();
      paint.painter!.paint(canvas, paint.size);
      final shadow = canvas.invocations
          .map((record) => record.invocation)
          .singleWhere((call) => call.memberName == #drawShadow);
      final shadowPath = shadow.positionalArguments.first as Path;
      final roundedPath = Path()
        ..addRRect(RRect.fromRectAndRadius(Offset.zero & paint.size, radius));
      expect(
        Path.combine(PathOperation.xor, shadowPath, roundedPath).getBounds(),
        Rect.zero,
      );
      expect(shadow.positionalArguments[2], 8.0);

      expect(surfaceRect.height, 48);
      expect(surfaceRect.center.dx, layer.center.dx);
      expect(layer.bottom - surfaceRect.bottom, 24);
      final infoIcon = find.byType(f.WindowsIcon);
      final info = tester.getRect(infoIcon);
      final text = tester.getRect(find.text(_message));
      final close = tester.getRect(
        find.descendant(of: _surface, matching: find.byType(f.IconButton)),
      );
      expect(info.size, const Size.square(16));
      expect(info.left - surfaceRect.left, 16);
      expect(text.left - info.right, 12);
      expect(close.left - text.right, 12);
      expect(close.size, const Size.square(32));
      expect(surfaceRect.right - close.right, 8);
      expect(
        tester.widget<f.WindowsIcon>(infoIcon).color,
        theme.accentColor.defaultBrushFor(brightness),
      );
      expect(
        tester.widget<Icon>(_close).color,
        theme.resources.textFillColorSecondary,
      );
      final textStyle = DefaultTextStyle.of(tester.element(find.text(_message)))
          .style;
      expect(textStyle.fontSize, 14);
      expect(textStyle.fontWeight, FontWeight.w600);
      expect(textStyle.color, theme.resources.textFillColorPrimary);
      expect(
        tester.getSemantics(find.bySemanticsLabel(_message)),
        matchesSemantics(label: _message, isLiveRegion: true),
      );
    });
  }

  testWidgets('Fluent 全屏提示居中，满 3 秒开始淡出', (tester) async {
    final theme = await _pumpHost(tester);
    _show(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2999));
    final bounds = tester.getRect(find.byKey(_page));
    final message = tester.getRect(_surface);
    expect(message.center.dx, bounds.center.dx);
    expect(bounds.bottom - message.bottom, 24);
    expect(_fade(tester).status, AnimationStatus.completed);

    await tester.pump(const Duration(milliseconds: 1));
    expect(_fade(tester).status, AnimationStatus.reverse);
    await tester.pump(theme.mediumAnimationDuration ~/ 2);
    expect(_fade(tester).value, allOf(greaterThan(0), lessThan(1)));
    expect(tester.getRect(_surface), message);
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
    expect(_surface, findsNothing);
  });

  testWidgets('Fluent 临时提示关闭按钮立即触发淡出', (tester) async {
    await _pumpHost(tester);
    _show(tester, duration: const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(_close);
    expect(_fade(tester).status, AnimationStatus.reverse);
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
    expect(_surface, findsNothing);
  });

  for (final replace in [false, true]) {
    testWidgets('Fluent 新提示替换旧提示并使用显式时长（replace: $replace）', (tester) async {
      await _pumpHost(tester);
      _show(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      _show(
        tester,
        message: '新提示',
        duration: const Duration(seconds: 4),
        replace: replace,
      );
      await tester.pump();
      expect(find.text(_message), findsNothing);
      expect(find.text('新提示'), findsOneWidget);
      expect(_surface, findsOneWidget);

      await tester.pump(const Duration(milliseconds: 3999));
      expect(_fade(tester).status, AnimationStatus.completed);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_fade(tester).status, AnimationStatus.reverse);
      await tester.pumpAndSettle();
      expect(find.text('新提示'), findsNothing);
      expect(_surface, findsNothing);
    });
  }

  testWidgets('Fluent 内容区与窗口共用一条提示', (tester) async {
    final root = GlobalKey<NavigatorState>();
    await _pumpHost(tester, pane: true, navigatorKey: root);
    _show(tester);
    await tester.pumpAndSettle();
    expect(find.text(_message), findsOneWidget);

    showAppMessage(
      root.currentState!.overlay!.context,
      content: const Text('窗口提示'),
    );
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
    expect(find.text('窗口提示'), findsOneWidget);
    expect(_surface, findsOneWidget);
  });
}

Animation<double> _fade(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.ancestor(of: _surface, matching: find.byType(FadeTransition)).first,
    )
    .opacity;

void _show(
  WidgetTester tester, {
  String message = _message,
  Duration? duration,
  bool replace = false,
}) {
  showAppMessage(
    tester.element(find.byKey(_page)),
    content: Text(message),
    duration: duration,
    replace: replace,
  );
}

Future<f.FluentThemeData> _pumpHost(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  bool pane = false,
  GlobalKey<NavigatorState>? navigatorKey,
}) async {
  final theme = buildFluentTheme(brightness, null, false);
  const page = SizedBox.expand(key: _page);
  await tester.pumpWidget(
    AppPlatformStyleScope(
      style: AppPlatformStyle.fluent,
      child: f.FluentApp(
        navigatorKey: navigatorKey,
        theme: theme,
        home: pane
            ? f.NavigationView(
                pane: f.NavigationPane(
                  displayMode: f.PaneDisplayMode.expanded,
                  items: [],
                ),
                paneBodyBuilder: (_, _) => Navigator(
                  key: _layer,
                  onGenerateRoute: (_) =>
                      f.FluentPageRoute<void>(builder: (_) => page),
                ),
              )
            : page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return theme;
}
