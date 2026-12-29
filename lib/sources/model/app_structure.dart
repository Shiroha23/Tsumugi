import '../../core/encoding/text_decoding.dart';
import 'app/app_links.dart';
import 'app/app_models.dart';
import 'common.dart';
import 'cover_shape.dart';
import 'manifest.dart';
import '../../core/text/app_text.dart';

export 'app/app_links.dart' show appDisplayText, normalizeLinkItems, parseLink;
export 'app/app_models.dart';
export 'app/app_normalization.dart';

const supportedAppVersion = 1;

typedef AppStructureParse = ({
  AppStructure? structure,
  List<AppText> problems,

  /// 不影响结构可用的提示。
  List<AppText> warnings,
  bool versionTooHigh,
});

/// 诊断最多保留的条数；其余汇总为一条“另有 N 处问题”。
///
/// 清单来自外部，超限的数组、超长的键会让诊断成倍放大，所以条数与每条中引用的键长都有上限。
const maxAppProblems = 20;

/// 按清单对象缓存的 [parseAppStructure]（清单不可变，升级时是新对象）。界面会频繁读取。
AppStructureParse cachedAppStructure(SourceManifest manifest) =>
    _appParseCache[manifest] ??= parseAppStructure(manifest);

final _appParseCache = Expando<AppStructureParse>('appParse');

/// 应用结构的诊断独立于清单的安装校验（source-spec §9.7）。
AppStructureParse parseAppStructure(SourceManifest manifest) {
  final raw = manifest.app;
  if (raw == null) {
    return (
      structure: null,
      problems: manifest.hasInvalidAppShape
          ? const [AppText(AppTextId.errAppObject)]
          : const [],
      warnings: const [],
      versionTooHigh: false,
    );
  }
  final version = raw['version'];
  if (version is int && version > supportedAppVersion) {
    return (
      structure: null,
      problems: [
        AppText(AppTextId.errAppVersionNewer, [version, supportedAppVersion]),
      ],
      warnings: const [],
      versionTooHigh: true,
    );
  }
  final parser = _AppParser(manifest.engine);
  if (version != supportedAppVersion || version is! int) {
    parser.problems.add(const AppText(AppTextId.errAppVersion));
  }
  final app = parser.parse(raw);
  if (manifest.rules?['detail'] case {'links': final links?}
      when manifest.engine == SourceEngine.declarative) {
    parser.validateDetailLinks(links);
  }
  return (
    structure: parser.problems.isEmpty ? app : null,
    problems: parser.problems.toList(),
    warnings: parser.warnings.toList(),
    versionTooHigh: false,
  );
}

/// 有上限的诊断列表，见 [maxAppProblems]。
class _Problems {
  final _items = <AppText>[];
  var _omitted = 0;

  bool get isEmpty => _items.isEmpty;

  void add(AppText problem) {
    if (_items.length < maxAppProblems) {
      _items.add(problem);
    } else {
      _omitted++;
    }
  }

  List<AppText> toList() => List.unmodifiable([
    ..._items,
    if (_omitted > 0) AppText(AppTextId.errMoreProblems, [_omitted]),
  ]);
}

/// 诊断路径中引用的、由源控制的键：超过 32 字符时截断显示。
String _key(String key) => key.length <= 32 ? key : '${key.substring(0, 32)}…';

final _pagePattern = RegExp(r'^[a-z0-9_-]{1,32}$');
final _namePattern = RegExp(r'^[A-Za-z0-9_]{1,32}$');
final _scriptKeyPattern = RegExp(r'^[A-Za-z0-9._-]{1,64}$');

const _searchFields = ['id', 'title'];

class _AppParser {
  _AppParser(this.engine);

  final SourceEngine engine;
  final problems = _Problems();
  final warnings = _Problems();
  Map<String, Object?> _rawPages = const {};

  void validateDetailLinks(Object raw) {
    const path = 'rules.detail.links';
    final map = _object(raw, path);
    _string(map['list'], '$path.list');
    _fields(map['fields'], '$path.fields', const ['title', 'link']);
  }

