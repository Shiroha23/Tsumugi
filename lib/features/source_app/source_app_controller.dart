import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/source.dart';
import '../common/paged_feed.dart';
import '../common/source_search.dart';
import '../common/source_session.dart';
import '../explore/explore_controller.dart';
import '../explore/explore_preferences.dart';
import '../search/search_controller.dart';
import 'source_app_queue.dart';

part 'source_app_controller.g.dart';

typedef SourceAppKey = ({String sourceId, Object? session});

typedef AppTabKey = ({String page, int occurrence});

/// 同一页面可以出现在多个标签，按出现次序为它们分配独立实例。
List<AppTabKey> appTabKeys(AppStructure structure) {
  final occurrences = <String, int>{};
  return [
    for (final tab in structure.tabs)
      (
        page: tab.page,
        occurrence: occurrences.update(
          tab.page,
          (n) => n + 1,
          ifAbsent: () => 0,
        ),
      ),
  ];
}

typedef AppSectionView = ({
  String? selected,
  AsyncValue<AppDataResult>? result,
});

typedef AppFilterView = ({
  AppFilter definition,
  List<FilterOption> options,
  List<FilterOption> selected,
  bool changed,
  bool loading,
  Object? error,
});

typedef AppPageView = ({
  AppPage definition,
  Map<String, String> params,
  List<AppSectionView> sections,
  PagedFeed feed,
  List<AppFilterView> filters,
  bool waitingForOptions,
  Object contentKey,
});

typedef SourceAppView = ({
  InstalledSource? source,
  AppStructure? structure,
  AppTabKey? tab,
  Map<Object, AppPageView> pages,
  bool searching,
  String keyword,
  PagedFeed searchFeed,
});

/// 标签用页面 id 标识，子页面由路由分配独立的实例标识。
@riverpod
class SourceAppController extends _$SourceAppController {
  final _routes = <Object, PageLink>{};
  final _pages = <Object, _PageInstance>{};
  final _searchOwner = Object();
  final _searchCalls = PagedFeedCalls();
  late SourceAppQueue _queue;
  InstalledSource? _source;
  AppStructure? _structure;
  AppTabKey? _tab;
  Map<String, String>? _rootQuery;
  String? _savedTab;
  bool _applyRootQuery = false;
  Object? _visible;
  bool Function()? _routeIsCurrent;
  ({Object instance, Object contentKey, bool Function() isCurrent})?
  _filterSheet;
  bool _searching = false;
  String _keyword = '';
  PagedFeed _searchFeed = const PagedFeed();

  String get sourceId => app.sourceId;
  Object? get session => app.session;

  @override
  SourceAppView build(SourceAppKey app) {
    final sourceId = app.sourceId;
    _queue = ref.watch(sourceAppQueueProvider(sourceId));
    watchSourceChanges(ref, sourceId, _syncSource);
    ref.onDispose(() {
      _queue.hide(this);
      _cancelSessionCalls();
      _searchCalls.nextGeneration();
      _pages.clear();
      _routes.clear();
    });
    return _view;
  }

  SourceAppView get _view => (
    source: _source,
    structure: _structure,
    tab: _tab,
    pages: Map.unmodifiable({
      for (final entry in _pages.entries) entry.key: entry.value.view,
    }),
    searching: _searching,
    keyword: _keyword,
    searchFeed: _searchFeed,
  );

  void _publish() => state = _view;

  void _cancelSessionCalls() {
    _queue.cancel(_searchOwner);
    for (final page in _pages.values) {
      _queue.cancel(page);
      page.invalidate();
    }
  }

  void _syncSource(AsyncValue<InstalledSource?> installed, bool changed) {
    final source = installed.value;
    final structure = source?.isUsable == true ? source!.appStructure : null;
    final reset = changed || _structure == null || structure == null;
    _source = source;
    _structure = structure;
    if (!reset) {
      _publish();
      return;
    }

    _cancelSessionCalls();
    _searchCalls.nextGeneration();
    final previousPages = Map.of(_pages);
    _pages.clear();
    if (structure == null) {
      _tab = null;
      exitSearch();
      return;
    }

    final tabs = appTabKeys(structure);
    final previousTab = _tab;
    if (_rootQuery != null && !tabs.contains(_tab)) {
      _tab = _preferredTab(tabs, _rootQuery!['tab']);
    }
    if (previousTab != null && _visible == previousTab) _visible = _tab;
    for (final tab in tabs) {
      final old = previousPages[tab];
      if (tab == _tab || old != null) {
        _putPage(tab, PageLink(tab.page, params: old?.link.params ?? const {}));
      }
    }
    for (final entry in _routes.entries) {
      _putPage(entry.key, entry.value);
    }
    if (_applyRootQuery) {
      _configureRoot();
      return;
    }
    if (!supportsSourceSearch(source!.manifest!)) {
      exitSearch();
      return;
    }
    _searchFeed = const PagedFeed();
    _updateQueueVisibility();
    _publish();
    if (_searching && _keyword.isNotEmpty) {
      unawaited(loadMoreSearch());
    }
  }

