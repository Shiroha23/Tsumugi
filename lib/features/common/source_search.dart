import 'package:material_ui/material_ui.dart';

import '../../core/engine/script/static_exports.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/cupertino_search_bar.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/ui/cupertino_scroll_edge.dart';
import '../../shared/widgets/empty_state.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/model/manifest.dart';
import 'paged_feed.dart';
import 'adaptive_cover_shape.dart';
import 'cover_shape_records.dart';
import 'search_item_grid.dart';
import '../../l10n/l10n.dart';

/// 只看清单判断搜索入口：声明式检查规则，脚本静态识别 search 导出。
bool supportsSourceSearch(SourceManifest manifest) => switch (manifest.engine) {
  SourceEngine.declarative => manifest.rules?['search'] != null,
  SourceEngine.script => staticScriptExports(
    manifest.script ?? '',
  ).contains('search'),
};

class SourceSearchField extends StatefulWidget {
  const SourceSearchField({
    super.key,
    required this.keyword,
    required this.onSubmit,
    this.autofocus = false,
  });

  final String keyword;
  final ValueChanged<String> onSubmit;
  final bool autofocus;

  @override
  State<SourceSearchField> createState() => _SourceSearchFieldState();
}

class _SourceSearchFieldState extends State<SourceSearchField> {
  late final _controller = TextEditingController(text: widget.keyword);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const key = ValueKey('source-home-search');
    final hint = context.l10n.searchThisSource;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      // 在导航栏里，一直是玻璃（ios.md §4.5）。
      return CupertinoSearchBar(
        key: key,
        floating: true,
        cancellable: false,
        controller: _controller,
        autofocus: widget.autofocus,
        hintText: hint,
        onSubmitted: widget.onSubmit,
      );
    }
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    return AppTextField(
      key: key,
      controller: _controller,
      autofocus: widget.autofocus,
      textInputAction: TextInputAction.search,
      hintText: hint,
      compact: true,
      prefix: widget.autofocus || fluent ? null : const Icon(Icons.search),
      suffix: fluent
          ? AppIconButton(
              label: hint,
              icon: const Icon(Icons.search, size: 14),
              onPressed: () => widget.onSubmit(_controller.text),
            )
          : null,
      onSubmitted: widget.onSubmit,
    );
  }
}

class SourceSearchResults extends StatelessWidget {
  const SourceSearchResults({
    super.key,
    required this.sourceId,
    required this.sourceName,
    required this.type,
    required this.keyword,
    required this.feed,
    required this.onLoadMore,
    this.active = true,
    this.shape = CoverShape.portrait,
  });

  final String sourceId;

  /// iOS 在结果上方写明搜索的是哪个源。
  final String sourceName;
  final MediaType type;
  final String keyword;
  final PagedFeed feed;
  final VoidCallback onLoadMore;
  final bool active;

  /// 源提示的封面格子。
  final CoverShape shape;

  /// 圆角 12 的列表（docs/design/ios.md §5.19）。
  Widget _cupertino(BuildContext context) {
    final count = feed.items.length;
    final loading = count == 0 && (feed.loading || feed.hasMore);
    return SearchItemList(
      key: ValueKey(keyword),
      sourceId: sourceId,
      type: type,
      feed: feed,
      onLoadMore: onLoadMore,
      active: active,
      emptyMessage: context.l10n.noSearchResults,
      // 没有结果或整页出错时只显示提示。
      header: count == 0 && (!loading || feed.error != null)
          ? null
          : Padding(
              padding: cupertinoPageInsets(context).copyWith(top: 4, bottom: 8),
              child: Text(
                loading
                    ? context.l10n.searchInSource(sourceName)
                    : feed.hasMore
                    ? context.l10n.inSourceResultsLoaded(sourceName, count)
                    : context.l10n.inSourceResults(sourceName, count),
                style: AppTypography.of(context).supporting,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => keyword.isEmpty
      ? CupertinoBelowBar(
          child: EmptyState(
            icon: Icons.search,
            message: context.l10n.searchThisSourceHint,
          ),
        )
      : AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
      ? _cupertino(context)
      : KeyedSubtree(
          key: ValueKey(keyword),
          child: AdaptiveCoverShape(
            sourceId: sourceId,
            list: coverShapeSearchList,
            hint: shape,
            hasItems: feed.items.isNotEmpty,
            builder: (context, shape) => SearchItemGrid(
              key: const ValueKey('source-home-search-grid'),
              sourceId: sourceId,
              type: type,
              feed: feed,
              onLoadMore: onLoadMore,
              active: active,
              emptyMessage: context.l10n.noSearchResults,
              shape: shape,
            ),
          ),
        );
}
