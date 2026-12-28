import '../../network/host_policy.dart';
import '../expression/expression_engine.dart';
import 'fetcher.dart';
import 'rules.dart';
import 'template.dart';
import '../../../core/text/app_text.dart';

/// 声明式引擎的失败。[code] 取自 source-spec §6。
class DeclarativeException implements Exception {
  const DeclarativeException(this.code, [this.message, this.status]);

  static const network = 'E_NETWORK';
  static const http = 'E_HTTP';
  static const hostNotAllowed = 'E_HOST_NOT_ALLOWED';
  static const parse = 'E_PARSE';
  static const unsupported = 'E_UNSUPPORTED';

  final String code;

  /// 外部给出的文字，或待翻译的 `AppText`。
  final Object? message;
  final int? status;

  @override
  String toString() =>
      'DeclarativeException($code${status != null ? ' $status' : ''}'
      '${message != null ? ': $message' : ''})';
}

/// 声明式规则执行器（source-spec §3）。
///
/// 产出与 source-spec §2 同构的 JSON 值（`Map<String, Object?>`），由
/// `lib/sources/` 中的适配层转换为模型类型——`core` 不依赖 `sources`。
///
/// - 请求 URL 先做模板替换（§3.2），再基于 `baseUrl` 解析；不在白名单内的主机
///   直接拒绝（`E_HOST_NOT_ALLOWED`），网络层还会再检查一次。
/// - 结果中的 URL 字段（`cover`、图片、流）同样基于 `baseUrl` 解析为绝对地址；
///   `id` 类字段（条目 id、unit id、`nextPageId`）保持原样，留给下一次请求解析。
/// - 源的默认 headers 会附在封面、图片和流上（§5），供加载器 / 播放器使用。
class DeclarativeEngine {
  DeclarativeEngine({
    required this.baseUrl,
    required this.mediaType,
    required this.rules,
    required this.fetcher,
    ExpressionEngine? expressions,
    this.headers = const {},
    this.readLoginValues,
    this.settings = const {},
    HostPolicy? hostPolicy,
    DebugLog? log,
  }) : _log = log ?? _noLog,
       _hosts = hostPolicy ?? HostPolicy(baseUrl: baseUrl),
       expressions = expressions ?? ExpressionEngine(log: log);

  /// 清单中的 `baseUrl`。
  final Uri baseUrl;

  /// `comic` / `novel` / `video` / `music`，决定 `content` 的形状。
  final String mediaType;
  final DeclarativeRules rules;
  final Fetcher fetcher;
  final ExpressionEngine expressions;

  /// 源的默认请求 headers。
  final Map<String, String> headers;

  /// 用户设置（已合并默认值），对应模板变量 `{{setting.<key>}}`。
  final Map<String, String> settings;

  final HostPolicy _hosts;
  final DebugLog _log;

  static const _searchFields = {'id', 'title', 'cover', 'subtitle', 'tags'};
  static const _detailFields = {
    'title',
    'cover',
    'author',
    'description',
    'tags',
    'status',
    'updatedAt',
  };
  static const _unitFields = {'id', 'title', 'updatedAt'};
  static const _contentFields = {
    'comic': {'images'},
    'novel': {'text', 'nextPageId'},
    'video': {'streams', 'subtitles'},
    'music': {'streams', 'lyrics'},
  };

  Future<Map<String, Object?>> search(String keyword, int page) {
    final rule = rules.search ?? _unsupported('search');
    return _list(rule, {
      'keyword': Uri.encodeComponent(keyword),
      'page': '$page',
    });
  }

  /// 发现页分类；分类 id 为其在 `rules.explore` 中的下标。
  List<Map<String, Object?>> explore() {
    if (rules.explore.isEmpty) _unsupported('explore');
    return [
      for (final (i, e) in rules.explore.indexed) {'id': '$i', 'name': e.name},
    ];
  }

