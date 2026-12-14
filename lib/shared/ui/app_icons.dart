import 'package:material_ui/material_ui.dart';

import 'platform_style.dart';

abstract final class AppIcons {
  static const destinations = [
    (
      icon: Icons.bookmarks_outlined,
      selected: Icons.bookmarks_rounded,
      label: '收藏',
    ),
    (
      icon: Icons.extension_outlined,
      selected: Icons.extension_rounded,
      label: '源',
    ),
    (
      icon: Icons.person_outline_rounded,
      selected: Icons.person_rounded,
      label: '我的',
    ),
  ];
  static IconData? of(BuildContext context, IconData? icon) {
    if (AppPlatformStyle.of(context) != AppPlatformStyle.material) return icon;
    return switch (icon) {
      Icons.add => Icons.add_rounded,
      Icons.search => Icons.search_rounded,
      Icons.arrow_back => Icons.arrow_back_rounded,
      Icons.refresh => Icons.refresh_rounded,
      Icons.bookmark => Icons.bookmark_rounded,
      Icons.bookmark_border => Icons.bookmark_border_rounded,
      Icons.swap_vert => Icons.swap_vert_rounded,
      Icons.history => Icons.history_rounded,
      Icons.check => Icons.check_rounded,
      Icons.more_vert => Icons.more_vert_rounded,
      Icons.open_in_new => Icons.open_in_new_rounded,
      Icons.delete => Icons.delete_rounded,
      Icons.edit => Icons.edit_rounded,
      Icons.share => Icons.share_rounded,
      Icons.sort => Icons.sort_rounded,
      Icons.close => Icons.close_rounded,
      Icons.sync => Icons.sync_rounded,
      Icons.settings => Icons.settings_rounded,
      Icons.leaderboard => Icons.leaderboard_rounded,
      Icons.update => Icons.update_rounded,
      Icons.sell => Icons.sell_rounded,
      Icons.menu_book => Icons.menu_book_rounded,
      Icons.ondemand_video => Icons.ondemand_video_rounded,
      Icons.apps => Icons.apps_rounded,
      Icons.person_outline => Icons.person_outline_rounded,
      Icons.star_outline => Icons.star_outline_rounded,
      Icons.download_done => Icons.download_done_rounded,
      Icons.inventory_2 => Icons.inventory_2_rounded,
      Icons.delete_sweep => Icons.delete_sweep_rounded,
      Icons.home => Icons.home_rounded,
      Icons.category => Icons.category_rounded,
      Icons.person => Icons.person_rounded,
      Icons.list => Icons.list_rounded,
      Icons.star => Icons.star_rounded,
      Icons.music_note => Icons.music_note_rounded,
      Icons.tag => Icons.tag_rounded,
      Icons.menu => Icons.menu_rounded,
      Icons.filter_list => Icons.filter_list_rounded,
      Icons.clear => Icons.clear_rounded,
      Icons.play_arrow => Icons.play_arrow_rounded,
      Icons.download => Icons.download_rounded,
      Icons.download_outlined => Icons.download_rounded,
      Icons.palette_outlined => Icons.palette_rounded,
      Icons.smart_display_outlined => Icons.smart_display_rounded,
      Icons.info_outline => Icons.info_outline_rounded,
      _ => icon,
    };
  }

  static Widget widget(BuildContext context, Widget child) =>
      child is Icon && of(context, child.icon) != child.icon
      ? Icon(
          of(context, child.icon),
          key: child.key,
          size: child.size,
          color: child.color,
          semanticLabel: child.semanticLabel,
          textDirection: child.textDirection,
        )
      : child;
}
