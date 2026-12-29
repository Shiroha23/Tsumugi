import 'dart:async';
import 'dart:convert';

import '../../core/engine/script/host/tsumugi_api.dart';
import '../../core/engine/script/isolate_script_runtime.dart';
import '../../core/engine/script/script_runtime.dart';
import '../../core/network/source_http_client.dart';
import '../../core/storage/source_storage.dart';
import '../model/app/app_data.dart' show normalizeAppDataResult;
import '../model/app_structure.dart';
import '../model/common.dart';
import '../model/content.dart';
import '../model/manifest.dart';
import '../source.dart';
import '../source_call.dart';
import 'script_host.dart';
import 'script_ui.dart';
import '../../core/text/app_text.dart';

export 'script_host.dart' show ScriptHostLimits;
export 'script_ui.dart';

/// `engine: "script"` 的 [Source] 实现（docs/source-spec.md §4）。
///
/// 脚本在独立 worker isolate 中的 QuickJS 沙箱里执行（[IsolateScriptRuntime]）；
/// `tsumugi.http / storage / cookies / login / ui / log` 在主 isolate 执行（[ScriptHost]），
/// `crypto / html` 在 worker 内同步执行。入口调用串行执行。
///
/// 结果用 `lib/sources/model/` 的模型解析，`content` 按清单 `type` 分派。
/// 结果中的相对地址（封面、图片、流、字幕）基于 `baseUrl` 解析为绝对地址，
/// 清单 `headers` 合并到 `coverHeaders` 与图片 / 流的 `headers`（结果中的同名项优先）。
/// 不再使用时调用 [dispose]（同时关闭 [http]）。
///
/// 界面层调用控制（#65，[SourceCallTicket]）：在票据 zone 中发起的入口调用可被取消；
/// `ui.openWebView` 进行中时 [waitingForUser] 为 true。
/// worker 长时间无响应后该源暂时停用（#29），期间的调用以 [SourceSuspendedException] 失败。
class ScriptSource implements Source, UserWaitReporting {
  ScriptSource._(this.manifest, this._host, this._runtime, this._waits);

  /// 创建并加载脚本源。清单不合法、脚本缺失或加载失败时抛出
  /// [SourceErrorCode.parse] 的 [SourceException]。
  ///
  /// [settings] 为用户设置值，未设置的键取清单中的默认值。
  static Future<ScriptSource> create({
    required SourceManifest manifest,
    required SourceHttpClient http,
    required SourceStorage storage,
    ScriptUi ui = const UnavailableScriptUi(),
    Map<String, Object?> settings = const {},
    void Function(String message)? log,
    ScriptLimits limits = const ScriptLimits(),
    ScriptHostLimits hostLimits = const ScriptHostLimits(),
    Duration hangGrace = const Duration(seconds: 5),
  }) async {
    if (manifest.engine != SourceEngine.script) {
      throw const SourceException(
        SourceErrorCode.unsupported,
        AppText(AppTextId.errNotScript),
      );
    }
    final errors = manifest.validate();
    if (errors.isNotEmpty) {
      throw SourceException(SourceErrorCode.parse, errors.join('; '));
    }
    final script = manifest.script!;
    if (_looksLikePath(script)) {
      throw const SourceException(
        SourceErrorCode.unsupported,
        AppText(AppTextId.errScriptPath),
      );
    }

    final logger = log ?? (_) {};
    final host = ScriptHost(
      manifest: manifest,
      http: http,
      storage: storage,
      ui: ui,
      log: logger,
      limits: hostLimits,
    );
    final waits = _UserWaits();
    final functions = <String, HostFunction>{
      for (final MapEntry(key: path, value: fn) in host.functions.entries)
        path: interactiveHostPaths.contains(path) ? waits.track(fn) : fn,
    };
    final runtime = IsolateScriptRuntime(
      host: functions,
      notifications: notificationPaths,
      interactive: interactiveHostPaths,
      workerHost: tsumugiWorkerHost,
      workerHostConfig: {'baseUrl': manifest.baseUrl},
      prelude: buildTsumugiPrelude({
        'id': manifest.id,
        'baseUrl': manifest.baseUrl,
        'settings': {
          for (final s in manifest.settings)
            s.key: _jsonSafe(settings[s.key] ?? s.defaultValue),
        },
      }),
      limits: limits,
      hangGrace: hangGrace,
      // 无响应记录按源保存在进程级的表里：反复新建实例同样受冷却与数量上限约束。
      hangKey: 'script:${manifest.id}',
      log: (m) => logger('[${manifest.id}] $m'),
    );
    final source = ScriptSource._(manifest, host, runtime, waits);
    try {
      await runtime.load(script, name: '${manifest.id}.js');
    } on ScriptException catch (e) {
      // 先按运行时状态映射（停用 / 无响应），再释放。
      final suspended = source._mapScriptException(e);
      source.dispose();
      if (suspended is SourceSuspendedException) throw suspended;
      // 保留引擎 / 脚本给出的错误码（如模块初始化超限 → E_LIMIT），其余为 E_PARSE。
      final mapped = _toSourceException(e);
      throw SourceException(
        mapped.code,
        AppText(AppTextId.errScriptLoad, [mapped.message]),
        mapped.status,
      );
    } on Object catch (e) {
      source.dispose();
      throw SourceException(
        SourceErrorCode.parse,
        AppText(AppTextId.errScriptLoad, [e]),
      );
    }
    return source;
  }