  Future<Map<String, Object?>> exploreList(String categoryId, int page) {
    final i = int.tryParse(categoryId);
    if (i == null || i < 0 || i >= rules.explore.length) {
      throw DeclarativeException(
        DeclarativeException.unsupported,
        AppText(AppTextId.errUnknownCategory, [categoryId]),
      );
    }
    return _list(rules.explore[i], {'page': '$page'});
  }

  Future<Object> appData(
    Map<String, Object?> json,
    DeclarativeAppOutput output, {
    required Map<String, String> params,
    required Map<String, String> filters,
    required int page,
    int? limit,
    void Function()? checkCancelled,
  }) async {
    final rule = AppRequestRule.fromJson(json);
    final doc = await _fetch(
      rule.request,
      {'page': '$page'},
      params: params,
      filters: filters,
    );
    final items = await _appItems(
      rule.items,
      output,
      doc,
      'app.data',
      throwOnFailure: true,
      limit: limit,
      checkCancelled: checkCancelled,
    );
    if (output == DeclarativeAppOutput.filterOptions) return items;
    return {
      'items': items,
      'hasMore': await expressions.truthy(rule.hasMore, doc),
    };
  }

  Future<List<Map<String, Object?>>> _appItems(
    AppListRule rule,
    DeclarativeAppOutput output,
    SourceDocument doc,
    String where, {
    bool throwOnFailure = false,
    int? limit,
    void Function()? checkCancelled,
  }) async {
    final known = switch (output) {
      DeclarativeAppOutput.searchItems => _searchFields,
      DeclarativeAppOutput.banners => const {'image', 'title', 'subtitle'},
      DeclarativeAppOutput.links => const {'title'},
      DeclarativeAppOutput.filterOptions => const {'name', 'value'},
    };
    final requiredFields = switch (output) {
      DeclarativeAppOutput.searchItems => const <String>[],
      DeclarativeAppOutput.banners => const ['image'],
      DeclarativeAppOutput.links => const ['title', 'link'],
      DeclarativeAppOutput.filterOptions => const ['name', 'value'],
    };
    _warnUnknown('$where.fields', rule.fields.keys, known);
    final e = expressions;
    final f = rule.fields;
    final items = <Map<String, Object?>>[];
    for (final node in await e.nodes(
      rule.list,
      doc,
      throwOnFailure: throwOnFailure,
    )) {
      // 字段可能含 js: 片段：够数即停，被放弃的调用不再继续求值（§9.6）。
      // 规范化还可能再丢弃个别条目，所以结果可能少于上限。
      if (limit != null && items.length >= limit) break;
      checkCancelled?.call();
      final item = switch (output) {
        DeclarativeAppOutput.searchItems => await _searchItem(f, node, where),
        DeclarativeAppOutput.banners => <String, Object?>{
          'image': ?await e.string(f['image'], node),
          'title': ?await e.string(f['title'], node),
          'subtitle': ?await e.string(f['subtitle'], node),
        },
        DeclarativeAppOutput.links => <String, Object?>{
          'title': ?await e.string(f['title'], node),
        },
        DeclarativeAppOutput.filterOptions => <String, Object?>{
          'name': ?await e.string(f['name'], node),
          'value': ?switch (await e.appField(f['value'], node)) {
            final String value => value,
            final value => ExpressionEngine.stringify(value),
          },
        },
      };
      if (item == null) continue;
      if (output != DeclarativeAppOutput.filterOptions && rule.link != null) {
        item['link'] = await _appLink(rule.link!, node);
      }
      if (!requiredFields.every(item.containsKey)) {
        _log('$where: 跳过缺少必需字段的条目');
        continue;
      }
      items.add(item);
    }
    return items;
  }

  Future<Map<String, Object?>> _appLink(AppLinkRule rule, Object node) async =>
      {
        'page': ?rule.page,
        for (final MapEntry(:key, :value) in rule.fields.entries)
          key: ?await expressions.string(value, node),
        if (rule.params case final params?)
          'params': {
            for (final MapEntry(:key, :value) in params.entries)
              key: ?await expressions.appField(value, node),
          },
      };

