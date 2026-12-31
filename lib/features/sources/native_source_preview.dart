import 'package:flutter/widgets.dart';

import '../../l10n/app_text_l10n.dart';
import '../../l10n/l10n.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/native/native_sheet.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/registry/providers.dart';
import 'labels.dart';

/// 安装前的核对内容，导入、从仓库安装、安装同步来的源共用（docs/design/ios.md §13）。
/// 新增的主机与登录存储键带「新增」标记。[extra] 为来源等附加的行。
List<BloomNativeNode> nativeSourcePreview(
  BuildContext context,
  ImportPreview p, {
  List<(String, String)> extra = const [],
}) {
  final l10n = context.l10n;
  final m = p.manifest;
  final description = m.description?.trim() ?? '';
  BloomNativeNode permission(String value, String icon, bool added) =>
      _permission(context, value, icon, added ? l10n.newBadge : null);
  return [
    BloomNativeSection(
      key: 'about',
      footer: description.isEmpty ? null : description,
      children: [
        BloomNativeText(m.name, style: BloomNativeTextStyle.headline),
        nativeInfoRow(l10n.type, m.type.label(l10n)),
        nativeInfoRow(
          l10n.version,
          p.existing == null
              ? m.version
              : '${p.existing!.version} → ${m.version}',
        ),
        nativeInfoRow(l10n.engine, m.engine.label(l10n)),
        nativeInfoRow('ID', m.id),
        if (m.author case final author?) nativeInfoRow(l10n.author, author),
        if (m.lang case final lang?) nativeInfoRow(l10n.language, lang),
        if (m.nsfw) BloomNativeText('NSFW', key: 'nsfw', secondary: true),
        for (final (label, value) in extra) nativeInfoRow(label, value),
      ],
    ),
    if (p.hosts.isNotEmpty)
      BloomNativeSection(
        key: 'hosts',
        title: l10n.hostsToAccess,
        children: [
          for (final host in p.hosts)
            permission(host, 'globe', p.newHosts.contains(host)),
        ],
      ),
    if (p.loginStorageKeys.isNotEmpty)
      BloomNativeSection(
        key: 'storage',
        title: l10n.storageReadAfterLogin,
        children: [
          for (final key in p.loginStorageKeys)
            permission(key, 'key', p.newLoginStorageKeys.contains(key)),
        ],
      ),
    if (p.warnings.isNotEmpty)
      BloomNativeSection(
        key: 'warnings',
        children: [
          for (final warning in p.warnings)
            nativeNotice(context, l10n.text(warning), error: false),
        ],
      ),
  ];
}

/// 一项权限：图标、名称与「新增」标记。
BloomNativeNode _permission(
  BuildContext context,
  String title,
  String icon,
  String? badge,
) => BloomNativeRow(
  key: title,
  children: [
    BloomNativeSymbol(icon, size: 17),
    BloomNativeText(title),
    BloomNativeSpacer(),
    if (badge != null)
      BloomNativeText(
        badge,
        style: BloomNativeTextStyle.footnote,
        bold: true,
        color: AppleColors.red.resolveFrom(context),
      ),
  ],
);

/// 出错的原因，每条一行。
BloomNativeNode nativeErrors(BuildContext context, List<String> errors) =>
    BloomNativeSection(
      key: 'errors',
      children: [
        for (final error in errors) nativeNotice(context, error, error: true),
      ],
    );
