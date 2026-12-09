import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/app_structure.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_runtime.dart';
import '../../sources/source.dart';
import '../common/paged_feed.dart';
import '../common/source_search.dart';
import '../common/source_session.dart';
import '../explore/explore_controller.dart';
import '../search/search_controller.dart';
import 'source_app_queue.dart';

part 'source_app_controller.g.dart';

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

typedef AppPageView = ({
  AppPage definition,
  Map<String, String> params,
  List<AppSectionView> sections,
  PagedFeed feed,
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
  Object? _visible;
  bool Function()? _routeIsCurrent;
  bool _searching = false;
  String _keyword = '';
  PagedFeed _searchFeed = const PagedFeed();

  @override
  SourceAppView build(String sourceId) {
    _queue = SourceAppQueue(
      () => ref.read(sourceRuntimeProvider).get(sourceId),
    );
    watchSourceChanges(ref, sourceId, _syncSource);
    ref.onDispose(() {
      _queue.cancel();
      _searchCalls.nextGeneration();
      for (final page in _pages.values) {
        page.invalidate();
      }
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

    _queue.cancel();
    _searchCalls.nextGeneration();
    for (final page in _pages.values) {
      page.invalidate();
    }
    final previousPages = Map.of(_pages);
    _pages.clear();
    if (structure == null) {
      _tab = null;
      exitSearch();
      return;
    }

    final tabs = appTabKeys(structure);
    final previousTab = _tab;
    if (!tabs.contains(_tab)) _tab = tabs.first;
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

  void registerPage(Object instance, String pageId, Map<String, String> query) {
    final link = PageLink(pageId, params: query);
    _queue.cancel(page: instance);
    _pages.remove(instance)?.invalidate();
    _routes[instance] = link;
    _putPage(instance, link);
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
    _queue.cancel(page: instance);
    _pages[instance]?.invalidate();
    if (_visible == instance) {
      _visible = null;
      _updateQueueVisibility();
    }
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
    _queue.show(
      _structure == null
          ? null
          : _searching && _visible != null && _visible == _tab
          ? _searchOwner
          : _visible,
      _routeIsCurrent,
    );
  }

  bool _isVisible(Object page) =>
      _visible == page && !(page == _tab && _searching);

  void selectTab(AppTabKey tab, {Map<String, String>? params}) {
    final structure = _structure;
    if (structure == null || !appTabKeys(structure).contains(tab)) {
      return;
    }
    final previous = _tab;
    final old = _pages[tab];
    if (old == null ||
        (params != null && !mapEquals(params, old.link.params))) {
      _queue.cancel(page: tab);
      old?.invalidate();
      _putPage(tab, PageLink(tab.page, params: params ?? const {}));
    }
    if (_visible == previous) _visible = tab;
    _tab = tab;
    exitSearch();
  }

  void _putPage(Object instance, PageLink link) {
    final structure = _structure;
    final definition = structure?.pages[link.page];
    if (structure == null || definition == null) return;
    // 手工输入的路由也走同一套参数校验。
    final checked = parseLink({
      'page': link.page,
      'params': link.params,
    }, structure) as PageLink?;
    _pages[instance] = _PageInstance(
      definition,
      checked ?? PageLink(link.page),
    );
  }

  void ensureSection(Object instance, int index, Object contentKey) {
    final page = _pages[instance];
    if (!_isVisible(instance) ||
        page == null ||
        page.contentKey != contentKey ||
        page.sections[index].result != null) {
      return;
    }
    unawaited(_loadSection(instance, page, index));
  }

  Future<void> switchSection(Object instance, int index, String value) async {
    final page = _pages[instance];
    if (page == null || !_isVisible(instance)) return;
    final section = page.sections[index];
    if (section.selected == value) return;
    _cancelSection(instance, page, index);
    section.selected = value;
    await _loadSection(instance, page, index);
  }

  void _cancelSection(Object instance, _PageInstance page, int index) {
    final section = page.sections[index];
    section.calls.nextGeneration();
    _queue.cancel(page: instance, owner: section.calls);
    section.result = null;
  }

  Future<void> retrySection(Object instance, int index) async {
    final page = _pages[instance];
    if (page == null ||
        !_isVisible(instance) ||
        page.sections[index].result is! AsyncError) {
      return;
    }
    await _loadSection(instance, page, index);
  }

  Future<void> retryErrors(Object instance) async {
    final page = _pages[instance];
    if (page == null) return;
    await Future.wait([
      for (var i = 0; i < page.sections.length; i++)
        if (page.sections[i].result is AsyncError)
          _loadSection(instance, page, i),
    ]);
  }

  Future<void> refresh(Object instance) async {
    final page = _pages[instance];
    if (page == null || !_isVisible(instance)) return;
    _queue.cancel(page: instance);
    page.invalidate();
    page.feed = const PagedFeed();
    if (page.definition.kind == AppPageKind.feed) {
      await loadFeed(instance);
    } else {
      await Future.wait([
        for (var i = 0; i < page.sections.length; i++)
          _loadSection(instance, page, i),
      ]);
    }
  }

  Future<void> _loadSection(
    Object instance,
    _PageInstance page,
    int index,
  ) async {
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
        instance,
        section.calls,
        ref.read(exploreTimeoutProvider),
        (source) => source.appData(request),
      ),
    );
    if (!ref.mounted || !section.calls.isCurrent(generation)) return;
    section.result = result;
    _publish();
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
    await page.feedCalls.loadNext(
      page.feed,
      (result) {
        page.feed = result;
        _publish();
      },
      (number) => _queue.call(
        instance,
        page.feedCalls,
        ref.read(exploreTimeoutProvider),
        (source) async {
          final result = await source.appData(
            AppDataRequest.feed(
              page.definition.data!,
              page: number,
              params: page.params,
              filters: page.filters,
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
    _queue.cancel(page: _searchOwner);
    _searching = false;
    _keyword = '';
    _searchFeed = const PagedFeed();
    _updateQueueVisibility();
    _publish();
  }

  Future<void> search(String keyword) async {
    if (!_searching) return;
    _searchCalls.nextGeneration();
    _queue.cancel(page: _searchOwner);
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
      filters = Map.unmodifiable({
        for (final filter in definition.filters)
          filter.key: _initialValue(filter, link.params[filter.key]),
      }),
      sections = [
        for (final section in definition.sections)
          _SectionInstance(section.switchConfig?.defaultValue),
      ];

  final AppPage definition;
  final PageLink link;
  final Map<String, String> params;
  final Map<String, String> filters;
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
    feed: feed,
    contentKey: contentKey,
  );

  void invalidate() {
    feedCalls.nextGeneration();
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

String _initialValue(AppFilter filter, String? param) {
  final options = filter.options;
  if (options == null || options.isEmpty) return '';
  final fromParam = param == null ? null : findFilterOptionPath(options, param);
  final fallback = filter.defaultValue;
  final path =
      fromParam ??
      (fallback == null ? null : findFilterOptionPath(options, fallback));
  var option = path?.last ?? options.first;
  while (option.children.isNotEmpty) {
    option = option.children.first;
  }
  return option.value;
}
