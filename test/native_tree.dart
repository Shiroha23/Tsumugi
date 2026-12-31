import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/ui/native/native_bar.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';

// 测试环境里没有 SwiftUI：读取发给系统的页面描述，并代替系统发送事件。

/// 导航栏右侧的按钮是单独一块系统视图。
Finder _barViews() => find.descendant(
  of: find.byType(NativeBarActions),
  matching: find.byType(BloomNativeView),
);

/// 组件来自哪块视图：true 为导航栏按钮。
final _inBar = Expando<bool>();

/// 最上面一页的描述，不含叠在导航栏上的按钮与大标题。
BloomNativeTree nativeTree(WidgetTester tester) {
  final bars = {
    ...tester.widgetList<BloomNativeView>(_barViews()),
    ...tester.widgetList<BloomNativeView>(
      find.descendant(
        of: find.byType(NativeBarTitle),
        matching: find.byType(BloomNativeView),
      ),
    ),
  };
  return BloomNativeTree(
    tester
        .widgetList<BloomNativeView>(
          find.byType(BloomNativeView, skipOffstage: false),
        )
        .lastWhere((view) => !bars.contains(view))
        .child,
  );
}

/// 导航栏右侧按钮的描述；没有按钮时为 null。
BloomNativeTree? nativeBarTree(WidgetTester tester) =>
    switch (tester.widgetList<BloomNativeView>(_barViews())) {
      final views when views.isEmpty => null,
      final views => BloomNativeTree(views.last.child),
    };

/// 页面与导航栏按钮里的所有组件，按出现顺序。
List<Map<String, Object?>> allNativeNodes(WidgetTester tester) {
  final found = <Map<String, Object?>>[];
  void visit(Map<String, Object?> node, {required bool bar}) {
    _inBar[node] = bar;
    found.add(node);
    for (final child in [
      ...node['children']! as List,
      ...(node['slots']! as Map).values,
    ]) {
      visit(child as Map<String, Object?>, bar: bar);
    }
  }

  visit(nativeTree(tester).root, bar: false);
  if (nativeBarTree(tester) case final tree?) visit(tree.root, bar: true);
  return found;
}

/// 像系统那样发回 [node] 的事件；组件不在或不能操作时为 false。
bool dispatchNative(
  WidgetTester tester,
  Map<String, Object?> node,
  String event, [
  Object? value,
]) => (_inBar[node] ?? false ? nativeBarTree(tester)! : nativeTree(tester))
    .dispatch({'id': node['id'], 'name': event, 'value': value});

/// 页面里所有 [type] 组件，按出现顺序。
List<Map<String, Object?>> nativeNodes(WidgetTester tester, String type) => [
  for (final node in allNativeNodes(tester))
    if (node['type'] == type) node,
];

Object? nativeProp(Map<String, Object?> node, String name) =>
    (node['props']! as Map)[name];

Map<String, Object?> nativeButton(WidgetTester tester, String label) =>
    nativeNodes(tester, 'button').firstWhere(
      (n) => nativeProp(n, 'label') == label,
      orElse: () => fail('没有按钮 $label'),
    );

/// 发送系统事件并等页面更新。
Future<void> sendNative(
  WidgetTester tester,
  Map<String, Object?> node,
  String event, [
  Object? value,
]) async {
  expect(dispatchNative(tester, node, event, value), isTrue);
  await nativeFrames(tester);
}

Future<void> nativeFrames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 页面上所有 SwiftUI 视图里第一个匹配的组件；阅读器与播放器有好几块，不只最上面一块。
/// 没有时为 null。
({BloomNativeTree tree, Map<String, Object?> node})? findNative(
  WidgetTester tester,
  String type,
  bool Function(Map<String, Object?> props) test,
) {
  for (final view in tester.widgetList<BloomNativeView>(
    find.byType(BloomNativeView),
  )) {
    final tree = BloomNativeTree(view.child);
    Map<String, Object?>? visit(Map<String, Object?> node) {
      if (node['type'] == type &&
          test((node['props']! as Map).cast<String, Object?>())) {
        return node;
      }
      for (final child in [
        ...node['children']! as List,
        ...(node['slots']! as Map).values,
      ]) {
        if (visit(child as Map<String, Object?>) case final found?) {
          return found;
        }
      }
      return null;
    }

    if (visit(tree.root) case final node?) return (tree: tree, node: node);
  }
  return null;
}

/// 向名称为 [label] 的组件发送系统事件并等页面更新。
Future<void> sendNativeTo(
  WidgetTester tester,
  String type,
  String label,
  String event, [
  Object? value,
]) async {
  final found = findNative(tester, type, (props) => props['label'] == label);
  expect(found, isNotNull, reason: '没有 $type $label');
  expect(
    found!.tree.dispatch({
      'id': found.node['id'],
      'name': event,
      'value': value,
    }),
    isTrue,
  );
  await nativeFrames(tester);
}
