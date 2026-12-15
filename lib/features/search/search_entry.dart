import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import 'search_routes.dart';

/// 页面顶部的搜索入口（窄屏与中等宽度）：外观像输入框，点击进入全局搜索页（architecture §4.7）。
/// 宽屏时搜索框在侧栏，页面不显示这个入口。
class SearchEntry extends StatelessWidget {
  const SearchEntry({super.key, this.hint = '搜索收藏和所有源'});

  final String hint;

  @override
  Widget build(BuildContext context) {
    return AppSearchEntry(
      hint: hint,
      onTap: () => context.push(SearchRoutes.path),
    );
  }
}
