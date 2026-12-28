import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/registry/providers.dart';

const loginStorageKeysTitle = '登录后读取的网页存储';

List<Widget> loginStorageKeyPreview(
  BuildContext context,
  ImportPreview preview,
) => [
  if (preview.loginStorageKeys.isNotEmpty) ...[
    const SizedBox(height: 12),
    Text(loginStorageKeysTitle, style: Theme.of(context).textTheme.titleSmall),
    for (final key in preview.loginStorageKeys)
      AppSelectableText(
        preview.newLoginStorageKeys.contains(key) ? '$key（新增）' : key,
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
          preview.newLoginStorageKeys.isEmpty ? '确认新增的主机' : '确认新增的源权限',
        ),
        content: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
            // iOS 的警告框只能放文字（ios.md §4.7）。
            ? Text(
                [
                  if (preview.newHosts.isNotEmpty)
                    ['新增主机', ...preview.newHosts].join('\n'),
                  if (preview.newLoginStorageKeys.isNotEmpty)
                    [
                      loginStorageKeysTitle,
                      ...preview.newLoginStorageKeys,
                    ].join('\n'),
                ].join('\n\n'),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview.newHosts.isNotEmpty) ...[
                    const Text('新增主机'),
                    for (final host in preview.newHosts)
                      AppSelectableText(host),
                  ],
                  if (preview.newLoginStorageKeys.isNotEmpty) ...[
                    const Text(loginStorageKeysTitle),
                    for (final key in preview.newLoginStorageKeys)
                      AppSelectableText(key),
                  ],
                ],
              ),
        actions: [
          AppDialogAction(label: '取消', onPressed: () => false),
          AppDialogAction(
            label: '确认并更新',
            onPressed: () => true,
            isDefault: true,
          ),
        ],
      ) ==
      true;
}