  AppStructure parse(Map<String, Object?> raw) {
    _rawPages = _object(raw['pages'], 'app.pages');
    final pages = <String, AppPage>{};
    if (_rawPages.length > 50) {
      // 超限时不再逐页解析：结构已不可用，只报一条。
      problems.add(const AppText(AppTextId.errAppPagesMax));
    }
    for (final entry in _rawPages.entries.take(50)) {
      final path = 'app.pages.${_key(entry.key)}';
      _checkName(entry.key, path, _pagePattern, '[a-z0-9_-]{1,32}');
      pages[entry.key] = _page(entry.key, _object(entry.value, path), path);
    }
    // 先收集全部页面的参数和筛选键，再规范化静态跳转（允许前向引用）。
    for (final id in pages.keys.toList()) {
      final page = pages[id]!;
      final rawPage = _rawPages[id];
      if (page.kind == AppPageKind.sections &&
          rawPage is Map<String, Object?>) {
        final path = 'app.pages.${_key(id)}.sections';
        final sections = _list(rawPage['sections'], path, max: 20);
        pages[id] = AppPage(
          id: id,
          kind: page.kind,
          title: page.title,
          params: page.params,
          sections: [
            for (var i = 0; i < sections.length; i++)
              _section(
                _object(sections[i], '$path[$i]'),
                '$path[$i]',
                page,
                pages,
              ),
          ],
        );
      }
    }
    final tabs = _list(raw['tabs'], 'app.tabs', min: 1, max: 5);
    return AppStructure(
      version: supportedAppVersion,
      tabs: [
        for (var i = 0; i < tabs.length; i++)
          _tab(_object(tabs[i], 'app.tabs[$i]'), 'app.tabs[$i]'),
      ],
      pages: pages,
    );
  }

  AppTab _tab(Map<String, Object?> map, String path) {
    final title = _string(map['title'], '$path.title');
    final icon = _string(map['icon'], '$path.icon');
    final page = _string(map['page'], '$path.page');
    if (page != null) {
      _checkPage(page, '$path.page');
    }
    return AppTab(
      title: appDisplayText(title ?? ''),
      icon: icon ?? '',
      page: page ?? '',
    );
  }

  AppPage _page(String id, Map<String, Object?> map, String path) {
    final kind = _enumValue(
      map['type'],
      AppPageKind.values,
      '$path.type',
      AppPageKind.sections,
      required: map.containsKey('type'),
    );
    final title = _string(map['title'], '$path.title', optional: true);
    final names = <String>{};
    final params = _list(map['params'], '$path.params', optional: true, max: 8);
    for (var i = 0; i < params.length; i++) {
      _name(params[i], '$path.params[$i]', names);
    }
    if (kind == AppPageKind.sections) {
      return AppPage(id: id, kind: kind, title: title, params: names);
    }

    final layout = _enumValue(
      map['layout'],
      AppFeedLayout.values,
      '$path.layout',
      AppFeedLayout.grid,
      required: map.containsKey('layout'),
    );
    final filters = _list(
      map['filters'],
      '$path.filters',
      optional: true,
      max: 8,
    );
    return AppPage(
      id: id,
      kind: kind,
      title: title,
      params: names.toList(),
      layout: layout,
      filters: [
        for (var i = 0; i < filters.length; i++)
          _filter(
            _object(filters[i], '$path.filters[$i]'),
            '$path.filters[$i]',
            names,
          ),
      ],
      data: _rule(map['data'], '$path.data', _searchFields),
      coverShape: _coverShape(map, path),
    );
  }