  void configureRoot(Map<String, String> query, String? savedTab) {
    if (mapEquals(_rootQuery, query)) return;
    _rootQuery = query;
    _savedTab = savedTab;
    _applyRootQuery = true;
    _configureRoot();
  }

  AppTabKey _preferredTab(List<AppTabKey> tabs, String? requested) =>
      tabs.where((tab) => tab.page == requested).firstOrNull ??
      tabs.where((tab) => tab.page == _savedTab).firstOrNull ??
      tabs.first;

  void _configureRoot() {
    final structure = _structure;
    if (structure == null) return;
    _applyRootQuery = false;
    final query = _rootQuery!;
    final requested = query['tab'];
    final tab = _preferredTab(appTabKeys(structure), requested);
    selectTab(
      tab,
      params: tab.page == requested
          ? {
              for (final entry in query.entries)
                if (entry.key.startsWith('param.'))
                  entry.key.substring('param.'.length): entry.value,
            }
          : const {},
      remember: false,
    );
    if (query['search'] case final keyword? when keyword.trim().isNotEmpty) {
      enterSearch(keyword);
    }
  }

  void registerPage(Object instance, String pageId, Map<String, String> query) {
    final link = PageLink(pageId, params: query);
    if (_pages.remove(instance) case final old?) {
      _queue.cancel(old);
      old.invalidate();
    }
    _routes[instance] = link;
    _putPage(instance, link);
    _updateQueueVisibility();
    _publish();
  }

  void unregisterPage(Object instance) {
    _routes.remove(instance);
    cancelPage(instance);
    _pages.remove(instance);
    // 路由在卸载阶段注销，等本帧结束再通知仍挂载的页面。
    scheduleMicrotask(() {
      if (ref.mounted) _publish();
    });
  }

  void cancelPage(Object instance) {
    if (_pages[instance] case final page?) {
      _queue.cancel(page);
      page.invalidate();
    }
    if (_visible == instance) {
      _visible = null;
    }
    _updateQueueVisibility();
  }

  void setVisible(Object page, bool visible, bool Function() isCurrent) {
    if (visible) {
      _visible = page;
      _routeIsCurrent = isCurrent;
    } else if (_visible == page) {
      _visible = null;
    }
    _updateQueueVisibility();
  }

  void _updateQueueVisibility() {
    final sheet = _filterSheet;
    if (sheet != null &&
        sheet.isCurrent() &&
        canUseFilterSheet(sheet.instance, sheet.contentKey)) {
      _queue.show(this, _pages[sheet.instance]!, sheet.isCurrent);
      return;
    }
    final routeIsCurrent = _routeIsCurrent;
    final page = _searching && _visible != null && _visible == _tab
        ? _searchOwner
        : _pages[_visible];
    if (page != null && routeIsCurrent != null && routeIsCurrent()) {
      _queue.show(this, page, routeIsCurrent);
    } else {
      _queue.hide(this);
    }
  }

  bool canUseFilterSheet(Object instance, Object contentKey) =>
      ref.mounted &&
      identical(_pages[instance]?.contentKey, contentKey) &&
      (instance is! AppTabKey || (instance == _tab && !_searching));

  /// 面板占据最上层路由时，筛选调用仍归属于打开面板的页面。
  void showFilterSheet(
    Object instance,
    Object contentKey,
    bool Function() isCurrent,
  ) {
    if (!canUseFilterSheet(instance, contentKey)) return;
    _filterSheet = (
      instance: instance,
      contentKey: contentKey,
      isCurrent: isCurrent,
    );
    _updateQueueVisibility();
  }

  void hideFilterSheet(bool Function() isCurrent) {
    if (!ref.mounted || _filterSheet?.isCurrent != isCurrent) return;
    _filterSheet = null;
    _updateQueueVisibility();
  }

  bool _isVisible(Object page) {
    final sheet = _filterSheet;
    return (sheet != null &&
            sheet.instance == page &&
            sheet.isCurrent() &&
            canUseFilterSheet(page, sheet.contentKey)) ||
        (_visible == page &&
            _routeIsCurrent?.call() == true &&
            !(page == _tab && _searching));
  }

