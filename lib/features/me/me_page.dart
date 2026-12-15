import '../../shared/ui/adaptive/adaptive.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/app_icons.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/platform_style.dart';
import '../settings/fluent_settings_page.dart';
import 'me_routes.dart';

/// 「我的」：记录（历史、下载）与设置（architecture §4.7）。原设置页并入这里。
class MePage extends StatelessWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final platform = Theme.of(context).platform;
    final mobile =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    if (fluent) {
      return FluentSettingsPage(
        children: [
          AppListTile(
            setting: true,
            leading: const Icon(Icons.palette_outlined),
            title: const Text('外观'),
            subtitle: const Text('主题与颜色'),
            onTap: () => context.push(MeRoutes.appearance),
          ),
          if (mobile)
            AppListTile(
              setting: true,
              leading: const Icon(Icons.smart_display_outlined),
              title: const Text('视频'),
              subtitle: const Text('后台播放与锁屏控制'),
              onTap: () => context.push(MeRoutes.video),
            ),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.sync),
            title: const Text('WebDAV 同步'),
            subtitle: const Text('在多台设备间同步收藏、进度与源'),
            onTap: () => context.push(MeRoutes.sync),
          ),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.info_outline),
            title: const Text('关于 Tsumugi'),
            subtitle: const Text('版本、许可证与源码'),
            onTap: () => context.push(MeRoutes.about),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '历史和下载可从左侧导航打开。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    return AppPage(
      largeTitle: true,
      title: '我的',
      body: ListView(
        children: [
          const _GroupHeader('记录'),
          AppListTile(
            setting: true,
            leading: Icon(AppIcons.of(context, Icons.history)),
            title: const Text('历史'),
            subtitle: const Text('最近阅读与观看的进度'),
            onTap: () => context.push(MeRoutes.history),
          ),
          AppListTile(
            setting: true,
            leading: Icon(AppIcons.of(context, Icons.download_outlined)),
            title: const Text('下载'),
            subtitle: const Text('已下载的章节与占用空间'),
            onTap: () => context.push(MeRoutes.downloads),
          ),
          const _GroupHeader('设置'),
          AppListTile(
            setting: true,
            leading: Icon(AppIcons.of(context, Icons.palette_outlined)),
            title: const Text('外观'),
            subtitle: const Text('浅色、深色与强调色'),
            onTap: () => context.push(MeRoutes.appearance),
          ),
          if (mobile)
            AppListTile(
              leading: Icon(AppIcons.of(context, Icons.smart_display_outlined)),
              title: const Text('视频'),
              subtitle: const Text('后台播放与锁屏控制'),
              onTap: () => context.push(MeRoutes.video),
            ),
          AppListTile(
            setting: true,
            leading: Icon(AppIcons.of(context, Icons.sync)),
            title: const Text('WebDAV 同步'),
            subtitle: const Text('在多台设备间同步收藏、进度与源'),
            onTap: () => context.push(MeRoutes.sync),
          ),
          AppListTile(
            setting: true,
            leading: Icon(AppIcons.of(context, Icons.info_outline)),
            title: const Text('关于 Tsumugi'),
            subtitle: const Text('版本、许可证与源码'),
            onTap: () => context.push(MeRoutes.about),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
