import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
import '../../../shared/ui/cupertino_search_bar.dart';
import '../../../shared/webview/open_in_browser.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../me/me_routes.dart';
import 'about_page.dart';
import 'fluent_licenses_page.dart' show licensesByPackageProvider;
import '../../../l10n/l10n.dart';

/// iOS「关于」（ios.md §5.15）。
class CupertinoAboutPage extends ConsumerWidget {
  const CupertinoAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final type = AppTypography.of(context);
    final colors = AppColors.of(context);
    return CupertinoGroupedPage(
      title: context.l10n.about,
      top: 8,
      children: [
        Column(
          spacing: 6,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: colors.accent,
                  shape: const RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.all(Radius.circular(18)),
                  ),
                ),
                child: Text(
                  'T',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 34,
                    letterSpacing: appleTracking(context, 34),
                    fontWeight: systemWeight(context, FontWeight.w600),
                    color: colors.onAccent,
                  ),
                ),
              ),
            ),
            Text('Tsumugi', style: type.sectionTitle),
            Text(
              context.l10n.versionLabel(version ?? '…'),
              key: const ValueKey('about-version'),
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
        CupertinoGroup(
          footer: context.l10n.licenseShort,
          children: [
            _LinkRow(context.l10n.sourceRepository, sourceRepositoryUrl),
            _LinkRow(context.l10n.nativeSources, releasesUrl),
            CupertinoGroupRow(
              title: Text(context.l10n.thirdPartyLicenses),
              disclosure: true,
              onTap: () => context.push(MeRoutes.licenses),
            ),
          ],
        ),
      ],
    );
  }
}

/// 在浏览器中打开的链接，行尾为 ↗。
class _LinkRow extends ConsumerStatefulWidget {
  const _LinkRow(this.title, this.url);

  final String title;
  final String url;

  @override
  ConsumerState<_LinkRow> createState() => _LinkRowState();
}

class _LinkRowState extends ConsumerState<_LinkRow> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) => CupertinoGroupRow(
    title: Text(widget.title),
    subtitle: _copied
        ? Semantics(
            liveRegion: true,
            child: Text(context.l10n.browserFailedCopied),
          )
        : null,
    trailing: AppIcon(
      Icons.arrow_outward_rounded,
      size: 16,
      color: CupertinoColors.tertiaryLabel.resolveFrom(context),
    ),
    onTap: () async {
      try {
        await ref.read(openInBrowserProvider)(Uri.parse(widget.url));
        if (mounted && _copied) setState(() => _copied = false);
      } on Object {
        // 没有可用的浏览器时改为复制地址。
        await Clipboard.setData(ClipboardData(text: widget.url));
        if (mounted) setState(() => _copied = true);
      }
    },
  );
}

/// iOS「第三方许可证」（ios.md §5.16）：行尾为条数，点行进入正文。
class CupertinoLicensesPage extends ConsumerStatefulWidget {
  const CupertinoLicensesPage({super.key});

  @override
  ConsumerState<CupertinoLicensesPage> createState() =>
      _CupertinoLicensesPageState();
}

class _CupertinoLicensesPageState extends ConsumerState<CupertinoLicensesPage> {
  final _text = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final licenses = ref.watch(licensesByPackageProvider);
    final query = _filter.trim().toLowerCase();
    final packages = [
      for (final MapEntry(:key, :value) in (licenses.value ?? {}).entries)
        if (key.toLowerCase().contains(query)) (key, value.length),
    ];
    return CupertinoGroupedPage.slivers(
      title: context.l10n.thirdPartyLicenses,
      top: 16,
      gap: 12,
      listSearch: licenses.hasError
          ? null
          : CupertinoListSearch(
              key: const ValueKey('licenses-filter'),
              controller: _text,
              hintText: context.l10n.searchPackages,
              onChanged: (value) => setState(() => _filter = value),
            ),
      status: licenses.hasError
          ? CupertinoStatusView(
              icon: Icons.error_outline_rounded,
              title: context.l10n.licensesLoadFailed,
              description: '${licenses.error}',
            )
          : null,
      slivers: [
        SliverToBoxAdapter(
          child: Text(
            context.l10n.licensesIntroCupertino,
            style: AppTypography.of(context).supporting,
          ),
        ),
        if (!licenses.hasValue)
          const SliverToBoxAdapter(
            child: CupertinoSkeletonGroup(
              rowHeight: CupertinoGroup.rowHeight,
              leading: null,
            ),
          )
        else if (packages.isEmpty)
          SliverToBoxAdapter(
            child: Text(
              context.l10n.noMatchingPackages,
              textAlign: TextAlign.center,
              style: AppTypography.of(context).supporting,
            ),
          )
        else
          CupertinoSliverGroup(
            itemCount: packages.length,
            itemBuilder: (context, i) {
              final (name, count) = packages[i];
              return CupertinoGroupRow(
                key: ValueKey('license-package-$name'),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                value: context.l10n.entryCount(count),
                disclosure: true,
                onTap: () => context.push(MeRoutes.license(name)),
              );
            },
          ),
      ],
    );
  }
}

/// iOS 单个包的许可证全文：每条一张卡片，正文可选中复制。
class CupertinoLicenseDetailPage extends ConsumerWidget {
  const CupertinoLicenseDetailPage({super.key, required this.package});

  final String package;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(licensesByPackageProvider).value?[package];
    return SelectionArea(
      child: CupertinoGroupedPage.slivers(
        title: package,
        slivers: [
          if (entries == null)
            const SliverToBoxAdapter(
              child: CupertinoSkeletonGroup(rows: 4, leading: null),
            )
          else
            SliverList.separated(
              itemCount: entries.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: CupertinoGroup.gap),
              itemBuilder: (_, i) => _LicenseCard(entries[i]),
            ),
        ],
      ),
    );
  }
}

class _LicenseCard extends StatelessWidget {
  const _LicenseCard(this.entry);

  final LicenseEntry entry;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: AppColors.of(context).card,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(CupertinoGroup.radius),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(CupertinoGroup.inset),
      child: DefaultTextStyle.merge(
        style: AppTypography.of(context).body,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            for (final p in entry.paragraphs)
              if (p.indent == LicenseParagraph.centeredIndent)
                Text(p.text, textAlign: TextAlign.center)
              else
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 16.0 * p.indent),
                  child: Text(p.text),
                ),
          ],
        ),
      ),
    ),
  );
}
