import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../shared/ui/platform_style.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_runtime.dart';
import '../../sources/source_call.dart';

part 'search_controller.g.dart';

/// 单个源一次搜索（含首次创建源实例）的最长等待时间。源等待用户操作（验证页）期间暂停计时，
/// 超时后取消底层调用（[runSourceCall]，#65）。
@Riverpod(keepAlive: true)
Duration searchTimeout(Ref ref) => const Duration(seconds: 30);

/// 一个源的搜索结果分组。
@immutable
final class SourceSearchGroup {
  const SourceSearchGroup({
    required this.sourceId,
    required this.sourceName,
    required this.type,
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.loading = false,
    this.error,
  });

  final String sourceId;
  final String sourceName;
  final MediaType type;
  final List<SearchItem> items;

  /// 已成功加载的最后一页（从 1 开始）；0 表示还没有任何一页成功。
  final int page;
  final bool hasMore;

  /// 正在加载第 [page] + 1 页。
  final bool loading;

  /// 最近一次加载的错误（[SourceException]、[TimeoutException] 等）。
  final Object? error;

  SourceSearchGroup copyWith({
    List<SearchItem>? items,
    int? page,
    bool? hasMore,
    bool? loading,
    Object? Function()? error,
  }) => SourceSearchGroup(
    sourceId: sourceId,
    sourceName: sourceName,
    type: type,
    items: items ?? this.items,
    page: page ?? this.page,
    hasMore: hasMore ?? this.hasMore,
    loading: loading ?? this.loading,
    error: error == null ? this.error : error(),
  );
}

@immutable
final class SearchState {
  const SearchState({
    this.keyword = '',
    this.type = MediaType.comic,
    this.groups = const [],
    this.started = false,
  });

  final String keyword;

  /// null 为全部类型（安卓与 iOS 提供）。
  final MediaType? type;

  /// 按源排序的分组；每个源的结果到达时就地更新（流式出现）。
  final List<SourceSearchGroup> groups;

  /// 是否已经发起过搜索（区分「还没搜」和「没有可用源」）。
  final bool started;

  SearchState copyWith({List<SourceSearchGroup>? groups}) => SearchState(
    keyword: keyword,
    type: type,
    groups: groups ?? this.groups,
    started: started,
  );
}

/// 对所有已启用的源并发搜索（architecture §5.1）。单源失败 / 超时只影响自己的分组。
@riverpod
class SourceSearchController extends _$SourceSearchController {
  /// 每次新搜索递增；过时的结果按它丢弃。
  int _generation = 0;

  /// 当前 [state] 中分组所属的搜索代号。新搜索在读取注册表期间旧分组仍在显示，
  /// 此时两者不相等，旧分组不能再发起分页请求。
  int _shownGeneration = 0;

  /// 当前一代搜索进行中的调用；新搜索开始或控制器销毁时取消（释放各源的串行队列）。
  final _tickets = <SourceCallTicket>{};

  @override
  SearchState build() {
    ref.onDispose(_cancelAll);
    return ref.watch(routerPlatformStyleProvider) == AppPlatformStyle.fluent
        ? const SearchState()
        : const SearchState(type: null);
  }

  void _cancelAll() {
    for (final t in _tickets.toList()) {
      t.cancel();
    }
    _tickets.clear();
  }

  /// 切换媒体类型；已有关键词时按新类型重新搜索。从「全部」切到某个类型时
  /// 已有这些源的结果，只筛选、不再请求。
  Future<void> setType(MediaType? type) async {
    if (type == state.type) return;
    if (state.type == null &&
        state.started &&
        _shownGeneration == _generation) {
      state = SearchState(
        keyword: state.keyword,
        type: type,
        groups: [
          for (final g in state.groups)
            if (g.type == type) g,
        ],
        started: true,
      );
      return;
    }
    state = SearchState(
      keyword: state.keyword,
      type: type,
      groups: state.groups,
      started: state.started,
    );
    if (state.keyword.isNotEmpty) await search(state.keyword);
  }

  /// 退出搜索：取消进行中的调用，清掉关键词与结果，保留所选类型。
  void clear() {
    _shownGeneration = ++_generation;
    _cancelAll();
    state = SearchState(type: state.type);
  }

  Future<void> search(String keyword) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return;
    final gen = ++_generation;
    _cancelAll();
    final type = state.type;
    final sources = await ref.read(sourceRegistryProvider).enabled(type: type);
    if (!ref.mounted || gen != _generation) return;
    _shownGeneration = gen;
    state = SearchState(
      keyword: kw,
      type: type,
      started: true,
      groups: [
        for (final s in sources)
          SourceSearchGroup(
            sourceId: s.id,
            sourceName: s.name,
            type: s.type,
            loading: true,
          ),
      ],
    );
    await Future.wait([for (final s in sources) _load(gen, s.id, kw, 1)]);
  }

  /// 加载 [sourceId] 的下一页（也用于失败后的重试）。
  Future<void> loadMore(String sourceId) async {
    // 新搜索尚未替换旧分组：旧关键词的分页请求不能混进新结果。
    if (_shownGeneration != _generation) return;
    final group = _group(sourceId);
    if (group == null || group.loading) return;
    if (group.page > 0 && !group.hasMore && group.error == null) return;
    _update(sourceId, (g) => g.copyWith(loading: true, error: () => null));
    await _load(_generation, sourceId, state.keyword, group.page + 1);
  }

  Future<void> _load(int gen, String sourceId, String keyword, int page) async {
    final timeout = ref.read(searchTimeoutProvider);
    final ticket = SourceCallTicket();
    _tickets.add(ticket);
    try {
      final result = await runSourceCall(
        acquire: () => ref.read(sourceRuntimeProvider).get(sourceId),
        run: (source) => source.search(keyword, page),
        timeout: timeout,
        ticket: ticket,
      ).whenComplete(() => _tickets.remove(ticket));
      if (!ref.mounted || gen != _generation) return;
      _update(
        sourceId,
        (g) => g.copyWith(
          items: [...g.items, ...result.items],
          page: page,
          hasMore: result.hasMore,
          loading: false,
          error: () => null,
        ),
      );
    } catch (e) {
      if (!ref.mounted || gen != _generation) return;
      _update(sourceId, (g) => g.copyWith(loading: false, error: () => e));
    }
  }

  SourceSearchGroup? _group(String sourceId) =>
      state.groups.where((g) => g.sourceId == sourceId).firstOrNull;

  void _update(
    String sourceId,
    SourceSearchGroup Function(SourceSearchGroup) change,
  ) {
    state = state.copyWith(
      groups: [
        for (final g in state.groups) g.sourceId == sourceId ? change(g) : g,
      ],
    );
  }
}
