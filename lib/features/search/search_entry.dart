import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'search_routes.dart';
import '../../l10n/l10n.dart';

/// 安卓顶层页的固定搜索栏，传给 `AppPage.search`。
({String hint, VoidCallback onTap, Widget? trailing}) topLevelSearch(
  BuildContext context, {
  Widget? trailing,
}) => (
  hint: context.l10n.searchLibraryAndSources,
  onTap: () => context.push(SearchRoutes.path),
  trailing: trailing,
);
