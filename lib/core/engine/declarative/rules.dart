/// 声明式规则（source-spec §3.1）的类型化表示。
///
/// 只做结构校验；表达式本身的语法错误在求值时记录日志（§3.3）。
library;

import '../../encoding/text_decoding.dart';
import '../../../core/text/app_text.dart';

/// `request` 对象。
class RequestRule {
  const RequestRule({
    required this.url,
    this.method = 'GET',
    this.body,
    this.headers = const {},
    this.charset,
  });

  factory RequestRule.fromJson(Object? json, String path) {
    final map = _map(json, path);
    final method = (_optString(map, 'method', path) ?? 'GET').toUpperCase();
    if (method != 'GET' && method != 'POST') {
      throw AppTextFormatException(
        AppText(AppTextId.errRuleMethod, [path, method]),
      );
    }
    final charset = _optString(map, 'charset', path);
    if (charset != null && normalizeCharset(charset) == null) {
      throw AppTextFormatException(
        AppText(AppTextId.errRuleCharset, [path, charset]),
      );
    }
    return RequestRule(
      url: _string(map, 'url', path),
      method: method,
      body: _optString(map, 'body', path),
      headers: _stringMap(map['headers'], '$path.headers'),
      charset: charset,
    );
  }

  final String url;
  final String method;
  final String? body;
  final Map<String, String> headers;

  /// 强制按此字符集解码响应（WHATWG 标签，如 `gbk`）；null 时自动识别（§5）。
  final String? charset;
}

/// 列表页规则：search 与 explore 的每个分类。
class ListRule {
  const ListRule({
    required this.request,
    required this.list,
    required this.fields,
    this.hasMore,
    this.name,
  });

  factory ListRule.fromJson(Object? json, String path, {bool named = false}) {
    final map = _map(json, path);
    return ListRule(
      name: named ? _string(map, 'name', path) : null,
      request: RequestRule.fromJson(map['request'], '$path.request'),
      list: _string(map, 'list', path),
      fields: _stringMap(map['fields'], '$path.fields'),
      hasMore: _optString(map, 'hasMore', path),
    );
  }

  final String? name;
  final RequestRule request;
  final String list;
  final Map<String, String> fields;
  final String? hasMore;
}

/// `detail.units`。
class UnitsRule {
  const UnitsRule({
    required this.list,
    required this.fields,
    this.reverse = false,
  });

  factory UnitsRule.fromJson(Object? json, String path) {
    final map = _map(json, path);
    final reverse = map['reverse'] ?? false;
    if (reverse is! bool) {
      throw AppTextFormatException(AppText(AppTextId.errRuleReverse, [path]));
    }
    return UnitsRule(
      list: _string(map, 'list', path),
      fields: _stringMap(map['fields'], '$path.fields'),
      reverse: reverse,
    );
  }

  final String list;
  final Map<String, String> fields;
  final bool reverse;
}

/// 应用数据的产出类型（source-spec §9.4）。
enum DeclarativeAppOutput { searchItems, banners, links, filterOptions }

class AppListRule {
  const AppListRule._(this.list, this.fields, this.link);

  factory AppListRule.fromJson(Object? json, String path) {
    final map = _map(json, path);
    final fields = {..._map(map['fields'], '$path.fields')};
    final rawLink = fields.remove('link');
    return AppListRule._(
      _string(map, 'list', path),
      _stringMap(fields, '$path.fields'),
      rawLink == null
          ? null
          : AppLinkRule.fromJson(rawLink, '$path.fields.link'),
    );
  }

  final String list;
  final Map<String, String> fields;
  final AppLinkRule? link;

  Iterable<String> get expressions sync* {
    yield list;
    yield* fields.values;
    if (link case final l?) yield* l.expressions;
  }
}

class AppLinkRule {
  const AppLinkRule._(this.page, this.fields, this.params);

