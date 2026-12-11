import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/desktop_interaction.dart';
import '../../sources/model/common.dart';
import 'search_item_tile.dart';

/// 一个条目的封面和标题；点击进入详情。
class SearchItemCard extends StatelessWidget {
  const SearchItemCard({
    super.key,
    required this.sourceId,
    required this.item,
    required this.type,
    this.onTap,
  });

  static const coverAspectRatio = 3 / 4;
  static const titleGap = 4.0;

  static double titleHeight(BuildContext context) {
    var style = DefaultTextStyle.of(context).style
        .merge(AppTypography.of(context).coverTitle);
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final painter = TextPainter(
      text: TextSpan(text: '标题\n标题', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  final String sourceId;
  final SearchItem item;
  final MediaType type;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    void open() {
      if (onTap case final callback?) {
        callback();
      } else {
        openSearchItem(context, sourceId: sourceId, type: type, item: item);
      }
    }

    Future<void> show([Offset? position]) => runAppActions(
      context: context,
      position: position,
      actions: [AppDialogAction(label: '打开', onPressed: () => open)],
    );

    final desktop = isDesktopPlatform(Theme.of(context).platform);
    return DesktopInkWell(
      onTap: open,
      onLongPress: desktop ? show : null,
      onSecondaryTapUp: (details) => show(details.globalPosition),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CoverImage(
            sourceId: sourceId,
            url: item.cover,
            headers: item.coverHeaders,
            aspectRatio: coverAspectRatio,
          ),
          const SizedBox(height: titleGap),
          Flexible(
            child: Text(
              item.title,
              style: AppTypography.of(context).coverTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