  @override
  final SourceManifest manifest;
  final ScriptHost _host;
  final IsolateScriptRuntime _runtime;
  final _UserWaits _waits;
  Future<void> _tail = Future.value();
  bool _disposed = false;

  SourceHttpClient get http => _host.http;

  /// worker 被重建的次数（诊断与测试用）。
  int get workerRestarts => _runtime.restarts;

  /// 是否因 worker 长时间无响应而暂时停用（#29）。
  bool get suspended => _runtime.suspended;

  @override
  bool get waitingForUser => _waits.waiting;

  @override
  Stream<bool> get waitingForUserChanges => _waits.changes;

  Uri get _base => http.config.baseUrl;

  @override
  Future<PageResult<SearchItem>> search(String keyword, int page) => _run(
    'search',
    [keyword, page],
    (v) => PageResult.fromJson(_map(v), (j) => SearchItem.fromJson(_item(j))),
  );

  @override
  Future<List<ExploreCategory>> explore() => _run('explore', const [], (v) {
    if (v is! List) {
      throw AppTextFormatException(const AppText(AppTextId.errExploreReturn));
    }
    return [
      for (final c in v)
        ExploreCategory.fromJson({
          ..._map(c),
          if (_map(c)['id'] case final num id) 'id': '$id',
        }),
    ];
  });

  @override
  Future<PageResult<SearchItem>> exploreList(String categoryId, int page) =>
      _run(
        'exploreList',
        [categoryId, page],
        (v) =>
            PageResult.fromJson(_map(v), (j) => SearchItem.fromJson(_item(j))),
      );

  @override
  Future<AppDataResult> appData(AppDataRequest raw) async {
    final request = raw.sanitized(log: _host.log);
    final app = cachedAppStructure(manifest).structure;
    final rule = request.rule;
    if (app == null || rule is! ScriptAppDataRule) {
      throw const SourceException(SourceErrorCode.unsupported);
    }
    return _run(
      'appData',
      [
        rule.key,
        {
          'params': Map.of(request.params),
          'filters': Map.of(request.filters),
          'page': request.page,
        },
      ],
      (value) => normalizeAppDataResult(
        value,
        request,
        app,
        baseUrl: _base,
        headers: manifest.headers,
        log: _host.log,
      ),
    );
  }

  @override
  Future<Detail> detail(String id) => _run(
    'detail',
    [id],
    (v) => Detail.fromAppJson(
      _detail(_map(v)),
      cachedAppStructure(manifest).structure,
      log: _host.log,
    ),
  );

