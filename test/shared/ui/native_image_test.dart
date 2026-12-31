import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/ui/native/native_image.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';

import '../../native_tree.dart';

/// 由系统显示的图片（docs/design/ios.md §13）。
void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('native_image'));
  tearDown(() => directory.deleteSync(recursive: true));

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: appLocalizations,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: child,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
  }

  testWidgets('本地图片直接交给系统，报告宽高比', (tester) async {
    final file = File('${directory.path}/a.png')..writeAsBytesSync(_png);
    double? ratio;
    await show(
      tester,
      NativeImageView(
        image: FileImage(file),
        color: const Color(0xFFFFFFFF),
        onAspectRatio: (value) => ratio = value,
      ),
    );
    expect(ratio, 1);
    final image = findNative(tester, 'asyncImage', (_) => true)!;
    expect((image.node['props']! as Map)['url'], file.uri.toString());
  });

  testWidgets('不是图片时可以重试，已下载的显示占位文字', (tester) async {
    final file = File('${directory.path}/b.png')
      ..writeAsBytesSync([1, 2, 3, 4]);
    var errors = 0;
    await show(
      tester,
      NativeImageView(
        image: FileImage(file),
        color: const Color(0xFFFFFFFF),
        label: '3',
        onError: () => errors++,
      ),
    );
    expect(errors, 1);
    expect(findNative(tester, 'text', (p) => p['text'] == '3'), isNotNull);
    expect(findNative(tester, 'button', (_) => true), isNotNull);

    await show(
      tester,
      const NativeImageView(
        key: ValueKey('missing'),
        image: null,
        color: Color(0xFFFFFFFF),
        missing: '［图片］',
      ),
    );
    expect(findNative(tester, 'text', (p) => p['text'] == '［图片］'), isNotNull);
    expect(find.byType(BloomNativeView), findsOneWidget);
    expect(findNative(tester, 'button', (_) => true), isNull);
  });
}

/// 1×1 的 PNG。
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);
