import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../l10n/l10n.dart';
import '../../image/source_image_loader.dart';
import '../../image/source_image_provider.dart';
import 'native_ui.dart';

/// 交给系统显示的原图放在这里；测试可覆盖。
final nativeImageDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) =>
      () async => Directory(
        '${(await getTemporaryDirectory()).path}'
        '${Platform.pathSeparator}native_images',
      ),
);

/// 系统的图片组件不能带 Cookie 与请求头：由应用按源的规则下载，存成文件再交给系统显示。
final nativeImagesProvider = Provider<NativeImages>(
  (ref) => NativeImages(ref.watch(nativeImageDirectoryProvider)),
);

typedef NativeImageFile = ({Uri uri, Size size, bool animated});

class NativeImages {
  NativeImages(this._open);

  /// 图片在磁盘图片缓存里另有一份，这里只留最近看的几十张。
  static const _keep = 48;

  final Future<Directory> Function() _open;
  Future<Directory>? _directory;
  final _files = <String>[];

  /// [provider] 只支持 [FileImage] 与 [SourceImageProvider]。下载失败或不是图片时抛出异常。
  Future<NativeImageFile> load(
    ImageProvider provider, {
    void Function(double? fraction)? onProgress,
  }) async {
    if (provider is FileImage) {
      final bytes = await provider.file.readAsBytes();
      return _describe(bytes, provider.file.uri);
    }
    final source = provider as SourceImageProvider;
    final bytes = await source.loader.load(
      source.sourceId,
      source.ref,
      onProgress: (p) {
        if (p.stage == ImageLoadStage.downloading) onProgress?.call(p.fraction);
      },
    );
    final name = sha256
        .convert('${source.sourceId}\n${source.ref.url}'.codeUnits)
        .toString();
    final directory = await (_directory ??= _prepare());
    final file = File('${directory.path}${Platform.pathSeparator}$name');
    final NativeImageFile result;
    try {
      result = await _describe(bytes, file.uri);
    } catch (_) {
      // 字节不是图片（例如站点返回了错误页）：不要留在缓存里。
      await source.loader.evict(source.sourceId, source.ref.url);
      rethrow;
    }
    if (!_files.remove(name)) {
      // 先写临时文件再改名，系统不会读到半张图。
      final part = File('${file.path}.${identityHashCode(bytes)}.part');
      await part.writeAsBytes(bytes);
      await part.rename(file.path);
    }
    _files.add(name);
    while (_files.length > _keep) {
      final old = _files.removeAt(0);
      File('${directory.path}${Platform.pathSeparator}$old')
          .delete()
          .then<void>((_) {}, onError: (Object _) {})
          .ignore();
    }
    return result;
  }

  /// 上次运行留下的先清掉。
  Future<Directory> _prepare() async {
    final directory = await _open();
    if (await directory.exists()) await directory.delete(recursive: true);
    return directory.create(recursive: true);
  }

  static bool _isGif(Uint8List bytes) =>
      bytes.length > 3 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46;

  static Future<NativeImageFile> _describe(Uint8List bytes, Uri uri) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(
      descriptor.width.toDouble(),
      descriptor.height.toDouble(),
    );
    descriptor.dispose();
    buffer.dispose();
    return (uri: uri, size: size, animated: _isGif(bytes));
  }
}

/// 由系统显示的一张图，按原比例放进给定的范围；高度不限时按宽度算，不放大。
class NativeImageView extends ConsumerStatefulWidget {
  const NativeImageView({
    super.key,
    required this.image,
    required this.color,
    this.label,
    this.missing,
    this.semanticLabel,
    this.onAspectRatio,
    this.onError,
  });

  /// 为 null 时没有这张图，直接显示 [missing]。
  final ImageProvider? image;

  /// 加载与出错时文字的颜色。
  final Color color;

  /// 加载与出错时显示，例如页码。
  final String? label;

  /// 显示不出来时的文字，代替重试按钮；用于已下载的图。
  final String? missing;
  final String? semanticLabel;

  /// 读到图片大小后调用（宽 / 高）。
  final ValueChanged<double>? onAspectRatio;
  final VoidCallback? onError;

  @override
  ConsumerState<NativeImageView> createState() => _NativeImageViewState();
}

class _NativeImageViewState extends ConsumerState<NativeImageView> {
  NativeImageFile? _file;
  double? _progress;
  bool _failed = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _load().ignore();
  }

  @override
  void didUpdateWidget(NativeImageView old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _load().ignore();
  }

  Future<void> _load() async {
    final attempt = ++_attempt;
    bool stale() => !mounted || attempt != _attempt;
    _failed = false;
    _progress = null;
    final image = widget.image;
    if (image == null) {
      _file = null;
      _failed = true;
      return;
    }
    try {
      final file = await ref
          .read(nativeImagesProvider)
          .load(
            image,
            onProgress: (value) {
              if (stale() || value == _progress) return;
              // 加载器可能在本方法返回前就回调。
              _progress = value;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!stale()) setState(() {});
              });
            },
          );
      if (stale()) return;
      setState(() => _file = file);
      widget.onAspectRatio?.call(file.size.aspectRatio);
    } catch (_) {
      if (stale()) return;
      setState(() {
        _file = null;
        _failed = true;
      });
      widget.onError?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return Center(child: _status(context));
    // 系统的图片组件不播放动图。
    if (file.animated) {
      return Image(
        image: widget.image!,
        fit: BoxFit.contain,
        semanticLabel: widget.semanticLabel,
      );
    }
    return Semantics(
      image: widget.semanticLabel != null,
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.hasBoundedHeight
              ? box.biggest
              : applyBoxFit(
                  BoxFit.scaleDown,
                  file.size,
                  Size(box.maxWidth, double.infinity),
                ).destination;
          return Center(
            child: SizedBox.fromSize(
              size: size,
              child: IgnorePointer(
                child: BloomNativeView(
                  child: BloomNativeNode(
                    key: file.uri.toString(),
                    type: 'asyncImage',
                    props: {
                      'url': file.uri.toString(),
                      'width': size.width,
                      'height': size.height,
                      'resizable': true,
                    },
                    slots: {'loading': BloomNativeSpacer()},
                  ).safeArea(),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _status(BuildContext context) => SizedBox(
    width: 240,
    height: 120,
    child: BloomNativeView(
      gestureMode: BloomNativeGestureMode.cooperative,
      child: BloomNativeColumn(
        spacing: 8,
        children: [
          if (widget.label case final label?)
            BloomNativeText(label, color: widget.color),
          if (_failed && widget.missing != null)
            BloomNativeText(widget.missing!, color: widget.color)
          else if (_failed)
            BloomNativeButton(
              label: context.l10n.tapToRetry,
              icon: 'arrow.clockwise',
              style: BloomNativeButtonStyle.bordered,
              onPressed: () => setState(() => _load().ignore()),
            )
          else
            BloomNativeProgress(value: _progress).frame(width: 96),
        ],
      ).tint(widget.color).safeArea(),
    ),
  );
}
