import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

export 'package:cupertino_native_better/cupertino_native_better.dart';

int? get appleIosMajorVersion => PlatformVersion.iosVersion;

List<NavigatorObserver> appleNavigationObservers() =>
    !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)
    ? [CNTabBarRouteObserver()]
    : [];
