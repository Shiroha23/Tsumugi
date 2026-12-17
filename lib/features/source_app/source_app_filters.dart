import 'dart:ui' show PointerDeviceKind;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/window_class.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/app_structure.dart';
import '../../sources/runtime/source_error_text.dart';
import 'source_app_controller.dart';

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

  Widget _group(AppPageView view, int index, {bool Function()? canAct}) =>
      _FilterGroup(
        filter: view.filters[index],
        onSelect: (level, option) {
          if (canAct?.call() == false) return;
          controller.selectFilter(
            instance,
            view.contentKey,
            index,
            level,
            option,
          );
        },
        onRetry: view.waitingForOptions
            ? null
            : () {
                if (canAct?.call() == false) return;
                controller.retryOptions(instance, index, view.contentKey);
              },
      );

  Future<void> _openSheet(BuildContext context) async {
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
          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 12),
                    const Expanded(child: Text('更多筛选')),
                    AppIconButton(
                      label: '关闭',
                      onPressed: close,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      for (final (index, _) in view.filters.indexed.skip(3))
                        _group(view, index, canAct: canAct),
                    ],
                  ),
                ),
              ],
            ),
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
    final wide = AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? fluentPaneMode(context) == f.PaneDisplayMode.expanded
        : WindowClass.of(context) != WindowClass.compact;
    final hidden = wide
        ? const <AppFilterView>[]
        : page.filters.skip(3).where(_hasRow).toList();
    final changed = hidden.where((filter) => filter.changed).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, _) in page.filters.indexed.take(
          wide ? page.filters.length : 3,
        ))
          _group(page, index),
        if (hidden.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AppButton(
              variant: AppButtonVariant.text,
              onPressed: () => _openSheet(context),
              child: Text(changed == 0 ? '更多筛选' : '更多筛选（$changed）'),
            ),
          ),
      ],
    );
  }
}

bool _hasRow(AppFilterView filter) =>
    filter.options.isNotEmpty || filter.error != null || filter.loading;

class _FilterGroup extends StatelessWidget {
  const _FilterGroup({
    required this.filter,
    required this.onSelect,
    required this.onRetry,
  });

  final AppFilterView filter;
  final void Function(int level, FilterOption option) onSelect;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (!_hasRow(filter)) return const SizedBox.shrink();
    final name = Text(
      filter.definition.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
          ? f.FluentTheme.of(context).typography.body?.copyWith(
              color: f.FluentTheme.of(context).resources.textFillColorSecondary,
            )
          : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          if (filter.error case final error?)
            _row(
              context,
              name,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppTooltip(
                  message: describeSourceError(error).title,
                  child: AppButton(
                    variant: AppButtonVariant.text,
                    onPressed: onRetry,
                    child: const Text('重试'),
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

  Widget _row(BuildContext context, Widget? name, Widget choices) => Row(
    children: [
      SizedBox(
        width: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
            ? 44
            : (MediaQuery.sizeOf(context).width * 0.23)
                  .clamp(56.0, 112.0)
                  .toDouble(),
        child: name,
      ),
      const SizedBox(width: 8),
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
            AppChoiceChip(
              label: Text(option.name),
              selected: filter.selected[level] == option,
              onSelected: filter.loading
                  ? null
                  : (selected) {
                      if (selected) onSelect(level, option);
                    },
            ),
      ],
    );
    if (!fluent) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: row,
      );
    }
    return _FluentFilterScroller(child: row);
  }
}

/// 放不下的筛选行横向滑动：悬停显示叠在底部的滚动条，鼠标可按住拖动；
/// 竖向滚轮仍交给整页（Windows 设计文档 §5.8）。
class _FluentFilterScroller extends StatefulWidget {
  const _FluentFilterScroller({required this.child});

  final Widget child;

  @override
  State<_FluentFilterScroller> createState() => _FluentFilterScrollerState();
}

class _FluentFilterScrollerState extends State<_FluentFilterScroller> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        scrollbars: false,
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: f.Scrollbar(
        controller: _controller,
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: widget.child,
        ),
      ),
    );
  }
}

const _smallFilterButton = f.ButtonStyle(
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
);
