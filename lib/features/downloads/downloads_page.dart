import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/adaptive/ios_page.dart';
import '../../shared/download/providers.dart';
import 'downloads_view.dart';

/// 「我的 › 下载」（architecture §4.7）：顶部为已下载内容的总占用与「清空」，下面是下载的条目。
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (isIosInterface(context)) {
      return const DownloadsList(
        iosPageHeader: IosGroup(children: [DownloadUsageTile()]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: appBarBackButton(context),
        title: const Text('下载'),
      ),
      body: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DownloadUsageTile(),
          Divider(height: 1),
          Expanded(child: DownloadsList()),
        ],
      ),
    );
  }
}

/// 已下载内容的总占用与「清空」（architecture §4.5）。
class DownloadUsageTile extends ConsumerWidget {
  const DownloadUsageTile({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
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
    return ListTile(
      leading: const AppIcon(Icons.sd_storage_outlined),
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
