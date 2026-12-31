part of 'adaptive.dart';

/// 设置类页面里的一行：图标、标题、右侧的当前值，点按后进入下一页。
class CupertinoSettingsItem {
  const CupertinoSettingsItem({
    required this.icon,
    required this.color,
    required this.title,
    this.value,
    required this.onTap,
  });

  final IconData icon;

  /// Flutter 绘制时图标块的颜色；系统列表的图标一律用强调色。
  final Color color;
  final String title;
  final String? value;
  final VoidCallback onTap;
}

/// 设置类页面的分组列表（docs/design/ios.md §5.11），占满页面宽度，边距自己留。
///
/// iOS 26 起整个列表由系统绘制（SwiftUI `List`），更早的系统用 [CupertinoGroup]。
class CupertinoSettingsList extends StatelessWidget {
  const CupertinoSettingsList({super.key, required this.groups});

  final List<List<CupertinoSettingsItem>> groups;

  /// 只用来告诉控件包深浅色：它读 Flutter 自带的 `Theme`，不认识 `material_ui` 的。
  static final _light = m.ThemeData(brightness: Brightness.light);
  static final _dark = m.ThemeData(brightness: Brightness.dark);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inset = cupertinoGroupInset(box.maxWidth);
      return AppNativeControls.of(context)
          // 系统列表左右自带边距，手机上占满宽度；iPad 上让出这段边距后仍居中。
          ? Padding(
              padding: EdgeInsets.symmetric(
                horizontal: math.max(0, inset - 20),
              ),
              child: _system(context),
            )
          : Padding(
              padding: EdgeInsets.fromLTRB(inset, 16, inset, 0),
              child: _drawn(),
            );
    },
  );

  Widget _system(BuildContext context) => m.Theme(
    data: Theme.of(context).brightness == Brightness.dark ? _dark : _light,
    child: u.CupertinoNativeList(
      activeColor: Theme.of(context).colorScheme.primary,
      onRowTap: (id) {
        final [group, row] = [
          for (final part in id.split('.')) int.parse(part),
        ];
        groups[group][row].onTap();
      },
      sections: [
        for (final (i, group) in groups.indexed)
          u.CupertinoNativeListSection(
            children: [
              for (final (j, item) in group.indexed)
                u.CupertinoNativeListTile(
                  id: '$i.$j',
                  title: item.title,
                  leading: switch (sfSymbolName(item.icon)) {
                    null => null,
                    final name => u.CupertinoNativeIcon.named(name),
                  },
                  additionalInfo: item.value,
                  showChevron: true,
                ),
            ],
          ),
      ],
    ),
  );

  Widget _drawn() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: CupertinoGroup.gap,
    children: [
      for (final group in groups)
        CupertinoGroup(
          children: [
            for (final item in group)
              CupertinoGroupRow(
                leading: CupertinoIconTile(icon: item.icon, color: item.color),
                title: Text(item.title),
                value: item.value,
                disclosure: true,
                onTap: item.onTap,
              ),
          ],
        ),
    ],
  );
}
