import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tsumugi/app/window_back_history.dart';

void main() {
  late GoRouter router;
  late WindowBackHistory history;

  GoRoute page(String path, [List<RouteBase> routes = const []]) =>
      GoRoute(path: path, builder: (_, _) => Text(path), routes: routes);

  Future<void> start(WidgetTester tester) async {
    router = GoRouter(
      initialLocation: '/library',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => shell,
          branches: [
            StatefulShellBranch(routes: [page('/library')]),
            StatefulShellBranch(
              routes: [
                page('/me', [page('about')]),
              ],
            ),
          ],
        ),
        page('/source/:id'),
        page('/detail'),
      ],
    );
    addTearDown(router.dispose);
    history = WindowBackHistory.of(router);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String location) async {
    router.go(location);
    await tester.pumpAndSettle();
  }

  Future<void> push(WidgetTester tester, String location) async {
    router.push<void>(location).ignore();
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester, String expected) async {
    history.back();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, expected);
  }

  testWidgets('在窗格里切换页面后逐页返回，回到第一页后不能再返回', (tester) async {
    await start(tester);
    expect(history.canGoBack, isFalse);
    await go(tester, '/me');
    await go(tester, '/source/a');
    await go(tester, '/source/a');
    await go(tester, '/source/b');
    await back(tester, '/source/a');
    await back(tester, '/me');
    await back(tester, '/library');
    expect(history.canGoBack, isFalse);
  });

  testWidgets('从压栈的页面切走，返回时恢复整个页面栈', (tester) async {
    await start(tester);
    await push(tester, '/source/a');
    await push(tester, '/detail');
    await go(tester, '/me');
    await back(tester, '/detail');
    await back(tester, '/source/a');
    await back(tester, '/library');
    expect(history.canGoBack, isFalse);
  });

  testWidgets('从压栈的页面点窗格里底下那一页，也记一步', (tester) async {
    await start(tester);
    await push(tester, '/source/a');
    await go(tester, '/library');
    expect(history.canGoBack, isTrue);
    await back(tester, '/source/a');
    await back(tester, '/library');
    expect(history.canGoBack, isFalse);
  });

  testWidgets('返回、进下级页与回上级页不另记', (tester) async {
    await start(tester);
    await push(tester, '/source/a');
    router.pop();
    await tester.pumpAndSettle();
    expect(history.canGoBack, isFalse);
    await go(tester, '/me');
    await go(tester, '/me/about');
    await go(tester, '/me');
    await back(tester, '/library');
    expect(history.canGoBack, isFalse);
  });

  testWidgets('替换栈顶不另记', (tester) async {
    await start(tester);
    await push(tester, '/source/a');
    router.pushReplacement<void>('/detail').ignore();
    await tester.pumpAndSettle();
    expect(history.canGoBack, isFalse);
    await back(tester, '/library');
  });
}
