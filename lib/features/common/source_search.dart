import 'package:material_ui/material_ui.dart';

import '../../core/engine/script/static_exports.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../sources/model/common.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/model/manifest.dart';
import 'paged_feed.dart';
import 'search_item_grid.dart';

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
  Widget build(BuildContext context) => AppTextField(
    key: const ValueKey('source-home-search'),
    controller: _controller,
    autofocus: widget.autofocus,
    textInputAction: TextInputAction.search,
    hintText: '在此源中搜索',
    compact: true,
    prefix:
        widget.autofocus ||
            AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? null
        : const Icon(Icons.search),
    suffix: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? AppIconButton(
            label: '在此源中搜索',
            icon: const Icon(Icons.search, size: 14),
            onPressed: () => widget.onSubmit(_controller.text),
          )
        : null,
    onSubmitted: widget.onSubmit,
  );
}

class SourceSearchResults extends StatelessWidget {
  const SourceSearchResults({
    super.key,
    required this.sourceId,
    required this.type,
    required this.keyword,
    required this.feed,
    required this.onLoadMore,
    this.active = true,
    this.shape = CoverShape.portrait,
  });

  final String sourceId;
  final MediaType type;
  final String keyword;
  final PagedFeed feed;
  final VoidCallback onLoadMore;
  final bool active;
  final CoverShape shape;

  @override
  Widget build(BuildContext context) => keyword.isEmpty
      ? const EmptyState(icon: Icons.search, message: '输入关键词搜索此源')
      : KeyedSubtree(
          key: ValueKey(keyword),
          child: SearchItemGrid(
            key: const ValueKey('source-home-search-grid'),
            sourceId: sourceId,
            type: type,
            feed: feed,
            onLoadMore: onLoadMore,
            active: active,
            emptyMessage: '没有搜索结果',
            shape: shape,
          ),
        );
}
