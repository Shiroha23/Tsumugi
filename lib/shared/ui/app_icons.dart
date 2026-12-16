import 'package:fluent_ui/fluent_ui.dart' show FluentIcons;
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
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return switch (icon) {
        Icons.add || Icons.add_rounded => FluentIcons.add,
        Icons.add_circle => FluentIcons.circle_addition,
        Icons.apps ||
        Icons.apps_outlined ||
        Icons.apps_rounded => FluentIcons.all_apps,
        Icons.arrow_back || Icons.arrow_back_rounded => FluentIcons.back,
        Icons.arrow_forward => FluentIcons.forward,
        Icons.article_outlined ||
        Icons.description_outlined => FluentIcons.page,
        Icons.block => FluentIcons.blocked,
        Icons.bookmark ||
        Icons.bookmark_rounded => FluentIcons.single_bookmark_solid,
        Icons.bookmark_border ||
        Icons.bookmark_border_rounded => FluentIcons.single_bookmark,
        Icons.bookmarks_outlined => FluentIcons.single_bookmark,
        Icons.bookmarks_rounded => FluentIcons.single_bookmark_solid,
        Icons.broken_image_outlined => FluentIcons.photo_error,
        Icons.category ||
        Icons.category_outlined ||
        Icons.category_rounded => FluentIcons.category_classification,
        Icons.check || Icons.check_rounded => FluentIcons.accept,
        Icons.clear || Icons.clear_rounded => FluentIcons.clear,
        Icons.close || Icons.close_rounded => FluentIcons.cancel,
        Icons.code => FluentIcons.code,
        Icons.content_paste => FluentIcons.paste,
        Icons.login => FluentIcons.contact,
        Icons.public || Icons.cookie_outlined => FluentIcons.globe,
        Icons.copy => FluentIcons.copy,
        Icons.delete ||
        Icons.delete_outline ||
        Icons.delete_rounded ||
        Icons.delete_sweep ||
        Icons.delete_sweep_outlined ||
        Icons.delete_sweep_rounded => FluentIcons.delete,
        Icons.download ||
        Icons.download_outlined ||
        Icons.download_rounded ||
        Icons.downloading ||
        Icons.file_download_outlined ||
        Icons.system_update_alt => FluentIcons.download,
        Icons.download_done ||
        Icons.download_done_rounded => FluentIcons.completed,
        Icons.drag_handle => FluentIcons.gripper_bar_horizontal,
        Icons.edit || Icons.edit_rounded => FluentIcons.edit,
        Icons.error_outline => FluentIcons.error_badge,
        Icons.extension ||
        Icons.extension_outlined ||
        Icons.extension_rounded => FluentIcons.puzzle,
        Icons.extension_off_outlined => FluentIcons.plug_disconnected,
        Icons.file_open_outlined => FluentIcons.open_file,
        Icons.filter_list || Icons.filter_list_rounded => FluentIcons.filter,
        Icons.filter_list_off => FluentIcons.clear_filter,
        Icons.fullscreen => FluentIcons.full_screen,
        Icons.fullscreen_exit => FluentIcons.back_to_window,
        Icons.gpp_maybe_outlined ||
        Icons.verified_user_outlined => FluentIcons.shield,
        Icons.history ||
        Icons.history_rounded ||
        Icons.update ||
        Icons.update_rounded => FluentIcons.history,
        Icons.home ||
        Icons.home_outlined ||
        Icons.home_rounded => FluentIcons.home,
        Icons.image_outlined => FluentIcons.photo2,
        Icons.inbox_outlined => FluentIcons.inbox,
        Icons.info_outline ||
        Icons.info_outline_rounded ||
        Icons.new_releases => FluentIcons.info,
        Icons.inventory_2 ||
        Icons.inventory_2_outlined ||
        Icons.inventory_2_rounded => FluentIcons.package,
        Icons.leaderboard ||
        Icons.leaderboard_outlined ||
        Icons.leaderboard_rounded => FluentIcons.chart,
        Icons.list || Icons.list_rounded => FluentIcons.list,
        Icons.menu || Icons.menu_rounded => FluentIcons.global_nav_button,
        Icons.menu_book ||
        Icons.menu_book_outlined ||
        Icons.menu_book_rounded => FluentIcons.reading_mode,
        Icons.more_vert || Icons.more_vert_rounded => FluentIcons.more,
        Icons.movie_outlined ||
        Icons.ondemand_video ||
        Icons.ondemand_video_rounded ||
        Icons.smart_display_outlined ||
        Icons.smart_display_rounded => FluentIcons.video,
        Icons.music_note ||
        Icons.music_note_outlined ||
        Icons.music_note_rounded => FluentIcons.music_note,
        Icons.open_in_new ||
        Icons.open_in_new_rounded => FluentIcons.open_in_new_window,
        Icons.palette_outlined || Icons.palette_rounded => FluentIcons.contrast,
        Icons.pause || Icons.pause_circle_outline => FluentIcons.pause,
        Icons.person ||
        Icons.person_outline ||
        Icons.person_outline_rounded ||
        Icons.person_rounded => FluentIcons.contact,
        Icons.photo_library_outlined => FluentIcons.picture_library,
        Icons.play_arrow || Icons.play_arrow_rounded => FluentIcons.play,
        Icons.refresh || Icons.refresh_rounded => FluentIcons.refresh,
        Icons.save_alt => FluentIcons.save,
        Icons.sd_storage_outlined => FluentIcons.hard_drive,
        Icons.search ||
        Icons.search_outlined ||
        Icons.search_rounded => FluentIcons.search,
        Icons.sell ||
        Icons.sell_outlined ||
        Icons.sell_rounded ||
        Icons.tag ||
        Icons.tag_rounded => FluentIcons.tag,
        Icons.settings ||
        Icons.settings_outlined ||
        Icons.settings_rounded ||
        Icons.tune => FluentIcons.settings,
        Icons.share || Icons.share_rounded => FluentIcons.share,
        Icons.skip_next => FluentIcons.next,
        Icons.skip_previous => FluentIcons.previous,
        Icons.sort ||
        Icons.sort_rounded ||
        Icons.swap_vert ||
        Icons.swap_vert_rounded => FluentIcons.sort,
        Icons.star ||
        Icons.star_outline ||
        Icons.star_outline_rounded ||
        Icons.star_rounded => FluentIcons.favorite_star,
        Icons.subtitles ||
        Icons.subtitles_off_outlined => FluentIcons.closed_caption,
        Icons.sync || Icons.sync_rounded => FluentIcons.sync,
        Icons.text_format => FluentIcons.font,
        Icons.warning_amber => FluentIcons.warning,
        _ => icon,
      };
    }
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