  Future<Map<String, Object?>> detail(String id) async {
    final rule = rules.detail ?? _unsupported('detail');
    final doc = await _fetch(rule.request, {'id': id});
    _warnUnknown('detail.fields', rule.fields.keys, _detailFields);
    final f = rule.fields;
    final e = expressions;

    final title = await e.string(f['title'], doc);
    if (title == null) _log('detail($id): title 为空');
    final cover = _url(await e.string(f['cover'], doc));

    final units = <Map<String, Object?>>[];
    if (rule.units case final u?) {
      _warnUnknown('detail.units.fields', u.fields.keys, _unitFields);
      final nodes = await e.nodes(u.list, doc);
      for (final node in u.reverse ? nodes.reversed : nodes) {
        final unitId = await e.string(u.fields['id'], node);
        if (unitId == null) {
          _log('detail($id): 跳过缺少 id 的 unit');
          continue;
        }
        units.add({
          'id': unitId,
          'title': await e.string(u.fields['title'], node) ?? '',
          'index': units.length,
          'updatedAt': ?await e.string(u.fields['updatedAt'], node),
        });
      }
    }

    return {
      'id': id,
      'title': title ?? '',
      'cover': ?cover,
      'author': ?await e.string(f['author'], doc),
      'description': ?await e.string(f['description'], doc),
      'tags': await e.strings(f['tags'], doc),
      'status': ?await e.string(f['status'], doc),
      'updatedAt': ?await e.string(f['updatedAt'], doc),
      'units': units,
      if (rule.links case final links?)
        'links': await _appItems(
          links,
          DeclarativeAppOutput.links,
          doc,
          'detail.links',
          limit: 20,
        ),
    };
  }

  Future<Map<String, Object?>> content(String unitId) async {
    final rule = rules.content ?? _unsupported('content');
    final known = _contentFields[mediaType];
    if (known == null) {
      throw DeclarativeException(
        DeclarativeException.unsupported,
        AppText(AppTextId.errUnknownMediaType, [mediaType]),
      );
    }
    final doc = await _fetch(rule.request, {'unitId': unitId});
    _warnUnknown('content', [
      ...rule.fields.keys,
      if (rule.subtitles != null) 'subtitles',
    ], known);
    final f = rule.fields;
    final e = expressions;

    switch (mediaType) {
      case 'comic':
        return {
          'images': [
            for (final s in await e.strings(f['images'], doc))
              if (_url(s) case final url?)
                {'url': url, 'headers': ?_mediaHeaders},
          ],
        };
      case 'novel':
        return {
          'text': (await e.strings(f['text'], doc)).join('\n'),
          'nextPageId': ?await e.string(f['nextPageId'], doc),
        };
      case 'video':
        return {
          'streams': _streams(await e.strings(f['streams'], doc)),
          if (rule.subtitles case final s?)
            'subtitles': await _subtitles(s, doc),
        };
      default: // music
        final lyrics = await e.string(f['lyrics'], doc);
        return {
          'streams': [
            for (final s in _streams(await e.strings(f['streams'], doc)))
              {...s}..remove('type'),
          ],
          if (lyrics != null)
            'lyrics': {
              'format': _lrcLine.hasMatch(lyrics) ? 'lrc' : 'text',
              'content': lyrics,
            },
        };
    }
  }

  static final _lrcLine = RegExp(r'^\[\d{1,3}:\d{2}', multiLine: true);

  List<Map<String, Object?>> _streams(List<String> urls) => [
    for (final s in urls)
      if (_url(s) case final url?)
        {'url': url, 'type': _streamType(url), 'headers': ?_mediaHeaders},
  ];

  static const _subtitleFields = {'url', 'lang', 'format'};