  void selectTab(
    AppTabKey tab, {
    Map<String, String>? params,
    bool remember = true,
  }) {
    final structure = _structure;
    if (structure == null || !appTabKeys(structure).contains(tab)) {
      return;
    }
    final previous = _tab;
    if (params != null) {
      params = _checkedPageLink(PageLink(tab.page, params: params)).params;
    }
    final old = _pages[tab];
    if (old == null ||
        (params != null && !mapEquals(params, old.link.params))) {
      if (old != null) {
        _queue.cancel(old);
        old.invalidate();
      }
      _putPage(tab, PageLink(tab.page, params: params ?? const {}));
    }
    if (_visible == previous) _visible = tab;
    _tab = tab;
    exitSearch();
    if (remember && previous != tab) {
      _savedTab = tab.page;
      unawaited(
        ref
            .read(exploreSettingsProvider.notifier)
            .change((preferences) => preferences.withTab(sourceId, tab.page)),
      );
    }
  }

  void _putPage(Object instance, PageLink link) {
    final structure = _structure;
    final definition = structure?.pages[link.page];
    if (structure == null || definition == null) return;
    _pages[instance] = _PageInstance(definition, _checkedPageLink(link));
  }

  // 手工输入的路由也走同一套参数校验。
  PageLink _checkedPageLink(PageLink link) =>
      parseLink({'page': link.page, 'params': link.params}, _structure!)
          as PageLink? ??
      PageLink(link.page);

  void ensureSection(Object instance, int index, Object contentKey) {
    final page = _pages[instance];
    if (!_isVisible(instance) ||
        page == null ||
        page.contentKey != contentKey ||
        page.sections[index].result != null) {
      return;
    }
    unawaited(_loadSection(page, index));
  }

  Future<void> switchSection(Object instance, int index, String value) async {
    final page = _pages[instance];
    if (page == null || !_isVisible(instance)) return;
    final section = page.sections[index];
    if (section.selected == value) return;
    _cancelSection(page, index);
    section.selected = value;
    await _loadSection(page, index);
  }

  void _cancelSection(_PageInstance page, int index) {
    final section = page.sections[index];
    section.calls.nextGeneration();
    _queue.cancel(page, owner: section.calls);
    section.result = null;
  }

  Future<void> retrySection(Object instance, int index) async {
    final page = _pages[instance];
    if (page == null ||
        !_isVisible(instance) ||
        page.sections[index].result is! AsyncError) {
      return;
    }
    await _loadSection(page, index);
  }

  Future<void> retryErrors(Object instance) async {
    final page = _pages[instance];
    if (page == null) return;
    await Future.wait([
      for (var i = 0; i < page.sections.length; i++)
        if (page.sections[i].result is AsyncError) _loadSection(page, i),
    ]);
  }

  Future<void> refresh(Object instance) async {
    final page = _pages[instance];
    if (page == null || !_isVisible(instance)) return;
    _queue.cancel(page);
    page.invalidate();
    page.feed = const PagedFeed();
    if (page.definition.kind == AppPageKind.feed) {
      page.optionsReady = false;
      if (await _loadOptions(page)) await loadFeed(instance);
    } else {
      await Future.wait([
        for (var i = 0; i < page.sections.length; i++) _loadSection(page, i),
      ]);
    }
  }

  Future<void> _loadSection(_PageInstance page, int index) async {
    final section = page.sections[index];
    final definition = page.definition.sections[index];
    final generation = section.calls.generation;
    section.result = const AsyncLoading();
    _publish();
    final request = AppDataRequest.section(
      definition,
      params: page.params,
      filters: {
        if (definition.switchConfig case final config?)
          config.key: section.selected!,
      },
    );
    final AsyncValue<AppDataResult> result = await AsyncValue.guard(
      () => _queue.call(
        page,
        section.calls,
        ref.read(exploreTimeoutProvider),
        (source) => source.appData(request),
      ),
    );
    if (!ref.mounted || !section.calls.isCurrent(generation)) return;
    section.result = result;
    _publish();
  }

  Future<bool> _loadOptions(_PageInstance page) async {
    final generation = page.optionsCalls.generation;
    page.loadingOptions = true;
    _publish();
    await Future.wait([
      for (final filter in page.filters)
        if (filter.definition.optionsFrom != null)
          _loadOption(page, filter, preserve: true),
    ]);
    if (!ref.mounted || !page.optionsCalls.isCurrent(generation)) return false;
    page.loadingOptions = false;
    page.optionsReady = true;
    return true;
  }

