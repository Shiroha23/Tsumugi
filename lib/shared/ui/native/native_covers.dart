import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../../sources/model/cover_shape.dart';
import '../../image/image_providers.dart';

/// 放已裁好封面的目录；测试可覆盖。
final nativeCoverDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) =>
      () async => Directory(
        '${(await getApplicationCacheDirectory()).path}'
        '${Platform.pathSeparator}native_covers',
      ),
);

/// SwiftUI 页面用的封面：由应用按源的规则下载，裁成格子的尺寸后存成文件，
/// 再把文件地址交给系统显示（docs/design/ios.md §13）。
///
/// 系统的图片组件不能带 Cookie 与请求头，也不会裁切填满格子，所以这两步在这里做。
final nativeCoversProvider = NotifierProvider<NativeCovers, Map<String, Uri>>(
  NativeCovers.new,
);

class NativeCovers extends Notifier<Map<String, Uri>> {
  static const _parallel = 6;
  static const _maxBytes = 128 * 1024 * 1024;

  /// 已请求过的封面；失败的留在里面，本次运行不再重试，免得每次重建都发请求。
  final _requested = <String>{};
  final _queue = Queue<Future<void> Function()>();
  final _ready = <String, Uri>{};
  int _running = 0;
  Timer? _flush;
  Future<Directory>? _directory;

  @override
  Map<String, Uri> build() {
    ref.onDispose(() {
      _flush?.cancel();
      _queue.clear();
    });
    return const {};
  }

  static String keyOf(
    String sourceId,
    String url,
    int width,
    int height, {
    double? shade,
    bool shadow = false,
  }) => sha256
      .convert(
        '2\n$sourceId\n$url\n${width}x$height${shade == null ? '' : '/$shade'}'
                '${shadow ? '/shadow' : ''}'
            .codeUnits,
      )
      .toString();

  /// 准备一张 [width]×[height] 像素的封面；好了之后出现在 [state] 里，键见 [keyOf]。
  /// [shadow] 不为 null 时裁成圆角并带阴影（详情页用），图片四周多出
  /// [nativeCoverShadowMargin]。[shade] 不为 null 时铺满裁切并在底部压暗，值为一点的像素数（横幅用）。
  void request({
    required String sourceId,
    required String url,
    Headers? headers,
    required int width,
    required int height,
    double? shade,
    NativeCoverShadow? shadow,
  }) {
    final key = keyOf(
      sourceId,
      url,
      width,
      height,
      shade: shade,
      shadow: shadow != null,
    );
    if (!_requested.add(key)) return;
    _queue.add(() async {
      final directory = await (_directory ??= _open());
      final file = File('${directory.path}${Platform.pathSeparator}$key.png');
      if (!await file.exists()) {
        final bytes = await ref
            .read(sourceImageLoaderProvider)
            .load(sourceId, ImageRef(url: url, headers: headers));
        final png = await renderNativeCover(
          bytes,
          width,
          height,
          shade: shade,
          shadow: shadow,
        );
        // 先写临时文件再改名，中途退出不会留下半张图。
        final part = File('${file.path}.part');
        await part.writeAsBytes(png);
        await part.rename(file.path);
      }
      if (ref.mounted) _add(key, file.uri);
    });
    _pump();
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      _running++;
      _queue
          .removeFirst()()
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() {
            _running--;
            if (ref.mounted) _pump();
          });
    }
  }

  /// 每次更新都会把整页重新发给系统，陆续到达的封面攒在一起发。
  void _add(String key, Uri uri) {
    _ready[key] = uri;
    _flush ??= Timer(const Duration(milliseconds: 120), () {
      _flush = null;
      state = {...state, ..._ready};
      _ready.clear();
    });
  }

  Future<Directory> _open() async {
    final directory = await ref.read(nativeCoverDirectoryProvider)();
    await directory.create(recursive: true);
    await _trim(directory);
    return directory;
  }

  /// 超过上限时从最旧的开始删；删掉的下次再裁。
  static Future<void> _trim(Directory directory) async {
    final files = [
      await for (final entry in directory.list())
        if (entry is File) (entry, await entry.stat()),
    ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    var total = files.fold(0, (sum, file) => sum + file.$2.size);
    for (final (file, stat) in files) {
      if (total <= _maxBytes) return;
      total -= stat.size;
      await file.delete();
    }
  }
}

/// 详情封面的阴影：一点的像素数与圆角。
typedef NativeCoverShadow = ({double scale, double radius});

/// 带阴影的封面四周的透明边：阴影向下 8、模糊 20。
const nativeCoverShadowMargin = 28.0;

/// 把图片画成 [width]×[height] 的 PNG：比例接近时铺满裁切；
/// 横竖不同时完整显示，空处用同一张图铺满并模糊（与 `CoverImage` 相同）。
/// 横幅总是铺满，底部 90 点渐变到 60% 黑，上面叠白字标题（ios.md §5.17）。
Future<Uint8List> renderNativeCover(
  Uint8List bytes,
  int width,
  int height, {
  double? shade,
  NativeCoverShadow? shadow,
}) async {
  final target = Size(width.toDouble(), height.toDouble());
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    // 只解码到铺满格子需要的大小，不放大。
    getTargetSize: (w, h) {
      final scale = math.min(1.0, math.max(width / w, height / h));
      return ui.TargetImageSize(
        width: math.max(1, (w * scale).round()),
        height: math.max(1, (h * scale).round()),
      );
    },
  );
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final margin = shadow == null
      ? 0
      : (nativeCoverShadowMargin * shadow.scale).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (shadow != null) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & target,
      Radius.circular(shadow.radius * shadow.scale),
    );
    canvas
      ..translate(margin.toDouble(), margin.toDouble())
      // 0 8 20，18%（ios.md §5.6）。
      ..drawRRect(
        shape.shift(Offset(0, 8 * shadow.scale)),
        BoxShadow(
          color: const Color(0x2E000000),
          blurRadius: 20 * shadow.scale,
        ).toPaint(),
      )
      ..clipRRect(shape);
  }
  final source = Size(image.width.toDouble(), image.height.toDouble());
  void draw(BoxFit fit, Paint paint, {double outset = 0}) {
    final sizes = applyBoxFit(fit, source, target);
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(sizes.source, Offset.zero & source),
      Alignment.center
          .inscribe(sizes.destination, Offset.zero & target)
          .inflate(outset),
      paint..filterQuality = FilterQuality.medium,
    );
  }

  if (shade != null ||
      coverShapeForAspectRatio(source.aspectRatio) ==
          coverShapeForAspectRatio(target.aspectRatio)) {
    draw(BoxFit.cover, Paint());
  } else {
    final sigma = target.shortestSide / 8;
    draw(
      BoxFit.cover,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
      // 模糊会让边缘变淡：多画出一圈，变淡的部分落在格子外面。
      outset: 2 * sigma,
    );
    draw(BoxFit.contain, Paint());
  }
  if (shade != null) {
    final band = Rect.fromLTRB(
      0,
      math.max(0, target.height - 90 * shade),
      target.width,
      target.height,
    );
    canvas.drawRect(
      band,
      Paint()
        ..shader = ui.Gradient.linear(band.topCenter, band.bottomCenter, const [
          Color(0x00000000),
          Color(0x99000000),
        ]),
    );
  }
  final picture = recorder.endRecording();
  final result = await picture.toImage(width + 2 * margin, height + 2 * margin);
  final data = await result.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  result.dispose();
  return data!.buffer.asUint8List();
}
