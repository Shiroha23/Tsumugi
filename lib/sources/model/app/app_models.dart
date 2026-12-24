import '../cover_shape.dart';

/// 源应用的不可变结构（source-spec §9）。
final class AppStructure {
  AppStructure({
    required this.version,
    required Iterable<AppTab> tabs,
    required Map<String, AppPage> pages,
  }) : tabs = List.unmodifiable(tabs),
       pages = Map.unmodifiable(pages);

  final int version;
  final List<AppTab> tabs;
  final Map<String, AppPage> pages;
}

final class AppTab {
  const AppTab({required this.title, required this.icon, required this.page});

  final String title;
  final String icon;
  final String page;
}

enum AppPageKind { sections, feed }

enum AppFeedLayout { grid, list }

final class AppPage {
  AppPage({
    required this.id,
    required this.kind,
    this.title,
    Iterable<String> params = const [],
    Iterable<AppSection> sections = const [],
    this.layout,
    Iterable<AppFilter> filters = const [],
    this.data,
    this.coverShape,
  }) : params = List.unmodifiable(params),
       sections = List.unmodifiable(sections),
       filters = List.unmodifiable(filters);

  final String id;
  final AppPageKind kind;

  /// 原始标题模板，代入参数后再做显示长度限制。
  final String? title;
  final List<String> params;
  final List<AppSection> sections;
  final AppFeedLayout? layout;
  final List<AppFilter> filters;
  final AppDataRule? data;

  /// 覆盖清单的封面比例；null 用清单的值。
  final CoverShape? coverShape;
}

enum AppSectionType { banner, row, grid, list, ranking, links }

final class AppSection {
  const AppSection({
    required this.type,
    this.title,
    this.more,
    required this.data,
    this.switchConfig,
    this.limit,
    this.aspectRatio,
    this.coverShape,
  });

  final AppSectionType type;
  final String? title;
  final Link? more;
  final AppDataRule data;

  /// 清单中的 switch 字段。
  final AppSwitch? switchConfig;
  final int? limit;
  final double? aspectRatio;

  /// 覆盖清单的封面比例；null 用清单的值。
  final CoverShape? coverShape;

  int get displayLimit =>
      limit ??
      switch (type) {
        AppSectionType.banner => 10,
        AppSectionType.row => 30,
        AppSectionType.grid => 12,
        AppSectionType.list || AppSectionType.ranking => 10,
        AppSectionType.links => 50,
      };
}

final class AppSwitch {
  AppSwitch({
    required this.key,
    required Iterable<FilterOption> options,
    required this.defaultValue,
  }) : options = List.unmodifiable(options);

  final String key;
  final List<FilterOption> options;
  final String defaultValue;
}

final class AppFilter {
  AppFilter({
    required this.key,
    required this.name,
    Iterable<FilterOption>? options,
    this.optionsFrom,
    this.defaultValue,
  }) : options = options == null ? null : List.unmodifiable(options);

  final String key;
  final String name;
  final List<FilterOption>? options;
  final AppDataRule? optionsFrom;

  /// 动态选项的默认值在取得选项后按同样的顺序查找。
  final String? defaultValue;
}

final class FilterOption {
  FilterOption({
    required this.name,
    required this.value,
    Iterable<FilterOption> children = const [],
  }) : children = List.unmodifiable(children);

  final String name;
  final String value;
  final List<FilterOption> children;
}

/// 从上到下先检查父选项，再进入子选项，返回第一个匹配的路径。
List<FilterOption>? findFilterOptionPath(
  Iterable<FilterOption> options,
  String value,
) {
  for (final option in options) {
    if (option.value == value) {
      return List.unmodifiable([option]);
    }
    final childPath = findFilterOptionPath(option.children, value);
    if (childPath != null) {
      return List.unmodifiable([option, ...childPath]);
    }
  }
  return null;
}

sealed class AppDataRule {
  const AppDataRule();
}

final class DeclarativeAppDataRule extends AppDataRule {
  DeclarativeAppDataRule(Map<String, Object?> json) : json = _freezeMap(json);

  final Map<String, Object?> json;
}

final class ScriptAppDataRule extends AppDataRule {
  const ScriptAppDataRule(this.key);

  final String key;
}

Map<String, Object?> _freezeMap(Map<String, Object?> value) => Map.unmodifiable(
  {for (final entry in value.entries) entry.key: _freezeJson(entry.value)},
);

Object? _freezeJson(Object? value) => switch (value) {
  Map<String, Object?>() => _freezeMap(value),
  List() => List<Object?>.unmodifiable(value.map(_freezeJson)),
  _ => value,
};

sealed class Link {
  const Link();
}

final class ItemLink extends Link {
  const ItemLink(this.id);

  final String id;

  @override
  bool operator ==(Object other) => other is ItemLink && other.id == id;

  @override
  int get hashCode => Object.hash(ItemLink, id);
}

final class PageLink extends Link {
  PageLink(this.page, {Map<String, String> params = const {}, this.title})
    : params = Map.unmodifiable(params);

  final String page;
  final Map<String, String> params;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is PageLink &&
      other.page == page &&
      other.title == title &&
      other.params.length == params.length &&
      params.entries.every((entry) => other.params[entry.key] == entry.value);

  @override
  int get hashCode => Object.hash(
    page,
    title,
    Object.hashAllUnordered(
      params.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

final class SearchLink extends Link {
  const SearchLink(this.keyword);

  final String keyword;

  @override
  bool operator ==(Object other) =>
      other is SearchLink && other.keyword == keyword;

  @override
  int get hashCode => Object.hash(SearchLink, keyword);
}

final class BannerItem {
  BannerItem({
    required this.image,
    Map<String, String>? imageHeaders,
    this.title,
    this.subtitle,
    this.link,
  }) : imageHeaders = imageHeaders == null
           ? null
           : Map.unmodifiable(imageHeaders);

  final String image;
  final Map<String, String>? imageHeaders;
  final String? title;
  final String? subtitle;
  final Link? link;
}

final class LinkItem {
  const LinkItem({required this.title, required this.link});

  final String title;
  final Link link;

  @override
  bool operator ==(Object other) =>
      other is LinkItem && other.title == title && other.link == link;

  @override
  int get hashCode => Object.hash(title, link);
}
