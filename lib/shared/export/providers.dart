import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/content.dart';
import '../../sources/runtime/source_runtime.dart';
import '../image/image_providers.dart';
import 'export_saver.dart';
import 'novel_export_job.dart';
import '../appearance/app_locale.dart';
import '../../l10n/l10n.dart';

export 'export_models.dart';
export 'export_saver.dart';
export 'novel_export_job.dart';

part 'providers.g.dart';

/// 创建导出任务：源实例来自 `SourceRuntime`（即 `sourceInstanceProvider` 背后的同一缓存实例），
/// 封面与 EPUB 正文图片经统一图片加载器（`sourceImageLoaderProvider`）取得。
class NovelExporter {
  const NovelExporter({
    required this.sourceFor,
    required this.l10n,
    this.loadImage,
    this.buildInIsolate = true,
  });

  final ExportSourceResolver sourceFor;
  final AppLocalizations Function() l10n;
  final ExportImageLoader? loadImage;
  final bool buildInIsolate;

  NovelExportJob create(NovelExportRequest request) => NovelExportJob(
    request: request,
    sourceFor: sourceFor,
    l10n: l10n,
    loadImage: loadImage,
    buildInIsolate: buildInIsolate,
  );
}

@riverpod
NovelExporter novelExporter(Ref ref) {
  final runtime = ref.watch(sourceRuntimeProvider);
  final images = ref.watch(sourceImageLoaderProvider);
  // 导出途中这个 provider 会自动释放，不能到时再用 ref 读。
  final l10n = ref.watch(l10nProvider);
  return NovelExporter(
    sourceFor: runtime.get,
    l10n: () => l10n,
    loadImage: (sourceId, url, headers) =>
        images.load(sourceId, ImageRef(url: url, headers: headers)),
  );
}

@riverpod
ExportSaver exportSaver(Ref ref) {
  final l10n = ref.watch(l10nProvider);
  return FilePickerExportSaver(() => l10n);
}