  AppSection _section(
    Map<String, Object?> map,
    String path,
    AppPage page,
    Map<String, AppPage> pages,
  ) {
    final type = _enumValue(
      map['type'],
      AppSectionType.values,
      '$path.type',
      AppSectionType.list,
      required: true,
    );
    final title = _string(map['title'], '$path.title', optional: true);
    final rawMore = map['more'];
    final more = rawMore == null ? null : parseAppLink(rawMore, pages);
    if (rawMore != null && more == null) {
      if (rawMore is Map<String, Object?> &&
          rawMore['page'] is String &&
          !_rawPages.containsKey(rawMore['page'])) {
        _checkPage(rawMore['page']! as String, '$path.more.page');
      } else {
        problems.add(AppText(AppTextId.errAppMore, [path]));
      }
    }
    final maxLimit = switch (type) {
      AppSectionType.grid || AppSectionType.list => 30,
      AppSectionType.ranking => 100,
      _ => null,
    };
    int? limit;
    if (map['limit'] case final raw? when maxLimit != null) {
      if (raw is int && raw >= 1 && raw <= maxLimit) {
        limit = raw;
      } else {
        problems.add(AppText(AppTextId.errAppLimit, [path, maxLimit]));
      }
    }
    double? aspectRatio;
    if (map['aspectRatio'] case final raw?) {
      // 宽高比限制为 1:10 至 10:1，避免布局尺寸极端或非有限。
      if (raw is num && raw >= 0.1 && raw <= 10) {
        aspectRatio = raw.toDouble();
      } else {
        problems.add(AppText(AppTextId.errAppAspectRatio, [path]));
      }
    }
    final fields = switch (type) {
      AppSectionType.banner => const ['image'],
      AppSectionType.links => const ['title', 'link'],
      _ => _searchFields,
    };
    final rawSwitch = map['switch'];
    return AppSection(
      type: type,
      title: title == null ? null : appDisplayText(title),
      more: more,
      limit: limit,
      aspectRatio:
          aspectRatio ?? (type == AppSectionType.banner ? 16 / 9 : null),
      switchConfig: rawSwitch == null
          ? null
          : _switch(_object(rawSwitch, '$path.switch'), '$path.switch', page),
      data: _rule(map['data'], '$path.data', fields),
      coverShape: _coverShape(map, path),
    );
  }

  /// 不认识的值只给警告，按没有声明处理（source-spec §9.7）。
  CoverShape? _coverShape(Map<String, Object?> map, String path) {
    if (!map.containsKey('coverShape')) return null;
    final shape = CoverShape.tryParse(map['coverShape']);
    if (shape == null) {
      warnings.add(unknownCoverShapeWarning('$path.coverShape'));
    }
    return shape;
  }

  AppSwitch _switch(Map<String, Object?> map, String path, AppPage page) {
    final key = _name(map['key'], '$path.key', page.params.toSet());
    final raw = _list(map['options'], '$path.options', min: 2, max: 8);
    final options = _options(raw, '$path.options', maxDepth: 1);
    return AppSwitch(
      key: key,
      options: options,
      defaultValue: _defaultValue(map, path, options) ?? '',
    );
  }

  AppFilter _filter(Map<String, Object?> map, String path, Set<String> names) {
    final key = _name(map['key'], '$path.key', names);
    final name = _string(map['name'], '$path.name');
    final dynamicOptions = map['optionsFrom'];
    final staticOptions = map['options'];
    if ((staticOptions == null) == (dynamicOptions == null)) {
      problems.add(AppText(AppTextId.errAppOptionsEither, [path]));
    }
    final options = staticOptions == null
        ? null
        : _options(
            _list(staticOptions, '$path.options', min: 1),
            '$path.options',
            maxDepth: 3,
          );
    return AppFilter(
      key: key,
      name: appDisplayText(name ?? ''),
      options: options,
      optionsFrom: dynamicOptions == null
          ? null
          : _rule(dynamicOptions, '$path.optionsFrom', const ['name', 'value']),
      defaultValue: _defaultValue(map, path, options),
    );
  }

