import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/registry/providers.dart';
import '../../l10n/l10n.dart';

List<Widget> loginStorageKeyPreview(
  BuildContext context,
  ImportPreview preview,
) => [
  if (preview.loginStorageKeys.isNotEmpty) ...[
    const SizedBox(height: 12),
    Text(
      context.l10n.storageReadAfterLogin,
      style: Theme.of(context).textTheme.titleSmall,
    ),
    for (final key in preview.loginStorageKeys)
      AppSelectableText(
        preview.newLoginStorageKeys.contains(key)
            ? context.l10n.newItem(key)
            : key,
      ),
  ],
];

Future<bool> confirmNewSourcePermissions(
  BuildContext context,
  ImportPreview preview,
) async {
  if (!preview.needsPermissionConfirmation) return true;
  return await showAppDialog<bool>(
        context: context,
        title: Text(
          preview.newLoginStorageKeys.isEmpty
              ? context.l10n.confirmNewHosts
              : context.l10n.confirmNewPermissions,
        ),
        content: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
            // iOS 的警告框只能放文字（ios.md §4.7）。
            ? Text(
                [
                  if (preview.newHosts.isNotEmpty)
                    [context.l10n.newHosts, ...preview.newHosts].join('\n'),
                  if (preview.newLoginStorageKeys.isNotEmpty)
                    [
                      context.l10n.storageReadAfterLogin,
                      ...preview.newLoginStorageKeys,
                    ].join('\n'),
                ].join('\n\n'),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview.newHosts.isNotEmpty) ...[
                    Text(context.l10n.newHosts),
                    for (final host in preview.newHosts)
                      AppSelectableText(host),
                  ],
                  if (preview.newLoginStorageKeys.isNotEmpty) ...[
                    Text(context.l10n.storageReadAfterLogin),
                    for (final key in preview.newLoginStorageKeys)
                      AppSelectableText(key),
                  ],
                ],
              ),
        actions: [
          AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
          AppDialogAction(
            label: context.l10n.confirmAndUpdate,
            onPressed: () => true,
            isDefault: true,
          ),
        ],
      ) ==
      true;
}
