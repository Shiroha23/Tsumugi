import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../search/search_entry.dart';
import '../source_home/source_home_routes.dart';
import '../sources/labels.dart';
import '../sources/sources_routes.dart';
import 'explore_controller.dart';
import 'explore_preferences.dart';

/// 「源」标签的源启动台（architecture §4.7）：提供分类或源应用的已启用源，点源进入源应用 / 源主页；
/// 右上「管理」进入源管理。列表规则与原发现页相同（§5.1）。
class ExplorePage extends ConsumerWidget {
  const ExplorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(exploreSourcesProvider);
    final preferences = ref.watch(exploreSettingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('源'),
        actions: [
          TextButton(
            onPressed: () => context.push(SourcesRoutes.manage),
            child: const Text('管理'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (WindowClass.of(context) != WindowClass.expanded)
            const SearchEntry(),
          Expanded(
            child: sources.isLoading || preferences.isLoading
                ? const Center(child: CircularProgressIndicator())
                : _buildList(
                    context,
                    ref,
                    sources.value ?? const [],
                    preferences.value ?? const ExplorePreferences.empty(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    WidgetRef ref,
    List<InstalledSource> sources,
    ExplorePreferences preferences,
  ) {
    if (sources.isEmpty) {
      return const EmptyState(
        icon: Icons.explore_off_outlined,
        message: '没有提供分类或源应用的已启用源\n点右上「管理」导入并启用',
      );
    }

    final types = {for (final source in sources) source.type};
    final selected = types.contains(preferences.type) ? preferences.type : null;
    final visible = orderExploreSources([
      for (final source in sources)
        if (selected == null || source.type == selected) source,
    ], preferences.recent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (types.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                for (final type in [
                  null,
                  ...MediaType.values.where(types.contains),
                ])
                  ChoiceChip(
                    label: Text(type?.label ?? '全部'),
                    selected: type == selected,
                    onSelected: (checked) {
                      if (checked) {
                        ref
                            .read(exploreSettingsProvider.notifier)
                            .change(
                              (preferences) => preferences.withType(type),
                            );
                      }
                    },
                  ),
              ],
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? const EmptyState(
                  icon: Icons.filter_list_off,
                  message: '当前类型没有提供分类或源应用的已启用源',
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final source = visible[index];
                    final lang = source.manifest?.lang;
                    return ListTile(
                      key: ValueKey('explore-source-${source.id}'),
                      leading: Icon(source.type.icon),
                      title: Text(source.name),
                      subtitle: Text(
                        lang == null || lang.isEmpty
                            ? source.type.label
                            : '${source.type.label} · $lang',
                      ),
                      onTap: () =>
                          context.push(SourceHomeRoutes.path(source.id)),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
