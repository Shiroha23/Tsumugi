import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'search_routes.dart';

const _hint = '搜索收藏和所有源';

/// 安卓顶层页的固定搜索栏，传给 `AppPage.search`。
({String hint, VoidCallback onTap, Widget? trailing}) topLevelSearch(
  BuildContext context, {
  Widget? trailing,
}) => (
  hint: _hint,
  onTap: () => context.push(SearchRoutes.path),
  trailing: trailing,
);
