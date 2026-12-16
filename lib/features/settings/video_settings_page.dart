import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/media_session/media_session.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/platform_style.dart';
import 'fluent_settings_page.dart';
import '../../shared/video/video_settings.dart';

class VideoSettingsPage extends ConsumerStatefulWidget {
  const VideoSettingsPage({super.key});

  @override
  ConsumerState<VideoSettingsPage> createState() => _VideoSettingsPageState();
}

class _VideoSettingsPageState extends ConsumerState<VideoSettingsPage> {
  VideoSettings? _settings;
  bool _saving = false;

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
    setState(() => _saving = true);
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
      if (mounted) {
        showAppMessage(context, content: Text('无法保存视频设置'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      // 桌面播放页不在切到后台时暂停（video_player_page 的
      // pauseUponEnteringBackgroundMode 只对触屏平台生效），也没有系统媒体控件，
      // 所以这里如实显示为始终开启、不可切换，不读写保存的设置。
      return FluentSettingsPage(
        section: '视频',
        children: [
          FluentCardRow(
            leading: const SizedBox(
              width: 20,
              child: AppIcon(Icons.smart_display_outlined, size: 16),
            ),
            title: const Text('后台继续播放'),
            subtitle: const Text('在 Windows 上，窗口最小化或切到其他应用时始终继续播放。'),
            trailing: const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Text('开'),
                AppSwitch(
                  semanticLabel: '后台继续播放',
                  value: true,
                  onChanged: null,
                ),
              ],
            ),
          ),
        ],
      );
    }
    return AppPage(
      title: '视频',
      body: ListView(
        children: [
          AppSwitchTile(
            settingIcon: Icons.smart_display_outlined,
            title: const Text('后台继续播放'),
            subtitle: const Text(
              '切到后台或锁屏时继续播放声音（不显示画面），并在锁屏和通知栏显示播放控件。下次打开播放页时生效。',
            ),
            value: _settings?.backgroundPlayback ?? false,
            onChanged: _settings == null || _saving
                ? null
                : _setBackgroundPlayback,
          ),
        ],
      ),
    );
  }
}
