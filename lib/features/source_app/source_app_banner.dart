import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../shared/image/source_image.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/app_structure.dart';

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

  @override
  Widget build(BuildContext context) {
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
  Widget build(BuildContext context) => Padding(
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
