import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_runtime.dart';
import '../../sources/source.dart';
import '../common/paged_feed.dart';
import '../explore/explore_controller.dart';
import '../explore/explore_preferences.dart';
import '../search/search_controller.dart';

part 'source_home_controller.g.dart';

@immutable
final class SourceHomeState {
  const SourceHomeState({
    this.installed = const AsyncLoading(),
    this.categories = const AsyncLoading(),
    this.categoryId,
    this.categoryFeed = const PagedFeed(),
    this.searching = false,
    this.keyword = '',
    this.searchFeed = const PagedFeed(),
  });

  final AsyncValue<InstalledSource?> installed;
  final AsyncValue<List<ExploreCategory>> categories;
  final String? categoryId;
  final PagedFeed categoryFeed;
  final bool searching;
  final String keyword;
  final PagedFeed searchFeed;

  InstalledSource? get source => installed.value;
  bool get hasExplore {
    final source = this.source;
    return source != null &&
        source.isUsable &&
        supportsExplore(source.manifest!);
  }

  SourceHomeState copyWith({
    AsyncValue<InstalledSource?>? installed,
    AsyncValue<List<ExploreCategory>>? categories,
    String? Function()? categoryId,
    PagedFeed? categoryFeed,
    bool? searching,
    String? keyword,
    PagedFeed? searchFeed,
  }) => SourceHomeState(
    installed: installed ?? this.installed,
    categories: categories ?? this.categories,
    categoryId: categoryId == null ? this.categoryId : categoryId(),
    categoryFeed: categoryFeed ?? this.categoryFeed,
    searching: searching ?? this.searching,
    keyword: keyword ?? this.keyword,
    searchFeed: searchFeed ?? this.searchFeed,
  );
}

@riverpod
class SourceHomeController extends _$SourceHomeController {
  final _categoryCalls = PagedFeedCalls();
  final _searchCalls = PagedFeedCalls();
  AsyncValue<InstalledSource?> _installed = const AsyncLoading();
  Timer? _syncTimer;
  bool _evicted = false;
  bool _recordedOpen = false;

  @override
  SourceHomeState build(String sourceId) {
    ref.listen(installedSourcesProvider(), (_, next) {
      _installed = next.whenData(
        (list) => list.where((source) => source.id == sourceId).firstOrNull,
      );
      _scheduleSync();
    }, fireImmediately: true);
    final evictions = ref.read(sourceRuntimeProvider).evictions.listen((id) {
      if (id != sourceId) return;
      _evicted = true;
      _scheduleSync();
    });
    ref.onDispose(evictions.cancel);
    ref.onDispose(() {
      _syncTimer?.cancel();
      _syncTimer = null;
      _evicted = false;
      _recordedOpen = false;
    });
    ref.onDispose(_categoryCalls.nextGeneration);
    ref.onDispose(_searchCalls.nextGeneration);
    return const SourceHomeState();
  }

  // 先等注册表推送这一轮的清单和启用状态，再处理运行时的驱逐通知。
  void _scheduleSync() => _syncTimer ??= Timer(Duration.zero, _syncSource);

  void _syncSource() {
    _syncTimer = null;
    if (!ref.mounted) return;
    final evicted = _evicted;
    _evicted = false;
    final previous = state;
    final source = _installed.value;
    if (source == null || !source.isUsable) {
      _categoryCalls.nextGeneration();
      _searchCalls.nextGeneration();
      state = SourceHomeState(installed: _installed);
      return;
    }
    if (!_recordedOpen) {
      _recordedOpen = true;
      final now = ref.read(exploreNowProvider)().millisecondsSinceEpoch;
      unawaited(
        ref
            .read(exploreSettingsProvider.notifier)
            .change((preferences) => preferences.opened(source.id, now)),
      );
    }
    final oldSource = previous.source;
    final changed =
        evicted ||
        (oldSource != null &&
            SourceRevision(oldSource) != SourceRevision(source));
    state = state.copyWith(installed: _installed);
    if (state.hasExplore && (!previous.hasExplore || changed)) {
      if (!previous.hasExplore && state.keyword.isNotEmpty) enterSearch();
      unawaited(reload());
    }
    if (!state.hasExplore && previous.hasExplore) {
      _categoryCalls.nextGeneration();
      state = state.copyWith(
        searching: false,
        categories: const AsyncLoading(),
        categoryId: () => null,
        categoryFeed: const PagedFeed(),
      );
    }
    if (changed &&
        (state.searching || !state.hasExplore) &&
        state.keyword.isNotEmpty) {
      unawaited(search(state.keyword));
    }
  }