  Future<void> _loadOption(
    _PageInstance page,
    _FilterInstance filter, {
    required bool preserve,
  }) async {
    final generation = page.optionsCalls.generation;
    filter.loading = true;
    filter.error = null;
    _publish();
    final request = AppDataRequest.optionsFrom(
      filter.definition.optionsFrom!,
      params: page.params,
      filters: {
        for (final group in page.filters)
          if (group.definition.optionsFrom == null)
            group.definition.key: group.value,
      },
    );
    final result = await AsyncValue.guard(
      () => _queue.call(
        page,
        page.optionsCalls,
        ref.read(exploreTimeoutProvider),
        (source) async =>
            await source.appData(request) as AppFilterOptionsResult,
      ),
    );
    if (!ref.mounted || !page.optionsCalls.isCurrent(generation)) return;
    filter.loading = false;
    filter.error = result.error;
    filter.setOptions(result.value?.options ?? const [], preserve: preserve);
    _publish();
  }

  Future<void> retryOptions(
    Object instance,
    int index,
    Object contentKey,
  ) async {
    final page = _pages[instance];
    if (page == null ||
        page.contentKey != contentKey ||
        !_isVisible(instance) ||
        !page.optionsReady) {
      return;
    }
    final filter = page.filters[index];
    if (filter.error == null || filter.loading) return;
    final previous = filter.value;
    final generation = page.optionsCalls.generation;
    await _loadOption(page, filter, preserve: false);
    if (!ref.mounted || !page.optionsCalls.isCurrent(generation)) return;
    if (filter.value != previous) await _restartFeed(instance, page);
  }

  Future<void> selectFilter(
    Object instance,
    Object contentKey,
    int index,
    int level,
    FilterOption option,
  ) async {
    final page = _pages[instance];
    if (page == null ||
        page.contentKey != contentKey ||
        !_isVisible(instance)) {
      return;
    }
    final filter = page.filters[index];
    if (filter.loading || level >= filter.selected.length) return;
    final options = level == 0
        ? filter.options
        : filter.selected[level - 1].children;
    if (!options.contains(option) || filter.selected[level] == option) {
      return;
    }
    final previous = filter.value;
    filter.selected = _completePath([...filter.selected.take(level), option]);
    if (previous == filter.value) {
      _publish();
    } else if (filter.definition.optionsFrom == null &&
        page.filters.any((group) => group.definition.optionsFrom != null)) {
      page.optionsCalls.nextGeneration();
      _queue.cancel(page, owner: page.optionsCalls);
      page.optionsReady = false;
      _resetFeed(page);
      if (await _loadOptions(page)) await loadFeed(instance);
    } else if (page.optionsReady) {
      await _restartFeed(instance, page);
    } else {
      _publish();
    }
  }

  Future<void> _restartFeed(Object instance, _PageInstance page) async {
    _resetFeed(page);
    await loadFeed(instance);
  }

  void _resetFeed(_PageInstance page) {
    page.feedCalls.nextGeneration();
    _queue.cancel(page, owner: page.feedCalls);
    page.feed = const PagedFeed();
  }

  Future<void> loadFeed(Object instance, {Object? initialContentKey}) async {
    final page = _pages[instance];
    if (page == null) return;
    if (initialContentKey != null &&
        (!_isVisible(instance) ||
            initialContentKey != page.contentKey ||
            page.feed.page != 0 ||
            page.feed.error != null)) {
      return;
    }
    if (!page.optionsReady) {
      if (page.loadingOptions || !await _loadOptions(page)) return;
    }
    final filters = {
      for (final filter in page.filters) filter.definition.key: filter.value,
    };
    await page.feedCalls.loadNext(
      page.feed,
      (result) {
        page.feed = result;
        _publish();
      },
      (number) => _queue.call(
        page,
        page.feedCalls,
        ref.read(exploreTimeoutProvider),
        (source) async {
          final result = await source.appData(
            AppDataRequest.feed(
              page.definition.data!,
              page: number,
              params: page.params,
              filters: filters,
            ),
          ) as AppSearchItemsResult;
          return PageResult(items: result.items, hasMore: result.hasMore);
        },
      ),
    );
  }

  void enterSearch([String? keyword]) {
    if (_source?.manifest case final manifest?
        when supportsSourceSearch(manifest)) {
      _searching = true;
      _updateQueueVisibility();
      _publish();
      if (keyword != null) unawaited(search(keyword));
    }
  }

  void exitSearch() {
    _searchCalls.nextGeneration();
    _queue.cancel(_searchOwner);
    _searching = false;
    _keyword = '';
    _searchFeed = const PagedFeed();
    _updateQueueVisibility();
    _publish();
  }

