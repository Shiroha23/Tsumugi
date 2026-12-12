import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_platform_style.dart';

/// Resolves a Material glyph for the current platform style.
IconData adaptiveIcon(BuildContext context, IconData icon) =>
    AppPlatformStyle.of(context).isCupertino
    ? _cupertinoIcons[icon] ?? icon
    : icon;

class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });

  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    return Icon(
      icon == null ? null : adaptiveIcon(context, icon),
      size: size,
      color: color,
      semanticLabel: semanticLabel,
    );
  }
}

/// Adapts an explicit back glyph while preserving the Material platform default.
class AppBackButtonIcon extends StatelessWidget {
  const AppBackButtonIcon({super.key});

  @override
  Widget build(BuildContext context) => AppPlatformStyle.of(context).isCupertino
      ? const AppIcon(Icons.arrow_back)
      : const BackButtonIcon();
}

/// Supplies the Cupertino glyph for a Material app bar's implied route action.
Widget? appBarBackButton(BuildContext context) {
  if (!AppPlatformStyle.of(context).isCupertino) return null;
  final route = ModalRoute.of(context);
  if (route == null || !route.impliesAppBarDismissal) return null;
  final localizations = MaterialLocalizations.of(context);
  final close = route is PageRoute<dynamic> && route.fullscreenDialog;
  return IconButton(
    icon: AppIcon(close ? Icons.close : Icons.arrow_back),
    tooltip: close
        ? localizations.closeButtonTooltip
        : localizations.backButtonTooltip,
    onPressed: () => Navigator.maybePop(context),
  );
}

/// Uses the expansion tile's controller to keep the Cupertino chevron in sync.
Widget? appExpansionIcon(BuildContext context) =>
    AppPlatformStyle.of(context).isCupertino ? const _ExpansionIcon() : null;

class _ExpansionIcon extends StatelessWidget {
  const _ExpansionIcon();

  @override
  Widget build(BuildContext context) {
    final controller = ExpansibleController.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) => AnimatedRotation(
        turns: controller.isExpanded ? 0.5 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeIn,
        child: child,
      ),
      child: const AppIcon(Icons.expand_more),
    );
  }
}

