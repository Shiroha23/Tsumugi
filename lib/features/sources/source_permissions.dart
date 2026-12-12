import 'package:flutter/material.dart';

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
      SelectableText(
        preview.newLoginStorageKeys.contains(key) ? '$key（新增）' : key,
      ),
  ],
];

Future<bool> confirmNewSourcePermissions(
  BuildContext context,
  ImportPreview preview,
) async {
  if (!preview.needsPermissionConfirmation) return true;
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            preview.newLoginStorageKeys.isEmpty ? '确认新增的主机' : '确认新增的源权限',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (preview.newHosts.isNotEmpty) ...[
                  const Text('新增主机'),
                  for (final host in preview.newHosts) SelectableText(host),
                ],
                if (preview.newLoginStorageKeys.isNotEmpty) ...[
                  const Text(loginStorageKeysTitle),
                  for (final key in preview.newLoginStorageKeys)
                    SelectableText(key),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确认并更新'),
            ),
          ],
        ),
      ) ==
      true;
}
