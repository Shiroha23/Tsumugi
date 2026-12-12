import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/history/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import 'open_item.dart';

/// 「我的 › 历史」（architecture §4.7）：最近阅读与观看，点击从记录的进度继续。
class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(recentHistoryProvider());
    final hasItems = history.value?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史'),
        actions: [
          if (hasItems)
            AppIconButton(
              label: '清空历史',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => _confirmClear(context, ref),
            ),
        ],
      ),
      body: switch (history) {
        AsyncData(:final value) when value.isEmpty => const EmptyState(
          icon: Icons.history,
          message: '还没有阅读记录',
        ),
        AsyncData(:final value) => ListView.builder(
          padding: _historyPadding,
          itemCount: value.length,
          itemBuilder: (context, i) => _HistoryTile(progress: value[i]),
        ),
        AsyncError(:final error) => EmptyState(
          icon: Icons.error_outline,
          message: '历史加载失败：$error',
        ),
        _ => const SkeletonList(
          padding: _historyPadding,
          tile: SkeletonTile(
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
          label: '清空',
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

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.progress});

  final ItemProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    void open() => openFromLibrary(context, ref, p.item, progress: p);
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
        AppDialogAction(
          label: '删除记录',
          icon: Icons.close,
          isDestructive: true,
          onPressed: () => remove,
        ),
      ],
    );
    return AppActionRegion(
      onContextMenu: showActions,
      child: ListTile(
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
