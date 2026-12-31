import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/native/native_ui.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../native_tree.dart';

/// 系统警告框（docs/design/ios.md §13）。
void main() {
  late BuildContext page;

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nativeShellProvider.overrideWithValue(true)],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh')],
          localizationsDelegates: appLocalizations,
          theme: buildTheme(
            Brightness.light,
            style: AppPlatformStyle.cupertino,
          ).copyWith(platform: TargetPlatform.iOS),
          home: Builder(
            builder: (context) {
              page = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    // 等文字加载。
    await tester.pump();
  }

  Future<bool?> ask() => showAppDialog<bool>(
    context: page,
    title: const Text('删除源'),
    content: const Text('确定吗？'),
    actions: [
      AppDialogAction(label: '取消', onPressed: () => false),
      AppDialogAction(label: '删除', onPressed: () => true),
    ],
  );

  testWidgets('按钮的结果；系统先报告关闭也不算取消', (tester) async {
    await pump(tester);
    bool? result;
    unawaited(ask().then((value) => result = value));
    await tester.pump();
    final alert = nativeNodes(tester, 'alert').single;
    expect(
      (
        nativeProp(alert, 'title'),
        nativeProp(alert, 'message'),
        nativeProp(alert, 'presented'),
      ),
      ('删除源', '确定吗？', true),
    );
    expect(nativeProp(nativeButton(tester, '取消'), 'role'), 'cancel');
    // 用户自己点出来的删除不用红字（§4.7）。
    expect(nativeProp(nativeButton(tester, '删除'), 'role'), 'normal');

    final tree = nativeTree(tester);
    final delete = nativeButton(tester, '删除');
    tree
      ..dispatch({'id': alert['id'], 'name': 'dismiss', 'value': null})
      ..dispatch({'id': delete['id'], 'name': 'press', 'value': null});
    await tester.pump();
    expect(result, isTrue);
    expect(nativeProp(nativeNodes(tester, 'alert').single, 'presented'), false);
    await nativeFrames(tester);
    expect(find.byType(BloomNativeView), findsNothing);
  });

  testWidgets('没有点按钮就关闭：返回 null', (tester) async {
    await pump(tester);
    var done = false;
    bool? result = true;
    ask().then((value) {
      result = value;
      done = true;
    }).ignore();
    await tester.pump();
    await sendNative(tester, nativeNodes(tester, 'alert').single, 'dismiss');
    expect((done, result), (true, null));
    await nativeFrames(tester);
    expect(find.byType(BloomNativeView), findsNothing);
  });

  testWidgets('带输入框：没填时不能确认，填了返回去掉空格的文字', (tester) async {
    await pump(tester);
    String? result;
    showCupertinoPrompt(
      page,
      title: '添加仓库',
      message: '说明',
      confirm: '下一步',
      placeholder: 'https://example.com/index.json',
    ).then((value) => result = value).ignore();
    await tester.pump();
    expect(nativeProp(nativeButton(tester, '下一步'), 'enabled'), isFalse);
    await sendNative(
      tester,
      nativeNodes(tester, 'textField').single,
      'change',
      ' https://example.com/a.json ',
    );
    expect(
      nativeProp(nativeNodes(tester, 'textField').single, 'value'),
      ' https://example.com/a.json ',
    );
    expect(nativeProp(nativeButton(tester, '下一步'), 'enabled'), isTrue);
    await sendNative(tester, nativeButton(tester, '下一步'), 'press');
    expect(result, 'https://example.com/a.json');
    await nativeFrames(tester);
    expect(find.byType(BloomNativeView), findsNothing);
  });
}
