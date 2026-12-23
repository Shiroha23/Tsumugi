import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/image/source_image_loader.dart';
import 'package:tsumugi/shared/image/source_image_provider.dart';
import 'package:tsumugi/sources/model/content.dart';

/// [size] 形如 `640x360`；与 [SizedImageLoader] 配合得到该尺寸的图片。
String coverUrl(String size) => 'https://img.example.com/$size.bmp';

/// 按地址里的尺寸返回纯色图片，不联网；[loads] 为加载次数。
class SizedImageLoader extends SourceImageLoader {
  SizedImageLoader() : super(httpClientFor: (_) => throw StateError('测试中不联网'));

  int loads = 0;
  bool fail = false;

  SourceImageProvider provider(String sourceId, String url) =>
      SourceImageProvider(
        sourceId: sourceId,
        ref: ImageRef(url: url),
        loader: this,
      );

  @override
  Future<Uint8List> load(
    String sourceId,
    ImageRef ref, {
    void Function(ImageLoadProgress)? onProgress,
  }) {
    loads++;
    if (fail) return Future.error(StateError('虚构的加载失败'));
    final match = RegExp(r'(\d+)x(\d+)').firstMatch(ref.url)!;
    return SynchronousFuture(_bmp(int.parse(match[1]!), int.parse(match[2]!)));
  }
}

Uint8List _bmp(int width, int height) {
  final length = ((width * 3 + 3) & ~3) * height;
  final data = ByteData(54 + length)
    ..setUint16(0, 0x424d)
    ..setUint32(2, 54 + length, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little);
  return data.buffer.asUint8List()..fillRange(54, 54 + length, 0x60);
}

/// 解码在真实异步中进行：交替让出真实时间与推进一帧。
Future<void> decodeImages(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}
