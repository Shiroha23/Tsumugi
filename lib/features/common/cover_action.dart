import 'package:flutter/services.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/model/cover_shape.dart';
import '../../sources/registry/providers.dart';
import 'source_session.dart';
import '../../shared/appearance/app_locale.dart';
import '../../l10n/l10n.dart';

String watchCoverSourceName(WidgetRef ref, String sourceId) =>
    ref.watch(
      installedSourcesProvider().select(
        (sources) => sources.value
            ?.where((source) => source.id == sourceId)
            .firstOrNull
            ?.name,
      ),
    ) ??
    ref.watch(l10nProvider).unknownSource;

/// 源在清单里声明的封面比例；源不存在或没有声明时为竖版。
CoverShape watchCoverShape(WidgetRef ref, String sourceId) =>
    ref.watch(
      installedSourcesProvider().select(
        (sources) => findInstalledSource(
          sources.value ?? const [],
          sourceId,
        )?.manifest?.coverShape,
      ),
    ) ??
    CoverShape.portrait;

class CoverAction extends StatelessWidget {
  const CoverAction({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.actions,
    this.borderRadius,
    this.fluentCard = false,
    this.sheet,
    this.preview,
    this.previewShape = CoverShape.portrait,
  });

  final String label;
  final VoidCallback onTap;
  final List<AppDialogAction<VoidCallback>>? actions;
  final Widget child;
  final BorderRadius? borderRadius;
  final bool fluentCard;

  /// 安卓长按面板头部的作品信息；没有时标题用 [label]。
  final ({String title, String? subtitle, Widget? cover})? sheet;

  /// iOS 长按时放大显示的封面，缺省为 [child] 本身（ios.md §4.7）。
  final Widget? preview;
  final CoverShape previewShape;

  @override
  Widget build(BuildContext context) {
    final corners =
        borderRadius ?? BorderRadius.circular(AppTokens.coverRadius(context));
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final actions =
        this.actions ??
        [
          AppDialogAction(
            label: context.l10n.open,
            icon: Icons.open_in_new,
            onPressed: () => onTap,
          ),
        ];
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: material ? sheet?.title ?? label : label,
      subtitle: sheet?.subtitle,
      leading: sheet?.cover,
      position: position,
      actions: actions,
    );

    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return Semantics(
        container: true,
        label: label,
        button: true,
        onTap: onTap,
        onLongPress: () {
          final box = context.findRenderObject()! as RenderBox;
          showActions(box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: ExcludeSemantics(
          child: AppActionRegion(
            borderRadius: corners,
            onContextMenu: showActions,
            hoverOverlay: AppColors.of(context).text.withValues(alpha: 0.08),
            child: AppFocusRing(
              shape: RoundedRectangleBorder(borderRadius: corners),
              child: CupertinoPreviewMenu(
                actions: actions,
                borderRadius: corners,
                preview: preview,
                previewSize: switch (previewShape) {
                  CoverShape.portrait => const Size(176, 235),
                  CoverShape.square => const Size.square(176),
                  CoverShape.landscape => const Size(235, 132),
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: corners,
                    hoverColor: Colors.transparent,
                    onTap: onTap,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    void handleLongPress() {
      final platform = Theme.of(context).platform;
      if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent &&
          (platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS)) {
        HapticFeedback.mediumImpact();
      }
      showActions();
    }

    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final resources = fluent ? f.FluentTheme.maybeOf(context)?.resources : null;
    return Semantics(
      container: true,
      label: label,
      button: true,
      onTap: onTap,
      onLongPress: handleLongPress,
      child: AppActionRegion(
        borderRadius: corners,
        onContextMenu: showActions,
        hoverOverlay: resources == null
            ? AppColors.of(context).text.withValues(alpha: 0.08)
            : fluentCard
            ? null
            : resources.subtleFillColorSecondary,
        child: AppFocusRing(
          shape: RoundedRectangleBorder(borderRadius: corners),
          child: InkWell(
            excludeFromSemantics: true,
            enableFeedback: false,
            borderRadius: corners,
            hoverColor: Colors.transparent,
            onTap: onTap,
            onLongPress: handleLongPress,
            child: child,
          ),
        ),
      ),
    );
  }
}