  factory AppLinkRule.fromJson(Object? json, String path) {
    final map = {..._map(json, path)};
    final page = _optString(map, 'page', path);
    final params = map.remove('params');
    map.remove('page');
    return AppLinkRule._(
      page,
      _stringMap(map, path),
      params == null ? null : _stringMap(params, '$path.params'),
    );
  }

  final String? page;
  final Map<String, String> fields;
  final Map<String, String>? params;

  Iterable<String> get expressions sync* {
    yield* fields.values;
    if (params case final p?) yield* p.values;
  }
}

class AppRequestRule {
  const AppRequestRule._(this.request, this.items, this.hasMore);

  factory AppRequestRule.fromJson(Map<String, Object?> json) =>
      AppRequestRule._(
        RequestRule.fromJson(json['request'], 'app.data.request'),
        AppListRule.fromJson(json, 'app.data'),
        _optString(json, 'hasMore', 'app.data'),
      );

  final RequestRule request;
  final AppListRule items;
  final String? hasMore;

  Iterable<String> get expressions sync* {
    yield* items.expressions;
    if (hasMore case final more?) yield more;
  }
}

class DetailRule {
  const DetailRule({
    required this.request,
    required this.fields,
    this.units,
    this.links,
  });

  factory DetailRule.fromJson(
    Object? json,
    String path, {
    bool includeLinks = true,
  }) {
    final map = _map(json, path);
    return DetailRule(
      request: map['request'] == null
          ? const RequestRule(url: '{{id}}')
          : RequestRule.fromJson(map['request'], '$path.request'),
      fields: _stringMap(map['fields'], '$path.fields'),
      units: map['units'] == null
          ? null
          : UnitsRule.fromJson(map['units'], '$path.units'),
      links: includeLinks && map['links'] != null
          ? AppListRule.fromJson(map['links'], '$path.links')
          : null,
    );
  }

  final RequestRule request;
  final Map<String, String> fields;
  final UnitsRule? units;
  final AppListRule? links;
}

/// `content.subtitles`（source-spec §3.1「视频外挂字幕」）。
///
/// 简写（字符串）等价于 `list` 为该表达式、只取 `url` 的完整写法，见 [urls]。
class SubtitlesRule {
  const SubtitlesRule.urls(String this.urls)
    : list = null,
      fields = const {},
      charset = null;

  const SubtitlesRule.list({
    required String this.list,
    required this.fields,
    this.charset,
  }) : urls = null;

  factory SubtitlesRule.fromJson(Object? json, String path) {
    if (json is String) {
      if (json.trim().isEmpty) {
        throw AppTextFormatException(
          AppText(AppTextId.errNonEmptyString, [path]),
        );
      }
      return SubtitlesRule.urls(json);
    }
    if (json is! Map) {
      throw AppTextFormatException(
        AppText(AppTextId.errStringOrObject, [path]),
      );
    }
    final map = _map(json, path);
    final fields = _stringMap(map['fields'], '$path.fields');
    if (fields['url']?.trim().isNotEmpty != true) {
      throw AppTextFormatException(AppText(AppTextId.errFieldsUrl, [path]));
    }
    final charset = _optString(map, 'charset', path);
    if (charset != null && normalizeCharset(charset) == null) {
      throw AppTextFormatException(
        AppText(AppTextId.errRuleCharset, [path, charset]),
      );
    }
    return SubtitlesRule.list(
      list: _string(map, 'list', path),
      fields: fields,
      charset: charset,
    );
  }

  /// 简写：多值表达式，每个值是一条字幕的 URL。
  final String? urls;

  /// 完整写法的列表节点表达式。
  final String? list;

  /// 完整写法：对每个列表节点求值的 `url` / `lang` / `format`。
  final Map<String, String> fields;

  /// 常量字符集标签（已校验），作用于本规则产出的全部字幕。
  final String? charset;

  Iterable<String> get expressions sync* {
    if (urls != null) yield urls!;
    if (list != null) yield list!;
    yield* fields.values;
  }
}