  Future<void> reload() async {
    if (!state.hasExplore) return;
    final current = state.categoryId;
    final generation = _categoryCalls.nextGeneration();
    state = state.copyWith(
      categories: const AsyncLoading(),
      categoryFeed: const PagedFeed(),
    );
    final List<ExploreCategory> categories;
    try {
      categories = await _call(_categoryCalls, (source) => source.explore());
    } catch (error, stack) {
      if (ref.mounted && _categoryCalls.isCurrent(generation)) {
        state = state.copyWith(categories: AsyncError(error, stack));
      }
      return;
    }
    if (!ref.mounted || !_categoryCalls.isCurrent(generation)) {
      return;
    }
    final preferred =
        current ??
        (await ref.read(exploreSettingsProvider.future)).categoryOf(sourceId);
    if (!ref.mounted || !_categoryCalls.isCurrent(generation)) {
      return;
    }
    final category =
        categories.where((c) => c.id == preferred).firstOrNull ??
        categories.firstOrNull;
    state = state.copyWith(
      categories: AsyncData(categories),
      categoryId: () => category?.id,
    );
    if (category != null) await loadMoreCategories();
  }

  Future<void> selectCategory(String id) async {
    if (id == state.categoryId ||
        state.categories.value?.any((category) => category.id == id) != true) {
      return;
    }
    _categoryCalls.nextGeneration();
    state = state.copyWith(
      categoryId: () => id,
      categoryFeed: const PagedFeed(),
    );
    final saving = ref
        .read(exploreSettingsProvider.notifier)
        .change((preferences) => preferences.withCategory(sourceId, id));
    await loadMoreCategories();
    await saving;
  }

  Future<void> loadMoreCategories() async {
    final id = state.categoryId;
    final feed = state.categoryFeed;
    if (!state.hasExplore ||
        state.categories is! AsyncData ||
        id == null ||
        !feed.canLoadNext) {
      return;
    }
    final generation = _categoryCalls.generation;
    state = state.copyWith(
      categoryFeed: feed.copyWith(loading: true, error: () => null),
    );
    final result = await _categoryCalls.loadPage(
      generation,
      feed,
      feed.page + 1,
      () => _call(
        _categoryCalls,
        (source) => source.exploreList(id, feed.page + 1),
      ),
    );
    if (result != null && ref.mounted && _categoryCalls.isCurrent(generation)) {
      state = state.copyWith(categoryFeed: result);
    }
  }

  void enterSearch() => state = state.copyWith(searching: true);

  void exitSearch() {
    _searchCalls.nextGeneration();
    state = state.copyWith(
      searching: false,
      keyword: '',
      searchFeed: const PagedFeed(),
    );
  }

  Future<void> search(String keyword) async {
    _searchCalls.nextGeneration();
    state = state.copyWith(
      keyword: keyword.trim(),
      searchFeed: const PagedFeed(),
    );
    await loadMoreSearch();
  }

  Future<void> loadMoreSearch() async {
    final keyword = state.keyword;
    final feed = state.searchFeed;
    if (state.source?.isUsable != true ||
        keyword.isEmpty ||
        !feed.canLoadNext) {
      return;
    }
    final generation = _searchCalls.generation;
    state = state.copyWith(
      searchFeed: feed.copyWith(loading: true, error: () => null),
    );
    final result = await _searchCalls.loadPage(
      generation,
      feed,
      feed.page + 1,
      () => _call(
        _searchCalls,
        (source) => source.search(keyword, feed.page + 1),
      ),
    );
    if (result != null && ref.mounted && _searchCalls.isCurrent(generation)) {
      state = state.copyWith(searchFeed: result);
    }
  }

  Future<T> _call<T>(PagedFeedCalls calls, Future<T> Function(Source) run) =>
      calls.call(
        acquire: () => ref.read(sourceRuntimeProvider).get(sourceId),
        run: run,
        timeout: identical(calls, _searchCalls)
            ? ref.read(searchTimeoutProvider)
            : ref.read(exploreTimeoutProvider),
      );
}
