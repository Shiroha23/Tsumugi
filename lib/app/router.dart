import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../features/comic/detail/comic_detail_page.dart';
import '../features/comic/detail/comic_routes.dart';
import '../features/comic/reader/reader_route.dart';
import '../features/downloads/download_routes.dart';
import '../features/explore/explore_page.dart';
import '../features/library/library_page.dart';
import '../features/novel/detail/novel_detail_page.dart';
import '../features/novel/novel_routes.dart';
import '../features/search/search_page.dart';
import '../features/settings/about/about_page.dart';
import '../features/settings/settings_page.dart';
import '../features/settings/settings_routes.dart';
import '../features/settings/sync/sync_settings_page.dart';
import '../features/settings/video_settings_page.dart';
import '../features/source_app/source_app_page.dart';
import '../features/source_home/source_home_routes.dart';
import '../features/sources/sources_page.dart';
import '../features/video/detail/video_detail_page.dart';
import '../features/video/video_routes.dart';
import '../shared/webview/providers.dart';
import '../sources/model/common.dart';
import 'shell.dart';

part 'router.g.dart';

abstract final class Routes {
  static const library = '/library';
  static const search = '/search';
  static const explore = '/explore';
  static const sources = '/sources';
  static const settings = '/settings';

  /// 漫画阅读器；地址用 `comicReaderLocation(...)` 生成。
  static const comicReader = comicReaderRoutePath;

  /// 小说阅读器；地址用 `NovelRoutes.reader(...)` 生成。
  static const novelReader = NovelRoutes.readerPath;
}

@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  final router = GoRouter(
    navigatorKey: ref.watch(rootNavigatorKeyProvider),
    initialLocation: Routes.library,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.library,
                builder: (_, _) => const LibraryPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.search,
                builder: (_, _) => const SearchPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.explore,
                builder: (_, _) => const ExplorePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.sources,
                builder: (_, _) => const SourcesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (_, _) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: SettingsRoutes.aboutPattern,
                    builder: (_, _) => const AboutPage(),
                  ),
                  GoRoute(
                    path: SettingsRoutes.syncPattern,
                    builder: (_, _) => const SyncSettingsPage(),
                  ),
                  GoRoute(
                    path: SettingsRoutes.videoPattern,
                    builder: (_, _) => const VideoSettingsPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: SourceHomeRoutes.pattern,
        name: SourceHomeRoutes.name,
        pageBuilder: (_, state) {
          final sourceId = state.pathParameters['sourceId']!;
          final root = state.uri.pathSegments.length == 2;
          final session = root && state.uri.hasQuery ? state.pageKey : null;
          return MaterialPage<void>(
            key: state.pageKey,
            name: SourceHomeRoutes.name,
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
            builder: (_, state) => SourceAppSubpage(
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
        ],
      ),
      // M6 下载：一个条目的下载章节（书架「下载」标签进入）。
      GoRoute(
        path: DownloadRoutes.itemPattern,
        builder: (_, state) => downloadItemPage(state.pathParameters),
      ),
      // M2 漫画：详情（搜索 / 详情会话）。itemId、unitId 经 URL 编码，见 ComicRoutes。
      GoRoute(
        path: ComicRoutes.detailPattern,
        builder: (_, state) => ComicDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
        routes: [
          // 漫画阅读器：完整路径即 Routes.comicReader（`?page=N` 为初始页，从 0 开始）。
          GoRoute(
            path: ComicRoutes.readerPattern,
            builder: (_, state) => comicReaderPageFromState(state),
          ),
        ],
      ),
      // M3 小说：详情与阅读器（`?pos=N` 为章节内字符偏移）。
      GoRoute(
        path: NovelRoutes.detailPattern,
        builder: (_, state) => NovelDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
        routes: [
          GoRoute(
            path: NovelRoutes.readerPattern,
            builder: (_, state) => novelReaderPageFromState(state),
          ),
        ],
      ),
      // M4 视频（技术验证）：详情与最小播放页。
      GoRoute(
        path: VideoRoutes.detailPattern,
        builder: (_, state) => VideoDetailPage(
          sourceId: state.pathParameters['sourceId']!,
          itemId: state.pathParameters['itemId']!,
          preview: state.extra is SearchItem
              ? state.extra! as SearchItem
              : null,
        ),
        routes: [
          GoRoute(
            path: VideoRoutes.playerPattern,
            builder: (_, state) => videoPlayerPageFromState(state),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
}
