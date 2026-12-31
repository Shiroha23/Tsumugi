import 'dart:async';
import 'dart:ui' show loadFontFromList;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 应用的 binding：iOS 上让系统控件直接收到触摸（docs/design/ios.md §3.1、§4.4）。
class AppBinding extends WidgetsFlutterBinding {
  static WidgetsBinding ensureInitialized() {
    if (_instance == null) AppBinding();
    return _instance!;
  }

  static AppBinding? _instance;

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
    _boldText = platformDispatcher.accessibilityFeatures.boldText;
  }

  bool _boldText = false;

  /// 「粗体文字」由 iOS 在字体里处理（ios.md §1.3），应用开着时切换，引擎仍用缓存的旧字体。
  /// 没有单独清缓存的接口；载入任意字体时引擎会清掉缓存，并通知所有文字重新排版。
  @override
  void handleAccessibilityFeaturesChanged() {
    super.handleAccessibilityFeaturesChanged();
    final bold = platformDispatcher.accessibilityFeatures.boldText;
    if (bold == _boldText) return;
    _boldText = bold;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(_reloadFonts());
    }
  }

  static Future<void> _reloadFonts() async {
    final font = await rootBundle.load('fonts/MaterialIcons-Regular.otf');
    await loadFontFromList(
      Uint8List.sublistView(font),
      fontFamily: 'TsumugiFontReload',
    );
  }

  @override
  BinaryMessenger createBinaryMessenger() {
    final messenger = super.createBinaryMessenger();
    return defaultTargetPlatform == TargetPlatform.iOS
        ? NativeTouchMessenger(messenger)
        : messenger;
  }
}

/// 创建系统标签栏、分段控件、开关、滑块与 SwiftUI 外壳时把手势策略改为 `doNotBlockGesture`。
///
/// 引擎默认先扣住触摸，等手势竞技场判定后再补发；手指离开得很快时，按下与抬起会挤在
/// 一起送到，iOS 26 的 `UITabBar` 不认，点按就丢了。控件包没有开放 [UiKitView] 的这个
/// 参数，所以在这里改创建消息；包支持后可以删掉。控件上面盖着 Flutter 控件时，
/// 触摸仍由引擎的命中测试挡住。
@visibleForTesting
class NativeTouchMessenger implements BinaryMessenger {
  NativeTouchMessenger(this._inner);

  final BinaryMessenger _inner;

  static const _viewTypes = {
    'CupertinoNativeTabBar',
    'CupertinoNativeSegmentedControl',
    'CupertinoNativeSwitch',
    'CupertinoNativeSlider',
    // iPhone 的整个外壳，里面有系统标签栏（ios.md §13）。
    'dev.bloom.native_ui/native_tree',
  };

  @override
  Future<ByteData?>? send(String channel, ByteData? message) => _inner.send(
    channel,
    channel == SystemChannels.platform_views.name && message != null
        ? _patch(message)
        : message,
  );

  ByteData _patch(ByteData message) {
    final codec = SystemChannels.platform_views.codec;
    final call = codec.decodeMethodCall(message);
    final args = call.arguments;
    if (call.method != 'create' ||
        args is! Map ||
        !_viewTypes.contains(args['viewType'])) {
      return message;
    }
    return codec.encodeMethodCall(
      MethodCall(call.method, {
        ...args,
        'gestureBlockingPolicy':
            UiKitViewGestureBlockingPolicy.doNotBlockGesture.name,
      }),
    );
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _inner.setMessageHandler(channel, handler);

  @override
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);
}