  List<FilterOption> _options(
    List<Object?> raw,
    String path, {
    required int maxDepth,
  }) {
    var count = 0;
    List<FilterOption> visit(List<Object?> entries, String path, int depth) {
      final options = <FilterOption>[];
      // 同一级 = 同一个父选项下的兄弟选项；不同父选项下可以各有一个“全部”。
      final siblingValues = <String>{};
      for (var i = 0; i < entries.length; i++) {
        // 超过总数上限后不再遍历（只报一条），避免超大数组放大诊断与耗时。
        if (++count > 300) {
          return options;
        }
        final optionPath = '$path[$i]';
        final map = _object(entries[i], optionPath);
        final name = _string(map['name'], '$optionPath.name');
        final value = _string(
          map['value'],
          '$optionPath.value',
          allowEmpty: true,
        );
        if (value != null) {
          // switch 的值同样代入 {{filter.*}}，与筛选选项同一上限。
          if (exceedsAppTextLimit(value, 256)) {
            problems.add(AppText(AppTextId.errAppOptionValueMax, [optionPath]));
          }
          if (!siblingValues.add(value)) {
            problems.add(
              AppText(AppTextId.errAppOptionValueDuplicate, [optionPath]),
            );
          }
        }
        final children = _list(
          map['children'],
          '$optionPath.children',
          optional: true,
        );
        if (children.isNotEmpty && depth == maxDepth) {
          problems.add(
            AppText(AppTextId.errAppOptionDepth, [optionPath, maxDepth]),
          );
        }
        options.add(
          FilterOption(
            name: appDisplayText(name ?? ''),
            value: value ?? '',
            children: depth < maxDepth
                ? visit(children, '$optionPath.children', depth + 1)
                : const [],
          ),
        );
      }
      return options;
    }

    final options = visit(raw, path, 1);
    if (count > 300) {
      problems.add(AppText(AppTextId.errAppOptionsMax, [path]));
    }
    return options;
  }

  String? _defaultValue(
    Map<String, Object?> map,
    String path,
    List<FilterOption>? options,
  ) {
    final value = _string(
      map['default'],
      '$path.default',
      optional: true,
      allowEmpty: true,
    );
    if (value != null) {
      if (options == null && exceedsAppTextLimit(value, 256)) {
        problems.add(AppText(AppTextId.errAppDefaultMax, [path]));
      }
      if (options != null && findFilterOptionPath(options, value) == null) {
        problems.add(AppText(AppTextId.errAppDefaultUnknown, [path]));
      }
      return value;
    }
    return options?.firstOrNull?.value;
  }

  AppDataRule _rule(Object? raw, String path, List<String> requiredFields) {
    final map = _object(raw, path);
    if (engine == SourceEngine.script) {
      if (['request', 'list', 'fields', 'hasMore'].any(map.containsKey)) {
        problems.add(AppText(AppTextId.errAppScriptRule, [path]));
      }
      final key = map['key'];
      _checkName(key, '$path.key', _scriptKeyPattern, '[A-Za-z0-9._-]{1,64}');
      return ScriptAppDataRule(key is String ? key : '');
    }
    if (map.containsKey('key')) {
      problems.add(AppText(AppTextId.errAppDeclarativeRule, [path]));
    }
    final request = _object(map['request'], '$path.request');
    _string(request['url'], '$path.request.url');
    final method = _string(
      request['method'],
      '$path.request.method',
      optional: true,
    );
    if (method != null &&
        method.toUpperCase() != 'GET' &&
        method.toUpperCase() != 'POST') {
      problems.add(AppText(AppTextId.errAppRequestMethod, [path]));
    }
    _string(
      request['body'],
      '$path.request.body',
      optional: true,
      allowEmpty: true,
    );
    final charset = _string(
      request['charset'],
      '$path.request.charset',
      optional: true,
    );
    if (charset != null && normalizeCharset(charset) == null) {
      problems.add(AppText(AppTextId.errAppRequestCharset, [path]));
    }
    if (request['headers'] case final headers?) {
      _stringMap(headers, '$path.request.headers');
    }
    _string(map['list'], '$path.list');
    _string(map['hasMore'], '$path.hasMore', optional: true);
    _fields(map['fields'], '$path.fields', requiredFields);
    return DeclarativeAppDataRule(map);
  }