/// `content`：除 `request` 与 `subtitles` 外，其余键都是按媒体类型解释的表达式。
class ContentRule {
  const ContentRule({
    required this.request,
    required this.fields,
    this.subtitles,
  });

  factory ContentRule.fromJson(Object? json, String path) {
    final map = _map(json, path);
    return ContentRule(
      request: map['request'] == null
          ? const RequestRule(url: '{{unitId}}')
          : RequestRule.fromJson(map['request'], '$path.request'),
      subtitles: map['subtitles'] == null
          ? null
          : SubtitlesRule.fromJson(map['subtitles'], '$path.subtitles'),
      fields: _stringMap(
        {...map}
          ..remove('request')
          ..remove('subtitles'),
        path,
      ),
    );
  }

  final RequestRule request;
  final Map<String, String> fields;

  /// 视频外挂字幕；只有 `video` 类型使用。
  final SubtitlesRule? subtitles;
}

class DeclarativeRules {
  const DeclarativeRules({
    this.search,
    this.explore = const [],
    this.detail,
    this.content,
  });

  /// 解析 `rules`；结构错误时抛出 [FormatException]。
  factory DeclarativeRules.fromJson(
    Map<String, dynamic> json, {
    bool includeDetailLinks = true,
  }) {
    final explore = json['explore'];
    if (explore != null && explore is! List) {
      throw AppTextFormatException(const AppText(AppTextId.errExploreArray));
    }
    return DeclarativeRules(
      search: json['search'] == null
          ? null
          : ListRule.fromJson(json['search'], 'rules.search'),
      explore: [
        for (final (i, e) in ((explore as List?) ?? const []).indexed)
          ListRule.fromJson(e, 'rules.explore[$i]', named: true),
      ],
      detail: json['detail'] == null
          ? null
          : DetailRule.fromJson(
              json['detail'],
              'rules.detail',
              includeLinks: includeDetailLinks,
            ),
      content: json['content'] == null
          ? null
          : ContentRule.fromJson(json['content'], 'rules.content'),
    );
  }

  final ListRule? search;
  final List<ListRule> explore;
  final DetailRule? detail;
  final ContentRule? content;

  /// 规则中所有表达式（用于预先收集 `js:` 片段）。
  Iterable<String> get expressions sync* {
    for (final l in [?search, ...explore]) {
      yield l.list;
      yield* l.fields.values;
      if (l.hasMore != null) yield l.hasMore!;
    }
    if (detail case final d?) {
      yield* d.fields.values;
      if (d.units case final u?) {
        yield u.list;
        yield* u.fields.values;
      }
      if (d.links case final l?) yield* l.expressions;
    }
    if (content case final c?) {
      yield* c.fields.values;
      if (c.subtitles case final s?) yield* s.expressions;
    }
  }
}

Map<String, Object?> _map(Object? json, String path) {
  if (json is Map<String, Object?>) return json;
  if (json is Map) return json.cast<String, Object?>();
  throw AppTextFormatException(AppText(AppTextId.errObject, [path]));
}

String _string(Map<String, Object?> map, String key, String path) {
  final v = map[key];
  if (v is String && v.trim().isNotEmpty) return v;
  throw AppTextFormatException(
    AppText(AppTextId.errKeyNonEmptyString, [path, key]),
  );
}

String? _optString(Map<String, Object?> map, String key, String path) {
  final v = map[key];
  if (v == null || v is String) return v as String?;
  throw AppTextFormatException(AppText(AppTextId.errKeyString, [path, key]));
}

Map<String, String> _stringMap(Object? json, String path) {
  if (json == null) return const {};
  final map = _map(json, path);
  return {
    for (final MapEntry(:key, :value) in map.entries)
      if (value != null)
        key: value is String
            ? value
            : throw AppTextFormatException(
                AppText(AppTextId.errKeyString, [path, key]),
              ),
  };
}
