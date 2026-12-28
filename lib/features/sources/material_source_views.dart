import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../sources/registry/providers.dart';
import 'labels.dart';
import 'source_monogram.dart';
import '../../l10n/l10n.dart';

/// 安卓分组里的一个源（android.md §5.5）：图标 40、名称 16、副文字 13。
/// 用于源管理、排序、某个仓库与导入预览。
class MaterialSourceRow extends StatelessWidget {
  const MaterialSourceRow({
    super.key,
    required this.name,
    required this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.dimmed = false,
    this.error = false,
    this.onTap,
    this.onLongPress,
  });

  final String name;
  final String subtitle;
  final Widget? trailing;
  final EdgeInsets padding;

  /// 停用的源：文字不透明度 0.6。
  final bool dimmed;

  /// 清单不可用：副文字为错误说明。
  final bool error;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    Widget dim(Widget child) =>
        dimmed ? Opacity(opacity: 0.6, child: child) : child;
    return AppListTile(
      padding: padding,
      gap: 14,
      leading: SourceMonogram(name: name, size: 40),
      title: dim(Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      subtitle: dim(
        Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.of(context).supporting.copyWith(
            color: error ? Theme.of(context).colorScheme.error : null,
          ),
        ),
      ),
      trailing: trailing,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// 安装前的预览（android.md §5.5、画板 A2-13）：源信息、访问的域名、需要的权限与来源。
/// 更新时新增的域名与存储键标「新增」并用 error 色。
class MaterialSourcePreview extends StatelessWidget {
  const MaterialSourcePreview(this.preview, {super.key, this.origin});

  final ImportPreview preview;

  /// 清单的来源（仓库名与地址等），显示在最后一行。
  final String? origin;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final m = p.manifest;
    final existing = p.existing;
    final permissions = [
      context.l10n.networkRequests,
      if (m.loginUrl != null) context.l10n.cookieLogin,
      if (p.loginStorageKeys.isNotEmpty)
        context.l10n.storageReadAfterLoginColon,
    ].join(context.l10n.listSeparator);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AppSettingsGroup(
          children: [
            MaterialSourceRow(
              name: m.name,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              subtitle: [
                existing == null
                    ? 'v${m.version}'
                    : 'v${existing.version} → v${m.version}',
                m.type.label(context.l10n),
                m.engine.label(context.l10n),
                if (m.nsfw) 'NSFW',
              ].join(' · '),
            ),
            if (m.description case final text? when text.trim().isNotEmpty)
              _DetailRow(context.l10n.description, [
                TextSpan(text: text.trim()),
              ]),
            _DetailRow(
              context.l10n.accessedDomains,
              _marked(context, p.hosts, p.newHosts),
            ),
            _DetailRow(context.l10n.requiredPermissions, [
              TextSpan(text: permissions),
              if (p.loginStorageKeys.isNotEmpty)
                ..._marked(context, p.loginStorageKeys, p.newLoginStorageKeys),
            ]),
            _DetailRow(context.l10n.idAndOrigin, [
              TextSpan(
                text: [
                  m.id,
                  if (m.author case final author?)
                    context.l10n.authorNamed(author),
                  if (m.lang case final lang?) context.l10n.languageNamed(lang),
                  ?origin,
                ].join(' · '),
              ),
            ]),
          ],
        ),
        if (p.warnings.isNotEmpty)
          AppInfoCard(icon: Icons.info_outline, message: p.warnings.join('\n')),
      ],
    );
  }

  List<InlineSpan> _marked(
    BuildContext context,
    List<String> values,
    List<String> added,
  ) => [
    for (final (i, value) in values.indexed) ...[
      if (i > 0) TextSpan(text: context.l10n.listSeparator),
      added.contains(value)
          ? TextSpan(
              text: context.l10n.newItem(value),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w500,
              ),
            )
          : TextSpan(text: value),
    ],
  ];
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.title, this.value);

  final String title;
  final List<InlineSpan> value;

  @override
  Widget build(BuildContext context) => AppListTile(
    title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
    subtitle: Text.rich(
      TextSpan(children: value),
      style: AppTypography.of(context).supporting,
    ),
  );
}