  void _fields(Object? raw, String path, List<String> requiredFields) {
    final fields = _object(raw, path);
    for (final key in requiredFields) {
      if (!fields.containsKey(key)) {
        problems.add(AppText(AppTextId.errAppFieldMissing, [path, key]));
      }
    }
    for (final entry in fields.entries) {
      final fieldPath = '$path.${_key(entry.key)}';
      if (entry.key == 'link') {
        _linkExpressions(entry.value, fieldPath);
      } else {
        _string(entry.value, fieldPath);
        if (entry.key == 'children' && requiredFields.contains('value')) {
          problems.add(AppText(AppTextId.errAppNestedDynamic, [fieldPath]));
        }
      }
    }
  }

  void _linkExpressions(Object? raw, String path) {
    final map = _object(raw, path);
    if (map.length == 1 &&
        (map.containsKey('item') || map.containsKey('search'))) {
      final key = map.keys.single;
      _string(map[key], '$path.$key');
      return;
    }
    if (!map.containsKey('page') ||
        map.keys.any(
          (key) => key != 'page' && key != 'params' && key != 'title',
        )) {
      problems.add(AppText(AppTextId.errAppLinkShape, [path]));
    }
    final page = _string(map['page'], '$path.page');
    if (page != null) {
      _checkPage(page, '$path.page');
    }
    if (map.containsKey('params')) {
      _stringMap(map['params'], '$path.params');
    }
    if (map.containsKey('title')) {
      _string(map['title'], '$path.title');
    }
  }

  void _checkPage(String id, String path) {
    if (!_rawPages.containsKey(id)) {
      problems.add(AppText(AppTextId.errAppUnknownPage, [path, _key(id)]));
    }
  }

  String _name(Object? value, String path, Set<String> names) {
    if (!_checkName(value, path, _namePattern, '[A-Za-z0-9_]{1,32}')) {
      return '';
    }
    final name = value! as String;
    if (!names.add(name)) {
      problems.add(AppText(AppTextId.errAppNameDuplicate, [path, name]));
    }
    return name;
  }

  bool _checkName(Object? value, String path, RegExp pattern, String format) {
    if (value is String && pattern.firstMatch(value)?.end == value.length) {
      return true;
    }
    problems.add(AppText(AppTextId.errAppFormat, [path, format]));
    return false;
  }

  T _enumValue<T extends Enum>(
    Object? value,
    List<T> values,
    String path,
    T fallback, {
    bool required = false,
  }) {
    if (value == null && !required) {
      return fallback;
    }
    for (final candidate in values) {
      if (value == candidate.name) {
        return candidate;
      }
    }
    problems.add(
      AppText(AppTextId.errAppOneOf, [
        path,
        [for (final value in values) value.name],
      ]),
    );
    return fallback;
  }

  Map<String, Object?> _object(Object? value, String path) {
    if (value is Map<String, Object?>) {
      return value;
    }
    problems.add(AppText(AppTextId.errObject, [path]));
    return const {};
  }

  void _stringMap(Object? value, String path) {
    for (final entry in _object(value, path).entries) {
      _string(entry.value, '$path.${_key(entry.key)}', allowEmpty: true);
    }
  }

  List<Object?> _list(
    Object? value,
    String path, {
    int? min,
    int? max,
    bool optional = false,
  }) {
    if (value is List<Object?>) {
      if (min != null && value.length < min) {
        problems.add(AppText(AppTextId.errAppMinItems, [path, min]));
      }
      if (max != null && value.length > max) {
        // 只处理前 max 项：结构已不可用，其余不再逐项诊断。
        problems.add(AppText(AppTextId.errAppMaxItems, [path, max]));
        return value.sublist(0, max);
      }
      return value;
    }
    if (value != null || !optional) {
      problems.add(AppText(AppTextId.errAppArray, [path]));
    }
    return const [];
  }

  String? _string(
    Object? value,
    String path, {
    bool optional = false,
    bool allowEmpty = false,
  }) {
    if (value == null && optional) {
      return null;
    }
    if (value is String && (allowEmpty || value.trim().isNotEmpty)) {
      return value;
    }
    problems.add(
      AppText(
        allowEmpty ? AppTextId.errAppString : AppTextId.errNonEmptyString,
        [path],
      ),
    );
    return null;
  }
}
