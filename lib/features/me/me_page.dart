import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/adaptive/ios_page.dart';
import 'me_routes.dart';

/// 「我的」：记录（历史、下载）与设置（architecture §4.7）。原设置页并入这里。
class MePage extends StatelessWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final mobile =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    return AppListPage(
      title: const Text('我的'),
      body: ListView(
        children: [
          const _GroupHeader('记录'),
          IosGroup(
            children: [
              ListTile(
                leading: const AppIcon(Icons.history),
                title: const Text('历史'),
                subtitle: const Text('最近阅读与观看的进度'),
                onTap: () => context.push(MeRoutes.history),
              ),
              ListTile(
                leading: const AppIcon(Icons.download_outlined),
                title: const Text('下载'),
                subtitle: const Text('已下载的章节与占用空间'),
                onTap: () => context.push(MeRoutes.downloads),
              ),
            ],
          ),
          const _GroupHeader('设置'),
          IosGroup(
            children: [
              ListTile(
                leading: const AppIcon(Icons.palette_outlined),
                title: const Text('外观'),
                subtitle: const Text('浅色、深色与强调色'),
                onTap: () => context.push(MeRoutes.appearance),
              ),
              if (mobile)
                ListTile(
                  leading: const AppIcon(Icons.smart_display_outlined),
                  title: const Text('视频'),
                  subtitle: const Text('后台播放与锁屏控制'),
                  onTap: () => context.push(MeRoutes.video),
                ),
              ListTile(
                leading: const AppIcon(Icons.sync),
                title: const Text('WebDAV 同步'),
                subtitle: const Text('在多台设备间同步书架、进度与源'),
                onTap: () => context.push(MeRoutes.sync),
              ),
              ListTile(
                leading: const AppIcon(Icons.info_outline),
                title: const Text('关于 Tsumugi'),
                subtitle: const Text('版本、许可证与源码'),
                onTap: () => context.push(MeRoutes.about),
              ),
            ],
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
