import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/explore/explore_controller.dart';
import '../features/me/me_routes.dart';
import '../features/sources/sources_routes.dart';
import '../l10n/l10n.dart';
import '../shared/ui/native/native_ui.dart';
import '../sources/repository/providers.dart';
import 'sidebar.dart';

/// 侧边栏里的一项：标签的 id 与标签里的页面。源的首页由路由盖在外壳上打开。
typedef NativeSidebarEntry = ({String tab, String? route});

/// 竖屏时系统侧边栏里标签下面的内容：各个源、源管理、历史与下载。
BloomNativeNode nativeSidebarFooter(
  BuildContext context,
  WidgetRef ref, {
  required ValueChanged<NativeSidebarEntry> onSelected,
  required ValueChanged<String> onSource,
}) {
  final l10n = context.l10n;
  final all = ref.watch(exploreSourcesProvider).value ?? const [];
  BloomNativeNode row(
    String key,
    String icon,
    String title,
    VoidCallback tap,
  ) => BloomNativeButton(
    key: key,
    label: title,
    style: BloomNativeButtonStyle.plain,
    onPressed: tap,
    child:
        BloomNativeRow(
              children: [
                BloomNativeSymbol(
                  icon,
                  size: 18,
                  color: CupertinoColors.systemBlue.resolveFrom(context),
                ).frame(width: 28),
                BloomNativeText(title, maxLines: 1),
                BloomNativeSpacer(),
              ],
            )
            .frame(height: 44)
            // 透明的底色让文字之间的空白也点得到。
            .background(const Color(0x05808080)),
  );
  return BloomNativeColumn(
    spacing: 0,
    children: [
      for (final source in fluentSidebarSources(all, all.length))
        row(
          'source/${source.id}',
          'globe',
          source.name,
          () => onSource(source.id),
        ),
      row(
        'manage',
        'square.grid.2x2',
        l10n.manageSources,
        () => onSelected((tab: 'sources', route: SourcesRoutes.manage)),
      ),
      row(
        'history',
        'clock.arrow.circlepath',
        l10n.history,
        () => onSelected((tab: 'me', route: MeRoutes.history)),
      ),
      row(
        'downloads',
        'arrow.down.circle',
        l10n.downloads,
        () => onSelected((tab: 'me', route: MeRoutes.downloads)),
      ),
    ],
  );
}

/// iPad 的侧边栏（docs/design/ios.md §13）：项目与 §3.3 相同，由系统的分组列表画。
BloomNativeNode nativeSidebar(
  BuildContext context,
  WidgetRef ref, {
  required NativeSidebarEntry selected,
  required ValueChanged<NativeSidebarEntry> onSelected,
  required ValueChanged<String> onSource,
}) {
  final l10n = context.l10n;
  final all = ref.watch(exploreSourcesProvider).value ?? const [];
  final updates = ref
      .watch(sourceRepositoryStatusProvider)
      .values
      .whereType<SourceUpdateAvailable>()
      .length;
  BloomNativeNode row(
    String key,
    String icon,
    String title,
    VoidCallback onTap, {
    bool active = false,
    String? value,
  }) {
    final label = BloomNativeRow(
      children: [
        BloomNativeSymbol(
          icon,
          size: 18,
          color: CupertinoColors.systemBlue.resolveFrom(context),
        ).frame(width: 28),
        BloomNativeText(title, bold: active, maxLines: 1),
        BloomNativeSpacer(),
        if (value != null) BloomNativeText(value, secondary: true),
        if (active)
          BloomNativeSymbol(
            'checkmark',
            size: 13,
            color: CupertinoColors.systemBlue.resolveFrom(context),
          ),
      ],
    );
    return BloomNativeButton(
      key: key,
      label: title,
      style: BloomNativeButtonStyle.automatic,
      onPressed: onTap,
      child: label,
    );
  }

  BloomNativeNode entry(
    String icon,
    String title,
    String tab, {
    String? route,
    String? value,
  }) {
    final target = (tab: tab, route: route);
    return row(
      '$tab/${route ?? ''}',
      icon,
      title,
      () => onSelected(target),
      active: selected == target,
      value: value,
    );
  }

  return BloomNativeList(
    children: [
      BloomNativeSection(
        key: 'top',
        children: [
          entry('magnifyingglass', l10n.search, 'search'),
          entry('bookmark', l10n.library, 'library'),
        ],
      ),
      BloomNativeSection(
        key: 'sources',
        title: l10n.sources,
        children: [
          entry('square.stack.3d.up', l10n.sources, 'sources'),
          for (final source in fluentSidebarSources(all, all.length))
            row(
              'source/${source.id}',
              'globe',
              source.name,
              () => onSource(source.id),
            ),
          entry(
            'square.grid.2x2',
            l10n.manageSources,
            'sources',
            route: SourcesRoutes.manage,
            value: updates > 0 ? '$updates' : null,
          ),
        ],
      ),
      BloomNativeSection(
        key: 'me',
        title: l10n.me,
        children: [
          entry(
            'clock.arrow.circlepath',
            l10n.history,
            'me',
            route: MeRoutes.history,
          ),
          entry(
            'arrow.down.circle',
            l10n.downloads,
            'me',
            route: MeRoutes.downloads,
          ),
          entry('gearshape', l10n.settings, 'me'),
        ],
      ),
    ],
  );
}
