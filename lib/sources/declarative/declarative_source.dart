import 'dart:convert';

import '../../core/engine/declarative/declarative_engine.dart';
import '../../core/engine/declarative/fetcher.dart';
import '../../core/engine/declarative/rules.dart';
import '../../core/engine/expression/expression_engine.dart';
import '../../core/engine/expression/js_evaluator.dart';
import '../../core/engine/script/isolate_script_runtime.dart';
import '../../core/engine/script/script_runtime.dart';
import '../../core/network/host_policy.dart';
import '../../core/network/source_session.dart';
import '../model/app/app_data.dart' show normalizeAppDataResult;
import '../model/app_structure.dart';
import '../model/common.dart';
import '../model/content.dart';
import '../model/manifest.dart';
import '../source.dart';
import '../source_call.dart';
import '../../core/text/app_text.dart';

/// `engine: "declarative"` 的 [Source] 实现：把 [DeclarativeEngine] 产出的 JSON
/// 转成 `lib/sources/model/` 中的模型，并把引擎错误映射为 [SourceException]。
///
/// 规则中用到 `js:` 时，所有片段在同一个 [ScriptRuntime] 沙箱中执行
/// （由 [scriptRuntimeFactory] 创建，首次用到时才加载）。不再使用时调用 [dispose]。
class DeclarativeSource implements Source {
  DeclarativeSource._(this.manifest, this._engine, this._js, this._log);

  /// 创建声明式源。清单不合法或规则结构错误时抛出
  /// [SourceErrorCode.parse] 的 [SourceException]。
  ///
  /// [settings] 为用户设置值，未设置的键取清单中的默认值。
  factory DeclarativeSource({
    required SourceManifest manifest,
    required Fetcher fetcher,
    SourceSession? session,
    ScriptRuntimeFactory? scriptRuntimeFactory,
    Map<String, Object?> settings = const {},
    DebugLog? log,
  }) {
    if (manifest.engine != SourceEngine.declarative) {
      throw const SourceException(
        SourceErrorCode.unsupported,
        AppText(AppTextId.errNotDeclarative),
      );
    }
    final errors = manifest.validate();
    if (errors.isNotEmpty) {
      throw SourceException(SourceErrorCode.parse, errors.join('; '));
    }

    final app = cachedAppStructure(manifest).structure;
    final DeclarativeRules rules;
    try {
      rules = DeclarativeRules.fromJson(
        manifest.rules!,
        includeDetailLinks: app != null,
      );
    } on FormatException catch (e) {
      throw SourceException(
        SourceErrorCode.parse,
        AppTextFormatException.of(e),
      );
    }

    final logger = log ?? (_) {};
    final probe = ExpressionEngine(log: logger);
    final snippets = {
      for (final source in [...rules.expressions, ..._appExpressions(app)])
        ...?probe.parse(source)?.jsSnippets,
    };
    final js = snippets.isEmpty || scriptRuntimeFactory == null
        ? null
        : ScriptJsEvaluator(scriptRuntimeFactory, snippets);
    if (snippets.isNotEmpty && js == null) {
      logger('规则包含 js: 步骤，但未提供脚本运行时，这些步骤将求值为空');
    }

    final baseUrl = Uri.parse(manifest.baseUrl);
    final engine = DeclarativeEngine(
      baseUrl: baseUrl,
      mediaType: manifest.type.name,
      rules: rules,
      fetcher: fetcher,
      expressions: ExpressionEngine(js: js, log: logger),
      headers: manifest.headers,
      readLoginValues: session == null || manifest.loginStorageKeys.isEmpty
          ? null
          : () async {
              await session.ready;
              return {
                for (final key in manifest.loginStorageKeys)
                  key: ?session.loginValues[key],
              };
            },
      settings: {
        for (final s in manifest.settings)
          // 字符串原样代入，其他值（布尔、数字、未知类型的 default）代入 JSON 编码（source-spec §1.1）。
          if ((settings[s.key] ?? s.defaultValue) case final v?)
            s.key: v is String ? v : jsonEncode(v),
      },
      hostPolicy: HostPolicy(
        baseUrl: baseUrl,
        allowedHosts: manifest.allowedHosts,
      ),
      log: logger,
    );
    return DeclarativeSource._(manifest, engine, js, logger);
  }

