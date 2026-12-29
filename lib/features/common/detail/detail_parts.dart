import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/library/providers.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_motion.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../downloads/download_dialog.dart';
import '../source_app_link.dart';
import '../source_session.dart';

// 详情页与视频页共用的部件与操作。

String? seriesStatusLabel(SeriesStatus status, AppLocalizations l10n) =>
    switch (status) {
      SeriesStatus.ongoing => l10n.ongoing,
      SeriesStatus.completed => l10n.completed,
      SeriesStatus.unknown => null,
    };

/// 打开下载对话框，加入队列后提示。
Future<void> addToDownloads(
  BuildContext context, {
  required LibraryItem item,
  required Detail detail,
}) async {
  final n = await showDownloadDialog(context, item: item, detail: detail);
  if (n == null || !context.mounted) return;
  showAppSuccess(
    context,
    content: Text(
      item.mediaType == MediaType.video
          ? (n == 0
                ? context.l10n.episodesAllQueued
                : context.l10n.episodesQueued(n))
          : (n == 0
                ? context.l10n.chaptersAllQueued
                : context.l10n.chaptersQueued(n)),
    ),
  );
}

/// 收藏或取消收藏；安卓取消后可以撤销。
Future<void> toggleLibrary(
  BuildContext context,
  WidgetRef ref, {
  required LibraryItem item,
  required bool inLibrary,
}) async {
  final repo = ref.read(libraryRepositoryProvider);
  if (inLibrary && AppPlatformStyle.of(context) == AppPlatformStyle.material) {
    final undo = await repo.removeWithUndo(item.sourceId, item.itemId);
    if (undo == null || !context.mounted) return;
    showAppMessage(
      context,
      replace: true,
      content: Text(context.l10n.removedFromLibrary(item.title)),
      action: (label: context.l10n.undo, onPressed: undo),
    );
  } else if (inLibrary) {
    await repo.remove(item.sourceId, item.itemId);
  } else {
    await repo.add(item);
    if (context.mounted &&
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      unawaited(HapticFeedback.successNotification());
    }
  }
}

/// 指向源应用内其他页面的链接。
class DetailLinks extends ConsumerWidget {
  const DetailLinks({
    super.key,
    required this.sourceId,
    required this.detail,
    this.padding = const EdgeInsets.only(top: 12),
    this.onOpen,
  });

  final String sourceId;
  final Detail detail;
  final EdgeInsets padding;

  /// 打开链接之前执行（视频页先暂停）。
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedSourcesProvider()).value;
    if (installed == null) return const SizedBox.shrink();
    final source = findInstalledSource(installed, sourceId);
    if (source == null) return const SizedBox.shrink();
    final links = detail.links
        .where((item) => canFollowSourceAppLink(source, item.link))
        .toList();
    if (links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final item in links)
            AppActionChip(
              label: Text(item.title),
              onPressed: () {
                onOpen?.call();
                followSourceAppLink(context, source, item.link);
              },
            ),
        ],
      ),
    );
  }
}

/// 最多 3 行的简介；放不下时行尾显示「更多」，点一下展开或收起。
class CupertinoDescription extends StatefulWidget {
  const CupertinoDescription(this.text, {super.key});

  final String text;

  @override
  State<CupertinoDescription> createState() => _CupertinoDescriptionState();
}

class _CupertinoDescriptionState extends State<CupertinoDescription> {
  static const _lines = 3;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.of(context).body.copyWith(
      height: 1.45,
      // 画板为 #3C3C43，即 secondaryLabel 去掉透明度。
      color: CupertinoColors.secondaryLabel
          .resolveFrom(context)
          .withValues(alpha: 1),
    );
    final background = Theme.of(context).scaffoldBackgroundColor;
    final text = Text(
      widget.text,
      style: style,
      maxLines: _expanded ? null : _lines,
      overflow: _expanded ? null : TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: boldAwareStyle(
              context,
              DefaultTextStyle.of(context).style.merge(style),
            ),
          ),
          maxLines: _lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: box.maxWidth);
        final clipped = painter.didExceedMaxLines;
        painter.dispose();
        if (!clipped) return text;
        final content = Stack(
          alignment: AlignmentDirectional.bottomEnd,
          children: [
            SizedBox(width: double.infinity, child: text),
            if (!_expanded)
              // 读屏读到的已经是全文。
              ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [background.withValues(alpha: 0), background],
                      stops: const [0, .4],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: MediaQuery.textScalerOf(context).scale(32),
                    ),
                    child: Text(
                      context.l10n.more,
                      style: style.copyWith(
                        color: AppColors.of(context).accent,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = !_expanded),
          child: MediaQuery.disableAnimationsOf(context)
              ? content
              : AnimatedSize(
                  duration: CupertinoMotion.settle,
                  curve: CupertinoMotion.curve,
                  alignment: Alignment.topCenter,
                  child: content,
                ),
        );
      },
    );
  }
}
