import '../ui/adaptive/adaptive.dart';

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// A static placeholder with no ticker or interaction.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = 4,
    this.card = false,
  });

  final double? width;
  final double? height;
  final double radius;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: card ? colors.card : colors.selected,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

class SkeletonCover extends StatelessWidget {
  const SkeletonCover({super.key, this.width, this.aspectRatio = 3 / 4});

  final double? width;

  /// Null fills the available space, like an expanded CoverImage.
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    const box = SkeletonBox(radius: 8);
    return SizedBox(
      width: width,
      child: aspectRatio == null
          ? box
          : AspectRatio(aspectRatio: aspectRatio!, child: box),
    );
  }
}

/// Reserves the height of the surrounding text style, including system scaling.
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({super.key, this.width = 120});

  final double width;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final painter = TextPainter(
      text: TextSpan(text: '标题', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final height = painter.height;
    painter.dispose();
    return SizedBox(
      height: height,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SkeletonBox(width: width, height: height * 0.55),
      ),
    );
  }
}

/// Uses ListTile's spacing and typography so placeholders match the real rows.
class SkeletonTile extends StatelessWidget {
  const SkeletonTile({
    super.key,
    this.leading,
    this.trailing,
    this.subtitleLines = 0,
    this.dense,
    this.minTileHeight,
    this.titleAlignment,
  });

  final Widget? leading;
  final Widget? trailing;
  final int subtitleLines;
  final bool? dense;
  final double? minTileHeight;
  final ListTileTitleAlignment? titleAlignment;

  @override
  Widget build(BuildContext context) => AppListTile(
    dense: dense,
    minTileHeight: minTileHeight,
    titleAlignment: titleAlignment,
    leading: leading,
    trailing: trailing,
    title: const SkeletonLine(),
    subtitle: subtitleLines == 0
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < subtitleLines; i++)
                const SkeletonLine(width: 88),
            ],
          ),
    isThreeLine: subtitleLines > 1,
  );
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    required this.tile,
    this.padding,
    this.header,
  });

  final Widget tile;
  final EdgeInsetsGeometry? padding;
  final Widget? header;

  @override
  Widget build(BuildContext context) => ListView(
    padding: padding,
    children: [?header, for (var i = 0; i < 8; i++) tile],
  );
}
