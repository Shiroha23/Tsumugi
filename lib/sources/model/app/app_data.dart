import '../../../core/engine/declarative/template.dart' show isAppTemplateKey;
import '../common.dart';
import 'app_links.dart';
import 'app_models.dart';
import 'app_normalization.dart';
import '../../../core/text/app_text.dart';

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

  /// 本次最多保留的条目数（§9.2 的显示上限、横幅 10、链接 50、选项 300）；feed 页为 null。
  int? get maxItems => switch (output) {
    AppDataOutput.banners => limit == null || limit! > 10 ? 10 : limit,
    AppDataOutput.links => limit ?? 50,
    AppDataOutput.filterOptions => 300,
    AppDataOutput.searchItems => limit,
  };

  /// 引擎入口的纵深防御：参数与筛选通常来自已校验的跳转与选项，这里再丢弃
  /// 名称不合法、参数超过 1024 字符或筛选值超过 256 字符的项（source-spec §9.3、§9.5）。
  AppDataRequest sanitized({void Function(String)? log}) {
    Map<String, String> keep(Map<String, String> values, String kind, int max) {
      final out = <String, String>{};
      for (final MapEntry(:key, :value) in values.entries) {
        if (!isAppTemplateKey(key) || exceedsAppTextLimit(value, max)) {
          log?.call('忽略无效的应用$kind：名称或长度不合法');
          continue;
        }
        out[key] = value;
      }
      return out;
    }

    return AppDataRequest(
      rule: rule,
      output: output,
      params: keep(params, '参数', 1024),
      filters: keep(filters, '筛选值', 256),
      page: page < 1 ? 1 : page,
      limit: limit,
    );
  }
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
    if (options == null) {
      throw AppTextFormatException(
        const AppText(AppTextId.errFilterOptionsArray),
      );
    }
    return AppFilterOptionsResult(options);
  }
  final result = readAppItemsResult(json);
  if (result == null) {
    throw AppTextFormatException(const AppText(AppTextId.errAppDataShape));
  }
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
