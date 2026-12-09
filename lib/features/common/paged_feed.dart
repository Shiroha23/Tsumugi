import 'package:flutter/foundation.dart';

import '../../sources/model/common.dart';
import '../../sources/source.dart';
import '../../sources/source_call.dart';

/// 逐页加载的条目列表（逐页追加）。
@immutable
final class PagedFeed {
  const PagedFeed({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.loading = false,
    this.error,
  });

  final List<SearchItem> items;

  /// 已成功加载的最后一页（从 1 开始）；0 表示还没有任何一页成功。
  final int page;
  final bool hasMore;

  /// 正在加载第 [page] + 1 页。
  final bool loading;

  /// 最近一次加载的错误。
  final Object? error;

  bool get canLoadNext => !loading && (page == 0 || hasMore || error != null);

  PagedFeed copyWith({
    List<SearchItem>? items,
    int? page,
    bool? hasMore,
    bool? loading,
    Object? Function()? error,
  }) => PagedFeed(
    items: items ?? this.items,
    page: page ?? this.page,
    hasMore: hasMore ?? this.hasMore,
    loading: loading ?? this.loading,
    error: error == null ? this.error : error(),
  );
}

/// 一组分页调用的生命周期。换分类、换关键词或销毁时使旧结果作废，并取消调用。
final class PagedFeedCalls {
  int _generation = 0;
  final _tickets = <SourceCallTicket>{};

  int get generation => _generation;

  bool isCurrent(int generation) => generation == _generation;

  int nextGeneration() {
    ++_generation;
    final tickets = _tickets.toList();
    _tickets.clear();
    for (final ticket in tickets) {
      ticket.cancel();
    }
    return _generation;
  }

  Future<T> call<T>({
    required Future<Source> Function() acquire,
    required Future<T> Function(Source source) run,
    required Duration timeout,
  }) {
    final ticket = SourceCallTicket();
    _tickets.add(ticket);
    return runSourceCall(
      acquire: acquire,
      run: run,
      timeout: timeout,
      ticket: ticket,
    ).whenComplete(() => _tickets.remove(ticket));
  }

  /// 开始取下一页，统一处理加载标记、分页与过时结果。
  Future<void> loadNext(
    PagedFeed feed,
    void Function(PagedFeed) update,
    Future<PageResult<SearchItem>> Function(int page) load,
  ) async {
    if (!feed.canLoadNext) return;
    final current = generation;
    final page = feed.page + 1;
    update(feed.copyWith(loading: true, error: () => null));
    final result = await loadPage(current, feed, page, () => load(page));
    if (result != null && isCurrent(current)) update(result);
  }

  /// 追加成功的页；失败保留已加载的内容，过时结果返回 null。
  Future<PagedFeed?> loadPage(
    int generation,
    PagedFeed feed,
    int page,
    Future<PageResult<SearchItem>> Function() load,
  ) async {
    if (!isCurrent(generation)) return null;
    try {
      final result = await load();
      if (!isCurrent(generation)) return null;
      return PagedFeed(
        items: List.unmodifiable([...feed.items, ...result.items]),
        page: page,
        hasMore: result.hasMore,
      );
    } catch (error) {
      if (!isCurrent(generation)) return null;
      return feed.copyWith(loading: false, error: () => error);
    }
  }
}
