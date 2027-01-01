import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../me/me_routes.dart';
import '../fluent_settings_page.dart';
import '../../../l10n/l10n.dart';

/// [LicenseRegistry] 里的许可证按包名分组，包名不区分大小写排序。
///
/// 一条许可证可以属于多个包，此时在每个包下都出现一次（与 Flutter 的 LicensePage 相同）。
final licensesByPackageProvider =
    FutureProvider<Map<String, List<LicenseEntry>>>((ref) async {
      final byPackage = <String, List<LicenseEntry>>{};
      await for (final entry in LicenseRegistry.licenses) {
        for (final package in entry.packages) {
          (byPackage[package] ??= []).add(entry);
        }
      }
      final names = byPackage.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return {for (final name in names) name: byPackage[name]!};
    });

/// Windows「第三方许可证」列表页（docs/design/windows.md「关于」，画板 17）。
class FluentLicensesPage extends ConsumerStatefulWidget {
  const FluentLicensesPage({super.key});

  @override
  ConsumerState<FluentLicensesPage> createState() => _FluentLicensesPageState();
}

class _FluentLicensesPageState extends ConsumerState<FluentLicensesPage> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final licenses = ref.watch(licensesByPackageProvider);
    final query = _filter.trim().toLowerCase();
    return FluentSettingsPage(
      parents: [
        (context.l10n.settings, MeRoutes.root),
        (context.l10n.about, MeRoutes.about),
      ],
      section: context.l10n.thirdPartyLicenses,
      actions: [
        AppPageAction.custom(
          SizedBox(
            width: 200,
            child: f.TextBox(
              key: const ValueKey('licenses-filter'),
              placeholder: context.l10n.filter,
              onChanged: (value) => setState(() => _filter = value),
            ),
          ),
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.l10n.licensesIntroFluent,
            style: theme.typography.caption?.copyWith(
              color: theme.resources.textFillColorSecondary,
            ),
          ),
        ),
        ...switch (licenses) {
          AsyncData(:final value) => [
            for (final MapEntry(key: name, value: entries) in value.entries)
              if (query.isEmpty || name.toLowerCase().contains(query))
                FluentCardRow(
                  key: ValueKey('license-package-$name'),
                  height: 48,
                  title: Text(name),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 16,
                    children: [
                      Text(
                        context.l10n.entryCount(entries.length),
                        style: theme.typography.caption?.copyWith(
                          color: theme.resources.textFillColorSecondary,
                        ),
                      ),
                      const Icon(f.WindowsIcons.chevron_right, size: 13),
                    ],
                  ),
                  onPressed: () => context.go(MeRoutes.license(name)),
                ),
          ],
          AsyncError(:final error) => [
            Text(context.l10n.licensesLoadFailedReason(error)),
          ],
          _ => [const Center(child: AppProgressRing())],
        },
      ],
    );
  }
}

/// Windows 单个包的许可证全文（画板 18）：每条许可证一张卡片，正文可选中复制。
class FluentLicenseDetailPage extends ConsumerWidget {
  const FluentLicenseDetailPage({super.key, required this.package});

  final String package;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = f.FluentTheme.of(context);
    final entries = ref.watch(licensesByPackageProvider).value?[package];
    final caption = theme.typography.caption?.copyWith(
      color: theme.resources.textFillColorSecondary,
    );
    return FluentSettingsPage(
      parents: [
        (context.l10n.about, MeRoutes.about),
        (context.l10n.thirdPartyLicenses, MeRoutes.licenses),
      ],
      section: package,
      children: [
        if (entries == null)
          const Center(child: AppProgressRing())
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              context.l10n.licenseCount(entries.length),
              style: caption,
            ),
          ),
          SelectionArea(
            child: Column(
              spacing: 4,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries)
                  f.Card(
                    backgroundColor:
                        theme.resources.cardBackgroundFillColorDefault,
                    borderRadius: BorderRadius.circular(4),
                    padding: const EdgeInsets.all(16),
                    child: _LicenseText(entry),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _LicenseText extends StatelessWidget {
  const _LicenseText(this.entry);

  final LicenseEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = f.FluentTheme.of(context).typography.body
        ?.copyWith(height: 20 / 14);
    return Column(
      // 画板：段落之间空一行（行高 20）。
      spacing: 20,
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
