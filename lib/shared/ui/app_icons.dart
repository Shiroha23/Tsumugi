import 'package:fluent_ui/fluent_ui.dart' show WindowsIcons;
import 'package:material_ui/material_ui.dart';

import 'platform_style.dart';
import '../../l10n/l10n.dart';

/// 顶层栏目的图标与名称。
extension type AppDestinations(AppLocalizations l10n) {
  List<({IconData icon, String label, IconData selected})> get all => [
    (
      icon: Icons.bookmark_border_rounded,
      selected: Icons.bookmark_rounded,
      label: l10n.library,
    ),
    (
      icon: Icons.grid_view_outlined,
      selected: Icons.grid_view_rounded,
      label: l10n.sources,
    ),
    (
      icon: Icons.person_outline_rounded,
      selected: Icons.person_rounded,
      label: l10n.me,
    ),
  ];
}

abstract final class AppIcons {
  static IconData? of(BuildContext context, IconData? icon) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return switch (icon) {
        Icons.add || Icons.add_rounded => WindowsIcons.add,
        Icons.add_circle => WindowsIcons.add_to,
        Icons.apps ||
        Icons.apps_outlined ||
        Icons.apps_rounded => WindowsIcons.all_apps,
        Icons.arrow_back ||
        Icons.arrow_back_rounded ||
        Icons.arrow_back_ios_new_rounded => WindowsIcons.back,
        Icons.arrow_forward => WindowsIcons.forward,
        Icons.arrow_downward_rounded => WindowsIcons.download,
        Icons.arrow_outward_rounded => WindowsIcons.open_in_new_window,
        Icons.article_outlined ||
        Icons.description_outlined => WindowsIcons.page,
        Icons.block => WindowsIcons.blocked,
        Icons.bookmark ||
        Icons.bookmark_rounded => WindowsIcons.favorite_star_fill,
        Icons.bookmark_border ||
        Icons.bookmark_border_rounded => WindowsIcons.favorite_star,
        Icons.broken_image_outlined => WindowsIcons.photo,
        Icons.category ||
        Icons.category_outlined ||
        Icons.category_rounded => WindowsIcons.tiles,
        Icons.check || Icons.check_rounded => WindowsIcons.accept,
        Icons.clear ||
        Icons.clear_rounded ||
        Icons.cancel_rounded => WindowsIcons.clear,
        Icons.close || Icons.close_rounded => WindowsIcons.cancel,
        Icons.code => WindowsIcons.code,
        Icons.content_paste => WindowsIcons.paste,
        Icons.login => WindowsIcons.contact,
        Icons.public || Icons.cookie_outlined => WindowsIcons.globe,
        Icons.language ||
        Icons.language_rounded => WindowsIcons.locale_language,
        Icons.copy => WindowsIcons.copy,
        Icons.delete ||
        Icons.delete_outline ||
        Icons.delete_outline_rounded ||
        Icons.delete_rounded ||
        Icons.delete_sweep ||
        Icons.delete_sweep_outlined ||
        Icons.delete_sweep_rounded => WindowsIcons.delete,
        Icons.download ||
        Icons.download_outlined ||
        Icons.download_rounded ||
        Icons.downloading ||
        Icons.file_download_outlined ||
        Icons.system_update_alt => WindowsIcons.download,
        Icons.download_done ||
        Icons.download_done_rounded => WindowsIcons.completed,
        Icons.drag_handle ||
        Icons.drag_indicator => WindowsIcons.gripper_bar_horizontal,
        Icons.edit || Icons.edit_rounded => WindowsIcons.edit,
        Icons.error_outline ||
        Icons.error_outline_rounded => WindowsIcons.error_badge,
        Icons.extension ||
        Icons.extension_outlined ||
        Icons.extension_rounded => WindowsIcons.puzzle,
        Icons.extension_off_outlined => WindowsIcons.puzzle,
        Icons.file_open_outlined => WindowsIcons.open_file,
        Icons.filter_list || Icons.filter_list_rounded => WindowsIcons.filter,
        Icons.filter_list_off => WindowsIcons.filter,
        Icons.fullscreen ||
        Icons.fullscreen_rounded => WindowsIcons.full_screen,
        Icons.fullscreen_exit => WindowsIcons.back_to_window,
        Icons.grid_view_outlined ||
        Icons.grid_view_rounded => WindowsIcons.all_apps,
        Icons.gpp_maybe_outlined ||
        Icons.verified_user_outlined => WindowsIcons.shield,
        Icons.history ||
        Icons.history_rounded ||
        Icons.update ||
        Icons.update_rounded => WindowsIcons.history,
        Icons.home ||
        Icons.home_outlined ||
        Icons.home_rounded => WindowsIcons.home,
        Icons.image_outlined => WindowsIcons.photo2,
        Icons.inbox_outlined => WindowsIcons.search,
        Icons.info_outline ||
        Icons.info_outline_rounded ||
        Icons.new_releases => WindowsIcons.info,
        Icons.inventory_2 ||
        Icons.inventory_2_outlined ||
        Icons.inventory_2_rounded => WindowsIcons.package,
        Icons.leaderboard ||
        Icons.leaderboard_outlined ||
        Icons.leaderboard_rounded => WindowsIcons.area_chart,
        Icons.list ||
        Icons.list_rounded ||
        Icons.format_list_bulleted_rounded => WindowsIcons.list,
        Icons.menu || Icons.menu_rounded => WindowsIcons.global_nav_button,
        Icons.menu_book ||
        Icons.menu_book_outlined ||
        Icons.menu_book_rounded => WindowsIcons.reading_mode,
        Icons.more_vert ||
        Icons.more_vert_rounded ||
        Icons.more_horiz => WindowsIcons.more,
        Icons.chevron_right ||
        Icons.chevron_right_rounded => WindowsIcons.chevron_right,
        Icons.keyboard_arrow_down_rounded => WindowsIcons.chevron_down,
        Icons.keyboard_arrow_up_rounded => WindowsIcons.chevron_up,
        Icons.movie_outlined ||
        Icons.ondemand_video ||
        Icons.ondemand_video_rounded ||
        Icons.smart_display_outlined ||
        Icons.smart_display_rounded => WindowsIcons.video,
        Icons.music_note ||
        Icons.music_note_outlined ||
        Icons.music_note_rounded => WindowsIcons.music_note,
        Icons.open_in_new ||
        Icons.open_in_new_rounded => WindowsIcons.open_in_new_window,
        Icons.contrast ||
        Icons.contrast_rounded ||
        Icons.palette_outlined ||
        Icons.palette_rounded => WindowsIcons.contrast,
        Icons.pause ||
        Icons.pause_rounded ||
        Icons.pause_circle_outline => WindowsIcons.pause,
        Icons.person ||
        Icons.person_outline ||
        Icons.person_outline_rounded ||
        Icons.person_rounded => WindowsIcons.contact,
        Icons.photo_library_outlined => WindowsIcons.photo_collection,
        Icons.play_arrow ||
        Icons.play_arrow_outlined ||
        Icons.play_arrow_rounded ||
        Icons.play_circle_outline_rounded => WindowsIcons.play,
        Icons.refresh || Icons.refresh_rounded => WindowsIcons.refresh,
        Icons.save_alt => WindowsIcons.save,
        Icons.sd_storage_outlined => WindowsIcons.hard_drive,
        Icons.search ||
        Icons.search_outlined ||
        Icons.search_rounded => WindowsIcons.search,
        Icons.sell ||
        Icons.sell_outlined ||
        Icons.sell_rounded ||
        Icons.tag ||
        Icons.tag_rounded => WindowsIcons.tag,
        Icons.settings ||
        Icons.settings_outlined ||
        Icons.settings_rounded ||
        Icons.tune ||
        Icons.tune_rounded => WindowsIcons.settings,
        Icons.share || Icons.share_rounded => WindowsIcons.share,
        Icons.skip_next || Icons.skip_next_rounded => WindowsIcons.next,
        Icons.brightness_6 ||
        Icons.light_mode_rounded => WindowsIcons.brightness,
        Icons.speed_rounded => WindowsIcons.speed_high,
        Icons.volume_up || Icons.volume_up_rounded => WindowsIcons.volume3,
        Icons.volume_off || Icons.volume_off_rounded => WindowsIcons.mute,
        Icons.skip_previous ||
        Icons.skip_previous_rounded => WindowsIcons.previous,
        Icons.sort ||
        Icons.sort_rounded ||
        Icons.swap_vert ||
        Icons.swap_vert_rounded => WindowsIcons.sort,
        Icons.star ||
        Icons.star_outline ||
        Icons.star_outline_rounded ||
        Icons.star_rounded => WindowsIcons.favorite_star,
        Icons.subtitles ||
        Icons.subtitles_outlined ||
        Icons.subtitles_off_outlined => WindowsIcons.cc,
        Icons.format_size_rounded => WindowsIcons.font_size,
        Icons.unfold_more_rounded => WindowsIcons.scroll_up_down,
        Icons.sync || Icons.sync_rounded => WindowsIcons.sync,
        Icons.text_format => WindowsIcons.font,
        Icons.warning_amber ||
        Icons.warning_amber_rounded ||
        Icons.warning_rounded => WindowsIcons.warning,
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