  /// `content.subtitles`（§3.1「视频外挂字幕」）：非法条目丢弃并记录日志，不影响其他条目。
  Future<List<Map<String, Object?>>> _subtitles(
    SubtitlesRule rule,
    SourceDocument doc,
  ) async {
    final e = expressions;
    final out = <Map<String, Object?>>[];
    void add(String? ref, {String? lang, String? format}) {
      final url = ref == null ? null : resolveUrl(baseUrl, ref);
      if (url == null || (url.scheme != 'http' && url.scheme != 'https')) {
        _log('content.subtitles: 跳过无效的地址 ${ref ?? '(空)'}');
        return;
      }
      final String? fmt;
      if (format == null) {
        fmt = _subtitleFormat(url.path);
      } else {
        fmt = _subtitleFormats[format.trim().toLowerCase()];
        if (fmt == null) {
          _log('content.subtitles: 跳过 format 无效的条目 `$format`');
          return;
        }
      }
      out.add({
        'url': url.toString(),
        'lang': ?lang,
        'format': ?fmt,
        'charset': ?rule.charset,
      });
    }

    if (rule.urls case final urls?) {
      for (final s in await e.strings(urls, doc)) {
        add(s);
      }
      return out;
    }
    _warnUnknown('content.subtitles.fields', rule.fields.keys, _subtitleFields);
    final f = rule.fields;
    for (final node in await e.nodes(rule.list, doc)) {
      add(
        await e.string(f['url'], node),
        lang: await e.string(f['lang'], node),
        format: await e.string(f['format'], node),
      );
    }
    return out;
  }

  static const _subtitleFormats = {
    'srt': 'srt',
    'vtt': 'vtt',
    'webvtt': 'vtt',
    'ass': 'ass',
    'ssa': 'ass',
  };

  /// 按 URL 路径的扩展名推断字幕格式；推断不出时为 null（客户端按内容识别）。
  static String? _subtitleFormat(String path) {
    final p = path.toLowerCase();
    final dot = p.lastIndexOf('.');
    if (dot < 0 || dot < p.lastIndexOf('/')) return null;
    return switch (p.substring(dot + 1)) {
      'srt' => 'srt',
      'vtt' => 'vtt',
      'ass' || 'ssa' => 'ass',
      _ => null,
    };
  }

  static String _streamType(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8')) return 'hls';
    if (path.endsWith('.mpd')) return 'dash';
    if (path.endsWith('.mp4')) return 'mp4';
    return 'auto';
  }

  Map<String, String>? get _mediaHeaders => headers.isEmpty ? null : headers;

  Future<Map<String, Object?>> _list(
    ListRule rule,
    Map<String, String> vars,
  ) async {
    final doc = await _fetch(rule.request, vars);
    final where = rule.name == null ? 'search' : 'explore(${rule.name})';
    _warnUnknown('$where.fields', rule.fields.keys, _searchFields);
    final e = expressions;
    final items = [
      for (final node in await e.nodes(rule.list, doc))
        ?await _searchItem(rule.fields, node, where),
    ];
    return {'items': items, 'hasMore': await e.truthy(rule.hasMore, doc)};
  }

  Future<Map<String, Object?>?> _searchItem(
    Map<String, String> fields,
    Object node,
    String where,
  ) async {
    final e = expressions;
    final id = await e.string(fields['id'], node);
    final title = await e.string(fields['title'], node);
    if (id == null || title == null) {
      _log('$where: 跳过缺少 id 或 title 的条目');
      return null;
    }
    final cover = _url(await e.string(fields['cover'], node));
    return {
      'id': id,
      'title': title,
      'cover': ?cover,
      if (cover != null) 'coverHeaders': ?_mediaHeaders,
      'subtitle': ?await e.string(fields['subtitle'], node),
      'tags': await e.strings(fields['tags'], node),
    };
  }

  final Future<Map<String, String>> Function()? readLoginValues;

