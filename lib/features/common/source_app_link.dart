import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../source_home/source_home_routes.dart';
import 'search_item_tile.dart';
import 'source_search.dart';

bool canFollowSourceAppLink(InstalledSource source, Link link) {
  final structure = source.isUsable ? source.appStructure : null;
  if (structure == null) return false;
  return switch (link) {
    ItemLink() => true,
    PageLink(:final page) => structure.pages.containsKey(page),
    SearchLink() => supportsSourceSearch(source.manifest!),
  };
}

/// 源给出的 Link 只有本源页面、条目和搜索三个目的地。
void followSourceAppLink(
  BuildContext context,
  InstalledSource source,
  Link link, {
  SourceAppRouteScope? scope,
  void Function(String page, Map<String, String> params)? onTab,
  ValueChanged<String>? onSearch,
}) {
  if (!canFollowSourceAppLink(source, link)) return;
  switch (link) {
    case ItemLink(:final id):
      openSearchItem(
        context,
        sourceId: source.id,
        type: source.type,
        item: SearchItem(id: id, title: ''),
      );
    case PageLink(:final page, :final params):
      if (source.appStructure!.tabs.any((tab) => tab.page == page)) {
        if (onTab != null) {
          onTab(page, params);
        } else {
          unawaited(
            context.push<void>(
              SourceHomeRoutes.path(source.id, tab: page, params: params),
            ),
          );
        }
      } else {
        unawaited(
          context.push<void>(
            SourceHomeRoutes.page(source.id, page, params: params),
            extra: scope ?? (session: Object(), hasRoot: false),
          ),
        );
      }
    case SearchLink(:final keyword):
      if (onSearch != null) {
        onSearch(keyword);
      } else {
        unawaited(
          context.push<void>(SourceHomeRoutes.path(source.id, search: keyword)),
        );
      }
  }
}
