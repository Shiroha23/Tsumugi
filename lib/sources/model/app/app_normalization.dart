import '../common.dart';
import 'app_links.dart';
import 'app_models.dart';

/// 分区与 feed 的结果必须是带 items 数组的对象，否则由调用方报告 E_PARSE。
/// 声明式列表求值成功后也可用相同的结果形状交给规范化函数。
({List<Object?> items, bool hasMore})? readAppItemsResult(Object? json) {
  if (json is Map<String, Object?> && json['items'] is List<Object?>) {
    return (
      items: json['items']! as List<Object?>,
      hasMore: json['hasMore'] == true,
    );
  }
  return null;
}

/// 返回 null 表示动态结果整体不是数组。无效的单项与超限项会被丢弃。
List<FilterOption>? normalizeFilterOptions(
  Object? json, {
  void Function(String)? log,
}) {
  if (json is! List<Object?>) {
    return null;
  }
  var remaining = 300;
  List<FilterOption> visit(List<Object?> list, int depth) {
    final options = <FilterOption>[];
    // 同一级 = 同一个父选项下的兄弟选项。
    final siblingValues = <String>{};
    for (final entry in list) {
      if (remaining == 0) {
        break;
      }
      if (entry is! Map<String, Object?>) {
        log?.call('跳过无效的筛选选项');
        continue;
      }
      final name = entry['name'];
      final value = entry['value'];
      final children = entry['children'];
      if (name is! String ||
          name.trim().isEmpty ||
          value is! String ||
          exceedsAppTextLimit(value, 256) ||
          (children != null && children is! List<Object?>) ||
          !siblingValues.add(value)) {
        log?.call('跳过无效的筛选选项');
        continue;
      }
      remaining--;
      options.add(
        FilterOption(
          name: appDisplayText(name),
          value: value,
          children: depth < 2 && children is List<Object?>
              ? visit(children, depth + 1)
              : const [],
        ),
      );
    }
    return options;
  }

  return List.unmodifiable(visit(json, 0));
}

/// 接受列表项的 URL 简写；图片加载时仍经本源的网络白名单。
List<BannerItem>? normalizeBannerItems(
  Object? json,
  AppStructure app, {
  required Uri baseUrl,
  Headers headers = const {},
  int? limit,
  void Function(String)? log,
}) {
  return normalizeAppItems(
    json,
    limit == null || limit > 10 ? 10 : limit,
    (entry) {
      final image = _imageUrl(entry['image'], baseUrl);
      final title = entry['title'];
      final subtitle = entry['subtitle'];
      final ownHeaders = entry['imageHeaders'];
      if (image == null ||
          (title != null && title is! String) ||
          (subtitle != null && subtitle is! String) ||
          !_validHeaders(ownHeaders)) {
        return null;
      }
      return BannerItem(
        image: image,
        title: title is String ? appDisplayText(title) : null,
        subtitle: subtitle is String ? appDisplayText(subtitle) : null,
        imageHeaders: _mergeHeaders(headers, ownHeaders),
        link: parseLink(entry['link'], app, log: log),
      );
    },
    shorthandKey: 'image',
    log: log,
  );
}

/// 分区传入 [AppSection.displayLimit]；feed 每页保留所有合格条目。
List<SearchItem>? normalizeSearchItems(
  Object? json,
  AppStructure app, {
  required Uri baseUrl,
  Headers headers = const {},
  int? limit,
  void Function(String)? log,
}) => normalizeAppItems(json, limit, (entry) {
  final id = entry['id'];
  final title = entry['title'];
  final cover = entry['cover'];
  final subtitle = entry['subtitle'];
  final tags = entry['tags'];
  final ownHeaders = entry['coverHeaders'];
  if (id is! String ||
      id.trim().isEmpty ||
      title is! String ||
      title.trim().isEmpty ||
      (cover != null && cover is! String) ||
      (subtitle != null && subtitle is! String) ||
      (tags != null && (tags is! List || tags.any((tag) => tag is! String))) ||
      !_validHeaders(ownHeaders)) {
    return null;
  }

  return SearchItem(
    id: id,
    title: appDisplayText(title),
    cover: _imageUrl(cover, baseUrl),
    coverHeaders: _mergeHeaders(cover == null ? const {} : headers, ownHeaders),
    subtitle: subtitle is String ? appDisplayText(subtitle) : null,
    tags: [
      if (tags is List)
        for (final tag in tags.cast<String>()) appDisplayText(tag),
    ],
    link: parseLink(entry['link'], app, log: log),
  );
}, log: log);

String? _imageUrl(Object? raw, Uri baseUrl) {
  if (raw is! String || raw.trim().isEmpty) {
    return null;
  }
  final ref = Uri.tryParse(raw.trim());
  if (ref == null) {
    return null;
  }
  final uri = baseUrl.resolveUri(ref);
  return (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty
      ? uri.toString()
      : null;
}

bool _validHeaders(Object? raw) =>
    raw == null ||
    (raw is Map<String, Object?> &&
        raw.values.every((value) => value is String));

Headers? _mergeHeaders(Headers defaults, Object? raw) {
  final headers = {
    ...defaults,
    if (raw is Map<String, Object?>) ...raw.cast<String, String>(),
  };
  return headers.isEmpty ? null : headers;
}