final _cupertinoIcons = <IconData, IconData>{
  Icons.add: CupertinoIcons.add,
  Icons.add_circle: CupertinoIcons.add_circled_solid,
  Icons.apps: CupertinoIcons.square_grid_2x2_fill,
  Icons.apps_outlined: CupertinoIcons.square_grid_2x2,
  Icons.arrow_back: CupertinoIcons.chevron_back,
  Icons.arrow_drop_down: CupertinoIcons.chevron_down,
  Icons.arrow_forward: CupertinoIcons.arrow_right,
  Icons.article_outlined: CupertinoIcons.doc_text,
  Icons.block: CupertinoIcons.nosign,
  Icons.bookmark: CupertinoIcons.bookmark_fill,
  Icons.bookmark_add_outlined: CupertinoIcons.bookmark,
  Icons.broken_image_outlined: CupertinoIcons.exclamationmark_square,
  Icons.category_outlined: CupertinoIcons.square_grid_2x2,
  Icons.check: CupertinoIcons.check_mark,
  Icons.close: CupertinoIcons.xmark,
  Icons.code: CupertinoIcons.chevron_left_slash_chevron_right,
  Icons.collections_bookmark: CupertinoIcons.book_fill,
  Icons.collections_bookmark_outlined: CupertinoIcons.book,
  Icons.content_paste: CupertinoIcons.doc_on_clipboard,
  Icons.cookie_outlined: CupertinoIcons.circle_grid_hex,
  Icons.copy: CupertinoIcons.doc_on_doc,
  Icons.delete: CupertinoIcons.trash_fill,
  Icons.delete_outline: CupertinoIcons.trash,
  Icons.delete_sweep_outlined: CupertinoIcons.trash,
  Icons.description_outlined: CupertinoIcons.doc,
  Icons.download: CupertinoIcons.arrow_down_square_fill,
  Icons.download_done: CupertinoIcons.checkmark_circle,
  Icons.download_outlined: CupertinoIcons.arrow_down_square,
  Icons.downloading: CupertinoIcons.arrow_down_circle,
  Icons.drag_handle: CupertinoIcons.line_horizontal_3,
  Icons.edit: CupertinoIcons.pencil,
  Icons.edit_outlined: CupertinoIcons.pencil_outline,
  Icons.error_outline: CupertinoIcons.exclamationmark_circle,
  Icons.expand_more: CupertinoIcons.chevron_down,
  Icons.extension: CupertinoIcons.cube_fill,
  Icons.extension_off_outlined: CupertinoIcons.cube_box,
  Icons.extension_outlined: CupertinoIcons.cube,
  Icons.file_download_outlined: CupertinoIcons.arrow_down_doc,
  Icons.file_open_outlined: CupertinoIcons.doc_text_search,
  Icons.filter_list_off: CupertinoIcons.line_horizontal_3_decrease_circle,
  Icons.fullscreen: CupertinoIcons.arrow_up_left_arrow_down_right,
  Icons.fullscreen_exit: CupertinoIcons.arrow_down_right_arrow_up_left,
  Icons.gpp_maybe_outlined: CupertinoIcons.exclamationmark_shield,
  Icons.history: CupertinoIcons.clock,
  Icons.home_outlined: CupertinoIcons.house,
  Icons.image_outlined: CupertinoIcons.photo,
  Icons.inbox_outlined: CupertinoIcons.tray,
  Icons.info_outline: CupertinoIcons.info_circle,
  Icons.inventory_2_outlined: CupertinoIcons.archivebox,
  Icons.leaderboard_outlined: CupertinoIcons.chart_bar,
  Icons.list: CupertinoIcons.list_bullet,
  Icons.login: CupertinoIcons.arrow_right_to_line,
  Icons.menu_book: CupertinoIcons.book_fill,
  Icons.menu_book_outlined: CupertinoIcons.book,
  Icons.more_horiz: CupertinoIcons.ellipsis,
  Icons.more_vert: CupertinoIcons.ellipsis,
  Icons.movie_outlined: CupertinoIcons.film,
  Icons.music_note_outlined: CupertinoIcons.music_note,
  Icons.new_releases: CupertinoIcons.exclamationmark_circle_fill,
  Icons.ondemand_video: CupertinoIcons.tv,
  Icons.open_in_new: CupertinoIcons.arrow_up_right_square,
  Icons.share_outlined: CupertinoIcons.share,
  Icons.palette_outlined: CupertinoIcons.paintbrush,
  Icons.pause: CupertinoIcons.pause,
  Icons.pause_circle_outline: CupertinoIcons.pause_circle,
  Icons.person: CupertinoIcons.person_fill,
  Icons.person_outline: CupertinoIcons.person,
  Icons.photo_library_outlined: CupertinoIcons.photo_on_rectangle,
  Icons.play_arrow: CupertinoIcons.play_fill,
  Icons.public: CupertinoIcons.globe,
  Icons.refresh: CupertinoIcons.refresh,
  Icons.save_alt: CupertinoIcons.tray_arrow_down,
  Icons.sd_storage_outlined: CupertinoIcons.floppy_disk,
  Icons.search: CupertinoIcons.search,
  Icons.search_outlined: CupertinoIcons.search,
  Icons.sell_outlined: CupertinoIcons.tag,
  Icons.settings: CupertinoIcons.gear_alt_fill,
  Icons.settings_outlined: CupertinoIcons.gear_alt,
  Icons.skip_next: CupertinoIcons.forward_end_fill,
  Icons.skip_previous: CupertinoIcons.backward_end_fill,
  Icons.smart_display_outlined: CupertinoIcons.play_rectangle,
  Icons.sort: CupertinoIcons.sort_down,
  Icons.star_outline: CupertinoIcons.star,
  Icons.subtitles: CupertinoIcons.captions_bubble_fill,
  Icons.subtitles_off_outlined: CupertinoIcons.captions_bubble,
  Icons.swap_vert: CupertinoIcons.arrow_up_arrow_down,
  Icons.sync: CupertinoIcons.arrow_2_circlepath,
  Icons.system_update_alt: CupertinoIcons.arrow_down_to_line,
  Icons.text_format: CupertinoIcons.textformat,
  Icons.tune: CupertinoIcons.slider_horizontal_3,
  Icons.update: CupertinoIcons.arrow_clockwise_circle,
  Icons.verified_user_outlined: CupertinoIcons.checkmark_shield,
  Icons.warning_amber: CupertinoIcons.exclamationmark_triangle,
};
