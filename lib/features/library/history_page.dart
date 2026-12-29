import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../common/source_session.dart';
import '../video/player/video_playlist.dart' show formatPlaybackPosition;
import 'open_item.dart';

/// 「我的 › 历史」（architecture §4.7）：最近阅读与观看，点击从记录的进度继续。
class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(recentHistoryProvider());
    final hasItems = history.value?.isNotEmpty ?? false;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final insets = fluent
        ? fluentPageInsets(context).copyWith(top: 0)
        : EdgeInsets.zero;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertinoPage(context, ref, history);
    }
    return AppPage(
      title: '历史',
      actions: [
        if (hasItems && fluent)
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _confirmClear(context, ref),
              child: const Text('清除全部'),
            ),
          )
        else if (hasItems)
          AppPageAction(
            label: '清除全部历史',
            icon: Icons.delete_outline,
            onPressed: () => _confirmClear(context, ref),
          ),
      ],
      body: switch (history) {
        AsyncData(:final value) when value.isEmpty && material =>
          const MaterialStatusView(
            icon: Icons.history,
            title: '还没有阅读记录',
            description: '读过或看过的内容会按日期列在这里。',
          ),
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: insets,
          child: const EmptyState(icon: Icons.history, message: '还没有阅读记录'),
        ),
        AsyncData(:final value) when material => _MaterialHistoryList(
          value,
          onRemove: (p) => _removeWithUndo(context, ref, p),
        ),
        AsyncData(:final value) => _FluentHistoryList(value),
        AsyncError(:final error) when material => MaterialStatusView(
          icon: Icons.error_outline,
          title: '历史加载失败',
          description: '$error',
        ),
        AsyncLoading() when material => const _MaterialHistorySkeleton(),
        AsyncError(:final error) => Padding(
          padding: insets,
          child: EmptyState(
            icon: Icons.error_outline,
            message: '历史加载失败：$error',
          ),
        ),
        _ => SkeletonList(
          padding: insets + _historyPadding,
          tile: const SkeletonTile(
            leading: SkeletonCover(width: _historyCoverWidth),
            subtitleLines: 1,
            trailing: SkeletonBox(width: 36, height: 36, radius: 10),
          ),
        ),
      },
    );
  }

  /// iOS 历史（ios.md §5.4）：按日分组，行高 72。
  Widget _cupertinoPage(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<ItemProgress>> history,
  ) {
    final groups = _groupByDay(history.value ?? const [], alwaysYear: false);
    return CupertinoGroupedPage.slivers(
      title: '历史',
      sidebarRoot: true,
      gap: 12,
      actions: [
        if (groups.isNotEmpty)
          AppPageAction(
            label: '清除全部历史',
            icon: Icons.delete_outline_rounded,
            onPressed: () => _confirmClear(context, ref),
          ),
      ],
      status: switch (history) {
        AsyncData() when groups.isEmpty => const CupertinoStatusView(
          icon: Icons.history_rounded,
          title: '还没有阅读记录',
          description: '读过或看过的内容会按日期列在这里。',
        ),
        AsyncError(:final error) => CupertinoStatusView(
          icon: Icons.error_outline_rounded,
          title: '历史加载失败',
          description: '$error',
        ),
        _ => null,
      },
      slivers: [
        if (!history.hasValue)
          const SliverToBoxAdapter(child: CupertinoSkeletonGroup())
        else
          for (final (i, (label, items)) in groups.indexed)
            CupertinoSliverGroup(
              title: label,
              footer: i == groups.length - 1 ? '向左轻扫可删除单条记录。' : null,
              itemCount: items.length,
              itemBuilder: (_, i) => _HistoryTile(
                key: ValueKey('${items[i].sourceId}\n${items[i].itemId}'),
                progress: items[i],
              ),
            ),
      ],
    );
  }

  /// [context] 必须是页面的：删掉的那一行（或整个列表）可能先于提示被卸载。
  Future<void> _removeWithUndo(
    BuildContext context,
    WidgetRef ref,
    ItemProgress p,
  ) async {
    final undo = await ref
        .read(historyRepositoryProvider)
        .removeHistoryWithUndo(p.sourceId, p.itemId);
    if (undo == null || !context.mounted) return;
    showAppMessage(
      context,
      replace: true,
      content: const Text('已删除 1 条记录'),
      action: (label: '撤销', onPressed: undo),
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final style = AppPlatformStyle.of(context);
    final material = style == AppPlatformStyle.material;
    final cupertino = style == AppPlatformStyle.cupertino;
    final ok = await showAppDialog<bool>(
      context: context,
      actionSheet: true,
      icon: material ? Icons.delete_outline : null,
      title: Text(
        material
            ? '清除全部历史？'
            : cupertino
            ? '清除全部历史记录？'
            : '清空历史',
      ),
      content: Text(
        material
            ? '所有阅读与观看记录都会删除，收藏和下载不受影响。此操作无法撤销。'
            : cupertino
            ? '阅读进度会一起清除，此操作不可撤销。'
            : '确定清空全部阅读历史与进度吗？此操作不可撤销。',
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: style == AppPlatformStyle.fluent ? '清除全部' : '清除',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok == true) await ref.read(historyRepositoryProvider).clearHistory();
  }
}

const _historyPadding = EdgeInsets.symmetric(vertical: 8);
const _historyCoverWidth = 42.0;

/// 按本地日期分组，保持原有顺序；今天、昨天之外给出日期。
List<(String, List<ItemProgress>)> _groupByDay(
  List<ItemProgress> items, {
  required bool alwaysYear,
}) {
  DateTime day(DateTime t) {
    final local = t.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  final now = DateTime.now();
  final today = day(now);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final groups = <DateTime, List<ItemProgress>>{};
  for (final item in items) {
    (groups[day(item.updatedAt)] ??= []).add(item);
  }
  String label(DateTime d) {
    if (d == today) return '今天';
    if (d == yesterday) return '昨天';
    final year = alwaysYear || d.year != now.year ? '${d.year} 年 ' : '';
    return '$year${d.month} 月 ${d.day} 日';
  }

  return [for (final entry in groups.entries) (label(entry.key), entry.value)];
}

String _clock(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

/// 安卓历史（android.md §5.8、画板 A1-12）：日期小标题与高 72 的行。
class _MaterialHistoryList extends StatelessWidget {
  const _MaterialHistoryList(this.items, {required this.onRemove});

  final List<ItemProgress> items;
  final ValueChanged<ItemProgress> onRemove;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      for (final (label, items) in _groupByDay(items, alwaysYear: false)) ...[
        SliverPadding(
          padding: materialPageInsets(context),
          sliver: SliverToBoxAdapter(
            child: AppGroupTitle(
              label,
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, i) => _HistoryTile(
            progress: items[i],
            onRemove: () => onRemove(items[i]),
          ),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ],
  );
}

class _MaterialHistorySkeleton extends StatelessWidget {
  const _MaterialHistorySkeleton();

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: materialPageInsets(context).copyWith(top: 36),
    itemCount: 8,
    itemBuilder: (_, _) => const SizedBox(
      height: _materialRowHeight,
      child: Row(
        spacing: 16,
        children: [
          SkeletonBox(
            width: _materialCoverSize,
            height: _materialCoverSize,
            radius: 8,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                SkeletonBox(width: 120, height: 16),
                SkeletonBox(width: 180, height: 12),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

const _materialRowHeight = 72.0;
const _materialCoverSize = 56.0;

class _FluentHistoryList extends StatelessWidget {
  const _FluentHistoryList(this.items);

  final List<ItemProgress> items;

  @override
  Widget build(BuildContext context) {
    final groups = _groupByDay(items, alwaysYear: true);
    final slivers = <Widget>[
      for (final (i, (label, items)) in groups.indexed) ...[
        SliverPadding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 16, bottom: 8),
          sliver: SliverToBoxAdapter(child: FluentGroupHeading(label)),
        ),
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _HistoryTile(progress: items[index]),
          ),
        ),
      ],
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: fluentPageInsets(context).copyWith(top: 0, bottom: 24),
          sliver: SliverConstrainedCrossAxis(
            maxExtent: fluentContentMaxWidth,
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
        ),
      ],
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({super.key, required this.progress, this.onRemove});

  final ItemProgress progress;

  /// 安卓由页面删除并给出「撤销」。
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    void open() => openFromLibrary(context, ref, p.item, progress: p);
    // 看过的视频直接播放，没有「查看详情」（architecture §5.2）。
    final openDetail = p.item.mediaType == MediaType.video
        ? null
        : () => openFromLibrary(context, ref, p.item);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, ref, open, openDetail);
    }
    void remove() =>
        ref.read(historyRepositoryProvider).removeHistory(p.sourceId, p.itemId);
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: p.item.title,
      position: position,
      actions: [
        AppDialogAction(
          label: '继续',
          icon: Icons.play_arrow,
          onPressed: () => open,
        ),
        if (openDetail != null)
          AppDialogAction(
            label: '查看详情',
            icon: Icons.open_in_new,
            onPressed: () => openDetail,
          ),
        AppDialogAction(
          label: '删除记录',
          icon: Icons.close,
          isDestructive: true,
          onPressed: () => remove,
        ),
      ],
    );
    if (fluent) {
      final theme = f.FluentTheme.of(context);
      final name = findInstalledSource(
        ref.watch(installedSourcesProvider()).value ?? [],
        p.sourceId,
      )?.name;
      return AppActionRegion(
        onContextMenu: showActions,
        child: FluentCardRow(
          listRow: true,
          leading: f.Tooltip(
            message: openDetail == null ? '继续' : '查看详情',
            excludeFromSemantics: true,
            child: f.HoverButton(
              cursor: SystemMouseCursors.click,
              semanticLabel:
                  '${openDetail == null ? '继续' : '查看详情'}：${p.item.title}',
              onPressed: openDetail ?? open,
              builder: (_, states) => DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: states.isHovered
                      ? theme.resources.subtleFillColorSecondary
                      : null,
                ),
                child: IgnorePointer(
                  child: CoverImage(
                    width: 36,
                    sourceId: p.sourceId,
                    url: p.item.cover,
                    headers: p.item.coverHeaders,
                  ),
                ),
              ),
            ),
          ),
          title: Text(
            p.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [?name, fluentHistoryProgressLabel(p)].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            _clock(p.updatedAt),
            style: theme.typography.caption?.copyWith(
              color: theme.resources.textFillColorSecondary,
            ),
          ),
          trailingActionAlwaysVisible: true,
          trailingAction: SizedBox.square(
            dimension: 32,
            child: AppIconButton(
              label: '删除记录',
              icon: const Icon(Icons.close, size: 12),
              onPressed: remove,
            ),
          ),
          onPressed: open,
        ),
      );
    }
    final source = findInstalledSource(
      ref.watch(installedSourcesProvider()).value ?? [],
      p.sourceId,
    )?.name;
    return CupertinoSwipeAction(
      key: ValueKey('history-${p.sourceId}-${p.itemId}'),
      onAction: remove,
      child: AppActionRegion(
        onContextMenu: showActions,
        child: CupertinoGroupRow(
          minHeight: 72,
          leading: CoverImage(
            width: 56,
            aspectRatio: 1,
            blurFill: true,
            borderRadius: BorderRadius.circular(6),
            sourceId: p.sourceId,
            url: p.item.cover,
            headers: p.item.coverHeaders,
          ),
          title: Text(
            p.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [?source, fluentHistoryProgressLabel(p)].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          value: _clock(p.updatedAt),
          valueSize: 15,
          onTap: open,
          onLongPress: showActions,
        ),
      ),
    );
  }

  Widget _material(
    BuildContext context,
    WidgetRef ref,
    VoidCallback open,
    VoidCallback? openDetail,
  ) {
    final p = progress;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final source = findInstalledSource(
      ref.watch(installedSourcesProvider()).value ?? [],
      p.sourceId,
    )?.name;
    final subtitle = [?source, fluentHistoryProgressLabel(p)].join(' · ');
    final remove = onRemove!;
    final insets = materialPageInsets(context);
    Widget cover() => CoverImage(
      width: _materialCoverSize,
      aspectRatio: 1,
      blurFill: true,
      borderRadius: BorderRadius.circular(8),
      sourceId: p.sourceId,
      url: p.item.cover,
      headers: p.item.coverHeaders,
    );
    final actions = <AppDialogAction<VoidCallback>>[
      AppDialogAction(
        label: '继续',
        icon: Icons.play_arrow,
        onPressed: () => open,
      ),
      if (openDetail != null)
        AppDialogAction(
          label: '详情',
          icon: Icons.info_outline,
          onPressed: () => openDetail,
        ),
      AppDialogAction(
        label: '删除记录',
        icon: Icons.delete_outline,
        isDestructive: true,
        onPressed: () => remove,
      ),
    ];
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: p.item.title,
      subtitle: subtitle,
      leading: cover(),
      position: position,
      actions: actions,
    );
    return AppActionRegion(
      onContextMenu: showActions,
      child: AppListTile(
        minTileHeight: _materialRowHeight,
        // 行尾按钮右侧留 8（画板），比文字的边距小一半。
        padding: EdgeInsets.only(left: insets.left, right: insets.right / 2),
        gap: 16,
        leading: cover(),
        title: Text(p.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.of(context).supporting,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(
              _clock(p.updatedAt),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            AppMenuButton<VoidCallback>(
              tooltip: '更多',
              small: true,
              items: [
                if (openDetail != null)
                  AppMenuItem(
                    value: openDetail,
                    label: '详情',
                    icon: Icons.info_outline,
                  ),
                AppMenuItem(
                  value: remove,
                  label: '删除记录',
                  icon: Icons.delete_outline,
                  isDestructive: true,
                ),
              ],
              onSelected: (action) => action(),
            ),
          ],
        ),
        onTap: open,
        onLongPress: showActions,
      ),
    );
  }
}

/// 历史中的进度描述，例如“第 3 话 · 第 12/20 页”。
String progressLabel(ItemProgress p) {
  final page = p.page;
  if (page == null) return p.unitTitle;
  final count = p.pageCount;
  return count == null
      ? '${p.unitTitle} · 第 ${page + 1} 页'
      : '${p.unitTitle} · 第 ${page + 1}/$count 页';
}

String fluentHistoryProgressLabel(ItemProgress progress) {
  final position = progress.position;
  if (progress.item.mediaType == MediaType.video &&
      position != null &&
      position > 0) {
    final time = formatPlaybackPosition(Duration(milliseconds: position));
    return '${progress.unitTitle} · $time';
  }
  return progressLabel(progress);
}

/// 粗粒度相对时间：刚刚 / N 分钟前 / N 小时前 / N 天前 / 日期。
String relativeTime(DateTime time, DateTime now) {
  final d = now.difference(time);
  if (d.inMinutes < 1) return '刚刚';
  if (d.inHours < 1) return '${d.inMinutes} 分钟前';
  if (d.inDays < 1) return '${d.inHours} 小时前';
  if (d.inDays < 7) return '${d.inDays} 天前';
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}
