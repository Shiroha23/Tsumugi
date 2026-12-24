import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../shared/image/source_image.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/window_class.dart';
import '../../sources/model/app_structure.dart';
import 'material_source_app.dart';

class SourceAppBanner extends StatefulWidget {
  const SourceAppBanner({
    super.key,
    required this.sourceId,
    required this.items,
    required this.aspectRatio,
    required this.active,
    required this.onLink,
  });

  final String sourceId;
  final List<BannerItem> items;
  final double aspectRatio;
  final bool active;
  final ValueChanged<Link> onLink;

  @override
  State<SourceAppBanner> createState() => _SourceAppBannerState();
}

class _SourceAppBannerState extends State<SourceAppBanner> {
  final _pages = PageController();
  Timer? _timer;
  bool _dragging = false;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant SourceAppBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length != oldWidget.items.length) {
      _index = _index.clamp(0, widget.items.length - 1);
    }
    if (widget.active != oldWidget.active || widget.items != oldWidget.items) {
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (!widget.active || _dragging || widget.items.length < 2) return;
    _timer = Timer(const Duration(seconds: 5), () async {
      if (!_pages.hasClients) return;
      final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
      if (fluent && MediaQuery.disableAnimationsOf(context)) return;
      if (AppPlatformStyle.of(context) == AppPlatformStyle.material &&
          (MediaQuery.disableAnimationsOf(context) ||
              MediaQuery.accessibleNavigationOf(context))) {
        // 减弱动态效果或读屏时不自动翻页，设置改回后继续。
        _schedule();
        return;
      }
      await _pages.animateToPage(
        (_index + 1) % widget.items.length,
        duration: Duration(milliseconds: fluent ? 250 : 300),
        curve: Curves.easeInOut,
      );
      if (mounted && !_dragging) _schedule();
    });
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
            notification.dragDetails != null ||
        notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle) {
      _dragging = true;
      _timer?.cancel();
    } else if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      _schedule();
    }
    return false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// 安卓的横幅（android.md §5.7）：标题与页点叠在图片底部。
  Widget _material(BuildContext context) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final edge = compact ? 18.0 : 24.0;
    final many = widget.items.length > 1;
    final text = Theme.of(context).textTheme;
    // 页点最多占 16 + 11 × (n - 1)，标题在它左侧换行或省略。
    final dots = many ? 16 + 11.0 * (widget.items.length - 1) + 16 : 0.0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: materialSourceGutter(context)),
      child: _BannerFrame(
        aspectRatio: widget.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: PageView.builder(
                controller: _pages,
                physics: many ? null : const NeverScrollableScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (index) => setState(() => _index = index),
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final link = item.link;
                  final title = item.title ?? '';
                  final subtitle = item.subtitle ?? '';
                  final captioned = title.isNotEmpty || subtitle.isNotEmpty;
                  return Semantics(
                    button: link != null,
                    label: link != null && !captioned ? '打开横幅内容' : null,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CoverImage(
                          sourceId: widget.sourceId,
                          url: item.image,
                          headers: item.imageHeaders,
                          expand: true,
                          alwaysFill: true,
                          borderRadius: BorderRadius.zero,
                          // 描边是直角的，会被外框的圆角裁断；画板没有描边。
                          outlined: false,
                        ),
                        if (captioned || many)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              height: compact ? 90 : 100,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0),
                                    Colors.black.withValues(alpha: 0.6),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (captioned)
                          PositionedDirectional(
                            start: edge,
                            end: edge + dots,
                            top: 16,
                            bottom: compact ? 16 : 20,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (title.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleMedium?.copyWith(
                                        fontSize: compact ? 18 : 22,
                                        height: 1.3,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                if (subtitle.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodyMedium?.copyWith(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        // 盖在图片上，按下与聚焦的状态层才看得见。
                        if (link != null)
                          Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              onTap: () => widget.onLink(link),
                              focusColor: Colors.white.withValues(alpha: 0.24),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (many)
              PositionedDirectional(
                end: edge,
                bottom: compact ? 20 : 28,
                child: IgnorePointer(
                  child: Row(
                    key: const ValueKey('source-app-banner-indicators'),
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            color: Colors.white.withValues(
                              alpha: i == _index ? 1 : 0.5,
                            ),
                          ),
                          child: SizedBox(
                            width: i == _index ? 16 : 6,
                            height: 6,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context);
    }
    final theme = Theme.of(context);
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent
        ? f.FluentTheme.of(context)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          // 宽屏上按宽度铺满会占满整屏：高度不超过 _maxHeight，居中显示。
          _BannerFrame(
            aspectRatio: widget.aspectRatio,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: PageView.builder(
                controller: _pages,
                physics: widget.items.length == 1
                    ? const NeverScrollableScrollPhysics()
                    : null,
                itemCount: widget.items.length,
                onPageChanged: (index) => setState(() => _index = index),
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final link = item.link;
                  return Semantics(
                    button: link != null,
                    label:
                        link != null &&
                            (item.title?.isNotEmpty != true) &&
                            (item.subtitle?.isNotEmpty != true)
                        ? '打开横幅内容'
                        : null,
                    child: InkWell(
                      onTap: link == null ? null : () => widget.onLink(link),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CoverImage(
                            sourceId: widget.sourceId,
                            url: item.image,
                            headers: item.imageHeaders,
                            expand: true,
                            alwaysFill: true,
                          ),
                          if (item.title != null || item.subtitle != null)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: SizedBox(
                                width: double.infinity,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    // 叠在图片上，与主题无关：深色遮罩 + 白字。
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        (fluent
                                                    ?.resources
                                                    .smokeFillColorDefault ??
                                                Colors.black)
                                            .withValues(alpha: 0.72),
                                      ],
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      24,
                                      16,
                                      12,
                                    ),
                                    child: DefaultTextStyle(
                                      style: theme.textTheme.bodyMedium!
                                          .copyWith(color: Colors.white),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (item.title case final title?)
                                            Flexible(
                                              child: Text(
                                                title,
                                                style: fluent
                                                    ?.typography
                                                    .subtitle
                                                    ?.copyWith(
                                                      color: fluent
                                                          .resources
                                                          .textOnAccentFillColorSelectedText,
                                                    ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          if (item.subtitle
                                              case final subtitle?)
                                            Flexible(
                                              child: Text(
                                                subtitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          if (widget.items.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                key: const ValueKey('source-app-banner-indicators'),
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  for (var i = 0; i < widget.items.length; i++)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                      ),
                      child: const SizedBox.square(dimension: 6),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

const _maxHeight = 360.0;

class SourceAppBannerSkeleton extends StatelessWidget {
  const SourceAppBannerSkeleton({super.key, required this.aspectRatio});

  final double aspectRatio;

  @override
  Widget build(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.material
      ? Padding(
          padding: EdgeInsets.symmetric(
            horizontal: materialSourceGutter(context),
          ),
          child: _BannerFrame(
            aspectRatio: aspectRatio,
            child: const SkeletonBox(radius: 28),
          ),
        )
      : Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(
            child: _BannerFrame(
              aspectRatio: aspectRatio,
              child: SkeletonBox(
                radius: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
                    ? 8
                    : 6,
              ),
            ),
          ),
        );
}

class _BannerFrame extends StatelessWidget {
  const _BannerFrame({required this.aspectRatio, required this.child});

  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return SizedBox(
        width: double.infinity,
        height: WindowClass.of(context) == WindowClass.compact ? 180 : 220,
        child: AppFocusRing(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: child,
          ),
        ),
      );
    }
    final frame = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: child,
    );
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return SizedBox(width: double.infinity, height: 220, child: frame);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _maxHeight * aspectRatio),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: child),
      ),
    );
  }
}
