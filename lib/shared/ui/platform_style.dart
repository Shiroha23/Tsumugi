import 'package:material_ui/material_ui.dart';

/// 由主题平台决定，测试可在子树中覆盖。
enum AppPlatformStyle {
  material,
  fluent,
  cupertino;

  static AppPlatformStyle of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppPlatformStyleScope>();
    return scope?.style ??
        switch (Theme.of(context).platform) {
          TargetPlatform.windows => fluent,
          TargetPlatform.iOS => cupertino,
          _ => material,
        };
  }
}

class AppPlatformStyleScope extends InheritedWidget {
  const AppPlatformStyleScope({
    super.key,
    required this.style,
    required super.child,
  });
  final AppPlatformStyle style;

  @override
  bool updateShouldNotify(AppPlatformStyleScope oldWidget) =>
      style != oldWidget.style;
}
