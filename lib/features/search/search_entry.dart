import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import 'search_routes.dart';

/// 页面顶部的搜索入口（窄屏与中等宽度）：外观像输入框，点击进入全局搜索页（architecture §4.7）。
/// 宽屏时搜索框在侧栏，页面不显示这个入口。
class SearchEntry extends StatelessWidget {
  const SearchEntry({super.key, this.hint = '搜索书架和所有源'});

  final String hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('search-entry'),
          onTap: () => context.push(SearchRoutes.path),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 16),
                AppIcon(Icons.search, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
