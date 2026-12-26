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
import '../../../shared/webview/open_in_browser.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../me/me_routes.dart';
import 'about_page.dart';
import 'fluent_licenses_page.dart' show licensesByPackageProvider;

/// iOS「关于」（ios.md §5.15）。
class CupertinoAboutPage extends ConsumerWidget {
  const CupertinoAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    final type = AppTypography.of(context);
    final colors = AppColors.of(context);
    return CupertinoGroupedPage(
      title: '关于',
      top: 8,
      gap: 24,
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
                    fontWeight: systemWeight(context, FontWeight.w600),
                    color: colors.onAccent,
                  ),
                ),
              ),
            ),
            Text('Tsumugi', style: type.sectionTitle),
            Text(
              '版本 ${version ?? '…'}',
              key: const ValueKey('about-version'),
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
        CupertinoGroup(
          footer: '本程序是自由软件，按 GPL-3.0-or-later 发布，不提供任何担保。',
          children: [
            const _LinkRow('源码仓库', sourceRepositoryUrl),
            const _LinkRow('原生组件源码包', releasesUrl),
            CupertinoGroupRow(
              title: const Text('第三方许可证'),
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
        ? Semantics(liveRegion: true, child: const Text('无法打开浏览器，已复制链接'))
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
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final licenses = ref.watch(licensesByPackageProvider);
    final query = _filter.trim().toLowerCase();
    final packages = [
      for (final MapEntry(:key, :value) in (licenses.value ?? {}).entries)
        if (key.toLowerCase().contains(query)) (key, value.length),
    ];
    return CupertinoGroupedPage.slivers(
      title: '第三方许可证',
      gap: 12,
      status: licenses.hasError
          ? CupertinoStatusView(
              icon: Icons.error_outline_rounded,
              title: '无法读取许可证',
              description: '${licenses.error}',
              screenTop: 270,
            )
          : null,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                'Tsumugi 使用的开源组件及其许可证，按包名排序。',
                style: AppTypography.of(context).supporting,
              ),
              CupertinoSearchField(
                key: const ValueKey('licenses-filter'),
                hintText: '搜索包名',
                onChanged: (value) => setState(() => _filter = value),
              ),
            ],
          ),
        ),
        if (!licenses.hasValue)
          const SliverToBoxAdapter(
            child: CupertinoSkeletonGroup(rowHeight: 64, leading: null),
          )
        else if (packages.isEmpty)
          SliverToBoxAdapter(
            child: Text(
              '没有匹配的包',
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
                value: '$count 条',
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
              separatorBuilder: (_, _) => const SizedBox(height: 20),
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
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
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
