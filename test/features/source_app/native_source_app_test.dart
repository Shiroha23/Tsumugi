import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/source_home/source_home_routes.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/app_structure.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/source.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../native_tree.dart';
import '../app_harness.dart';

const _id = 'com.example.native';

Map<String, Object?> _rule(String name) => {
  'request': {'url': '/$name'},
  'list': 'css:li',
  'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
};

/// iPhone 的源应用（docs/design/ios.md §13）：检查发给系统的描述与事件。
void main() {
  testWidgets('分区滚进画面才加载，标签与搜索由系统控件切换', (tester) async {
    final requests = <String>[];
    final app = AppHarness(
      FakeFactory(
        (manifest) => FakeSource(
          manifest,
          onAppData: (request) async {
            final rule = request.rule as DeclarativeAppDataRule;
            final url = (rule.json['request']! as Map)['url'] as String;
            requests.add('$url#${request.page}');
            return AppSearchItemsResult([
              SearchItem(id: '$url/${request.page}', title: '$url 的条目'),
            ], url == '/feed' && request.page == 1);
          },
        ),
      ),
      style: AppPlatformStyle.cupertino,
      nativeControls: true,
      overrides: [nativeShellProvider.overrideWithValue(true)],
    );
    final manifest = jsonDecode(fakeManifestJson(_id, name: '示例应用')) as Map;
    manifest['app'] = {
      'version': 1,
      'tabs': [
        {'title': '首页', 'icon': 'home', 'page': 'home'},
        {'title': '分类', 'icon': 'category', 'page': 'feed'},
      ],
      'pages': {
        'home': {
          'sections': [
            {'type': 'row', 'title': '热门', 'data': _rule('hot')},
            {'type': 'ranking', 'title': '排行', 'data': _rule('rank')},
          ],
        },
        'feed': {
          'type': 'feed',
          'data': _rule('feed'),
          'filters': [
            {
              'key': 'a',
              'name': '类型',
              'options': [
                {'name': '全部', 'value': ''},
                {'name': '甲', 'value': '1'},
              ],
            },
            {
              'key': 'b',
              'name': '地区',
              'options': [
                {'name': '不限', 'value': ''},
                {'name': '乙', 'value': '2'},
              ],
            },
          ],
        },
      },
    };
    await app.install(tester, [jsonEncode(manifest)]);
    await app.pump(tester, size: const Size(402, 874));
    app.router.go(SourceHomeRoutes.path(_id));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // 还没有报告可见，不请求。
    expect(requests, isEmpty);
    final sections = nativeNodes(tester, 'scrollTarget');
    expect(sections, hasLength(2));
    await sendNative(tester, sections.first, 'visibility', true);
    expect(requests, ['/hot#1']);
    expect(nativeButton(tester, '/hot 的条目'), isNotNull);
    await sendNative(
      tester,
      nativeNodes(tester, 'scrollTarget').last,
      'visibility',
      true,
    );
    expect(requests.last, '/rank#1');

    // 换标签：条目流先加载第一页，末尾的进度圈可见时再加载下一页。
    await sendNative(tester, nativeNodes(tester, 'tabs').single, 'select', '1');
    expect(requests.last, '/feed#1');
    await sendNative(
      tester,
      nativeNodes(tester, 'scrollTarget').last,
      'visibility',
      true,
    );
    expect(requests.last, '/feed#2');

    // 第二组筛选在系统表单里，选择后重新加载。
    await sendNative(tester, nativeButton(tester, '筛选'), 'press');
    expect(
      nativeNodes(
        tester,
        'presentation',
      ).any((n) => nativeProp(n, 'presented') == true),
      isTrue,
    );
    final count = requests.length;
    await sendNative(tester, nativeNodes(tester, 'picker').last, 'select', 1);
    expect(requests.length, greaterThan(count));
    expect(nativeButton(tester, '筛选 · 1'), isNotNull);

    await tester.pumpWidget(const SizedBox());
    await app.dispose(tester);
  });
}