  @override
  Future<MediaContent> content(String unitId) => _run('content', [
    unitId,
  ], (v) => MediaContent.fromJson(manifest.type, _content(_map(v))));

  /// 调用任意导出（测试与规则调试用），错误同样映射为 [SourceException]。
  Future<Object?> debugCall(String export, [List<Object?> args = const []]) =>
      _run(export, args, (v) => v);

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _runtime.dispose();
    _waits.close();
    http.close();
  }

  // ---------------------------------------------------------------------------

  /// 串行执行入口调用，每次调用一个 [ScriptCallScope]（请求计数、取消）。
  Future<T> _run<T>(
    String export,
    List<Object?> args,
    T Function(Object? value) convert,
  ) {
    // 票据取自发起调用时的 zone（排队期间 zone 不变，但在这里读取最明确）。
    final ticket = SourceCallTicket.current;
    final result = _tail.then((_) async {
      if (_disposed) {
        throw const SourceException(
          SourceErrorCode.unsupported,
          AppText(AppTextId.errSourceReleased),
        );
      }
      // 排队期间已被取消（如界面超时）：不再执行，队列继续往下走。
      if (ticket != null && ticket.cancelled) {
        throw const SourceCallCancelledException();
      }
      final scope = _host.begin();
      final waitCall = _waits.beginCall(ticket);
      // 入口调用串行执行：注册期间运行时进行中的调用就是这一次。
      final unregister = ticket?.onCancel(_runtime.cancelCurrent);
      final Object? value;
      try {
        value = await _runtime.call(export, args);
      } on ScriptException catch (e) {
        throw _mapScriptException(e);
      } on StateError catch (e) {
        throw SourceException(SourceErrorCode.parse, e.message);
      } finally {
        unregister?.call();
        // 调用结束（含取消 / 超限）即不再算“等待用户”，即使验证页仍开着。
        _waits.endCall(waitCall);
        scope.close();
      }
      try {
        return convert(value);
      } on SourceException {
        rethrow;
      } on Object catch (e) {
        throw SourceException(
          SourceErrorCode.parse,
          AppText(AppTextId.errExportReturn, [export, e]),
        );
      }
    });
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Exception _mapScriptException(ScriptException e) {
    switch (e.code) {
      case ScriptException.cancelled:
        return const SourceCallCancelledException();
      case ScriptException.suspended:
        return SourceSuspendedException(
          manifest.name,
          processWide: _runtime.suspension == ScriptSuspension.process,
        );
      // 本源的 worker 被看门狗放弃（此后进入停用）：同样提示暂时停用。
      // 全进程原因导致的停用不归咎于本源，这里按普通 E_LIMIT 处理。
      case ScriptException.limit
          when _runtime.suspension == ScriptSuspension.source:
        return SourceSuspendedException(manifest.name);
    }
    return _toSourceException(e);
  }

  static SourceException _toSourceException(ScriptException e) {
    final code = e.code == null ? null : SourceErrorCode.fromWire(e.code!);
    // 未捕获的普通 JS 异常、未知错误码：视为脚本未能解析出结果。
    return SourceException(
      code ?? SourceErrorCode.parse,
      code == null && e.code != null
          ? '${e.code}: ${e.message}'
          : e.message == undeclaredLoginKeyMessage
          ? const AppText(AppTextId.errUndeclaredLoginKey)
          : e.message,
      code == SourceErrorCode.http ? e.status : null,
    );
  }

  // --- 结果规范化 -------------------------------------------------------------

  static Map<String, dynamic> _map(Object? v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return v.cast<String, dynamic>();
    throw AppTextFormatException(
      AppText(AppTextId.errReturnObject, [v.runtimeType]),
    );
  }

  Map<String, dynamic> _item(Object? j) {
    final m = Map<String, dynamic>.of(_map(j));
    if (m['cover'] case final String cover) {
      m['cover'] = _abs(cover);
      m['coverHeaders'] = _mergeHeaders(m['coverHeaders']);
    }
    return m;
  }

  Map<String, dynamic> _detail(Map<String, dynamic> j) {
    final m = Map<String, dynamic>.of(j);
    if (m['cover'] case final String cover) m['cover'] = _abs(cover);
    m['units'] ??= const [];
    return m;
  }

  Map<String, dynamic> _content(Map<String, dynamic> j) {
    final m = Map<String, dynamic>.of(j);
    Object? refs(Object? list, {bool headers = true}) => list is List
        ? [
            for (final r in list)
              switch (r) {
                String() => {
                  'url': _abs(r),
                  if (headers) 'headers': _mergeHeaders(null),
                },
                Map() => {
                  ...r.cast<String, dynamic>(),
                  if (r['url'] case final String u) 'url': _abs(u),
                  if (headers) 'headers': _mergeHeaders(r['headers']),
                },
                // 非法元素不能被静默丢弃（source-spec §4.1：不符合结构 → E_PARSE）。
                _ => throw AppTextFormatException(
                  AppText(AppTextId.errInvalidEntry, [jsonEncode(r)]),
                ),
              },
          ]
        : list;
    switch (manifest.type) {
      case MediaType.comic:
        m['images'] = refs(m['images']);
      case MediaType.video:
        m['streams'] = refs(m['streams']);
        m['subtitles'] = refs(m['subtitles'], headers: false);
      case MediaType.music:
        m['streams'] = refs(m['streams']);
      case MediaType.novel:
    }
    m.removeWhere((_, v) => v == null);
    return m;
  }

  String _abs(String url) {
    final u = Uri.tryParse(url.trim());
    return u == null ? url : _base.resolveUri(u).toString();
  }

  Map<String, String>? _mergeHeaders(Object? own) {
    final merged = <String, String>{
      ...manifest.headers,
      if (own is Map)
        for (final e in own.entries)
          if (e.value != null) '${e.key}': '${e.value}',
    };
    return merged.isEmpty ? null : merged;
  }

  static bool _looksLikePath(String script) {
    final s = script.trim();
    return !s.contains('\n') &&
        s.endsWith('.js') &&
        !s.contains(' ') &&
        !s.contains('(');
  }

  static Object? _jsonSafe(Object? v) => switch (v) {
    null || bool() || num() || String() => v,
    final List l => [for (final e in l) _jsonSafe(e)],
    final Map m => {for (final e in m.entries) '${e.key}': _jsonSafe(e.value)},
    _ => '$v',
  };
}

