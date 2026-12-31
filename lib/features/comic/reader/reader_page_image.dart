import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../shared/image/source_image.dart';
import '../../../shared/ui/native/native_image.dart';
import '../../../shared/ui/native/native_ui.dart' show nativeShellOf;

/// 阅读器中的单页图片：自行监听 [ImageStream]，以便把图片宽高比报告给阅读器
/// （纵向模式据此计算每页高度）。加载中显示进度，失败显示重试。
/// iOS 26 起由系统显示图片（docs/design/ios.md §13）。
class ReaderPageImage extends StatelessWidget {
  const ReaderPageImage({
    super.key,
    required this.image,
    required this.pageNumber,
    this.fit = BoxFit.contain,
    this.onAspectRatio,
    this.onError,
  });

  final ImageProvider image;

  /// 从 1 开始，仅用于占位显示。
  final int pageNumber;
  final BoxFit fit;

  /// 解码出图片后调用（宽 / 高）。
  final ValueChanged<double>? onAspectRatio;

  /// 加载失败时调用（例如已下载的页无法解码，阅读器据此回退到网络）。
  final VoidCallback? onError;

  @override
  Widget build(BuildContext context) => nativeShellOf(context)
      ? NativeImageView(
          image: image,
          color: Colors.white54,
          label: '$pageNumber',
          onAspectRatio: onAspectRatio,
          onError: onError,
        )
      : _PageImage(this);
}

class _PageImage extends StatefulWidget {
  const _PageImage(this.page);

  final ReaderPageImage page;

  @override
  State<_PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<_PageImage> {
  ReaderPageImage get _page => widget.page;

  ImageStream? _stream;
  ImageInfo? _info;
  ImageChunkEvent? _chunk;
  Object? _error;
  late final _listener = ImageStreamListener(
    _onImage,
    onChunk: (e) {
      if (mounted) setState(() => _chunk = e);
    },
    onError: (e, _) {
      if (!mounted) return;
      setState(() => _error = e);
      _page.onError?.call();
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_PageImage old) {
    super.didUpdateWidget(old);
    if (old.page.image != _page.image) _resolve();
  }

  void _resolve() {
    final stream = _page.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _onImage(ImageInfo info, bool _) {
    if (!mounted) {
      info.dispose();
      return;
    }
    final old = _info;
    setState(() {
      _info = info;
      _error = null;
      _chunk = null;
    });
    old?.dispose();
    if (info.image.height > 0) {
      _page.onAspectRatio?.call(info.image.width / info.image.height);
    }
  }

  void _retry() {
    _stream?.removeListener(_listener);
    _stream = null;
    _page.image.evict();
    setState(() {
      _error = null;
      _chunk = null;
    });
    _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_info case final info?) {
      return RawImage(
        image: info.image,
        scale: info.scale,
        fit: _page.fit,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.medium,
      );
    }
    final color = Colors.white54;
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${_page.pageNumber}', style: TextStyle(color: color)),
            const SizedBox(height: 8),
            Theme(
              data: ThemeData(
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                brightness: Brightness.dark,
                fontFamilyFallback: platformCjkFontFallback(
                  Localizations.maybeLocaleOf(context),
                ),
              ),
              child: ImageErrorPlaceholder(onRetry: _retry),
            ),
          ],
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${_page.pageNumber}', style: TextStyle(color: color)),
          const SizedBox(height: 8),
          ImageLoadingIndicator(progress: _chunk, color: color),
        ],
      ),
    );
  }
}
