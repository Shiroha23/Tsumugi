import 'dart:convert';

import 'package:cupertino_native_better/utils/slice_bridge.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/app_route_page.dart';
import 'package:tsumugi/sources/model/app/app_data.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

const _id = 'com.example.app';

Map<String, dynamic> _section(String type) => {
  'type': type,
  'title': type,
  'data': {
    'request': {'url': '/$type'},
    'list': 'css:.item',
    'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
  },
};

/// 真实的源应用页：每张封面上都有一个透明的系统长按菜单视图，换页期间要能全部挪到
/// 整页内容之后（docs/design/ios.md §7）。封面外面多了不能照搬的图层时，它们会留在
/// 原处，各占一个叠加层，画面上看不出来，所以在这里核对。
void main() {
  testWidgets('从源应用右滑返回：封面的长按视图都合成在整页内容之后', (tester) async {
    CNSliceBridge.debugRoundedClipEngineOverride = true;
    final messenger = tester.binding.defaultBinaryMessenger;
    final previews = <int>{};
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (call) {
      if (call.method == 'create') {
        final args = call.arguments as Map;
        if (args['viewType'] == 'CNContextMenuPreview') {
          final id = args['id'] as int;
          previews.add(id);
          messenger.setMockMethodCallHandler(
            MethodChannel('CNContextMenuPreview_$id'),
            (_) async => null,
          );
        }
      }
      return Future.value();
    });
    addTearDown(() {
      CNSliceBridge.debugRoundedClipEngineOverride = null;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });

    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onAppData: (request) async => AppSearchItemsResult([
            for (var i = 0; i < 12; i++)
              SearchItem(id: '/${request.hashCode}/$i', title: '封面$i'),
          ], false),
        ),
      ),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
    );
    await app.install(tester, [
      jsonEncode({
        ...jsonDecode(fakeManifestJson(_id, name: '示例漫画'))
            as Map<String, dynamic>,
        'app': {
          'version': 1,
          'tabs': [
            {'page': 'home', 'title': '首页', 'icon': 'home'},
          ],
          'pages': {
            'home': {
              'sections': [
                _section('row'),
                _section('ranking'),
                _section('grid'),
              ],
            },
          },
        },
      }),
    ]);
    await app.pump(
      tester,
      size: const Size(390, 844),
      app: MaterialApp.router(
        routerConfig: app.router,
        theme: buildTheme(
          Brightness.light,
          style: AppPlatformStyle.cupertino,
        ).copyWith(platform: TargetPlatform.iOS),
        // 真机上旧页有标签栏等系统控件，测试里是 Flutter 回退，由两个替身代替：
        // 下层有系统控件时，换页才要放空视图。
        builder: (_, child) => Stack(
          children: [
            for (var i = 0; i < 2; i++)
              const CNSliceBridge(child: SizedBox.square(dimension: 44)),
            child!,
          ],
        ),
      ),
    );
    app.router.push(SourceHomeRoutes.path(_id));
    await tester.pumpAndSettle();
    expect(previews.length, greaterThan(6));

    final route =
        ModalRoute.of(tester.element(find.text('封面0').first))!
            as AppPageRoute<dynamic>;
    expect(route.startEdgeBack(), isTrue);
    for (var i = 0; i < 3; i++) {
      route.updateEdgeBack(.12);
      await tester.pump(const Duration(milliseconds: 16));
    }

    final moved = <int>{};
    final left = <int, String>{};
    void walk(Layer? first, String path, {bool deferred = false}) {
      for (var layer = first; layer != null; layer = layer.nextSibling) {
        final type = '${layer.runtimeType}';
        if (layer is PlatformViewLayer && previews.contains(layer.viewId)) {
          if (deferred) {
            moved.add(layer.viewId);
          } else {
            left[layer.viewId] = path;
          }
        }
        if (layer is ContainerLayer) {
          walk(
            layer.firstChild,
            '$path > $type',
            deferred:
                deferred ||
                type == '_DeferLayer' && (layer as dynamic).deferred as bool,
          );
        }
      }
    }

    walk(tester.binding.renderViews.first.debugLayer, '');
    expect(left, isEmpty);
    expect(moved.length, greaterThan(6));

    route.endEdgeBack();
    await tester.pumpAndSettle();
    await app.dispose(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
