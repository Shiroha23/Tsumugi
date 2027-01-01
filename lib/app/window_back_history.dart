import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

/// Windows 的返回历史，照 WinUI `Frame`：在窗格里切换页面也算一步，能回到上一页
/// （docs/design/windows.md §3「返回」）。
///
/// 压栈打开的页面由 go_router 自己返回；这里记的是被 `go` 换掉的整个页面栈。
class WindowBackHistory {
  WindowBackHistory._(this._router) {
    _router.routerDelegate.addListener(_onChange);
    _onChange();
  }

  static final _instances = Expando<WindowBackHistory>();

  factory WindowBackHistory.of(GoRouter router) =>
      _instances[router] ??= WindowBackHistory._(router);

  final GoRouter _router;
  final _stack = <RouteMatchList>[];
  RouteMatchList? _current;
  RouteMatchList? _restoring;
  bool _goingUp = false;

  bool get canGoBack => _stack.isNotEmpty;

  /// 先交给页面（弹出层、源内搜索、压栈的页面），页面不处理时回到上一个页面栈。
  void back() => unawaited(_back());

  Future<void> _back() async {
    if (await _router.routerDelegate.popRoute()) return;
    if (_stack.isEmpty || _restoring != null) return;
    _router.restore(_restoring = _stack.removeLast());
  }

  /// 没有上一页时回到上级页，不另记一步。
  void goUp(String location) {
    _goingUp = true;
    _router.go(location);
  }

  void _onChange() {
    final next = _router.routerDelegate.currentConfiguration;
    final previous = _current;
    if (next.isEmpty || identical(previous, next)) return;
    _current = next;
    final restoring = _restoring;
    _restoring = null;
    final goingUp = _goingUp;
    _goingUp = false;
    if (previous == null || goingUp || _same(restoring, next)) return;
    if (_replaced(_pages(previous), _pages(next))) _stack.add(previous);
  }

  static bool _same(RouteMatchList? a, RouteMatchList b) =>
      a != null && listEquals(_ids(_pages(a)), _ids(_pages(b)));

  static bool _replaced(List<RouteMatchBase> from, List<RouteMatchBase> to) {
    // 压栈、替换栈顶都不算切换页面。
    if (to.any((page) => page is ImperativeRouteMatch)) return false;
    final a = _ids(from);
    final b = _ids(to);
    final shared = a.length < b.length ? a.length : b.length;
    if (!listEquals(a.sublist(0, shared), b.sublist(0, shared))) return true;
    // 进入下级页，或从下级页回到上级（如面包屑）。
    final removed = from.skip(shared);
    if (!removed.any((page) => page is ImperativeRouteMatch)) return false;
    // 剩下的是同一批对象时是返回；重新解析出来的是从窗格点了同一项。
    return !identical(from.first, to.first);
  }

  static List<RouteMatchBase> _pages(RouteMatchList list) {
    final pages = <RouteMatchBase>[];
    void visit(List<RouteMatchBase> matches) {
      for (final match in matches) {
        if (match is ShellRouteMatch) {
          visit(match.matches);
        } else {
          pages.add(match);
        }
      }
    }

    visit(list.matches);
    return pages;
  }

  static List<Object> _ids(List<RouteMatchBase> pages) => [
    for (final page in pages) (page.matchedLocation, page.pageKey),
  ];
}
