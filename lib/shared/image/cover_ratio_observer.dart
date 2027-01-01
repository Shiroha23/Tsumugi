import 'package:flutter/widgets.dart';

/// 接收子树里每张封面的加载情况；[cover] 只用来区分不同的封面。
///
/// 可能在 build 期间调用，实现里不能直接 `setState`。
abstract interface class CoverRatioObserver {
  void coverLoading(Object cover);

  /// [aspectRatio] 为图片的宽高比，加载失败时为 null。
  void coverLoaded(Object cover, double? aspectRatio);

  /// 封面已移除，或不再有图片地址。
  void coverRemoved(Object cover);
}

class CoverRatioScope extends InheritedWidget {
  const CoverRatioScope({
    super.key,
    required this.observer,
    required super.child,
  });

  final CoverRatioObserver observer;

  /// 不建立依赖：同一位置的 [observer] 不会更换。
  static CoverRatioObserver? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CoverRatioScope>()?.observer;

  @override
  bool updateShouldNotify(CoverRatioScope oldWidget) => false;
}
