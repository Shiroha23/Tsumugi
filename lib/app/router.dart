import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../features/comic/detail/comic_detail_page.dart';
import '../features/comic/detail/comic_routes.dart';
import '../features/comic/reader/reader_route.dart';
import '../features/downloads/download_routes.dart';
import '../features/downloads/downloads_page.dart';
import '../features/library/history_page.dart';
import '../features/library/library_page.dart';
import '../features/library/library_routes.dart';
import '../features/me/me_page.dart';
import '../features/me/me_routes.dart';
import '../features/novel/detail/novel_detail_page.dart';
import '../features/novel/novel_routes.dart';
import '../features/search/search_page.dart';
import '../features/search/search_routes.dart';
import '../features/settings/about/about_page.dart';
import '../features/settings/about/fluent_licenses_page.dart';
import '../features/settings/about/cupertino_about_page.dart';
import '../features/settings/about/material_about_page.dart';
import '../features/settings/appearance_page.dart';
import '../features/settings/language_page.dart';
import '../features/settings/sync/sync_settings_page.dart';
import '../features/settings/video_settings_page.dart';
import '../features/source_app/source_app_page.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/repository/repositories_page.dart';
import '../features/sources/repository/repository_browse_page.dart';
import '../features/sources/sources_launcher_page.dart';
import '../features/sources/sources_page.dart';
import '../features/sources/sources_routes.dart';
import '../features/video/detail/video_detail_page.dart';
import '../features/video/video_routes.dart';
import '../shared/ui/adaptive/adaptive.dart';
import '../shared/ui/native/native_ui.dart' show nativeShellProvider;
import '../shared/ui/platform_style.dart';
import '../shared/webview/providers.dart';
import '../shared/widgets/app_route_page.dart';
import '../shared/widgets/content_switch_fade.dart';
import '../shared/widgets/material_page_motion.dart';
import '../sources/model/common.dart';
import 'back_navigation.dart';
import 'cupertino_pad_frame.dart';
import 'framed_page.dart';
import 'native_shell.dart';
import 'shell.dart';
import 'single_shell_host.dart';
import 'window_chrome.dart';

part 'router.g.dart';

abstract final class Routes {
  static const library = LibraryRoutes.root;
  static const search = SearchRoutes.path;
  static const sources = SourcesRoutes.launcher;
  static const me = MeRoutes.root;

  /// 漫画阅读器；地址用 `comicReaderLocation(...)` 生成。
  static const comicReader = comicReaderRoutePath;

  /// 小说阅读器；地址用 `NovelRoutes.reader(...)` 生成。
  static const novelReader = NovelRoutes.readerPath;
}