  static Iterable<String> _appExpressions(AppStructure? app) sync* {
    if (app == null) return;
    for (final page in app.pages.values) {
      for (final rule in [
        page.data,
        for (final section in page.sections) section.data,
        for (final filter in page.filters) filter.optionsFrom,
      ]) {
        if (rule is DeclarativeAppDataRule) {
          yield* AppRequestRule.fromJson(rule.json).expressions;
        }
      }
    }
  }

  @override
  final SourceManifest manifest;
  final DeclarativeEngine _engine;
  final ScriptJsEvaluator? _js;
  final DebugLog _log;

  @override
  Future<PageResult<SearchItem>> search(String keyword, int page) => _guard(
    () async => PageResult.fromJson(
      await _engine.search(keyword, page),
      SearchItem.fromJson,
    ),
  );

  @override
  Future<List<ExploreCategory>> explore() => _guard(
    () async => [
      for (final c in _engine.explore()) ExploreCategory.fromJson(c),
    ],
  );

  @override
  Future<PageResult<SearchItem>> exploreList(String categoryId, int page) =>
      _guard(
        () async => PageResult.fromJson(
          await _engine.exploreList(categoryId, page),
          SearchItem.fromJson,
        ),
      );

  @override
  Future<AppDataResult> appData(AppDataRequest raw) => _guard(() async {
    final request = raw.sanitized(log: _log);
    final app = cachedAppStructure(manifest).structure;
    final rule = request.rule;
    if (app == null || rule is! DeclarativeAppDataRule) {
      throw const SourceException(SourceErrorCode.unsupported);
    }
    final output = switch (request.output) {
      AppDataOutput.searchItems => DeclarativeAppOutput.searchItems,
      AppDataOutput.banners => DeclarativeAppOutput.banners,
      AppDataOutput.links => DeclarativeAppOutput.links,
      AppDataOutput.filterOptions => DeclarativeAppOutput.filterOptions,
    };
    final json = await _engine.appData(
      rule.json,
      output,
      params: request.params,
      filters: request.filters,
      page: request.page,
      limit: request.maxItems,
      checkCancelled: () {
        if (SourceCallTicket.current?.cancelled ?? false) {
          throw const SourceCallCancelledException();
        }
      },
    );
    return normalizeAppDataResult(
      json,
      request,
      app,
      baseUrl: _engine.baseUrl,
      headers: manifest.headers,
      log: _log,
    );
  });

  @override
  Future<Detail> detail(String id) => _guard(
    () async => Detail.fromAppJson(
      await _engine.detail(id),
      cachedAppStructure(manifest).structure,
      log: _log,
    ),
  );

  @override
  Future<MediaContent> content(String unitId) => _guard(
    () async =>
        MediaContent.fromJson(manifest.type, await _engine.content(unitId)),
  );

  /// 释放 `js:` 使用的脚本运行时。
  void dispose() => _js?.dispose();

  Future<T> _guard<T>(Future<T> Function() body) async {
    final ticket = SourceCallTicket.current;
    final T result;
    try {
      result = await body();
    } on Object catch (e) {
      // 引擎会将请求取消包装成网络错误，源层按票据恢复取消语义。
      if (ticket?.cancelled ?? false) {
        throw const SourceCallCancelledException();
      }
      if (e is ScriptException) {
        // `js:` 片段的 worker 曾长时间无响应（#29，architecture §5.5）。
        if (e.code == ScriptException.suspended) {
          throw SourceSuspendedException(
            manifest.name,
            processWide:
                e.message == IsolateScriptRuntime.processWideSuspensionMessage,
          );
        }
        throw SourceException(SourceErrorCode.parse, '$e');
      }
      if (e is DeclarativeException) {
        throw SourceException(
          SourceErrorCode.fromWire(e.code) ?? SourceErrorCode.network,
          e.message,
          e.status,
        );
      }
      if (e is SourceException || e is SourceCallCancelledException) rethrow;
      // 模型转换失败等。
      throw SourceException(
        SourceErrorCode.parse,
        e is AppTextFormatException ? e.text : '$e',
      );
    }
    if (ticket?.cancelled ?? false) {
      throw const SourceCallCancelledException();
    }
    return result;
  }
}
