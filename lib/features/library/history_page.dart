import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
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
    final insets = fluent
        ? fluentPageInsets(context).copyWith(top: 0)
        : EdgeInsets.zero;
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
            label: '清空历史',
            icon: Icons.delete_sweep_outlined,
            onPressed: () => _confirmClear(context, ref),
          ),
      ],
      body: switch (history) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: insets,
          child: const EmptyState(icon: Icons.history, message: '还没有阅读记录'),
        ),
        AsyncData(:final value) when fluent => _FluentHistoryList(value),
        AsyncData(:final value) => ListView.builder(
          padding: _historyPadding,
          itemCount: value.length,
          itemBuilder: (context, i) => _HistoryTile(progress: value[i]),
        ),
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

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('清空历史'),
      content: const Text('确定清空全部阅读历史与进度吗？此操作不可撤销。'),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
              ? '清除全部'
              : '清空',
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

class _FluentHistoryList extends StatelessWidget {
  const _FluentHistoryList(this.items);

  final List<ItemProgress> items;

  @override
  Widget build(BuildContext context) {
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
    final slivers = <Widget>[
      for (final entry in groups.entries) ...[
        SliverPadding(
          padding: EdgeInsets.only(
            top: entry.key == groups.keys.first ? 0 : 16,
            bottom: 8,
          ),
          sliver: SliverToBoxAdapter(
            child: FluentGroupHeading(
              entry.key == today
                  ? '今天'
                  : entry.key == yesterday
                  ? '昨天'
                  : '${entry.key.year} 年 ${entry.key.month} 月 ${entry.key.day} 日',
            ),
          ),
        ),
        SliverList.builder(
          itemCount: entry.value.length,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _HistoryTile(progress: entry.value[index]),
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
  const _HistoryTile({required this.progress});

  final ItemProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    void open() => openFromLibrary(context, ref, p.item, progress: p);
    void openDetail() => openFromLibrary(context, ref, p.item);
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
        if (fluent)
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
      final local = p.updatedAt.toLocal();
      final time =
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      return AppActionRegion(
        onContextMenu: showActions,
        child: FluentCardRow(
          listRow: true,
          leading: f.Tooltip(
            message: '查看详情',
            excludeFromSemantics: true,
            child: f.HoverButton(
              cursor: SystemMouseCursors.click,
              semanticLabel: '查看详情：${p.item.title}',
              onPressed: openDetail,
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
            time,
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
    return AppActionRegion(
      onContextMenu: showActions,
      child: AppListTile(
        leading: SizedBox(
          width: _historyCoverWidth,
          child: CoverImage(
            sourceId: p.item.sourceId,
            url: p.item.cover,
            headers: p.item.coverHeaders,
          ),
        ),
        title: Text(p.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${progressLabel(p)} · ${relativeTime(p.updatedAt, DateTime.now())}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: AppIconButton(
          label: '删除记录',
          icon: const Icon(Icons.close),
          onPressed: remove,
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
