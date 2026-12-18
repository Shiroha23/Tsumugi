import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import 'downloads_view.dart';

/// 「我的 › 下载」（architecture §4.7）：顶部为已下载内容的总占用与「清空」，下面是下载的条目。
class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final hasTasks =
          ref.watch(allDownloadUnitsProvider).value?.isNotEmpty == true;
      final total = ref.watch(downloadTotalBytesProvider);
      return AppPage(
        title: '下载',
        actions: [
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              onPressed: hasTasks
                  ? ref.read(downloadManagerProvider).pauseAll
                  : null,
              child: const Text('全部暂停'),
            ),
          ),
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              onPressed: total.value == null || total.value == 0
                  ? null
                  : () => DownloadUsageTile._confirmClear(context, ref),
              child: const Text('清空'),
            ),
          ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Padding(
              padding: fluentPageInsets(context).copyWith(top: 0),
              child: const FluentContentWidth(child: DownloadUsageTile()),
            ),
            const Expanded(child: DownloadsList()),
          ],
        ),
      );
    }
    return AppPage(
      title: '下载',
      body: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DownloadUsageTile(),
          AppDivider(height: 1),
          Expanded(child: DownloadsList()),
        ],
      ),
    );
  }
}

/// 已下载内容的总占用与「清空」（architecture §4.5）。
class DownloadUsageTile extends ConsumerWidget {
  const DownloadUsageTile({super.key});

  static Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('清空下载'),
      content: const Text('确定删除全部已下载的漫画与小说吗？阅读进度会保留，此操作不可撤销。'),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: '清空',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await ref.read(downloadManagerProvider).deleteAll();
    ref.invalidate(downloadTotalBytesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(downloadTotalBytesProvider);
    // 只在 unit 增删或状态变化时重新统计占用（下载中的进度更新不触发全目录扫描）。
    ref.listen(
      allDownloadUnitsProvider.select(
        (v) => {
          for (final u in v.value ?? const <DownloadUnit>[])
            '${u.sourceId}\n${u.itemId}\n${u.unitId}': u.status,
        }.toString(),
      ),
      (_, _) => ref.invalidate(downloadTotalBytesProvider),
    );
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final count = ref.watch(downloadItemsProvider).value?.length;
      final usage = switch (total) {
        AsyncData(:final value) => '已占用 ${formatBytes(value)}',
        AsyncError() => '无法统计占用',
        _ => '正在统计…',
      };
      final free = ref.watch(downloadFreeBytesProvider).value;
      final used = total.value;
      final theme = f.FluentTheme.of(context);
      return f.Card(
        key: const ValueKey('download-storage-overview'),
        backgroundColor: theme.resources.cardBackgroundFillColorDefault,
        borderRadius: BorderRadius.circular(4),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    count == null ? usage : '$usage · 共 $count 部',
                    style: theme.typography.body,
                  ),
                ),
                if (free != null)
                  Text(
                    '磁盘剩余 ${formatBytes(free)}',
                    style: theme.typography.caption?.copyWith(
                      color: theme.resources.textFillColorSecondary,
                    ),
                  ),
              ],
            ),
            if (free != null && used != null) ...[
              const SizedBox(height: 10),
              // 下载占用相对于「已占用 + 磁盘剩余」（下载最多还能用到的空间）的比例。
              AppProgressBar(
                value: used + free == 0 ? 0 : used / (used + free),
              ),
            ],
          ],
        ),
      );
    }
    return AppListTile(
      leading: const Icon(Icons.sd_storage_outlined),
      title: const Text('已下载内容'),
      subtitle: Text(switch (total) {
        AsyncData(:final value) => '占用 ${formatBytes(value)}',
        AsyncError() => '无法统计占用',
        _ => '正在统计…',
      }),
      trailing: AppButton(
        variant: AppButtonVariant.text,
        onPressed: total.value == null || total.value == 0
            ? null
            : () => _confirmClear(context, ref),
        child: const Text('清空'),
      ),
    );
  }
}
