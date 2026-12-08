import 'dart:async';
import 'dart:convert';
import 'dart:io';

abstract interface class PendingOriginStore {
  Future<Set<String>> read();
  Future<void> record(String origin);
  Future<void> remove(Set<String> origins);
}

/// 只保存待清理的 HTTP / HTTPS origin。串行化读改写以免导航事件覆盖彼此的记录。
class FilePendingOriginStore implements PendingOriginStore {
  FilePendingOriginStore(this._file, {required this.log});

  static const maxOrigins = 512;
  static const maxOriginLength = 2048;
  // 每条只含 ASCII origin、两侧引号和一个逗号，外加数组的方括号。
  static const _maxFileBytes = maxOrigins * (maxOriginLength + 3) + 2;

  final Future<File> Function() _file;
  final void Function(String) log;
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function(File) operation) {
    final next = _tail.then((_) async => operation(await _file()));
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  @override
  Future<Set<String>> read() => _serial(_read);

  @override
  Future<void> record(String origin) => _serial((file) async {
    if (!_valid(origin)) throw const FormatException('网页存储 origin 无效');
    final origins = await _read(file);
    origins
      ..remove(origin)
      ..add(origin);
    _trim(origins);
    await _write(file, origins);
  });

  @override
  Future<void> remove(Set<String> origins) => _serial((file) async {
    final current = await _read(file);
    if (current.any(origins.contains)) {
      await _write(file, current..removeAll(origins));
    }
  });

  Future<Set<String>> _read(File file) async {
    if (!await file.exists()) return {};
    final input = await file.open();
    final List<int> bytes;
    try {
      bytes = await input.read(_maxFileBytes + 1);
    } finally {
      await input.close();
    }
    final Set<String> origins;
    try {
      if (bytes.length > _maxFileBytes) {
        throw const FormatException('网页存储 origin 记录超限');
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! List || decoded.any((v) => v is! String || !_valid(v))) {
        throw const FormatException('网页存储 origin 记录无效');
      }
      origins = decoded.cast<String>().toSet();
    } on FormatException {
      log('网页存储 origin 记录损坏，按空重建');
      await _write(file, {});
      return {};
    }
    if (_trim(origins)) await _write(file, origins);
    return origins;
  }

  bool _trim(Set<String> origins) {
    final excess = origins.length - maxOrigins;
    if (excess <= 0) return false;
    origins.removeAll(origins.take(excess).toList());
    log('网页存储 origin 记录超限，丢弃最旧的 $excess 条');
    return true;
  }

  static bool _valid(String origin) {
    if (origin.length > maxOriginLength) return false;
    final uri = Uri.tryParse(origin);
    return _webOrigin(uri) == origin;
  }

  static Future<void> _write(File file, Set<String> origins) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(origins.toList()), flush: true);
    await tmp.rename(file.path);
  }
}

String? _webOrigin(Uri? url) =>
    url != null &&
        url.host.isNotEmpty &&
        (url.isScheme('http') || url.isScheme('https'))
    ? url.origin
    : null;

/// 页面内的导航拦截和加载事件共用同一次记录写入。
class MainFrameOrigins {
  MainFrameOrigins(this._store);

  final PendingOriginStore _store;
  final _records = <String, Future<void>>{};

  Iterable<String> get visited => _records.keys;

  Future<void> record(Uri? url) async {
    if (_webOrigin(url) case final origin?) {
      await _records.putIfAbsent(origin, () => _store.record(origin));
    }
  }

  Future<bool> allowNavigation(Uri? url, bool Function() canNavigate) async {
    if (!canNavigate()) return false;
    await record(url);
    // 写入时页面可能已经关闭。
    return canNavigate();
  }
}
