import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/cupertino_layout.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/window_class.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/app_structure.dart';
import '../../shared/source_error_text.dart';
import '../common/cupertino_media_controls.dart';
import 'fluent_horizontal_scroll.dart';
import 'material_source_app.dart';
import 'source_app_controller.dart';
import '../../l10n/l10n.dart';

class SourceAppFilters extends StatelessWidget {
  const SourceAppFilters({
    super.key,
    required this.page,
    required this.controller,
    required this.instance,
  });

  final AppPageView page;
  final SourceAppController controller;
  final Object instance;

  Widget _group(
    AppPageView view,
    int index, {
    bool Function()? canAct,
    bool wrap = false,
  }) => _FilterGroup(
    wrap: wrap,
    filter: view.filters[index],
    names: [for (final filter in view.filters) filter.definition.name],
    onSelect: (level, option) {
      if (canAct?.call() == false) return;
      controller.selectFilter(instance, view.contentKey, index, level, option);
    },
    onRetry: view.waitingForOptions
        ? null
        : () {
            if (canAct?.call() == false) return;
            controller.retryOptions(instance, index, view.contentKey);
          },
  );

  /// iOS 只有第一组作标签，其余都在「筛选」表单里（ios.md §5.18）。
  static bool _cupertino(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;

  static List<AppFilterView> _inSheet(BuildContext context, AppPageView page) =>
      page.filters.skip(_cupertino(context) ? 1 : 3).where(_hasRow).toList();

  /// iOS 导航栏里的「筛选 · N」；没有可放进表单的筛选时为 null。
  static AppPageAction? action(
    BuildContext context, {
    required AppPageView? page,
    required SourceAppController controller,
    required Object instance,
  }) {
    if (page == null || !_cupertino(context)) return null;
    final hidden = _inSheet(context, page);
    if (hidden.isEmpty) return null;
    final changed = hidden.where((filter) => filter.changed).length;
    return AppPageAction.bar(
      AppBarItem(
        label: context.l10n.filter,
        text: changed == 0
            ? context.l10n.filter
            : context.l10n.filterCount(changed),
        onPressed: () => SourceAppFilters(
          page: page,
          controller: controller,
          instance: instance,
        ).openSheet(context),
      ),
    );
  }

  Future<void> openSheet(BuildContext context) async {
    final cupertino = _cupertino(context);
    final pageRoute = ModalRoute.of(context);
    final contentKey = page.contentKey;
    ModalRoute<dynamic>? sheetRoute;
    bool isCurrent() => sheetRoute?.isCurrent == true;
    bool isValid() =>
        context.mounted &&
        pageRoute?.isActive == true &&
        controller.canUseFilterSheet(instance, contentKey);

    void close() {
      final route = sheetRoute;
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        route.navigator!.pop();
      } else {
        route.navigator!.removeRoute(route);
      }
    }

    bool canAct() {
      if (!isValid() || !isCurrent()) {
        close();
        return false;
      }
      return true;
    }

    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      grouped: cupertino,
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, ref, _) {
          sheetRoute = ModalRoute.of(sheetContext);
          final current = ModalRoute.isCurrentOf(sheetContext) == true;
          final view = ref
              .watch(
                sourceAppControllerProvider((
                  sourceId: controller.sourceId,
                  session: controller.session,
                )),
              )
              .pages[instance];
          final valid = view != null && isValid();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!sheetContext.mounted) return;
            if (!isValid()) {
              close();
            } else if (current && isCurrent()) {
              controller.showFilterSheet(instance, contentKey, isCurrent);
            }
          });
          if (!valid) return const SizedBox.shrink();
          final sheet = SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (cupertino)
                  CupertinoSheetHeader(title: context.l10n.filter)
                else
                  Row(
                    children: [
                      if (AppPlatformStyle.of(sheetContext) ==
                          AppPlatformStyle.material) ...[
                        SizedBox(width: materialSourceGutter(sheetContext)),
                        Expanded(
                          child: Text(
                            context.l10n.moreFilters,
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                        ),
                      ] else ...[
                        const SizedBox(width: 16),
                        Expanded(child: Text(context.l10n.moreFilters)),
                      ],
                      AppIconButton(
                        label: context.l10n.close,
                        onPressed: close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.only(bottom: cupertino ? 24 : 8),
                    children: [
                      for (final (index, _) in view.filters.indexed.skip(
                        cupertino ? 1 : 3,
                      ))
                        _group(view, index, canAct: canAct, wrap: cupertino),
                    ],
                  ),
                ),
              ],
            ),
          );
          if (!cupertino) return sheet;
          // 深色下表单与卡片同色，标签改用填充色才看得见。
          final theme = Theme.of(sheetContext);
          final colors = AppColors.of(sheetContext);
          return Theme(
            data: theme.copyWith(
              extensions: [
                for (final extension in theme.extensions.values)
                  if (extension is! AppColors) extension,
                colors.copyWith(
                  card: CupertinoColors.tertiarySystemFill.resolveFrom(
                    sheetContext,
                  ),
                ),
              ],
            ),
            child: sheet,
          );
        },
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
    );
    controller.hideFilterSheet(isCurrent);
  }

  @override
  Widget build(BuildContext context) {
    if (_cupertino(context)) {
      final conditions = [
        for (final filter in _inSheet(context, page))
          if (filter.changed)
            for (final option in filter.selected.reversed.take(1)) option.name,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (page.filters.isNotEmpty) _group(page, 0),
          if (conditions.isNotEmpty)
            Padding(
              padding: cupertinoPageInsets(context).copyWith(top: 7),
              child: Text(
                conditions.join(' · '),
                style: AppTypography.of(context).supporting,
              ),
            ),
        ],
      );
    }
    final wide = AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? fluentPaneMode(context) == f.PaneDisplayMode.expanded
        : WindowClass.of(context) != WindowClass.compact;
    final hidden = wide
        ? const <AppFilterView>[]
        : page.filters.skip(3).where(_hasRow).toList();
    final changed = hidden.where((filter) => filter.changed).length;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final shown = [
      for (final (index, filter) in page.filters.indexed.take(
        wide ? page.filters.length : 3,
      ))
        if (!fluent || _hasRow(filter)) _group(page, index),
    ];
    // Fluent 照画板：组间距 8；筛选区与下方封面网格（自带 12 内边距）相距 18。
    return Padding(
      padding: EdgeInsets.only(bottom: fluent && shown.isNotEmpty ? 6 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: fluent ? 8 : 0,
        children: [
          ...shown,
          if (hidden.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: material ? materialSourceGutter(context) : 12,
              ),
              child: material
                  ? AppActionChip(
                      avatar: const Icon(Icons.tune),
                      onPressed: () => openSheet(context),
                      label: Text(
                        changed == 0
                            ? context.l10n.moreFilters
                            : context.l10n.moreFiltersCount(changed),
                      ),
                    )
                  : AppButton(
                      variant: AppButtonVariant.text,
                      onPressed: () => openSheet(context),
                      child: Text(
                        changed == 0
                            ? context.l10n.moreFilters
                            : context.l10n.moreFiltersCountLabel(changed),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

bool _hasRow(AppFilterView filter) =>
    filter.options.isNotEmpty || filter.error != null || filter.loading;

Widget _chip(
  AppFilterView filter,
  int level,
  FilterOption option,
  void Function(int level, FilterOption option) onSelect,
) => AppChoiceChip(
  label: Text(option.name),
  showCheckmark: false,
  selected: filter.selected.elementAtOrNull(level) == option,
  onSelected: filter.loading
      ? null
      : (selected) {
          if (selected) onSelect(level, option);
        },
);

class _FilterGroup extends StatelessWidget {
  const _FilterGroup({
    required this.filter,
    required this.names,
    required this.onSelect,
    required this.onRetry,
    required this.wrap,
  });

  final AppFilterView filter;

  /// iOS 表单里的一组：组名在上，选项放不下时换行。
  final bool wrap;

  /// 本页全部筛选的组名，安卓据此统一组名列宽。
  final List<String> names;
  final void Function(int level, FilterOption option) onSelect;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (!_hasRow(filter)) return const SizedBox.shrink();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertino(context);
    }
    final name = Text(
      filter.definition.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
          ? f.FluentTheme.of(context).typography.body?.copyWith(
              color: f.FluentTheme.of(context).resources.textFillColorSecondary,
            )
          : AppPlatformStyle.of(context) == AppPlatformStyle.material
          ? _materialNameStyle(context)
          : null,
    );
    return Padding(
      padding: AppPlatformStyle.of(context) == AppPlatformStyle.material
          ? EdgeInsetsDirectional.only(start: materialSourceGutter(context))
          : const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        spacing: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
            ? 8
            : 0,
        children: [
          if (filter.error case final error?)
            _row(
              context,
              name,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppTooltip(
                  message: describeSourceError(error, context.l10n).title,
                  child: AppButton(
                    variant: AppButtonVariant.text,
                    onPressed: onRetry,
                    child: Text(context.l10n.retry),
                  ),
                ),
              ),
            )
          else if (filter.options.isEmpty)
            _row(
              context,
              name,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SkeletonBox(width: 112, height: 16, radius: 8),
                ),
              ),
            )
          else ...[
            _row(context, name, _choices(context, 0, filter.options)),
            for (final (level, option) in filter.selected.indexed)
              if (option.children.isNotEmpty)
                _row(
                  context,
                  null,
                  _choices(context, level + 1, option.children),
                ),
          ],
        ],
      ),
    );
  }

  Widget _cupertino(BuildContext context) {
    final insets = wrap
        ? const EdgeInsets.symmetric(horizontal: 16)
        : cupertinoPageInsets(context);
    Widget level(int level, List<FilterOption> options) {
      final chips = [
        for (final option in options) _chip(filter, level, option, onSelect),
      ];
      return wrap
          ? Padding(
              padding: insets,
              child: Wrap(spacing: 8, children: chips),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: insets,
              child: Row(spacing: 8, children: chips),
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (wrap)
          Padding(
            // 与分组列表的小标题相同；标签自己上方还有 5 的触控区。
            padding: insets.copyWith(top: 16, bottom: 5),
            child: Semantics(
              header: true,
              child: Text(
                filter.definition.name,
                style: TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  letterSpacing: appleTracking(context, 17),
                  fontWeight: systemWeight(context, FontWeight.w600),
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ),
        if (filter.error case final error?)
          Padding(
            padding: insets,
            child: SourceErrorView(
              error: error,
              compact: true,
              compactMessage: context.l10n.filterLoadFailed(
                filter.definition.name,
              ),
              onRetry: onRetry,
            ),
          )
        else if (filter.options.isEmpty)
          Padding(
            padding: insets.copyWith(top: 5, bottom: 5),
            child: const Row(
              spacing: 8,
              children: [
                SkeletonBox(width: 58, height: 34, radius: 17),
                SkeletonBox(width: 74, height: 34, radius: 17),
                SkeletonBox(width: 58, height: 34, radius: 17),
              ],
            ),
          )
        else ...[
          level(0, filter.options),
          for (final (index, option) in filter.selected.indexed)
            if (option.children.isNotEmpty) level(index + 1, option.children),
        ],
      ],
    );
  }

  TextStyle? _materialNameStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  /// 组名列：两个字时为画板的 36，更长时按最长的组名加宽，各行对齐。
  double _materialNameWidth(BuildContext context) {
    var width = 36.0;
    for (final name in names) {
      final painter = TextPainter(
        text: TextSpan(text: name, style: _materialNameStyle(context)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      width = math.max(width, painter.width.ceilToDouble());
      painter.dispose();
    }
    return math.min(width, 112);
  }

  Widget _row(BuildContext context, Widget? name, Widget choices) => Row(
    children: [
      SizedBox(
        width: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
            ? 44
            : AppPlatformStyle.of(context) == AppPlatformStyle.material
            ? _materialNameWidth(context)
            : (MediaQuery.sizeOf(context).width * 0.23)
                  .clamp(56.0, 112.0)
                  .toDouble(),
        child: name,
      ),
      SizedBox(
        width: AppPlatformStyle.of(context) == AppPlatformStyle.fluent ? 6 : 8,
      ),
      Expanded(child: choices),
    ],
  );

  Widget _choices(BuildContext context, int level, List<FilterOption> options) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final toggleStyle = fluent
        ? f.ToggleButtonThemeData(
            checkedButtonStyle: f.ToggleButtonThemeData.standard(
              f.FluentTheme.of(context),
            ).checkedButtonStyle!.copyWith(padding: _smallFilterButton.padding),
            uncheckedButtonStyle: _smallFilterButton,
          )
        : null;
    final row = Row(
      spacing: fluent ? 6 : 8,
      children: [
        for (final option in options)
          if (toggleStyle != null)
            SizedBox(
              height: 28,
              child: f.ToggleButton(
                checked: filter.selected.elementAtOrNull(level) == option,
                onChanged: filter.loading
                    ? null
                    : (checked) {
                        if (checked) onSelect(level, option);
                      },
                style: toggleStyle,
                child: Text(option.name),
              ),
            )
          else
            _chip(filter, level, option, onSelect),
      ],
    );
    if (!fluent) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: AppPlatformStyle.of(context) == AppPlatformStyle.material
            ? EdgeInsetsDirectional.only(end: materialSourceGutter(context))
            : null,
        child: row,
      );
    }
    return FluentHorizontalScroll(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: row,
      ),
    );
  }
}

const _smallFilterButton = f.ButtonStyle(
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
);
