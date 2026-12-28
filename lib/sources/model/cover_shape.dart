import '../../core/text/app_text.dart';

/// 封面格子的比例（source-spec §1 `coverShape`）。
enum CoverShape {
  portrait(3 / 4),
  landscape(16 / 9),
  square(1);

  const CoverShape(this.aspectRatio);

  /// 格子的宽高比。
  final double aspectRatio;

  /// 不认识的值返回 null。
  static CoverShape? tryParse(Object? value) =>
      value is String ? values.asNameMap()[value] : null;
}

/// `coverShape` 不认识时给用户看的警告；[path] 为字段路径。
AppText unknownCoverShapeWarning(String path) =>
    AppText(AppTextId.errCoverShape, [
      path,
      [for (final shape in CoverShape.values) shape.name],
    ]);

/// 按图片宽高比分类（architecture §4.8.4「封面比例」）：两个边界都算方形。
CoverShape coverShapeForAspectRatio(double aspectRatio) =>
    switch (aspectRatio) {
      < 0.9 => CoverShape.portrait,
      > 1.1 => CoverShape.landscape,
      _ => CoverShape.square,
    };
