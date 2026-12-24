import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 用系统浏览器打开应用自己的固定地址（关于页的源码仓库等）；源提供的地址不要走这里。
final openInBrowserProvider = Provider<Future<void> Function(Uri uri)>(
  (ref) => (uri) {
    assert(uri.isScheme('https'));
    return InAppBrowser.openWithSystemBrowser(url: WebUri.uri(uri));
  },
);