  Future<SourceDocument> _fetch(
    RequestRule rule,
    Map<String, String> vars, {
    Map<String, String> params = const {},
    Map<String, String> filters = const {},
  }) async {
    final all = {
      ...vars,
      'baseUrl': baseUrl.toString(),
      for (final MapEntry(:key, :value) in settings.entries)
        'setting.$key': value,
    };
    // 应用参数与筛选可能来自站点内容，仅加入 URL 和请求体的变量表。
    final requestVars = {
      ...all,
      for (final MapEntry(:key, :value) in params.entries)
        if (isAppTemplateKey(key)) 'param.$key': Uri.encodeComponent(value),
      for (final MapEntry(:key, :value) in filters.entries)
        if (isAppTemplateKey(key)) 'filter.$key': Uri.encodeComponent(value),
    };
    void missing(String name) => _log('模板变量 {{$name}} 未定义');
    String render(String t) =>
        renderTemplate(t, requestVars, onMissing: missing);

    final urlParam = wholeUrlParam(rule.url);
    if (urlParam != null && (params[urlParam]?.trim() ?? '').isEmpty) {
      // 地址整个来自参数而参数缺省：是规则与调用不匹配，不是网络问题。
      throw DeclarativeException(
        DeclarativeException.parse,
        AppText(AppTextId.errUrlParamEmpty, [urlParam]),
      );
    }
    final rendered = urlParam == null ? render(rule.url) : params[urlParam]!;
    final url = resolveUrl(baseUrl, rendered);
    if (url == null) {
      throw DeclarativeException(
        DeclarativeException.network,
        AppText(AppTextId.errInvalidUrl, [rendered]),
      );
    }
    if (!_hosts.isAllowed(url)) {
      throw DeclarativeException(DeclarativeException.hostNotAllowed, url.host);
    }
    final body = rule.body == null ? null : render(rule.body!);
    final loginValues = await readLoginValues?.call() ?? const {};
    final headerVars = {
      ...all,
      for (final MapEntry(:key, :value) in loginValues.entries)
        'login.$key': value,
    };
    final reqHeaders = {...headers};
    final sensitiveHeaders = <String>{};
    for (final MapEntry(:key, :value) in rule.headers.entries) {
      final name = key.toLowerCase();
      sensitiveHeaders.remove(name);
      reqHeaders.removeWhere((header, _) => header.toLowerCase() == name);
      reqHeaders[key] = renderTemplate(
        value,
        headerVars,
        onMissing: missing,
        onSubstituted: (variable) {
          if (variable.startsWith('login.')) sensitiveHeaders.add(name);
        },
      );
    }
    if (body != null &&
        !reqHeaders.keys.any((k) => k.toLowerCase() == 'content-type')) {
      final trimmed = body.trimLeft();
      reqHeaders['Content-Type'] =
          trimmed.startsWith('{') || trimmed.startsWith('[')
          ? 'application/json; charset=utf-8'
          : 'application/x-www-form-urlencoded; charset=utf-8';
    }

    final request = FetchRequest(
      url: url,
      method: rule.method,
      headers: reqHeaders,
      sensitiveHeaders: sensitiveHeaders,
      body: body,
      charset: rule.charset,
    );
    final FetchResponse response;
    try {
      response = await fetcher.fetch(request);
    } on FetchException catch (e) {
      throw DeclarativeException(e.code, e.message, e.status);
    } on DeclarativeException {
      rethrow;
    } on Object catch (e) {
      throw DeclarativeException(DeclarativeException.network, '$request: $e');
    }
    if (response.status < 200 || response.status >= 300) {
      throw DeclarativeException(
        DeclarativeException.http,
        '$request',
        response.status,
      );
    }
    return SourceDocument(response.body);
  }

  String? _url(String? ref) =>
      ref == null ? null : resolveUrl(baseUrl, ref)?.toString();

  void _warnUnknown(String where, Iterable<String> keys, Set<String> known) {
    for (final k in keys) {
      if (!known.contains(k)) _log('$where: 未知字段 `$k` 已忽略');
    }
  }

  Never _unsupported(String what) => throw DeclarativeException(
    DeclarativeException.unsupported,
    AppText(AppTextId.errRuleMissing, [what]),
  );
}

void _noLog(String _) {}
