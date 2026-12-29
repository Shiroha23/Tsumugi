import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/media_session/media_session.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/platform_style.dart';
import 'material_settings_page.dart';
import '../../shared/video/video_settings.dart';
import '../../l10n/l10n.dart';

/// 「视频」设置（Android / iOS 的后台播放开关）。Windows 不提供这一页
/// （始终在后台继续播放，docs/design/windows.md §5.7），路由会重定向回设置根页。
class VideoSettingsPage extends ConsumerStatefulWidget {
  const VideoSettingsPage({super.key});

  @override
  ConsumerState<VideoSettingsPage> createState() => _VideoSettingsPageState();
}

class _VideoSettingsPageState extends ConsumerState<VideoSettingsPage> {
  VideoSettings? _settings;
  bool _saving = false;

  /// iOS：上一次没有保存成功。
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await ref.read(videoSettingsStoreProvider).load();
    if (mounted) setState(() => _settings = settings);
  }

  Future<void> _setBackgroundPlayback(bool enabled) async {
    final settings = VideoSettings(backgroundPlayback: enabled);
    final requestPermission =
        enabled &&
        _settings?.backgroundPlayback == false &&
        Theme.of(context).platform == TargetPlatform.android;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref.read(videoSettingsStoreProvider).save(settings);
      if (!mounted) return;
      setState(() => _settings = settings);
      if (requestPermission) {
        await ref
            .read(mediaSessionControllerProvider)
            .requestNotificationPermission();
      }
    } on Object {
      if (!mounted) return;
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        setState(() => _failed = true);
      } else {
        showAppMessage(
          context,
          content: Text(context.l10n.videoSettingsSaveFailed),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialSettingsPage(
        title: context.l10n.video,
        children: [
          AppGroupTitle(
            context.l10n.playback,
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
          ),
          AppSettingsGroup(
            children: [
              AppSwitchTile(
                title: Text(context.l10n.backgroundPlayback),
                subtitle: Text(context.l10n.backgroundPlaybackNoteAndroid),
                value: _settings?.backgroundPlayback ?? false,
                onChanged: _settings == null || _saving
                    ? null
                    : _setBackgroundPlayback,
              ),
            ],
          ),
        ],
      );
    }
    return CupertinoGroupedPage(
      title: context.l10n.video,
      children: [
        CupertinoGroup(
          footer: context.l10n.backgroundPlaybackNoteIos,
          children: [
            AppSwitchTile(
              title: Text(context.l10n.backgroundPlayback),
              subtitle: _failed
                  ? Semantics(
                      liveRegion: true,
                      child: Text(
                        context.l10n.saveFailedRetry,
                        style: TextStyle(
                          color: AppleColors.red.resolveFrom(context),
                        ),
                      ),
                    )
                  : null,
              value: _settings?.backgroundPlayback ?? false,
              onChanged: _settings == null || _saving
                  ? null
                  : _setBackgroundPlayback,
            ),
          ],
        ),
      ],
    );
  }
}
