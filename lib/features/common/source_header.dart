import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/registry/providers.dart';
import '../sources/labels.dart';
import '../sources/source_actions.dart';

class SourceTitle extends StatelessWidget {
  const SourceTitle({super.key, required this.source});

  final InstalledSource? source;

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    if (source == null) return const Text('源主页');
    return Row(
      children: [
        Icon(source.type.icon),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                source.type.label,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SourceMenu extends ConsumerWidget {
  const SourceMenu({super.key, required this.source});

  final InstalledSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = SourceActions(context, ref);
    return PopupMenuButton<VoidCallback>(
      tooltip: '源菜单',
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => actions.openLogin(source),
          child: const Text('登录 / 打开网页'),
        ),
        if (SourceActions.hasSettings(source))
          PopupMenuItem(
            value: () => actions.openSettings(source),
            child: const Text('源设置'),
          ),
        PopupMenuItem(
          value: () => actions.confirmClearSession(source),
          child: const Text('清除 Cookie 与登录状态'),
        ),
      ],
    );
  }
}