/// 进行中的入口调用里，交互式宿主调用（`ui.openWebView`）的计数。
///
/// 只统计当前调用发起的：调用结束（含取消、超限）后即使验证页仍开着也不再算等待，
/// 迟到的结束通知按调用编号忽略。
class _UserWaits {
  final _controller = StreamController<bool>.broadcast(sync: true);
  int _seq = 0;
  int? _call;
  SourceCallTicket? _ticket;
  int _depth = 0;

  bool get waiting => _depth > 0;
  Stream<bool> get changes => _controller.stream;

  int beginCall(SourceCallTicket? ticket) {
    _call = ++_seq;
    _ticket = ticket;
    _set(0);
    return _seq;
  }

  void endCall(int call) {
    if (_call != call) return;
    _call = null;
    _ticket = null;
    _set(0);
  }

  HostFunction track(HostFunction fn) => (args) async {
    final call = _call;
    if (call != null) {
      _ticket?.markAwaitedUser();
      _set(_depth + 1);
    }
    try {
      return await fn(args);
    } finally {
      if (call != null && call == _call) _set(_depth - 1);
    }
  };

  void _set(int depth) {
    final was = waiting;
    _depth = depth < 0 ? 0 : depth;
    if (waiting != was && !_controller.isClosed) _controller.add(waiting);
  }

  void close() => unawaited(_controller.close());
}
