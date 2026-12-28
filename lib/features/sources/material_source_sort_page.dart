import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/material_layout.dart';
import '../../sources/registry/providers.dart';
import 'labels.dart';
import 'material_source_views.dart';
import '../../l10n/l10n.dart';

/// 安卓的源排序（android.md §5.5、画板 A2-12）：所有类型排成一列，拖动后立即保存。
class MaterialSourceSortPage extends ConsumerStatefulWidget {
  const MaterialSourceSortPage({super.key});

  @override
  ConsumerState<MaterialSourceSortPage> createState() =>
      _MaterialSourceSortPageState();
}

class _MaterialSourceSortPageState
    extends ConsumerState<MaterialSourceSortPage> {
  /// 拖动排序后、数据库回推新顺序之前的本地顺序，避免列表闪回。
  List<String>? _pending;

  @override
  Widget build(BuildContext context) {
    ref.listen(installedSourcesProvider(), (_, next) {
      if (next.hasValue && _pending != null) setState(() => _pending = null);
    });
    final all = ref.watch(installedSourcesProvider()).value ?? const [];
    final insets = materialPageInsets(context);
    final byId = {for (final s in all) s.id: s};
    final pending = _pending;
    final order =
        pending != null &&
            pending.length == all.length &&
            pending.every(byId.containsKey)
        ? [for (final id in pending) byId[id]!]
        : all;
    void close() => Navigator.of(context).pop();
    return AppPage(
      title: context.l10n.sort,
      leading: AppIconButton(
        label: context.l10n.close,
        icon: const Icon(Icons.close),
        onPressed: close,
      ),
      actions: [
        AppPageAction.custom(
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AppButton(
              variant: AppButtonVariant.text,
              onPressed: close,
              child: Text(context.l10n.done),
            ),
          ),
        ),
      ],
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: insets,
            sliver: SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Text(
                  context.l10n.sortNote,
                  style: AppTypography.of(context).supporting,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: insets.copyWith(
              bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            sliver: SliverReorderableList(
              itemCount: order.length,
              onReorderItem: (from, to) {
                if (from == to) return;
                final ids = [for (final s in order) s.id];
                ids.insert(to, ids.removeAt(from));
                setState(() => _pending = ids);
                ref.read(sourceRegistryProvider).reorder(ids);
              },
              proxyDecorator: (child, index, _) =>
                  AppDraggedRow(last: index == order.length - 1, child: child),
              itemBuilder: (context, i) => _row(order[i], i, order.length),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(InstalledSource source, int index, int count) => AppGroupItem(
    key: ValueKey(source.id),
    index: index,
    count: count,
    child: MaterialSourceRow(
      name: source.name,
      subtitle: 'v${source.version} · ${source.type.label(context.l10n)}',
      // 触控区 48，图标仍与其他行的行尾对齐。
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
      trailing: ReorderableDragStartListener(
        index: index,
        child: SizedBox.square(
          dimension: 48,
          child: AppIcon(
            Icons.drag_indicator,
            size: 24,
            semanticLabel: context.l10n.dragToSort,
          ),
        ),
      ),
    ),
  );
}
