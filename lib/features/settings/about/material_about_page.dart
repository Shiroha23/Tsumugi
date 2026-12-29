import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/webview/open_in_browser.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../me/me_routes.dart';
import '../material_settings_page.dart';
import 'about_page.dart';
import 'fluent_licenses_page.dart' show licensesByPackageProvider;
import '../../../l10n/l10n.dart';
import '../../../shared/source_error_text.dart';

/// 安卓「关于」（android.md §5.8、画板 A1-18）。
class MaterialAboutPage extends ConsumerWidget {
  const MaterialAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MaterialSettingsPage(
      title: context.l10n.about,
      top: 8,
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(24),
            ),
            child: ExcludeSemantics(
              child: Text(
                'T',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w600,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Tsumugi',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          context.l10n.versionAndLicense(version ?? '…'),
          key: const ValueKey('about-version'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        AppSettingsGroup(
          children: [
            _LinkRow(
              icon: Icons.code,
              title: context.l10n.sourceRepository,
              subtitle: context.l10n.openInBrowser,
              url: sourceRepositoryUrl,
            ),
            _LinkRow(
              icon: Icons.inventory_2_outlined,
              title: context.l10n.releasesAndNative,
              subtitle: context.l10n.nativeSourcesHint,
              url: releasesUrl,
            ),
            AppListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(context.l10n.thirdPartyLicenses),
              subtitle: Text(context.l10n.thirdPartyLicensesHint),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(MeRoutes.licenses),
            ),
          ],
        ),
        _Note(
          context.l10n.copyrightNotice,
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
        ),
      ],
    );
  }
}

class _LinkRow extends ConsumerWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.url,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.open_in_new),
    onTap: () async {
      try {
        await ref.read(openInBrowserProvider)(Uri.parse(url));
      } on Object {
        // 没有可用的浏览器时改为复制地址。
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) {
          showAppMessage(
            context,
            content: Text(context.l10n.browserFailedCopied),
          );
        }
      }
    },
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {required this.padding});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(
      text,
      style: AppTypography.of(context).supporting.copyWith(height: 1.5),
    ),
  );
}

/// 安卓「第三方许可证」（画板 A1-19）：高 56 的行，行尾为条数；顶栏的搜索按钮打开筛选框。
class MaterialLicensesPage extends ConsumerStatefulWidget {
  const MaterialLicensesPage({super.key});

  @override
  ConsumerState<MaterialLicensesPage> createState() =>
      _MaterialLicensesPageState();
}

class _MaterialLicensesPageState extends ConsumerState<MaterialLicensesPage> {
  bool _filtering = false;
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final licenses = ref.watch(licensesByPackageProvider);
    final query = _filter.trim().toLowerCase();
    final packages = [
      for (final MapEntry(:key, :value) in (licenses.value ?? {}).entries)
        if (query.isEmpty || key.toLowerCase().contains(query))
          (key, value.length),
    ];
    final insets = materialPageInsets(context);
    return AppPage(
      title: context.l10n.thirdPartyLicenses,
      actions: [
        AppPageAction(
          label: _filtering ? context.l10n.closeFilter : context.l10n.filter,
          icon: _filtering ? Icons.close : Icons.search,
          onPressed: () => setState(() {
            _filtering = !_filtering;
            _filter = '';
          }),
        ),
      ],
      body: switch (licenses) {
        AsyncError(:final error) => MaterialStatusView(
          icon: Icons.error_outline,
          title: context.l10n.licensesLoadFailed,
          description: errorText(error, context.l10n),
        ),
        AsyncData() => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: insets,
              sliver: SliverList.list(
                children: [
                  _Note(
                    context.l10n.licensesIntroMaterial,
                    padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                  ),
                  if (_filtering)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppTextField(
                        key: const ValueKey('licenses-filter'),
                        autofocus: true,
                        labelText: context.l10n.filter,
                        onChanged: (value) => setState(() => _filter = value),
                      ),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: insets.copyWith(bottom: 24),
              sliver: SliverList.builder(
                itemCount: packages.length,
                itemBuilder: (context, i) {
                  final (name, count) = packages[i];
                  return AppGroupItem(
                    index: i,
                    count: packages.length,
                    child: AppListTile(
                      key: ValueKey('license-package-$name'),
                      minTileHeight: 56,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      title: Text(name),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          Text(
                            context.l10n.entryCount(count),
                            style: AppTypography.of(context).supporting,
                          ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      onTap: () => context.push(MeRoutes.license(name)),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        _ => const Center(child: AppProgressRing()),
      },
    );
  }
}

/// 安卓单个包的许可证全文（画板 A1-20）：每条一张卡片，正文可选中复制。
class MaterialLicenseDetailPage extends ConsumerWidget {
  const MaterialLicenseDetailPage({super.key, required this.package});

  final String package;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final entries = ref.watch(licensesByPackageProvider).value?[package];
    return AppPage(
      title: package,
      subtitle: entries == null
          ? null
          : context.l10n.licenseCount(entries.length),
      body: entries == null
          ? const Center(child: AppProgressRing())
          : SelectionArea(
              child: ListView.separated(
                padding: materialPageInsets(context).copyWith(bottom: 24),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, i) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _LicenseBody(entries[i]),
                  ),
                ),
              ),
            ),
    );
  }
}

class _LicenseBody extends StatelessWidget {
  const _LicenseBody(this.entry);

  final LicenseEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      height: 21 / 14,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Column(
      spacing: 14,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final paragraph in entry.paragraphs)
          if (paragraph.indent == LicenseParagraph.centeredIndent)
            Text(paragraph.text, style: style, textAlign: TextAlign.center)
          else
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: 16.0 * paragraph.indent,
              ),
              child: Text(paragraph.text, style: style),
            ),
      ],
    );
  }
}
