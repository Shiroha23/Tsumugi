import 'dart:ui' as ui;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Dark Fluent Acrylic uses srcOver for its backdrop', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: f.FluentTheme(
          data: f.FluentThemeData(brightness: Brightness.dark),
          child: const Center(
            child: f.Acrylic(
              tint: Color(0xCC202020),
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      ),
    );

    expect(_acrylicBackdrops, findsNWidgets(2));
    expect(
      tester
          .widgetList<BackdropFilter>(_acrylicBackdrops)
          .map((filter) => filter.blendMode),
      everyElement(BlendMode.srcOver),
    );
  });

  testWidgets('Light Fluent Acrylic skips the transparent tint stage', (
    tester,
  ) async {
    await _pumpSurface(
      tester,
      Brightness.light,
      const f.Acrylic(
        luminosityAlpha: 0.85,
        child: SizedBox(width: 200, height: 100),
      ),
    );

    expect(_acrylicBackdrops, findsOneWidget);
    final backdrop = tester.widget<BackdropFilter>(_acrylicBackdrops);
    expect(backdrop.filter, isNot(isA<ColorFilter>()));
  });

  testWidgets('Dark Fluent Acrylic applies tint above the material filter', (
    tester,
  ) async {
    const luminosityAlpha = 0.96;
    const acrylic = f.Acrylic(
      luminosityAlpha: luminosityAlpha,
      child: SizedBox(width: 200, height: 100),
    );
    await _pumpSurface(tester, Brightness.dark, acrylic);

    final theme = f.FluentTheme.of(tester.element(find.byWidget(acrylic)));
    final effectiveTint = f.AcrylicHelper.getEffectiveTintColor(
      theme.acrylicBackgroundColor,
      theme.acrylicTintOpacity,
      luminosityOpacity: luminosityAlpha,
    );
    expect(_acrylicBackdrops, findsNWidgets(2));
    final backdrops = tester.widgetList<BackdropFilter>(_acrylicBackdrops);
    expect(backdrops.first.filter, isNot(isA<ColorFilter>()));
    expect(
      backdrops.last.filter,
      ColorFilter.mode(effectiveTint, BlendMode.color),
    );
    expect(
      backdrops.map((filter) => filter.blendMode),
      everyElement(BlendMode.srcOver),
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} Acrylic preserves its software colour', (
      tester,
    ) async {
      final acrylic = f.Acrylic(
        luminosityAlpha: brightness == Brightness.light ? 0.85 : 0.96,
        child: const SizedBox(width: 200, height: 100),
      );
      await _pumpSurface(tester, brightness, acrylic);
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/AcrylicNoise.png', package: 'fluent_ui'),
          tester.element(find.byWidget(acrylic)),
        ),
      );
      await tester.pump();
      final pixel = await _captureCentre(tester, acrylic);
      final expected = brightness == Brightness.light
          ? _lightSoftwareCentre
          : _darkSoftwareCentre;
      expect(pixel.take(3), orderedEquals(expected.map((c) => closeTo(c, 3))));
      expect(pixel.last, 0xFF);
    });

    testWidgets('${brightness.name} Acrylic flyout centre ignores elevation', (
      tester,
    ) async {
      const child = SizedBox(width: 200, height: 100);
      final elevated = await _captureFlyoutCentre(
        tester,
        brightness,
        const f.FlyoutContent(child: child),
      );
      final flat = await _captureFlyoutCentre(
        tester,
        brightness,
        const f.FlyoutContent(elevation: 0, child: child),
      );

      final pixels = 'RGBA at elevation 8: $elevated, at elevation 0: $flat';
      expect(
        elevated,
        orderedEquals(flat.map((channel) => closeTo(channel, 2))),
        reason: pixels,
      );
      if (brightness == Brightness.light) {
        expect(
          elevated.take(3),
          everyElement(greaterThanOrEqualTo(0xF0)),
          reason: pixels,
        );
      }
    });
  }

  testWidgets('Elevated Fluent flyout uses the exterior shadow painter', (
    tester,
  ) async {
    await _pumpSurface(
      tester,
      Brightness.light,
      const f.FlyoutContent(child: SizedBox(width: 200, height: 100)),
    );

    final flyout = find.byType(f.FlyoutContent);
    expect(
      find.descendant(of: flyout, matching: find.byType(PhysicalModel)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: flyout,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              widget.painter.runtimeType.toString() == '_FlyoutShadowPainter',
        ),
      ),
      findsOneWidget,
    );
  });
}

const _boundaryKey = Key('flyout capture');

// Centre RGB sampled with the original single filter in flutter_test, with noise.
const _lightSoftwareCentre = [0xF9, 0xF9, 0xF9];
const _darkSoftwareCentre = [0x2E, 0x2E, 0x2E];

Finder get _acrylicBackdrops => find.descendant(
  of: find.byType(f.Acrylic),
  matching: find.byType(BackdropFilter),
);

Future<List<int>> _captureFlyoutCentre(
  WidgetTester tester,
  Brightness brightness,
  f.FlyoutContent flyout,
) async {
  await _pumpSurface(tester, brightness, flyout);
  return _captureCentre(tester, flyout);
}

Future<List<int>> _captureCentre(WidgetTester tester, Widget surface) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final centre = boundary.globalToLocal(
    tester.getCenter(find.byWidget(surface)),
  );
  final pixel = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = (centre.dy.floor() * image.width + centre.dx.floor()) * 4;
      return List.generate(4, (channel) => bytes.getUint8(offset + channel));
    } finally {
      image.dispose();
    }
  });
  return pixel!;
}

Future<void> _pumpSurface(
  WidgetTester tester,
  Brightness brightness,
  Widget surface,
) {
  return tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: f.FluentTheme(
        data: f.FluentThemeData(brightness: brightness),
        child: RepaintBoundary(
          key: _boundaryKey,
          child: ColoredBox(
            color: brightness == Brightness.light
                ? const Color(0xFFF3F3F3)
                : const Color(0xFF202020),
            child: Center(child: surface),
          ),
        ),
      ),
    ),
  );
}
