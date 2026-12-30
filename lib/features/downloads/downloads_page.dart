import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import 'downloads_view.dart';
import '../../l10n/l10n.dart';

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
        title: context.l10n.downloads,
        actions: [
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              onPressed: hasTasks
                  ? ref.read(downloadManagerProvider).pauseAll
                  : null,
              child: Text(context.l10n.pauseAll),
            ),
          ),
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              onPressed: total.value == null || total.value == 0
                  ? null
                  : () => DownloadUsageTile._confirmClear(context, ref),
              child: Text(context.l10n.clearAll),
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
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialDownloadsPage(
        onClear: () => DownloadUsageTile._confirmClear(context, ref),
      );
    }
    return CupertinoDownloadsPage(
      onClear: () => DownloadUsageTile._confirmClear(context, ref),
    );
  }
}

/// Windows 的存储卡：已下载内容的总占用（architecture §4.5）。
class DownloadUsageTile extends ConsumerWidget {
  const DownloadUsageTile({super.key});

  static Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(context.l10n.clearDownloads),
      content: Text(context.l10n.clearDownloadsConfirm),
      actions: [
        AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
              ? context.l10n.clear
              : context.l10n.clearAll,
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
    listenDownloadUsage(ref);
    final count = ref.watch(downloadItemsProvider).value?.length;
    final usage = switch (total) {
      AsyncData(:final value) => context.l10n.usedSize(formatBytes(value)),
      AsyncError() => context.l10n.usageUnavailable,
      _ => context.l10n.usageCalculating,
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
                  count == null
                      ? usage
                      : context.l10n.usageAndWorks(usage, count),
                  style: theme.typography.body,
                ),
              ),
              if (free != null)
                Text(
                  context.l10n.diskFree(formatBytes(free)),
                  style: theme.typography.caption?.copyWith(
                    color: theme.resources.textFillColorSecondary,
                  ),
                ),
            ],
          ),
          if (free != null && used != null) ...[
            const SizedBox(height: 10),
            // 下载占用相对于「已占用 + 磁盘剩余」（下载最多还能用到的空间）的比例。
            AppProgressBar(value: used + free == 0 ? 0 : used / (used + free)),
          ],
        ],
      ),
    );
  }
}
