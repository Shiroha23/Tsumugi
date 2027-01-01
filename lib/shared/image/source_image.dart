import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../sources/model/common.dart';
import '../../sources/model/content.dart';
import '../../sources/model/cover_shape.dart';
import '../theme/app_tokens.dart';
import '../ui/adaptive/adaptive.dart';
import '../ui/platform_style.dart';
import '../widgets/skeleton.dart';
import 'image_providers.dart';
import 'cover_ratio_observer.dart';
import 'source_image_provider.dart';
import '../../l10n/l10n.dart';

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
              Text(
                context.l10n.tapToRetry,
                style: TextStyle(color: color, fontSize: 12),
              ),
          ],
        ),
      ),
    );
    if (!compact || onRetry == null) return placeholder;
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.retryImage,
      child: placeholder,
    );
  }
}

/// [provider] 已解码并在内存缓存里时返回图片的宽高比，否则返回 null；不会发起加载。
double? cachedImageAspectRatio(ImageProvider<Object> provider) {
  // SourceImageProvider 的缓存键就是它自己。
  final status = PaintingBinding.instance.imageCache.statusForKey(provider);
  if (status.pending || !status.tracked) return null;
  double? aspectRatio;
  final listener = ImageStreamListener((info, _) {
    aspectRatio = _aspectRatioOf(info);
    info.dispose();
  }, onError: (_, _) {});
  provider.resolve(ImageConfiguration.empty)
    ..addListener(listener)
    ..removeListener(listener);
  return aspectRatio;
}

double _aspectRatioOf(ImageInfo info) => info.image.width / info.image.height;

