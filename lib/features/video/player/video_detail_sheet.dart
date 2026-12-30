import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/cupertino_motion.dart';
import '../../../shared/ui/platform_style.dart';

/// 视频页的详情面板，没有遮罩。安卓铺满 [child] 所在的区域；iOS 是四周留 8 的浮动卡片。
/// 手机从底部升起，平板横屏的右栏从右边滑入。
///
/// 安卓的动画同底部面板（android.md §4.5），iOS 同应用自己升起的页面（ios.md §7）。
/// 「减弱动态效果」下安卓直接出现，iOS 淡入淡出。
class VideoDetailSheet extends StatefulWidget {
  const VideoDetailSheet({
    super.key,
    required this.open,
    this.fromRight = false,
    required this.sheet,
    required this.child,
  });

  final bool open;
  final bool fromRight;
  final WidgetBuilder sheet;

  /// 面板盖住的内容；打开时不接收触摸与焦点，读屏也读不到。
  final Widget child;

  @override
  State<VideoDetailSheet> createState() => _VideoDetailSheetState();
}

class _VideoDetailSheetState extends State<VideoDetailSheet>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
    // 「减弱动态效果」下的淡入淡出由这里决定时长，不再让框架缩短。
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didUpdateWidget(VideoDetailSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) _animate();
  }

  void _animate() {
    final target = widget.open ? 1.0 : 0.0;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (material) {
        _controller.value = target;
      } else {
        _controller.animateTo(target, duration: CupertinoMotion.fade);
      }
      return;
    }
    _controller.animateWith(
      material
          ? SpringSimulation(
              widget.open
                  ? Springs.expressiveDefaultSpatial
                  : Springs.expressiveFastEffects,
              _controller.value,
              target,
              _controller.velocity,
              snapToEnd: true,
            )
          : CupertinoMotion.modal.simulation(
              from: _controller.value,
              to: target,
              velocity: _controller.velocity,
            ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade =
        MediaQuery.disableAnimationsOf(context) &&
        AppPlatformStyle.of(context) != AppPlatformStyle.material;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: widget.open,
            child: ExcludeSemantics(
              excluding: widget.open,
              child: widget.child,
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = _controller.value;
              if (t == 0 && !widget.open) return const SizedBox.shrink();
              final sheet = IgnorePointer(ignoring: !widget.open, child: child);
              return fade
                  ? Opacity(opacity: t, child: sheet)
                  : FractionalTranslation(
                      translation: widget.fromRight
                          ? Offset(1 - t, 0)
                          : Offset(0, 1 - t),
                      child: sheet,
                    );
            },
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: context.l10n.details,
              child: AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
                  ? Padding(
                      key: const ValueKey('video-detail-sheet'),
                      padding: const EdgeInsets.only(top: 8),
                      child: CupertinoFloatingCard(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        child: Builder(builder: widget.sheet),
                      ),
                    )
                  : Material(
                      key: const ValueKey('video-detail-sheet'),
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: Builder(builder: widget.sheet),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
