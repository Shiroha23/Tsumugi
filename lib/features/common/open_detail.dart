import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// 一个页面只执行一次离开操作。
class DetailNavigation {
  bool _opening = false;

  Future<void> open(
    BuildContext context, {
    required String location,
    required String pattern,
    required String sourceId,
    required String itemId,
    required FutureOr<void> Function() prepare,
    bool replace = false,
  }) async {
    if (_opening || ModalRoute.isCurrentOf(context) != true) return;
    final router = GoRouter.of(context);
    final configuration = router.routerDelegate.currentConfiguration;
    _opening = true;
    await prepare();
    if (!context.mounted ||
        ModalRoute.isCurrentOf(context) != true ||
        router.routerDelegate.currentConfiguration != configuration) {
      _opening = false;
      return;
    }
    final pages = _leafMatches(configuration.matches).toList();
    final previous = pages.length < 2 ? null : pages[pages.length - 2];
    final parameters = previous is ImperativeRouteMatch
        ? previous.matches.pathParameters
        : configuration.pathParameters;
    if (!replace &&
        previous?.route.path == pattern &&
        parameters['sourceId'] == sourceId &&
        parameters['itemId'] == itemId) {
      context.pop();
    } else {
      context.pushReplacement(location);
    }
  }
}

Iterable<RouteMatch> _leafMatches(List<RouteMatchBase> matches) sync* {
  for (final match in matches) {
    switch (match) {
      case ShellRouteMatch(:final matches):
        yield* _leafMatches(matches);
      case RouteMatch():
        // push 内的子匹配仅用于解析地址，实际只加入一个页面。
        yield match;
    }
  }
}
