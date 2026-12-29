import '../ui/adaptive/adaptive.dart';
import '../ui/platform_style.dart';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../../l10n/l10n.dart';

/// A non-interactive placeholder for the final content.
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
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    // 安卓：高 16 以内的是文字骨架，全圆角。
    final corner =
        style == AppPlatformStyle.material && (height ?? double.infinity) <= 16
        ? height! / 2
        : radius;
    final box = SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fluent
              ? f.FluentTheme.of(context).resources.subtleFillColorSecondary
              : style == AppPlatformStyle.material
              ? Theme.of(context).colorScheme.surfaceContainerHighest
              : card || style == AppPlatformStyle.cupertino
              ? colors.card
              : colors.selected,
          borderRadius: BorderRadius.circular(corner),
        ),
      ),
    );
    return fluent && !MediaQuery.disableAnimationsOf(context)
        ? _FluentSkeletonPulse(child: box)
        : box;
  }
}

class _FluentSkeletonPulse extends StatefulWidget {
  const _FluentSkeletonPulse({required this.child});

  final Widget child;

  @override
  State<_FluentSkeletonPulse> createState() => _FluentSkeletonPulseState();
}

class _FluentSkeletonPulseState extends State<_FluentSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();
  late final _opacity = _clock.drive(
    TweenSequence([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: .45,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: .45,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 1,
      ),
    ]),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

class SkeletonCover extends StatelessWidget {
  const SkeletonCover({super.key, this.width, this.aspectRatio = 3 / 4});

  final double? width;

  /// Null fills the available space, like an expanded CoverImage.
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final box = SkeletonBox(radius: AppTokens.coverRadius(context));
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
      text: TextSpan(text: context.l10n.titleWord, style: style),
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
