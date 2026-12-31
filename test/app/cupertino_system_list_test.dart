import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/shared/theme/cupertino_tokens.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/cupertino_grouped_page.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

const _view = 'com.example.cupertino_native_ui/cupertino_native_list';

/// iOS 26 起「我的」的分组列表交给系统绘制（docs/design/ios.md §5.11）。
void main() {
  late List<String> taps;

  Widget page(Brightness brightness, {String value = '自动'}) =>
      AppNativeControlsScope(
        enabled: true,
        child: MaterialApp(
          theme: buildTheme(
            brightness,
            style: AppPlatformStyle.cupertino,
          ).copyWith(platform: TargetPlatform.iOS),
          themeAnimationDuration: Duration.zero,
          home: CupertinoGroupedPage.settings(
            title: '我的',
            root: true,
            groups: [
              [
                CupertinoSettingsItem(
                  icon: Icons.history_rounded,
                  color: AppleColors.indigo,
                  title: '历史',
                  onTap: () => taps.add('历史'),
                ),
              ],
              [
                CupertinoSettingsItem(
                  icon: Icons.contrast_rounded,
                  color: AppleColors.blue,
                  title: '外观',
                  value: value,
                  onTap: () => taps.add('外观'),
                ),
              ],
            ],
          ),
        ),
      );

  /// 在 iOS 上打开页面，返回发给系统列表的创建参数与之后的更新。
  Future<(int, Map<Object?, Object?>, List<MethodCall>)> open(
    WidgetTester tester,
    Size size,
    Brightness brightness,
  ) async {
    taps = [];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    int? id;
    Map<Object?, Object?>? params;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create' && call.arguments['viewType'] == _view) {
        id = call.arguments['id'] as int;
        params = const StandardMessageCodec().decodeMessage(
          ByteData.sublistView(call.arguments['params'] as Uint8List),
        ) as Map<Object?, Object?>;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
    await tester.pumpWidget(page(brightness));
    await tester.pump();
    final updates = <MethodCall>[];
    final channel = MethodChannel('cupertino_native_ui/list_$id');
    messenger.setMockMethodCallHandler(channel, (call) async {
      updates.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return (id!, params!, updates);
  }

  Future<void> send(WidgetTester tester, int id, MethodCall call) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'cupertino_native_ui/list_$id',
        const StandardMethodCodec().encodeMethodCall(call),
        (_) {},
      );

  for (final brightness in Brightness.values) {
    testWidgets('$brightness：列表交给系统，点按与更新都送到', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final (id, params, updates) = await open(
          tester,
          const Size(390, 844),
          brightness,
        );
        expect(params['isDark'], brightness == Brightness.dark);
        expect(params['style'], 'insetGrouped');
        final rows = [
          for (final section in params['sections']! as List)
            for (final row in (section as Map)['rows'] as List) row as Map,
        ];
        expect([for (final row in rows) row['title']], ['历史', '外观']);
        expect(
          [for (final row in rows) (row['icon'] as Map)['sfSymbol']],
          ['clock', 'circle.lefthalf.filled'],
        );

        final view = find.byType(UiKitView);
        expect(tester.getSize(view).width, 390);
        await send(
          tester,
          id,
          const MethodCall('onContentSize', {'height': 520.0}),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.getSize(view).height, 520);

        await send(tester, id, const MethodCall('onRowTap', {'id': '1.0'}));
        await send(tester, id, const MethodCall('onRowTap', {'id': '0.0'}));
        expect(taps, ['外观', '历史']);

        await tester.pumpWidget(page(brightness, value: '深色'));
        await tester.pump();
        expect(updates.last.method, 'updateList');
        expect('${updates.last.arguments}', contains('深色'));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('iPad：列表居中，左右留白相同', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await open(tester, const Size(1032, 1376), Brightness.light);
      final rect = tester.getRect(find.byType(UiKitView));
      expect(rect.width, 688);
      expect(rect.center.dx, 516);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
