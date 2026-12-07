import 'dart:async';
import 'dart:convert';

import '../../core/network/login_value.dart';
import 'webview_models.dart';

/// 校验网页返回的 JSON。错误信息不带站点返回的内容。
LocalStorageRead parseLocalStorage(Object? result, List<String> keys) {
  final Object? decoded;
  try {
    decoded = result is String ? jsonDecode(result) : null;
  } on FormatException {
    throw const FormatException('网页存储结果不是有效 JSON');
  }
  if (decoded is! Map<String, Object?> ||
      decoded.keys.any((key) => !keys.contains(key))) {
    throw const FormatException('网页存储结果包含意外的结构或键');
  }
  final values = <String, String?>{};
  final invalidKeys = <String>{};
  for (final MapEntry(:key, :value) in decoded.entries) {
    if (value == null || value is String) {
      values[key] = value as String?;
    } else {
      invalidKeys.add(key);
    }
  }
  return (values: values, invalidKeys: invalidKeys);
}

/// 在一个登录页内按顺序读取，保留每个键最后一次读到的非空合法值。
class LoginStorageCapture {
  LoginStorageCapture(this.request);

  final VerificationRequest request;
  final _values = <String, String>{};
  Future<void> _pending = Future.value();

  Map<String, String> get values => Map.unmodifiable(_values);

  Future<String?> capture(LiveWebView view, {Uri? expectedUrl}) {
    if (request.loginStorageKeys.isEmpty) return Future.value();
    final next = _pending.then((_) async {
      try {
        final result = await _read(view, expectedUrl);
        if (result == null) return '网页地址已变化，本次未读取登录令牌';
        final invalid = {...result.invalidKeys};
        for (final MapEntry(:key, :value) in result.values.entries) {
          if (value == null || value.isEmpty) continue;
          if (!isValidLoginValue(value)) {
            invalid.add(key);
          } else {
            _values[key] = value;
          }
        }
        final names = invalid.join('、');
        return invalid.isEmpty ? null : '网页存储值无效：$names';
      } on Object {
        return '读取网页存储失败，保留此前读到的登录令牌';
      }
    });
    _pending = next.then((_) {});
    return next;
  }

  Future<LocalStorageRead?> _read(LiveWebView view, Uri? expectedUrl) async {
    const limit = Duration(seconds: 2);
    final elapsed = Stopwatch()..start();
    Future<T> withinLimit<T>(Future<T> Function() operation) {
      final remaining = limit - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('读取网页存储超时');
      return operation().timeout(remaining);
    }

    final before = await withinLimit(view.mainFrameUrl);
    if (before == null ||
        !request.policy.isAllowed(before) ||
        (expectedUrl != null && before.origin != expectedUrl.origin)) {
      return null;
    }
    final result = await withinLimit(
      () => view.readLocalStorage(request.loginStorageKeys),
    );
    final after = await withinLimit(view.mainFrameUrl);
    if (after == null ||
        !request.policy.isAllowed(after) ||
        before.origin != after.origin) {
      return null;
    }
    return result;
  }
}
