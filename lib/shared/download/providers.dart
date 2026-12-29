import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/storage/app_database.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_runtime.dart';
import '../image/image_providers.dart';
import '../video/media_proxy_providers.dart';
import 'background_downloads.dart';
import 'download_library.dart';
import 'download_manager.dart';
import 'download_repository.dart';
import 'disk_space.dart';
import 'download_store.dart';
import '../../core/text/app_text.dart';
import '../appearance/app_locale.dart';

export 'background_downloads.dart';
export 'download_library.dart';
export 'download_manager.dart';
export 'download_repository.dart';
export 'download_store.dart';
export 'video_downloader.dart'
    show DownloadStorageException, VideoDownloadLimits;
export 'video_manifest.dart';

part 'providers.g.dart';

/// 下载目录：应用支持目录下的 `downloads/`（系统不会当作缓存清理，architecture §4.5）。
@Riverpod(keepAlive: true)
DownloadStore downloadStore(Ref ref) => DownloadStore(
  () async => Directory(
    '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}downloads',
  ),
);

@Riverpod(keepAlive: true)
DownloadRepository downloadRepository(Ref ref) =>
    DownloadRepository(ref.watch(appDatabaseProvider));

/// 全局下载队列。创建时即开始处理上次未完成的队列（`TsumugiApp` 启动时读取一次）。
@Riverpod(keepAlive: true)
DownloadManager downloadManager(Ref ref) {
  final runtime = ref.watch(sourceRuntimeProvider);
  final images = ref.watch(sourceImageLoaderProvider);
  final manager = DownloadManager(
    repository: ref.watch(downloadRepositoryProvider),
    store: ref.watch(downloadStoreProvider),
    sourceFor: runtime.get,
    fetchImage: images.download,
    // 与媒体代理相同：为该源新建使用其 SourceSession（Cookie、UA、令牌桶）的客户端（architecture §4.5.1）。
    videoClientFor: (sourceId) async {
      final manifest = (await ref.read(sourceRegistryProvider).get(sourceId))
          ?.manifest;
      if (manifest == null) {
        throw SourceUnavailableException(
          sourceId,
          const AppText(AppTextId.errSourceMissingOrBroken),
        );
      }
      return (
        ref.read(mediaProxyClientProvider)(manifest),
        Uri.parse(manifest.baseUrl),
      );
    },
  );
  ref.onDispose(manager.dispose);
  manager.start().ignore();
  return manager;
}

/// 平台的后台下载支持（Android 前台服务 / iOS 后台任务）；测试中覆盖。
@Riverpod(keepAlive: true)
BackgroundDownloadPlatform backgroundDownloadPlatform(Ref ref) =>
    defaultBackgroundDownloadPlatform(() => ref.read(l10nProvider));

/// 后台下载（architecture §4.5.1，#74）：把下载队列接到平台的后台支持上。`TsumugiApp` 启动时创建。
@Riverpod(keepAlive: true)
BackgroundDownloadController backgroundDownloads(Ref ref) {
  final controller = BackgroundDownloadController(
    manager: ref.watch(downloadManagerProvider),
    repository: ref.watch(downloadRepositoryProvider),
    platform: ref.watch(backgroundDownloadPlatformProvider),
    usesBackgroundTask: defaultTargetPlatform == TargetPlatform.iOS,
    l10n: () => ref.read(l10nProvider),
  )..attach();
  ref.onDispose(controller.dispose);
  return controller;
}

@Riverpod(keepAlive: true)
DownloadLibrary downloadLibrary(Ref ref) => DownloadLibrary(
  repository: ref.watch(downloadRepositoryProvider),
  store: ref.watch(downloadStoreProvider),
);

@riverpod
Stream<List<DownloadItem>> downloadItems(Ref ref) =>
    ref.watch(downloadRepositoryProvider).watchItems();

/// 至少有一个已下载完成章节的条目（`(sourceId, itemId)`）。
@riverpod
Stream<Set<(String, String)>> downloadedItemKeys(Ref ref) =>
    ref.watch(downloadRepositoryProvider).watchItemsWithDone();

@riverpod
Stream<DownloadItem?> downloadItem(Ref ref, String sourceId, String itemId) =>
    ref.watch(downloadRepositoryProvider).watchItem(sourceId, itemId);

/// 某条目的下载 unit（详情页章节列表的“已下载”标记、下载页的章节状态）。
@riverpod
Stream<List<DownloadUnit>> downloadUnits(
  Ref ref,
  String sourceId,
  String itemId,
) => ref.watch(downloadRepositoryProvider).watchUnits(sourceId, itemId);

@riverpod
Stream<List<DownloadUnit>> allDownloadUnits(Ref ref) =>
    ref.watch(downloadRepositoryProvider).watchAllUnits();

/// 下载目录的总占用（字节）。
@riverpod
Future<int> downloadTotalBytes(Ref ref) =>
    ref.watch(downloadStoreProvider).totalBytes();

/// 下载目录所在磁盘的剩余空间（字节）；不支持的平台或查询失败时为 null。
@riverpod
Future<int?> downloadFreeBytes(Ref ref) async {
  final dir = await ref.watch(downloadStoreProvider).root();
  // 目录可能还没建：从它往上找到第一个存在的祖先查询。
  var probe = dir;
  while (!await probe.exists() && probe.parent.path != probe.path) {
    probe = probe.parent;
  }
  return diskFreeBytes(probe.path);
}
