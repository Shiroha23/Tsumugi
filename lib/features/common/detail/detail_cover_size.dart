import 'dart:math' as math;
import 'dart:ui' show Size;

import '../../../sources/model/cover_shape.dart';

/// 封面按图片真实比例取尺寸：宽度按类别固定，比例限制在 0.5–2.4
/// （architecture §4.8.4）。[aspectRatio] 为 null 时用源声明的比例。
Size coverSizeFor(
  double? aspectRatio,
  CoverShape declared,
  double Function(CoverShape shape) widthOf,
) {
  final ratio = (aspectRatio ?? declared.aspectRatio).clamp(.5, 2.4);
  final width = widthOf(coverShapeForAspectRatio(ratio));
  return Size(width, (width / ratio).roundToDouble());
}

/// android.md §5.3。
Size materialCoverSize(double? aspectRatio, CoverShape declared) =>
    coverSizeFor(
      aspectRatio,
      declared,
      (shape) => switch (shape) {
        CoverShape.portrait => 112,
        CoverShape.square => 132,
        CoverShape.landscape => 160,
      },
    );

/// windows.md §5.3；[available] 为头部的可用宽。
Size fluentCoverSize(
  double? aspectRatio,
  CoverShape declared,
  double available,
) => coverSizeFor(
  aspectRatio,
  declared,
  (shape) => switch (shape) {
    CoverShape.portrait => available < 360 ? 92 : 160,
    CoverShape.square => math.min(213, available * .4),
    CoverShape.landscape => math.min(284, available * .4),
  },
);

/// 封面宽按类别固定，手机与 iPad 各一组（ios.md §5.3）。
Size cupertinoCoverSize(
  double? aspectRatio,
  CoverShape declared, {
  required bool pad,
}) => coverSizeFor(
  aspectRatio,
  declared,
  (shape) => switch (shape) {
    CoverShape.portrait => pad ? 160 : 132,
    CoverShape.square => pad ? 213 : 176,
    CoverShape.landscape => pad ? 320 : 256,
  },
);
