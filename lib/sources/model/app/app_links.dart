import 'app_models.dart';

/// 按 Unicode 码点计数，避免截断代理对。
bool exceedsAppTextLimit(String value, int limit) =>
    value.length > limit && value.runes.skip(limit).isNotEmpty;

String appDisplayText(String value, [int limit = 200]) {
  final text = value.trim();
  return exceedsAppTextLimit(text, limit)
      ? String.fromCharCodes(text.runes.take(limit))
      : text;
}

/// 解析应用跳转，页面参数仅保留目标页接受的名称。
Link? parseLink(Object? json, AppStructure app, {void Function(String)? log}) {
  final link = parseAppLink(json, app.pages);
  if (json != null && link == null) log?.call('丢弃无效的应用跳转');
  return link;
}

/// 校验静态跳转时，页面表已包含参数和筛选键。
Link? parseAppLink(Object? json, Map<String, AppPage> pages) {
  if (json is! Map<String, Object?>) {
    return null;
  }
  if (json.length == 1) {
    if (json['item'] case final String id when _validTarget(id)) {
      return ItemLink(id);
    }
    if (json['search'] case final String keyword when _validTarget(keyword)) {
      return SearchLink(keyword);
    }
  }
  if (json['page'] is! String ||
      json.keys.any(
        (key) => key != 'page' && key != 'params' && key != 'title',
      )) {
    return null;
  }
  final page = pages[json['page']];
  if (page == null) {
    return null;
  }

  final rawParams = json['params'];
  final rawTitle = json['title'];
  if ((json.containsKey('params') && rawParams is! Map<String, Object?>) ||
      (json.containsKey('title') && rawTitle is! String)) {
    return null;
  }

  final accepted = {
    ...page.params,
    if (page.kind == AppPageKind.feed)
      for (final filter in page.filters) filter.key,
  };
  final params = <String, String>{};
  if (rawParams is Map<String, Object?>) {
    for (final entry in rawParams.entries) {
      // 只接受标量：null、对象、数组转成的字符串（"null"、"{a: 1}"）会被代入请求地址。
      final value = switch (entry.value) {
        final String v => v,
        final num v => v.toString(),
        final bool v => v.toString(),
        _ => null,
      };
      if (value == null) {
        return null;
      }
      if (exceedsAppTextLimit(value, 1024)) {
        return null;
      }
      if (accepted.contains(entry.key)) {
        params[entry.key] = value;
      }
    }
  }

  final title = rawTitle is String ? rawTitle : null;
  if (title != null &&
      page.params.contains('title') &&
      !params.containsKey('title')) {
    if (exceedsAppTextLimit(title, 1024)) {
      return null;
    }
    params['title'] = title;
  }
  return PageLink(
    page.id,
    params: params,
    title: title == null ? null : appDisplayText(title),
  );
}

bool _validTarget(String value) =>
    value.trim().isNotEmpty && !exceedsAppTextLimit(value, 1024);

/// 返回 null 表示动态结果整体不是数组，由调用方报告 E_PARSE。
List<LinkItem>? normalizeLinkItems(
  Object? json,
  AppStructure app, {
  int limit = 50,
  void Function(String)? log,
}) => normalizeAppItems(json, limit, (entry) {
  final title = entry['title'];
  final link = parseLink(entry['link'], app, log: log);
  if (title is! String || title.trim().isEmpty || link == null) {
    return null;
  }
  return LinkItem(title: appDisplayText(title, 40), link: link);
}, log: log);

List<T>? normalizeAppItems<T>(
  Object? json,
  int? limit,
  T? Function(Map<String, Object?>) parse, {
  String? shorthandKey,
  void Function(String)? log,
}) {
  if (json is! List<Object?>) {
    return null;
  }
  final items = <T>[];
  for (final raw in json) {
    if (limit != null && items.length >= limit) {
      break;
    }
    final entry = raw is String && shorthandKey != null
        ? {shorthandKey: raw}
        : raw;
    if (entry is! Map<String, Object?>) {
      log?.call('跳过无效的应用数据条目');
      continue;
    }
    final item = parse(entry);
    if (item != null) {
      items.add(item);
    } else {
      log?.call('跳过无效的应用数据条目');
    }
  }
  return List.unmodifiable(items);
}
