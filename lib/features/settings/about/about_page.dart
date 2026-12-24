import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../me/me_routes.dart';
import '../fluent_settings_page.dart';
import 'cupertino_about_page.dart';
import 'material_about_page.dart';

/// 源码仓库地址（GPL-3.0 §6：对应源码；原生组件源码包随 Release 发布）。
const sourceRepositoryUrl = 'https://github.com/Shiroha23/Tsumugi';
const releasesUrl = '$sourceRepositoryUrl/releases';

const aboutLegalese =
    'Copyright © Tsumugi contributors\n'
    '本程序是自由软件，按 GNU 通用公共许可证第 3 版或（按你的选择）任何更新版本'
    '（GPL-3.0-or-later）发布，不提供任何担保。';

/// 应用版本，如 `0.1.0+1`。
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return info.buildNumber.isEmpty
      ? info.version
      : '${info.version}+${info.buildNumber}';
});

/// 「关于」页：版本、GPL-3.0 声明、源码地址与第三方许可证（architecture §6.4.1）。
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return const MaterialAboutPage();
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return const CupertinoAboutPage();
    }
    final version = ref.watch(appVersionProvider).value;
    final theme = Theme.of(context);
    return FluentSettingsPage(
      section: '关于',
      children: [
        FluentCardRow(
          height: 84,
          leading: const FluentAppMark(),
          title: Text(
            'Tsumugi',
            style: f.FluentTheme.of(context).typography.subtitle,
          ),
          subtitle: Text(
            '版本 ${version ?? '…'} · GPL-3.0-or-later',
            key: const ValueKey('about-version'),
          ),
        ),
        const _LinkTile(title: '源码仓库', url: sourceRepositoryUrl),
        FluentCardRow(
          height: 60,
          title: const Text('第三方许可证'),
          subtitle: const Text('Dart 包、Flutter 引擎与原生组件'),
          // 应用内页面（画板 17），不是外部链接。
          trailing: const Icon(f.WindowsIcons.chevron_right, size: 12),
          onPressed: () => context.go(MeRoutes.licenses),
        ),
        const _LinkTile(
          title: '发布与原生组件源码包',
          subtitle: '每个版本的 Release 附有 libmpv / FFmpeg 等原生组件的对应源码',
          url: releasesUrl,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            aboutLegalese,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Windows：点击复制地址（不引入打开外部链接的依赖）。
class _LinkTile extends StatelessWidget {
  const _LinkTile({required this.title, required this.url, this.subtitle});

  final String title;
  final String url;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) showAppMessage(context, content: const Text('已复制'));
    }

    return FluentCardRow(
      height: 60,
      title: Text(title),
      subtitle: Text(subtitle ?? '复制地址'),
      trailing: const Icon(f.WindowsIcons.open_in_new_window, size: 12),
      onPressed: copy,
    );
  }
}
