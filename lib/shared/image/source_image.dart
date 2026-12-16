import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../sources/model/common.dart';
import '../../sources/model/content.dart';
import '../theme/app_tokens.dart';
import '../ui/adaptive/adaptive.dart';
import '../ui/platform_style.dart';
import '../widgets/skeleton.dart';
import 'image_providers.dart';
import 'source_image_provider.dart';

/// 便捷方法：为 [ref] 构造使用全局加载器的 [SourceImageProvider]。
extension SourceImageRefX on WidgetRef {
  SourceImageProvider sourceImage(String sourceId, ImageRef image) =>
      SourceImageProvider(
        sourceId: sourceId,
        ref: image,
        loader: read(sourceImageLoaderProvider),
      );
}

/// 显示一张源图片：加载中显示进度，失败显示可点击重试的占位。替代 `Image.network`。
class SourceImage extends ConsumerStatefulWidget {
  const SourceImage({
    super.key,
    required this.sourceId,
    required this.image,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.placeholder,
    this.errorWidget,
    this.semanticLabel,
    this.imageBorderRadius,
  });

  final String sourceId;
  final ImageRef image;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final AlignmentGeometry alignment;

  /// 首帧解码前显示；未提供时使用 [ImageLoadingIndicator]。
  final Widget? placeholder;

  /// 失败时显示；为 null 时显示默认的“点击重试”占位。
  final Widget Function(BuildContext context, Object error, VoidCallback retry)?
  errorWidget;
  final String? semanticLabel;

  /// Clips decoded frames independently of loading and error placeholders.
  final BorderRadius? imageBorderRadius;

  @override
  ConsumerState<SourceImage> createState() => _SourceImageState();
}

class _SourceImageState extends ConsumerState<SourceImage> {
  int _attempt = 0;

  void _retry(SourceImageProvider provider) {
    provider.evict();
    setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final provider = ref.sourceImage(widget.sourceId, widget.image);
    final placeholder = widget.placeholder;
    final radius = widget.imageBorderRadius;
    return Image(
      key: ValueKey(_attempt),
      image: provider,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      semanticLabel: widget.semanticLabel,
      gaplessPlayback: true,
      frameBuilder: placeholder == null && radius == null
          ? null
          : (context, child, frame, synchronous) {
              if (frame == null && placeholder != null) {
                return _sized(placeholder);
              }
              return radius == null
                  ? child
                  : ClipRRect(borderRadius: radius, child: child);
            },
      loadingBuilder: widget.placeholder != null
          ? null
          : (context, child, progress) => progress == null
                ? child
                : _sized(
                    Center(child: ImageLoadingIndicator(progress: progress)),
                  ),
      errorBuilder: (context, error, _) {
        void retry() => _retry(provider);
        return _sized(
          widget.errorWidget?.call(context, error, retry) ??
              ImageErrorPlaceholder(onRetry: retry),
        );
      },
    );
  }

  Widget _sized(Widget child) =>
      SizedBox(width: widget.width, height: widget.height, child: child);
}

/// 图片下载进度：[progress] 有总长度时为确定进度（0..1），否则（或尚无进度）为不确定进度。
class ImageLoadingIndicator extends StatelessWidget {
  const ImageLoadingIndicator({
    super.key,
    this.progress,
    this.compact = false,
    this.color,
  });

  final ImageChunkEvent? progress;

  /// 小尺寸（18 px，用于封面等小图）；否则为 28 px。
  final bool compact;
  final Color? color;

  /// [progress] 对应的进度值；总长度未知时为 null。
  static double? fractionOf(ImageChunkEvent? progress) =>
      switch (progress?.expectedTotalBytes) {
        final t? when t > 0 => (progress!.cumulativeBytesLoaded / t).clamp(
          0.0,
          1.0,
        ),
        _ => null,
      };

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: compact ? 18 : 28,
    child: AppProgressRing(
      strokeWidth: compact ? 2 : 2.5,
      color: color,
      value: fractionOf(progress),
    ),
  );
}

/// 默认的图片失败占位：图标 + “点击重试”。
class ImageErrorPlaceholder extends StatelessWidget {
  const ImageErrorPlaceholder({
    super.key,
    this.onRetry,
    this.compact = false,
    this.color,
  });

  final VoidCallback? onRetry;
  final bool compact;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Theme.of(context).colorScheme.outline;
    final placeholder = InkWell(
      onTap: onRetry,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(Icons.broken_image_outlined, color: color),
            if (!compact && onRetry != null)
              Text('点击重试', style: TextStyle(color: color, fontSize: 12)),
          ],
        ),
      ),
    );
    if (!compact || onRetry == null) return placeholder;
    return Semantics(
      container: true,
      button: true,
      label: '重试加载图片',
      child: placeholder,
    );
  }
}

/// 封面：固定比例（默认 3:4）、圆角、无地址时显示占位。用于书架 / 搜索 / 详情。
///
/// [expand] 为 true 时不固定比例，填满父组件给的空间（裁剪显示），用于高度受限的网格单元。
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.sourceId,
    required this.url,
    this.headers,
    this.width,
    this.aspectRatio = 3 / 4,
    this.borderRadius,
    this.expand = false,
  });

  final String sourceId;

  /// 封面地址（`SearchItem.cover` / `Detail.cover`）；null 或空串显示占位。
  final String? url;

  /// `SearchItem.coverHeaders`。
  final Headers? headers;
  final double? width;
  final double aspectRatio;
  final BorderRadius? borderRadius;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final url = this.url;
    final borderRadius =
        this.borderRadius ??
        BorderRadius.circular(AppTokens.coverRadius(context));
    final placeholderColor =
        AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? f.FluentTheme.of(context).resources.subtleFillColorSecondary
        : null;
    Widget placeholder(Widget child) => placeholderColor == null
        ? child
        : ColoredBox(color: placeholderColor, child: child);
    const placeholderRadius = BorderRadius.all(Radius.circular(4));
    final image = ClipRRect(
      borderRadius: placeholderColor == null ? borderRadius : placeholderRadius,
      child: Container(
        color: placeholderColor == null ? colors.card : null,
        foregroundDecoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(color: colors.coverHairline),
        ),
        child: url == null || url.isEmpty
            ? placeholder(
                Center(
                  child: AppIcon(
                    Icons.image_outlined,
                    color: colors.textSecondary,
                  ),
                ),
              )
            : SourceImage(
                sourceId: sourceId,
                image: ImageRef(url: url, headers: headers),
                fit: BoxFit.cover,
                imageBorderRadius:
                    placeholderColor != null &&
                        borderRadius != placeholderRadius
                    ? borderRadius
                    : null,
                width: double.infinity,
                height: double.infinity,
                placeholder: SkeletonBox(radius: borderRadius.topLeft.x),
                errorWidget: (_, _, retry) => placeholder(
                  ImageErrorPlaceholder(
                    onRetry: retry,
                    compact: true,
                    color: colors.textSecondary,
                  ),
                ),
              ),
      ),
    );
    if (expand) return SizedBox(width: width, child: image);
    return SizedBox(
      width: width,
      child: AspectRatio(aspectRatio: aspectRatio, child: image),
    );
  }
}
