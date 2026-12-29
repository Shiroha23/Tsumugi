import 'dart:async';
import 'dart:convert';

import '../../core/network/login_value.dart';
import 'webview_models.dart';
import '../../core/text/app_text.dart';

// 每个值的码元最多转义成 6 个字符（\uXXXX），键名最多 64 个 ASCII 字符，
// 每项另留 6 个字符给两对引号、冒号和逗号。对象的大括号另计 2 个字符。
const _maxJsonCharsPerKey = maxLoginValueLength * 6 + 64 + 6;
const _jsonObjectBraces = 2;

/// 校验网页返回的 JSON。错误信息不带站点返回的内容。
LocalStorageRead parseLocalStorage(Object? result, List<String> keys) {
  if (result is! String ||
      result.length > keys.length * _maxJsonCharsPerKey + _jsonObjectBraces) {
    throw const FormatException('网页存储结果类型或长度超限');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(result);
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

typedef _CaptureRequest = ({
  LiveWebView view,
  Uri? expectedUrl,
  Completer<AppText?> result,
});

/// 保留每个键最后一次读到的非空合法值，合并尚未开始的读取。
class LoginStorageCapture {
  LoginStorageCapture(this.request);

  final VerificationRequest request;
  final _values = <String, String>{};
  bool _reading = false;
  _CaptureRequest? _pending;

  Map<String, String> get values => Map.unmodifiable(_values);

  Future<AppText?> capture(LiveWebView view, {Uri? expectedUrl}) {
    if (request.loginStorageKeys.isEmpty) return Future.value();
    final result = Completer<AppText?>();
    final next = (view: view, expectedUrl: expectedUrl, result: result);
    if (_reading) {
      _pending?.result.complete();
      _pending = next;
    } else {
      unawaited(_drain(next));
    }
    return result.future;
  }

  Future<void> _drain(_CaptureRequest first) async {
    _reading = true;
    _CaptureRequest? next = first;
    while (next != null) {
      next.result.complete(await _capture(next.view, next.expectedUrl));
      next = _pending;
      _pending = null;
    }
    _reading = false;
  }

  Future<AppText?> _capture(LiveWebView view, Uri? expectedUrl) async {
    try {
      final result = await _read(view, expectedUrl);
      if (result == null) return const AppText(AppTextId.errStorageUrlChanged);
      final invalid = {...result.invalidKeys};
      for (final MapEntry(:key, :value) in result.values.entries) {
        if (value == null || value.isEmpty) continue;
        if (!isValidLoginValue(value)) {
          invalid.add(key);
        } else {
          _values[key] = value;
        }
      }
      return invalid.isEmpty
          ? null
          : AppText(AppTextId.errStorageInvalid, [invalid.toList()]);
    } on Object {
      return const AppText(AppTextId.errStorageReadFailed);
    }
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
