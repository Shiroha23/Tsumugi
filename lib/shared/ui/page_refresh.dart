import 'package:flutter/widgets.dart';

/// 登记这一页的刷新动作，供 `F5` 使用（docs/design/windows.md §6）。每个路由最多一个生效。
class PageRefresh extends StatefulWidget {
  const PageRefresh({super.key, required this.onRefresh, required this.child});

  /// 为 null 时这一页暂时不能刷新。
  final VoidCallback? onRefresh;
  final Widget child;

  static final _pages = <_PageRefreshState>{};

  /// 刷新 [route] 上的页面；没有可以刷新的内容时返回 false。
  static bool run(Route<dynamic> route) {
    for (final page in _pages) {
      if (page._route != route) continue;
      if (page.widget.onRefresh case final refresh?) {
        refresh();
        return true;
      }
    }
    return false;
  }

  @override
  State<PageRefresh> createState() => _PageRefreshState();
}

class _PageRefreshState extends State<PageRefresh> {
  Route<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    PageRefresh._pages.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    PageRefresh._pages.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