  Future<void> search(String keyword) async {
    if (!_searching) return;
    _searchCalls.nextGeneration();
    _queue.cancel(_searchOwner);
    _keyword = keyword.trim();
    _searchFeed = const PagedFeed();
    _publish();
    await loadMoreSearch();
  }

  Future<void> loadMoreSearch() async {
    final keyword = _keyword;
    if (!_searching || keyword.isEmpty) return;
    await _searchCalls.loadNext(
      _searchFeed,
      (result) {
        _searchFeed = result;
        _publish();
      },
      (page) => _queue.call(
        _searchOwner,
        _searchCalls,
        ref.read(searchTimeoutProvider),
        (source) => source.search(keyword, page),
      ),
    );
  }
}

final class _PageInstance {
  _PageInstance(this.definition, this.link)
    : params = Map.unmodifiable({
        for (final key in definition.params) key: ?link.params[key],
      }),
      optionsReady = !definition.filters.any(
        (filter) => filter.optionsFrom != null,
      ),
      filters = [
        for (final filter in definition.filters)
          _FilterInstance(filter, link.params[filter.key]),
      ],
      sections = [
        for (final section in definition.sections)
          _SectionInstance(section.switchConfig?.defaultValue),
      ];

  final AppPage definition;
  final PageLink link;
  final Map<String, String> params;
  final List<_FilterInstance> filters;
  final optionsCalls = PagedFeedCalls();
  bool optionsReady;
  bool loadingOptions = false;
  final List<_SectionInstance> sections;
  final contentKey = Object();
  final feedCalls = PagedFeedCalls();
  PagedFeed feed = const PagedFeed();

  AppPageView get view => (
    definition: definition,
    params: params,
    sections: List.unmodifiable([
      for (final section in sections)
        (selected: section.selected, result: section.result),
    ]),
    feed: !optionsReady ? feed.copyWith(loading: true) : feed,
    filters: List.unmodifiable(filters.map((filter) => filter.view)),
    waitingForOptions: !optionsReady,
    contentKey: contentKey,
  );

  void invalidate() {
    feedCalls.nextGeneration();
    optionsCalls.nextGeneration();
    loadingOptions = false;
    for (final section in sections) {
      section.calls.nextGeneration();
    }
  }
}

final class _SectionInstance {
  _SectionInstance(this.selected);

  final calls = PagedFeedCalls();
  String? selected;
  AsyncValue<AppDataResult>? result;
}

final class _FilterInstance {
  _FilterInstance(this.definition, this.param) {
    setOptions(definition.options ?? const [], preserve: false);
  }

  final AppFilter definition;
  final String? param;
  List<FilterOption> options = const [];
  List<FilterOption> selected = const [];
  String initialValue = '';
  bool loading = false;
  Object? error;

  String get value => selected.lastOrNull?.value ?? '';

  AppFilterView get view => (
    definition: definition,
    options: options,
    selected: selected,
    changed: value != initialValue,
    loading: loading,
    error: error,
  );

  void setOptions(List<FilterOption> next, {required bool preserve}) {
    final initial = next.isEmpty
        ? const <FilterOption>[]
        : _completePath(
            _findPath(next, param) ??
                _findPath(next, definition.defaultValue) ??
                [next.first],
          );
    initialValue = initial.lastOrNull?.value ?? '';
    // 优先恢复整条路径，保留不同分支中值相同的选项。
    var siblings = next;
    final restored = <FilterOption>[];
    if (preserve) {
      for (final previous in selected) {
        final match = siblings
            .where((option) => option.value == previous.value)
            .firstOrNull;
        if (match == null) break;
        restored.add(match);
        siblings = match.children;
      }
    }
    final samePath = restored.isNotEmpty && restored.length == selected.length
        ? _completePath(restored)
        : null;
    final preserved = samePath?.last.value == value
        ? samePath
        : preserve && selected.isNotEmpty
        ? _findLeafPath(next, value)
        : null;
    options = next;
    selected = preserved ?? initial;
  }
}

List<FilterOption>? _findPath(List<FilterOption> options, String? value) =>
    value == null ? null : findFilterOptionPath(options, value);

List<FilterOption>? _findLeafPath(List<FilterOption> options, String value) {
  for (final option in options) {
    if (option.children.isEmpty && option.value == value) return [option];
    final path = _findLeafPath(option.children, value);
    if (path != null) return [option, ...path];
  }
  return null;
}

List<FilterOption> _completePath(List<FilterOption> path) {
  final result = [...path];
  while (result.last.children.isNotEmpty) {
    result.add(result.last.children.first);
  }
  return List.unmodifiable(result);
}
