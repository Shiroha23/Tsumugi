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
import '../../../l10n/l10n.dart';

/// 源码仓库地址（GPL-3.0 §6：对应源码；原生组件源码包随 Release 发布）。
const sourceRepositoryUrl = 'https://github.com/Shiroha23/Tsumugi';
const releasesUrl = '$sourceRepositoryUrl/releases';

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
      section: context.l10n.about,
      children: [
        FluentCardRow(
          height: 84,
          leading: const FluentAppMark(),
          title: Text(
            'Tsumugi',
            style: f.FluentTheme.of(context).typography.subtitle,
          ),
          subtitle: Text(
            context.l10n.versionAndLicense(version ?? '…'),
            key: const ValueKey('about-version'),
          ),
        ),
        _LinkTile(
          title: context.l10n.sourceRepository,
          url: sourceRepositoryUrl,
        ),
        FluentCardRow(
          height: 60,
          title: Text(context.l10n.thirdPartyLicenses),
          subtitle: Text(context.l10n.thirdPartyLicensesHint),
          // 应用内页面（画板 17），不是外部链接。
          trailing: const Icon(f.WindowsIcons.chevron_right, size: 12),
          onPressed: () => context.go(MeRoutes.licenses),
        ),
        _LinkTile(
          title: context.l10n.releasesAndNative,
          subtitle: context.l10n.releasesAndNativeHint,
          url: releasesUrl,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            context.l10n.copyrightNotice,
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
      if (context.mounted) {
        showAppMessage(context, content: Text(context.l10n.copied));
      }
    }

    return FluentCardRow(
      height: 60,
      title: Text(title),
      subtitle: Text(subtitle ?? context.l10n.copyAddress),
      trailing: const Icon(f.WindowsIcons.open_in_new_window, size: 12),
      onPressed: copy,
    );
  }
}
