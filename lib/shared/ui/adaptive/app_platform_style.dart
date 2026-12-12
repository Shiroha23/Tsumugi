import 'package:flutter/material.dart';

import 'apple_native.dart';

enum AppPlatformStyle {
  cupertinoGlass,
  cupertino,
  tsumugi;

  bool get isCupertino => this != tsumugi;

  static AppPlatformStyle resolve(TargetPlatform platform, {int? iosMajor}) =>
      switch (platform) {
        TargetPlatform.iOS when (iosMajor ?? appleIosMajorVersion ?? 0) >= 26 =>
          cupertinoGlass,
        TargetPlatform.iOS || TargetPlatform.macOS => cupertino,
        _ => tsumugi,
      };

  static AppPlatformStyle of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppPlatformStyleScope>()
          ?.style ??
      resolve(Theme.of(context).platform);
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
      oldWidget.style != style;
}
