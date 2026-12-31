import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';

// 测试环境里没有 SwiftUI：读取发给系统的页面描述，并代替系统发送事件。

/// 最上面一页的描述。
BloomNativeTree nativeTree(WidgetTester tester) => BloomNativeTree(
  tester.widget<BloomNativeView>(find.byType(BloomNativeView).last).child,
);

/// 页面里所有 [type] 组件，按出现顺序。
List<Map<String, Object?>> nativeNodes(WidgetTester tester, String type) {
  final found = <Map<String, Object?>>[];
  void visit(Map<String, Object?> node) {
    if (node['type'] == type) found.add(node);
    for (final child in node['children']! as List) {
      visit(child as Map<String, Object?>);
    }
    for (final slot in (node['slots']! as Map).values) {
      visit(slot as Map<String, Object?>);
    }
  }

  visit(nativeTree(tester).root);
  return found;
}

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
  expect(
    nativeTree(tester)
        .dispatch({'id': node['id'], 'name': event, 'value': value}),
    isTrue,
  );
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
