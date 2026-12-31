import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/history/providers.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/native/native_route.dart';
import '../../shared/ui/native/native_source_error.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import '../../sources/runtime/source_runtime.dart';
import '../common/detail/media_detail_provider.dart';
import '../common/native_items.dart';
import 'player/video_page_data.dart';
import 'player/material_video_controls.dart';
import 'player/video_fullscreen.dart';
import 'player/video_page_frame.dart';
import 'player/video_player_detail.dart';
import 'player/video_player_page.dart';
import 'player/video_playlist.dart';

/// 视频的播放页，画面下面带详情（architecture §5.2「视频详情与播放」）。
///
/// 这里决定播哪一集：地址指定的 → 上次看的 → 第一条线路的第一集；定了才创建播放器。
/// 详情取不到、也没有下载快照时整页显示出错。
class VideoPage extends ConsumerStatefulWidget {
  const VideoPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    this.unitId,
    this.start,
    this.preview,
  });

  final String sourceId;
  final String itemId;

  /// 地址里的 `ep`。
  final String? unitId;

  /// 地址里的 `pos`；为 null 时使用该剧集记录的进度。
  final Duration? start;

  /// 打开这一页的条目，详情没取到时先显示它的标题。
  final SearchItem? preview;

  @override
  ConsumerState<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends ConsumerState<VideoPage> {
  late String? _unitId = widget.unitId;

  void _retry() {
    // 源实例创建失败的结果也被 provider 缓存着，重试时一并清掉。
    ref.invalidate(sourceInstanceProvider(widget.sourceId));
    ref.invalidate(mediaDetailProvider(widget.sourceId, widget.itemId));
  }

  @override
  Widget build(BuildContext context) {
    final key = (widget.sourceId, widget.itemId);
    final async = ref.watch(videoPlayerDetailProvider(key));
    if (async case AsyncError(
      :final error,
      hasValue: false,
      isLoading: false,
    )) {
      return _error(context, error);
    }
    final detail = async.value;
    if (_unitId == null && detail != null) {
      // 进度只在这里读一次，之后换集由播放页负责。
      final progress = ref.watch(
        itemProgressProvider(widget.sourceId, widget.itemId),
      );
      if (progress.hasValue || progress.hasError) {
        _unitId = _pick(detail.detail, progress.value);
      }
    }
    if (_unitId case final unitId?) {
      return VideoPlayerPage(
        sourceId: widget.sourceId,
        itemId: widget.itemId,
        unitId: unitId,
        preview: widget.preview,
        start: widget.start,
      );
    }
    final playlist = detail == null ? null : VideoPlaylist(detail.detail);
    final empty = playlist?.lines.every((line) => line.units.isEmpty) ?? false;
    final title = detail?.detail.title ?? widget.preview?.title ?? '';
    return VideoPageFrame(
      // 还在读进度时继续显示骨架，免得先闪一下没有按钮的信息。
      data: watchVideoPageData(
        context,
        ref,
        sourceId: widget.sourceId,
        itemId: widget.itemId,
        title: title.isEmpty ? null : title,
        data: empty ? detail : null,
        preview: widget.preview,
        playlist: empty ? playlist : null,
      ),
      player: empty
          ? VideoPlayerNotice(context.l10n.noEpisodes)
          : const VideoPlayerLoading(),
    );
  }

  static String? _pick(Detail detail, ItemProgress? progress) {
    final playlist = VideoPlaylist(detail);
    if (progress != null && playlist.locate(progress.unitId) != null) {
      return progress.unitId;
    }
    return playlist.lines
        .where((line) => line.units.isNotEmpty)
        .firstOrNull
        ?.units
        .first
        .id;
  }

  Widget _error(BuildContext context, Object error) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    // 手机横着时与播放出错一样，说明铺满整屏。
    MediaQuery.sizeOf(context);
    if (!fluent && isPhoneLandscape(View.of(context))) {
      return VideoPageFrame(
        data: watchVideoPageData(
          context,
          ref,
          sourceId: widget.sourceId,
          itemId: widget.itemId,
          title: widget.preview?.title,
          data: null,
          preview: widget.preview,
          playlist: null,
        ),
        player: VideoPlayerError(
          error: error,
          sourceId: widget.sourceId,
          onRetry: _retry,
        ),
      );
    }
    final title = widget.preview?.title ?? '';
    if (nativeShellOf(context)) {
      return NativeRouteView(
        child: BloomNativeNavigation(
          title: title,
          largeTitle: false,
          leading: nativeBackButton(context),
          child: nativeSourceError(
            context,
            ref,
            error: error,
            sourceId: widget.sourceId,
            onRetry: _retry,
          ),
        ),
      );
    }
    final page = AppPage(
      title: fluent ? (title.isEmpty ? context.l10n.video : title) : null,
      body: Padding(
        padding: fluent
            ? fluentPageInsets(context).copyWith(top: 0)
            : EdgeInsets.zero,
        child: SourceErrorView(
          error: error,
          sourceId: widget.sourceId,
          onRetry: _retry,
        ),
      ),
    );
    return fluent
        ? WindowCaptionContent(
            title: title.isEmpty ? context.l10n.video : title,
            child: page,
          )
        : page;
  }
}