/// 封面：固定比例（默认 3:4）、圆角、无地址时显示占位。用于书架 / 搜索 / 详情。
///
/// 图片与格子是同一类比例时铺满裁切，否则完整显示、空处见 [blurFill]
/// （architecture §4.8.4「封面比例」）。
///
/// [expand] 为 true 时不固定比例，填满父组件给的空间，按竖版格子判断，用于高度受限的网格单元。
class CoverImage extends ConsumerStatefulWidget {
  const CoverImage({
    super.key,
    required this.sourceId,
    required this.url,
    this.headers,
    this.width,
    this.aspectRatio = 3 / 4,
    this.borderRadius,
    this.expand = false,
    this.alwaysFill = false,
    this.blurFill = true,
    this.outlined = true,
    this.sizeOf,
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

  /// 无论图片是什么比例都铺满裁切（横幅）。
  final bool alwaysFill;

  /// 完整显示时，空处用同一张图铺满并模糊；为 false 时只有底色（源应用的封面）。
  final bool blurFill;

  /// 沿 [borderRadius] 描一圈细边。
  final bool outlined;

  /// 由图片宽高比决定格子尺寸（详情页），代替 [width] 与 [aspectRatio]。
  /// 图片到达前、没有封面或加载失败时参数为 null。
  final Size Function(double? aspectRatio)? sizeOf;

  @override
  ConsumerState<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends ConsumerState<CoverImage> {
  late final _scrollAwareContext = DisposableBuildContext(this);
  late final _listener = ImageStreamListener(_onImage, onError: _onError);
  SourceImageProvider? _provider;
  ImageStream? _stream;
  CoverRatioObserver? _observer;
  bool _failed = false;

  /// 当前图片的宽高比；首帧前与失败时为 null。
  double? _aspectRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 与 Image 依赖相同的环境：它在这些变化时会自动重试失败的图片。
    TickerMode.valuesOf(context);
    createLocalImageConfiguration(context);
    _observer = CoverRatioScope.maybeOf(context);
    _resolve(force: _failed);
  }

  @override
  void didUpdateWidget(CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  @override
  void dispose() {
    _stopListening();
    _observer?.coverRemoved(this);
    _scrollAwareContext.dispose();
    super.dispose();
  }

  /// 与 [SourceImage] 听同一个图片流，两者在同一帧得到首帧；拿到比例后就不再听。
  void _resolve({bool force = false}) {
    final url = widget.url;
    final provider = url == null || url.isEmpty || widget.alwaysFill
        ? null
        : ref.sourceImage(
            widget.sourceId,
            ImageRef(url: url, headers: widget.headers),
          );
    if (provider == _provider && !force) return;
    _stopListening();
    _provider = provider;
    _aspectRatio = null;
    _failed = false;
    if (provider == null) {
      _observer?.coverRemoved(this);
      return;
    }
    _observer?.coverLoading(this);
    // 听之前先赋值：图片已在缓存里时会同步回调。
    final stream = _stream = ScrollAwareImageProvider(
      context: _scrollAwareContext,
      imageProvider: provider,
    ).resolve(createLocalImageConfiguration(context));
    stream.addListener(_listener);
  }

  void _stopListening() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void _onImage(ImageInfo info, bool synchronous) {
    final aspectRatio = _aspectRatioOf(info);
    info.dispose();
    _stopListening();
    _observer?.coverLoaded(this, aspectRatio);
    if (synchronous) {
      _aspectRatio = aspectRatio;
    } else {
      setState(() => _aspectRatio = aspectRatio);
    }
  }

  void _onError(Object _, StackTrace? _) {
    _stopListening();
    _observer?.coverLoaded(this, null);
    _failed = true;
  }

  /// 模糊的底与前景是同一张图，只解码一次；前景的位置不变，出现底时不重新加载。
  Widget _blurFill(bool contained, ImageRef cover, Widget child) {
    if (!widget.blurFill) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (contained)
          // 往外多铺两倍模糊半径，再由格子裁掉：模糊后最外圈会变淡。
          Positioned.fill(
            left: -16,
            top: -16,
            right: -16,
            bottom: -16,
            child: RepaintBoundary(
              key: const ValueKey('cover-blur'),
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 8,
                  sigmaY: 8,
                  tileMode: TileMode.clamp,
                ),
                child: SourceImage(
                  sourceId: widget.sourceId,
                  image: cover,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  placeholder: const SizedBox.expand(),
                  errorWidget: (_, _, _) => const SizedBox.expand(),
                ),
              ),
            ),
          ),
        KeyedSubtree(key: const ValueKey('cover-image'), child: child),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final url = widget.url;
    final borderRadius =
        widget.borderRadius ??
        BorderRadius.circular(AppTokens.coverRadius(context));
    final placeholderColor =
        AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? f.FluentTheme.of(context).resources.subtleFillColorSecondary
        : null;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    Widget placeholder(Widget child) => placeholderColor == null
        ? child
        : ColoredBox(color: placeholderColor, child: child);
    const placeholderRadius = BorderRadius.all(Radius.circular(4));

    final imageRatio = _aspectRatio;
    final size = widget.sizeOf?.call(imageRatio);
    final cellRatio =
        size?.aspectRatio ?? (widget.expand ? 3 / 4 : widget.aspectRatio);
    final contained =
        imageRatio != null &&
        (size == null
            ? coverShapeForAspectRatio(imageRatio) !=
                  coverShapeForAspectRatio(cellRatio)
            // 格子按图片取尺寸时，只有比例超出限值才对不上（容许取整的误差）。
            : (cellRatio / imageRatio - 1).abs() > .02);

    final cover = ImageRef(url: url ?? '', headers: widget.headers);
    final image = ClipRRect(
      // 完整显示时由格子裁圆角，图片自身不加。
      borderRadius: placeholderColor == null || contained
          ? borderRadius
          : placeholderRadius,
      child: Container(
        color: cupertino
            // 半透明：封面也会放在与 card 同色的卡片和分组行里。
            ? CupertinoColors.tertiarySystemFill.resolveFrom(context)
            : placeholderColor == null
            ? colors.card
            : contained
            ? placeholderColor
            : null,
        foregroundDecoration: BoxDecoration(
          borderRadius: borderRadius,
          border: widget.outlined
              ? Border.all(color: colors.coverHairline)
              : null,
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
            : _blurFill(
                contained,
                cover,
                SourceImage(
                  sourceId: widget.sourceId,
                  image: cover,
                  fit: contained ? BoxFit.contain : BoxFit.cover,
                  imageBorderRadius:
                      !contained &&
                          placeholderColor != null &&
                          borderRadius != placeholderRadius
                      ? borderRadius
                      : null,
                  width: double.infinity,
                  height: double.infinity,
                  placeholder: cupertino
                      ? const SizedBox.expand()
                      : SkeletonBox(radius: borderRadius.topLeft.x),
                  errorWidget: (_, _, retry) => placeholder(
                    ImageErrorPlaceholder(
                      onRetry: () {
                        retry();
                        setState(() => _resolve(force: true));
                      },
                      compact: true,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
      ),
    );
    if (size != null) return SizedBox.fromSize(size: size, child: image);
    if (widget.expand) return SizedBox(width: widget.width, child: image);
    return SizedBox(
      width: widget.width,
      child: AspectRatio(aspectRatio: cellRatio, child: image),
    );
  }
}
