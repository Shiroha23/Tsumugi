import '../common.dart';
import 'app_links.dart';
import 'app_models.dart';
import 'app_normalization.dart';

enum AppDataOutput { searchItems, banners, links, filterOptions }

final class AppDataRequest {
  const AppDataRequest({
    required this.rule,
    required this.output,
    this.params = const {},
    this.filters = const {},
    this.page = 1,
    this.limit,
  });

  AppDataRequest.section(
    AppSection section, {
    Map<String, String> params = const {},
    Map<String, String> filters = const {},
  }) : this(
         rule: section.data,
         output: switch (section.type) {
           AppSectionType.banner => AppDataOutput.banners,
           AppSectionType.links => AppDataOutput.links,
           _ => AppDataOutput.searchItems,
         },
         params: params,
         filters: filters,
         limit: section.displayLimit,
       );

  const AppDataRequest.feed(
    AppDataRule rule, {
    required int page,
    Map<String, String> params = const {},
    Map<String, String> filters = const {},
  }) : this(
         rule: rule,
         output: AppDataOutput.searchItems,
         page: page,
         params: params,
         filters: filters,
       );

  const AppDataRequest.optionsFrom(
    AppDataRule rule, {
    Map<String, String> params = const {},
    Map<String, String> filters = const {},
  }) : this(
         rule: rule,
         output: AppDataOutput.filterOptions,
         params: params,
         filters: filters,
       );

  final AppDataRule rule;
  final AppDataOutput output;
  final Map<String, String> params;
  final Map<String, String> filters;
  final int page;
  final int? limit;
}

sealed class AppDataResult {
  const AppDataResult();
}

final class AppSearchItemsResult extends AppDataResult {
  const AppSearchItemsResult(this.items, this.hasMore);

  final List<SearchItem> items;
  final bool hasMore;
}

final class AppBannersResult extends AppDataResult {
  const AppBannersResult(this.items);

  final List<BannerItem> items;
}

final class AppLinksResult extends AppDataResult {
  const AppLinksResult(this.items);

  final List<LinkItem> items;
}

final class AppFilterOptionsResult extends AppDataResult {
  const AppFilterOptionsResult(this.options);

  final List<FilterOption> options;
}

/// 两种引擎共用结果形状检查与规范化（source-spec §9.4）。
AppDataResult normalizeAppDataResult(
  Object? json,
  AppDataRequest request,
  AppStructure app, {
  required Uri baseUrl,
  required Headers headers,
  void Function(String)? log,
}) {
  if (request.output == AppDataOutput.filterOptions) {
    final options = normalizeFilterOptions(json, log: log);
    if (options == null) throw const FormatException('应用筛选选项应为数组');
    return AppFilterOptionsResult(options);
  }
  final result = readAppItemsResult(json);
  if (result == null) throw const FormatException('应用数据应为带 items 数组的对象');
  return switch (request.output) {
    AppDataOutput.searchItems => AppSearchItemsResult(
      normalizeSearchItems(
        result.items,
        app,
        baseUrl: baseUrl,
        headers: headers,
        limit: request.limit,
        log: log,
      )!,
      result.hasMore,
    ),
    AppDataOutput.banners => AppBannersResult(
      normalizeBannerItems(
        result.items,
        app,
        baseUrl: baseUrl,
        headers: headers,
        limit: request.limit,
        log: log,
      )!,
    ),
    AppDataOutput.links => AppLinksResult(
      normalizeLinkItems(
        result.items,
        app,
        limit: request.limit ?? 50,
        log: log,
      )!,
    ),
    AppDataOutput.filterOptions => throw StateError('筛选选项应已解析'),
  };
}