@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  final rootKey = ref.watch(rootNavigatorKeyProvider);
  final style = ref.watch(routerPlatformStyleProvider);
  final fluent = style == AppPlatformStyle.fluent;
  final cupertino = style == AppPlatformStyle.cupertino;
  // Windows 的导航窗格与 iPad 的侧边栏固定不动，页面在内层导航器里切换；
  // 阅读器与播放页盖住整个窗口。
  final fullWindowKey = fluent || cupertino ? rootKey : null;
  // iOS 26 起四个标签页是一棵 SwiftUI 树（docs/design/ios.md §13），
  // 标签里的下级页盖在整个外壳上面。
  final native = ref.watch(nativeShellProvider);
  final aboveTabs = native ? ref.watch(contentNavigatorKeyProvider) : null;
  final contentRoutes = <RouteBase>[
    // architecture §4.7：书架 · 源 · 我的。
    StatefulShellRoute(
      // iOS 推入下级页时外壳要一起左移，不能用没有转场的页。
      pageBuilder: (_, state, shell) => fluent
          ? AppRoutePage<void>(
              key: state.pageKey,
              child: SingleShellHost(shell: shell),
            )
          : native
          ? AppRoutePage<void>(
              key: state.pageKey,
              child: NativeShell(shell: shell),
            )
          : cupertino
          ? AppRoutePage<void>(
              key: state.pageKey,
              child: AppShell(shell: shell, location: state.uri.path),
            )
          : NoTransitionPage<void>(
              key: state.pageKey,
              child: AppShell(shell: shell, location: state.uri.path),
            ),
      navigatorContainerBuilder: (context, shell, children) {
        if (fluent) {
          return FluentBranchTransition(
            index: shell.currentIndex,
            branches: children,
          );
        }
        if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
          return MaterialBranchTransition(
            index: shell.currentIndex,
            branches: children,
          );
        }
        final selected = shell.currentIndex;
        return ContentSwitchFade(
          selection: selected,
          child: IndexedStack(
            index: selected,
            children: [
              for (final (index, child) in children.indexed)
                Offstage(
                  offstage: selected != index,
                  child: TickerMode(enabled: selected == index, child: child),
                ),
            ],
          ),
        );
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.library,
              pageBuilder: (_, state) => _page(
                state,
                native ? _tab : const LibraryPage(),
                inFrame: fluent,
              ),
              routes: [
                if (!fluent)
                  GoRoute(
                    path: LibraryRoutes.historyPattern,
                    parentNavigatorKey: aboveTabs,
                    pageBuilder: (_, state) =>
                        _page(state, const HistoryPage()),
                  ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: fluent ? SourcesRoutes.manage : Routes.sources,
              pageBuilder: (_, state) => _page(
                state,
                native
                    ? _tab
                    : fluent
                    ? const SourcesPage()
                    : const SourcesLauncherPage(),
                inFrame: fluent,
              ),
              routes: [
                if (fluent)
                  GoRoute(
                    path: SourcesRoutes.repositoriesPattern,
                    pageBuilder: (_, state) =>
                        _page(state, const RepositoriesPage(), inFrame: true),
                    routes: [
                      GoRoute(
                        path: SourcesRoutes.repositoryBrowsePattern,
                        pageBuilder: (_, state) {
                          final url = state.uri.queryParameters['url'] ?? '';
                          return _page(
                            state,
                            RepositoryBrowsePage(key: ValueKey(url), url: url),
                            inFrame: true,
                          );
                        },
                      ),
                    ],
                  )
                else
                  GoRoute(
                    path: SourcesRoutes.managePattern,
                    parentNavigatorKey: aboveTabs,
                    pageBuilder: (_, state) =>
                        _page(state, const SourcesPage()),
                  ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.me,
              pageBuilder: (_, state) =>
                  _page(state, native ? _tab : const MePage(), inFrame: fluent),
              routes: [
                if (!fluent) ...[
                  GoRoute(
                    path: MeRoutes.historyPattern,
                    parentNavigatorKey: aboveTabs,
                    pageBuilder: (_, state) =>
                        _page(state, const HistoryPage()),
                  ),
                  GoRoute(
                    path: MeRoutes.downloadsPattern,
                    parentNavigatorKey: aboveTabs,
                    pageBuilder: (_, state) =>
                        _page(state, const DownloadsPage()),
                    routes: [
                      // 二级页都保留底部导航栏（docs/design/android.md §9.1 第 5 项、
                      // ios.md §3.1）。
                      GoRoute(
                        path: DownloadRoutes.itemChildPattern,
                        pageBuilder: (_, state) => _page(
                          state,
                          downloadItemPage(state.pathParameters),
                        ),
                      ),
                    ],
                  ),
                ],
                GoRoute(
                  path: MeRoutes.appearancePattern,
                  parentNavigatorKey: aboveTabs,
                  pageBuilder: (_, state) =>
                      _page(state, const AppearancePage(), inFrame: fluent),
                ),
                GoRoute(
                  path: MeRoutes.languagePattern,
                  parentNavigatorKey: aboveTabs,
                  // Windows 的语言就在设置根页（docs/design/windows.md §5.7）。
                  redirect: fluent ? (_, _) => MeRoutes.root : null,
                  pageBuilder: (_, state) => _page(state, const LanguagePage()),
                ),
                GoRoute(
                  path: MeRoutes.videoPattern,
                  parentNavigatorKey: aboveTabs,
                  // Windows 始终在后台继续播放，没有可设置的内容，不提供这一页
                  // （docs/design/windows.md §5.7）：旧地址回到设置根页。
                  redirect: fluent ? (_, _) => MeRoutes.root : null,
                  pageBuilder: (_, state) =>
                      _page(state, const VideoSettingsPage()),
                ),
                GoRoute(
                  path: MeRoutes.syncPattern,
                  parentNavigatorKey: aboveTabs,
                  pageBuilder: (_, state) =>
                      _page(state, const SyncSettingsPage(), inFrame: fluent),
                ),
                GoRoute(
                  path: MeRoutes.aboutPattern,
                  parentNavigatorKey: aboveTabs,
                  pageBuilder: (_, state) =>
                      _page(state, const AboutPage(), inFrame: fluent),
                  routes: [
                    GoRoute(
                      path: MeRoutes.licensesPattern,
                      pageBuilder: (_, state) => _page(state, switch (style) {
                        AppPlatformStyle.fluent => const FluentLicensesPage(),
                        AppPlatformStyle.material =>
                          const MaterialLicensesPage(),
                        AppPlatformStyle.cupertino =>
                          const CupertinoLicensesPage(),
                      }, inFrame: fluent),
                      routes: [
                        GoRoute(
                          path: MeRoutes.licensePattern,
                          pageBuilder: (_, state) {
                            final package = state.pathParameters['package']!;
                            return _page(state, switch (style) {
                              AppPlatformStyle.fluent =>
                                FluentLicenseDetailPage(package: package),
                              AppPlatformStyle.material =>
                                MaterialLicenseDetailPage(package: package),
                              AppPlatformStyle.cupertino =>
                                CupertinoLicenseDetailPage(package: package),
                            }, inFrame: fluent);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        if (cupertino)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SearchRoutes.tab,
                pageBuilder: (_, state) =>
                    _page(state, native ? _tab : const SearchPage(tab: true)),
              ),
            ],
          ),
        if (fluent) ...[
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: MeRoutes.history,
                pageBuilder: (_, state) =>
                    _page(state, const HistoryPage(), inFrame: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: MeRoutes.downloads,
                pageBuilder: (_, state) =>
                    _page(state, const DownloadsPage(), inFrame: true),
                routes: [
                  GoRoute(
                    path: DownloadRoutes.itemChildPattern,
                    pageBuilder: (_, state) => _page(
                      state,
                      downloadItemPage(state.pathParameters),
                      inFrame: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ],
    ),
    // 全局搜索：外壳之外，从各处搜索入口进入（`?q=` 为带入的关键词）。
    GoRoute(
      path: Routes.search,
      pageBuilder: (_, state) => _framed(
        state,
        SearchPage(initialQuery: state.uri.queryParameters['q']),
      ),
    ),
    GoRoute(
      path: SourceHomeRoutes.pattern,
      name: SourceHomeRoutes.name,
      pageBuilder: (_, state) {
        final sourceId = state.pathParameters['sourceId']!;
        final root = state.uri.pathSegments.length == 2;
        final session = root && state.uri.hasQuery ? state.pageKey : null;
        return FramedPage<void>(
          // go_router 的 pageKey 只取路由模板（`/source/:sourceId`），各源相同；
          // 带上 sourceId，侧栏里换源时导航器才换页并播放页面刷新转场
          // （docs/design/windows.md §7）。
          key: ValueKey('${state.pageKey.value}#$sourceId'),
          name: SourceHomeRoutes.name,
          location: state.uri.path,
          child: SourceEntryPage(
            key: ValueKey(sourceId),
            sourceId: sourceId,
            session: session,
            query: root ? state.uri.queryParameters : const {},
          ),
        );
      },
      routes: [
        GoRoute(
          path: SourceHomeRoutes.pagePattern,
          pageBuilder: (_, state) => _framed(
            state,
            SourceAppSubpage(
              key: ValueKey((state.pageKey, state.pathParameters['sourceId'])),
              sourceId: state.pathParameters['sourceId']!,
              pageId: state.pathParameters['pageId']!,
              query: state.uri.queryParameters,
              scope: switch (state.extra) {
                final SourceAppRouteScope scope => scope,
                _ => (session: null, hasRoot: true),
              },
            ),
          ),
        ),
      ],
    ),
    // M2 漫画：详情（搜索 / 详情会话）。itemId、unitId 经 URL 编码，见 ComicRoutes。
    GoRoute(
      path: ComicRoutes.detailPattern,
      pageBuilder: (_, state) => _framed(
        state,
        ComicDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
      ),
      routes: [
        // 漫画阅读器：完整路径即 Routes.comicReader（`?page=N` 为初始页，从 0 开始）。
        GoRoute(
          path: ComicRoutes.readerPattern,
          parentNavigatorKey: fullWindowKey,
          pageBuilder: (_, state) =>
              _page(state, comicReaderPageFromState(state)),
        ),
      ],
    ),
    // M3 小说：详情与阅读器（`?pos=N` 为章节内字符偏移）。
    GoRoute(
      path: NovelRoutes.detailPattern,
      pageBuilder: (_, state) => _framed(
        state,
        NovelDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
      ),
      routes: [
        GoRoute(
          path: NovelRoutes.readerPattern,
          parentNavigatorKey: fullWindowKey,
          pageBuilder: (_, state) =>
              _page(state, novelReaderPageFromState(state)),
        ),
      ],
    ),
    GoRoute(
      path: VideoRoutes.detailPattern,
      pageBuilder: (_, state) => _framed(
        state,
        VideoDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
      ),
    ),
  ];
  // 视频播放页（`?ep=` 剧集、`?pos=` 起始位置，毫秒），盖住整个窗口，不在外壳里。
  final videoRoute = GoRoute(
    path: VideoRoutes.playPattern,
    pageBuilder: (_, state) => _page(
      state,
      videoPageFromState(state),
      frame: _plainWindow,
      coversFrame: true,
    ),
  );
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: Routes.library,
    observers: [
      BackRouteObserver(),
      ...AppNativeControls.navigatorObservers(style),
    ],
    redirect: (_, state) => legacyRedirect(state.uri, fluent: fluent),
    routes: fluent
        ? [
            ShellRoute(
              navigatorKey: ref.watch(contentNavigatorKeyProvider),
              pageBuilder: (_, state, navigator) => AppRoutePage<void>(
                key: state.pageKey,
                child: navigator,
                frame: (_, content) => FluentNavigationFrame(
                  location: state.uri.path,
                  child: content,
                ),
              ),
              routes: contentRoutes,
            ),
            videoRoute,
          ]
        : cupertino
        ? [
            ShellRoute(
              navigatorKey: ref.watch(contentNavigatorKeyProvider),
              pageBuilder: (_, state, navigator) => NoTransitionPage<void>(
                key: state.pageKey,
                child: native ? navigator : CupertinoPadFrame(child: navigator),
              ),
              routes: contentRoutes,
            ),
            videoRoute,
          ]
        : [...contentRoutes, videoRoute],
  );
  ref.onDispose(router.dispose);
  return router;
}

/// 五个标签时期的旧地址重定向到 architecture §4.7 的新地址（保留一个版本）：
/// `/explore` → 源入口，`/settings[/…]` → `/me[/…]`。Fluent 也重定向旧源入口。
/// 旧的下载章节地址与视频播放地址重定向到新地址。
String? legacyRedirect(Uri uri, {bool fluent = false}) {
  if (VideoRoutes.fromLegacy(uri) case final target?) return target;
  const settings = '/settings';
  final path = uri.path;
  final String target;
  if (path == '/explore' || (fluent && path == SourcesRoutes.launcher)) {
    target = fluent ? SourcesRoutes.manage : SourcesRoutes.launcher;
  } else if (path == settings || path.startsWith('$settings/')) {
    target = '${MeRoutes.root}${path.substring(settings.length)}';
  } else if (path.startsWith('/downloads/') && uri.pathSegments.length == 3) {
    target = '${MeRoutes.root}$path';
  } else {
    return null;
  }
  return Uri(path: target, query: uri.hasQuery ? uri.query : null).toString();
}

/// SwiftUI 外壳里各标签的占位；内容由 [NativeShell] 画。
const _tab = SizedBox.shrink();

/// 外壳之外、宽屏时带侧栏的页面（§4.7）。
FramedPage<void> _framed(GoRouterState state, Widget child) => FramedPage<void>(
  key: state.pageKey,
  location: state.uri.path,
  child: child,
);

// 显式声明 Page，避免 go_router 识别应用类型失败时回退到无转场页面。
AppRoutePage<void> _page(
  GoRouterState state,
  Widget child, {
  bool inFrame = false,
  Widget Function(BuildContext context, Widget child) frame = _windowLayer,
  bool coversFrame = false,
}) => AppRoutePage<void>(
  key: state.pageKey,
  name: state.name ?? state.path,
  arguments: {...state.pathParameters, ...state.uri.queryParameters},
  restorationId: state.pageKey.value,
  fluentDrillIn:
      (state.matchedLocation.startsWith('/me/') &&
          state.matchedLocation != MeRoutes.history &&
          state.matchedLocation != MeRoutes.downloads) ||
      state.matchedLocation.startsWith('/comic/') ||
      state.matchedLocation.startsWith('/novel/') ||
      state.matchedLocation.startsWith('/video/'),
  frame: inFrame ? null : frame,
  coversFrame: coversFrame,
  child: child,
);

/// Windows 的视频页：不叠内容层的半透明底色与描边，与标题栏同一底色（windows.md §5.9）。
Widget _plainWindow(BuildContext context, Widget child) => WindowLayer(
  showSurface: AppPlatformStyle.of(context) != AppPlatformStyle.fluent,
  child: child,
);

Widget _windowLayer(BuildContext context, Widget child) {
  final route = ModalRoute.of(context);
  if (AppPlatformStyle.of(context) != AppPlatformStyle.fluent ||
      route == null ||
      route.isFirst) {
    return WindowLayer(child: child);
  }
  final animation = route.animation!;
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) =>
        WindowLayer(showSurface: animation.isCompleted, child: child!),
  );
}
