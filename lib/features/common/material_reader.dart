import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../sources/model/common.dart';
import '../../l10n/l10n.dart';

// 安卓漫画与小说阅读器共用的部分（docs/design/android.md §5.10，画板 A1-22 至 A1-24）。

/// 阅读器的骨架：正文铺满，控件显示时上下各一条。
///
/// 控件条用应用主题；正文画在黑底或纸张上，按 [pageTheme] 配色。
class MaterialReaderFrame extends StatelessWidget {
  const MaterialReaderFrame({
    super.key,
    required this.background,
    required this.pageTheme,
    required this.focusNode,
    required this.onKeyEvent,
    required this.body,
    required this.showControls,
    required this.title,
    required this.subtitle,
    required this.onContents,
    required this.onSettings,
    required this.controls,
    this.badge,
  });

  final Color background;
  final ThemeData pageTheme;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final Widget body;
  final bool showControls;
  final String title;
  final String subtitle;
  final VoidCallback onContents;
  final VoidCallback onSettings;
  final Widget controls;

  /// 控件隐藏时右下角的页码。
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    // 状态栏图标的深浅跟着它下面的颜色走。
    final brightness = showControls
        ? Theme.of(context).brightness
        : pageTheme.brightness;
    final icons = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: brightness,
        statusBarIconBrightness: icons,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: background,
        body: Focus(
          focusNode: focusNode,
          autofocus: true,
          onKeyEvent: onKeyEvent,
          child: Stack(
            children: [
              Positioned.fill(
                child: Theme(data: pageTheme, child: body),
              ),
              if (badge case final badge?)
                Positioned(
                  // 换章时页码会消失再出现；没有 key 时顶栏会接手它的淡出动画。
                  key: const ValueKey('reader-badge'),
                  right: 12,
                  bottom: 8,
                  child: AppFade(
                    visible: !showControls,
                    removeHidden: true,
                    child: SafeArea(child: badge),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: AppFade(
                  visible: showControls,
                  removeHidden: true,
                  child: _TopBar(
                    title: title,
                    subtitle: subtitle,
                    onContents: onContents,
                    onSettings: onSettings,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AppFade(
                  visible: showControls,
                  removeHidden: true,
                  child: controls,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.onContents,
    required this.onSettings,
  });

  final String title;
  final String subtitle;
  final VoidCallback onContents;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget button(String label, IconData icon, VoidCallback onPressed) =>
        AppIconButton(label: label, icon: Icon(icon), onPressed: onPressed);
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButtonTheme(
                  data: IconButtonThemeData(
                    style: IconButton.styleFrom(
                      foregroundColor: scheme.onSurface,
                    ),
                  ),
                  child: button(
                    context.l10n.back,
                    Icons.arrow_back_rounded,
                    () => Navigator.of(context).maybePop(),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(child: AppPageTitle(title, subtitle)),
                button(
                  context.l10n.contents,
                  Icons.format_list_bulleted_rounded,
                  onContents,
                ),
                button(context.l10n.readingSettings, Icons.tune, onSettings),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部控件条：上一章、滑块与正下方的页码、下一章。拖动时只更新页码，松手后才跳转。
class ReaderControlBar extends StatefulWidget {
  const ReaderControlBar({
    super.key,
    required this.value,
    required this.max,
    this.divisions,
    this.rtl = false,
    required this.sliderLabel,
    required this.caption,
    required this.captionOf,
    required this.onSeek,
    required this.onPrevious,
    required this.onNext,
  });

  final double value;

  /// 不大于 0 时没有可拖的范围，只显示页码。
  final double max;
  final int? divisions;
  final bool rtl;
  final String sliderLabel;

  /// 当前位置的文字。
  final String caption;

  /// 拖到某处时的文字，读屏调整滑块时也用它。
  final String Function(double) captionOf;
  final ValueChanged<double> onSeek;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  State<ReaderControlBar> createState() => _ReaderControlBarState();
}

class _ReaderControlBarState extends State<ReaderControlBar> {
  double? _dragging;

  // 手柄高 44，在高 48 的触控区里居中，文字紧接手柄下沿。
  static const _handleInset = 2.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dragging = _dragging;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8 - _handleInset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              AppIconButton(
                label: context.l10n.previousChapter,
                icon: const Icon(Icons.skip_previous),
                variant: AppIconButtonVariant.tonalLarge,
                onPressed: widget.onPrevious,
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: kMinInteractiveDimension,
                      child: widget.max > 0 ? _slider() : null,
                    ),
                    Transform.translate(
                      offset: const Offset(0, -_handleInset),
                      child: Text(
                        dragging == null
                            ? widget.caption
                            : widget.captionOf(dragging),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: theme.textTheme.bodySmall!.copyWith(
                          height: 14 / 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AppIconButton(
                label: context.l10n.nextChapter,
                icon: const Icon(Icons.skip_next),
                variant: AppIconButtonVariant.tonalLarge,
                onPressed: widget.onNext,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider() => Directionality(
    textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
    child: AppSlider(
      semanticLabel: widget.sliderLabel,
      value: (_dragging ?? widget.value).clamp(0.0, widget.max),
      max: widget.max,
      divisions: widget.divisions,
      semanticFormatterCallback: widget.captionOf,
      onChanged: (v) => setState(() => _dragging = v),
      onChangeEnd: (v) {
        setState(() => _dragging = null);
        widget.onSeek(v);
      },
    ),
  );
}

/// 阅读器底部面板的标题，22。
class ReaderSheetTitle extends StatelessWidget {
  const ReaderSheetTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

/// 目录列表，打开时滚到当前章节附近。
class ReaderContentsList extends StatefulWidget {
  const ReaderContentsList({
    super.key,
    required this.chapters,
    required this.current,
    required this.onPick,
  });

  final List<Unit> chapters;
  final int current;
  final ValueChanged<Unit> onPick;

  @override
  State<ReaderContentsList> createState() => _ReaderContentsListState();
}

class _ReaderContentsListState extends State<ReaderContentsList> {
  ScrollController? _controller;
  double _extent = 56;

  double get _height => MediaQuery.sizeOf(context).height * 0.7;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 一行文字的高度加上下各 8。
    _extent = math.max(
      56,
      MediaQuery.textScalerOf(context).scale(16) * 1.5 + 16,
    );
    final padding = MediaQuery.paddingOf(context).bottom;
    final end = widget.chapters.length * _extent + padding - _height;
    _controller ??= ScrollController(
      initialScrollOffset: (math.max(0, widget.current - 3) * _extent).clamp(
        0,
        math.max(0, end),
      ),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height,
    child: ListView.builder(
      controller: _controller,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      itemExtent: _extent,
      itemCount: widget.chapters.length,
      itemBuilder: (context, i) {
        final unit = widget.chapters[i];
        final current = i == widget.current;
        return AppListTile(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          minTileHeight: _extent,
          selected: current,
          selectedColor: Theme.of(context).colorScheme.primary,
          title: Text(unit.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: current
              ? Icon(Icons.bookmark, semanticLabel: context.l10n.currentChapter)
              : null,
          onTap: () => widget.onPick(unit),
        );
      },
    ),
  );
}
