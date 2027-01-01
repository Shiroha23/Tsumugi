import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/image/source_image.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/model/cover_shape.dart';
import '../../common/detail/detail_cover_size.dart';
import '../../common/detail/detail_parts.dart';
import 'video_page_data.dart';
import 'video_player_layout.dart' show videoFluentMargin;

// 视频页的作品信息（android.md §5.9、ios.md §5.20、windows.md §5.9 的「合并后的视频页」）。

bool _isMaterial(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.material;

/// 手机详情里的封面：竖版格子 96×128；横版图片仍为横版，宽 160，
/// 最多占 [available] 的一半，高度随图片比例。
Size _phoneCoverSize(
  double? aspectRatio,
  CoverShape declared,
  double available,
) {
  final ratio = aspectRatio ?? declared.aspectRatio;
  if (coverShapeForAspectRatio(ratio) != CoverShape.landscape) {
    return const Size(96, 128);
  }
  final width = math.min(160.0, available * .5);
  return Size(width, (width / math.min(ratio, 2.4)).roundToDouble());
}

/// 手机与平板右栏的作品名、收藏与下载；[onDetails] 非空时点作品名或下面一行打开详情面板。
class VideoWorkRow extends StatelessWidget {
  const VideoWorkRow({
    super.key,
    required this.data,
    required this.onDetails,
    this.narrow = false,
  });

  final VideoPageData data;

  /// 平板的右栏较窄，「作者 · 源名 · 状态」移到按钮下面，占满一行。
  final bool narrow;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final material = _isMaterial(context);
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final titleStyle = material
        ? theme.textTheme.headlineSmall!.copyWith(height: 30 / 24)
        : AppTypography.of(context).pageTitle;
    final metaStyle = material
        ? theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          )
        : AppTypography.of(context).body.copyWith(color: colors.textSecondary);
    final loading = data.detail == null;
    final title = data.title == null
        ? DefaultTextStyle.merge(
            style: titleStyle,
            child: const SkeletonLine(width: 144),
          )
        : TruncationTooltip(
            message: data.title!,
            child: Text(
              data.title!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: titleStyle,
            ),
          );
    final details = onDetails;
    final Widget meta = loading
        ? DefaultTextStyle.merge(
            style: metaStyle,
            child: const SkeletonLine(width: 180),
          )
        : details == null
        ? _MetaLine(data: data, style: metaStyle)
        : Row(
            spacing: 8,
            children: [
              if (_metaParts(data, context.l10n) case final parts
                  when parts.isNotEmpty)
                Flexible(
                  child: Text(
                    parts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle,
                  ),
                ),
              Text(
                '${context.l10n.details} ›',
                semanticsLabel: context.l10n.details,
                maxLines: 1,
                style: material
                    ? theme.textTheme.labelLarge!.copyWith(
                        color: theme.colorScheme.primary,
                      )
                    : metaStyle.copyWith(color: colors.accent),
              ),
            ],
          );
    final spacing = material ? 4.0 : 2.0;
    Widget text = narrow
        ? meta
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: spacing,
            children: [title, meta],
          );
    if (details != null && !loading) {
      text = MergeSemantics(
        child: Semantics(
          button: true,
          child: material
              ? AppFocusRing(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: details,
                    child: text,
                  ),
                )
              : CupertinoTapArea(onTap: details, child: text),
        ),
      );
    }
    final row = Row(
      children: [
        Expanded(
          child: !narrow
              ? text
              : GestureDetector(
                  // 读屏与键盘用下面那一行。
                  excludeFromSemantics: true,
                  onTap: loading ? null : details,
                  child: title,
                ),
        ),
        SizedBox(width: material ? 8 : 12),
        if (loading)
          for (var i = 0; i < 2; i++)
            Padding(
              padding: EdgeInsets.only(
                left: material ? 4 : (i == 0 ? 0 : 8),
                right: material ? 4 : 0,
              ),
              child: SkeletonBox(
                width: material ? 40 : 44,
                height: material ? 40 : 44,
                radius: 22,
              ),
            )
        else if (material)
          for (final action in _actionsOf(data, context.l10n))
            AppIconButton(
              variant: AppIconButtonVariant.tonal,
              label: action.label,
              icon: Icon(action.icon),
              onPressed: action.onPressed,
            )
        else
          Row(
            spacing: 8,
            children: [
              for (final action in _actionsOf(data, context.l10n))
                CupertinoRoundButton(
                  diameter: 44,
                  iconSize: 20,
                  label: action.label,
                  icon: action.icon,
                  onPressed: action.onPressed,
                ),
            ],
          ),
      ],
    );
    return Padding(
      // 安卓按钮的触控区四边各比外观多 4。
      padding: material
          ? const EdgeInsets.fromLTRB(16, 16, 12, 8)
          : const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: !narrow
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                SizedBox(height: spacing),
                Padding(
                  padding: EdgeInsets.only(right: material ? 4 : 0),
                  child: text,
                ),
              ],
            ),
    );
  }
}

List<({String label, String text, IconData icon, VoidCallback? onPressed})>
_actionsOf(VideoPageData data, AppLocalizations l10n) => [
  (
    label: data.inLibrary ? l10n.removeFromLibrary : l10n.addToLibrary,
    text: data.inLibrary ? l10n.inLibrary : l10n.addToLibrary,
    icon: data.inLibrary
        ? Icons.bookmark_rounded
        : Icons.bookmark_border_rounded,
    onPressed: data.onLibrary,
  ),
  (
    label: l10n.download,
    text: l10n.download,
    icon: Icons.download_outlined,
    onPressed: data.onDownload,
  ),
];

List<String> _metaParts(VideoPageData data, AppLocalizations l10n) => [
  ?data.author,
  ?data.sourceName,
  ?seriesStatusLabel(data.detail!.status, l10n),
];

/// 「作者 · 源名 · 状态」，源名可点。
class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.data, required this.style});

  final VideoPageData data;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final parts = [
      if (data.author case final author?) Text(author, style: style),
      if (data.sourceName case final name?)
        _SourceLink(name: name, style: style, onTap: data.onSource),
      if (seriesStatusLabel(data.detail!.status, context.l10n)
          case final status?)
        Text(status, style: style),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, part) in parts.indexed) ...[
          if (i > 0) ExcludeSemantics(child: Text(' · ', style: style)),
          part,
        ],
      ],
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({
    required this.name,
    required this.style,
    required this.onTap,
    this.chevron = false,
  });

  final String name;
  final TextStyle style;
  final VoidCallback? onTap;

  /// iOS 单独成行时后面加「›」；安卓总是有。
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    if (onTap == null) return Text(name, style: style);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final theme = f.FluentTheme.of(context);
      final accent = theme.accentColor.defaultBrushFor(theme.brightness);
      return Semantics(
        link: true,
        child: f.HoverButton(
          cursor: SystemMouseCursors.click,
          onPressed: onTap,
          builder: (context, states) => f.FocusBorder(
            focused: states.isFocused,
            child: Text(
              name,
              style: style.copyWith(
                color: accent.withValues(alpha: states.isHovered ? .9 : 1),
              ),
            ),
          ),
        ),
      );
    }
    return DefaultTextStyle.merge(
      style: style.copyWith(color: AppColors.of(context).accent),
      child: AppTextLink(
        _isMaterial(context) || chevron ? '$name ›' : name,
        semanticLabel: name,
        onTap: onTap,
      ),
    );
  }
}

class _Tags extends StatelessWidget {
  const _Tags(this.tags);

  final List<String> tags;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final tag in tags)
        AppChip(
          label: Text(
            tag,
            style: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
                ? f.FluentTheme.of(context).typography.caption
                : null,
          ),
        ),
    ],
  );
}

List<Widget> _tagsAndLinks(VideoPageData data) => [
  if (data.detail!.tags.isNotEmpty) _Tags(data.detail!.tags),
  if (data.detail!.links.isNotEmpty)
    DetailLinks(
      sourceId: data.sourceId,
      detail: data.detail!,
      padding: EdgeInsets.zero,
      onOpen: data.onLeave,
    ),
];

double _coverRadius(BuildContext context) =>
    switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.fluent => 8,
      AppPlatformStyle.material => 12,
      AppPlatformStyle.cupertino => 10,
    };

class _Cover extends StatelessWidget {
  const _Cover(this.data, {required this.sizeOf});

  final VideoPageData data;

  final Size Function(double? aspectRatio) sizeOf;

  @override
  Widget build(BuildContext context) => CoverImage(
    sourceId: data.sourceId,
    url: data.cover,
    headers: data.coverHeaders,
    sizeOf: sizeOf,
    borderRadius: BorderRadius.circular(_coverRadius(context)),
  );
}

TextStyle _descriptionStyle(BuildContext context) {
  final theme = Theme.of(context);
  if (_isMaterial(context)) {
    return theme.textTheme.bodyMedium!.copyWith(
      height: 21 / 14,
      color: theme.colorScheme.onSurfaceVariant,
    );
  }
  return AppTypography.of(context).body.copyWith(
    height: 22 / 15,
    color: AppColors.of(context).textSecondary.withValues(alpha: 1),
  );
}

/// 手机详情里，封面在左、[child] 在右。
class _BesidePhoneCover extends StatelessWidget {
  const _BesidePhoneCover({required this.data, required this.child});

  final VideoPageData data;
  final Widget? child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        if (data.cover != null)
          _Cover(
            data,
            sizeOf: (ratio) =>
                _phoneCoverSize(ratio, data.coverShape, constraints.maxWidth),
          ),
        if (child case final child?) Expanded(child: child),
      ],
    ),
  );
}

/// 手机、只有一集时直接显示的详情：封面在左、简介在右，下面是标签与链接。
class VideoInlineDetail extends StatelessWidget {
  const VideoInlineDetail({super.key, required this.data});

  final VideoPageData data;

  @override
  Widget build(BuildContext context) {
    final description = data.description;
    final text = description == null
        ? null
        : Text(description, style: _descriptionStyle(context));
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: _isMaterial(context) ? 12 : 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          if (data.cover != null)
            _BesidePhoneCover(data: data, child: text)
          else
            ?text,
          ..._tagsAndLinks(data),
        ],
      ),
    );
  }
}

/// 手机详情面板的内容：标题行与可滚动的详情。
class VideoDetailContent extends StatelessWidget {
  const VideoDetailContent({
    super.key,
    required this.data,
    required this.onClose,
  });

  final VideoPageData data;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final material = _isMaterial(context);
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final type = AppTypography.of(context);
    final fact = material
        ? theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          )
        : type.body.copyWith(color: colors.textSecondary);
    final status = [
      ?seriesStatusLabel(data.detail!.status, context.l10n),
      if (data.unitCount > 0) context.l10n.unitCount('episode', data.unitCount),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, material),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              material ? 8 : 16,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                _BesidePhoneCover(
                  data: data,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        data.title ?? '',
                        style: material
                            ? theme.textTheme.titleMedium!.copyWith(
                                fontSize: 18,
                                height: 24 / 18,
                                letterSpacing: 0,
                              )
                            : type.groupTitle.copyWith(
                                fontWeight: systemWeight(
                                  context,
                                  FontWeight.w600,
                                ),
                              ),
                      ),
                      if (data.author case final author?)
                        Text(author, style: fact),
                      if (data.sourceName case final name?)
                        _SourceLink(
                          name: name,
                          style: fact,
                          onTap: data.onSource,
                          chevron: true,
                        ),
                      if (status.isNotEmpty) Text(status, style: fact),
                    ],
                  ),
                ),
                if (data.description case final description?)
                  Text(description, style: _descriptionStyle(context)),
                ..._tagsAndLinks(data),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, bool material) {
    if (material) {
      return Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  context.l10n.details,
                  style: Theme.of(context).textTheme.titleMedium!.copyWith(
                    fontSize: 18,
                    height: 24 / 18,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
            AppIconButton(
              label: context.l10n.close,
              icon: const Icon(Icons.close_rounded),
              onPressed: onClose,
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          // 关闭在前（HIG「Sheets」）。
          CupertinoCloseButton(onPressed: onClose),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                context.l10n.details,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  letterSpacing: appleTracking(context, 17),
                  fontWeight: systemWeight(context, FontWeight.w600),
                ),
              ),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// 平板与 Windows 的作品信息：作品名与带文字的收藏、下载，简介可展开。
class VideoWideInfo extends StatelessWidget {
  const VideoWideInfo({super.key, required this.data});

  final VideoPageData data;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _build(context, box.maxWidth));

  Widget _build(BuildContext context, double width) {
    final narrow = width < 480;
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    final material = style == AppPlatformStyle.material;
    final theme = Theme.of(context);
    final type = AppTypography.of(context);
    final fluentTheme = fluent ? f.FluentTheme.of(context) : null;
    final titleStyle = fluent
        ? fluentTheme!.typography.title!
        : material
        ? theme.textTheme.headlineSmall!.copyWith(height: 30 / 24)
        : type.pageTitle.copyWith(
            fontSize: narrow ? 22 : 28,
            height: narrow ? 28 / 22 : 34 / 28,
          );
    final metaStyle = fluent
        ? fluentTheme!.typography.caption!.copyWith(
            color: fluentTheme.resources.textFillColorSecondary,
          )
        : material
        ? theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          )
        : type.body.copyWith(color: AppColors.of(context).textSecondary);
    final loading = data.detail == null;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: material ? 4 : 2,
      children: [
        data.title == null
            ? DefaultTextStyle.merge(
                style: titleStyle,
                child: const SkeletonLine(width: 144),
              )
            : AppSelectableText(data.title!, style: titleStyle),
        loading
            ? DefaultTextStyle.merge(
                style: metaStyle,
                child: const SkeletonLine(width: 180),
              )
            : _MetaLine(data: data, style: metaStyle),
      ],
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (loading)
          for (final width in const [92.0, 80.0])
            SkeletonBox(
              width: width,
              height: fluent
                  ? 32
                  : material
                  ? 40
                  : 50,
              radius: fluent
                  ? 4
                  : material
                  ? 20
                  : 25,
            )
        else
          for (final action in _actionsOf(data, context.l10n))
            if (fluent || material)
              AppButton(
                variant: AppButtonVariant.secondary,
                icon: Icon(action.icon),
                onPressed: action.onPressed,
                child: Text(action.text, semanticsLabel: action.label),
              )
            else
              CupertinoActionButton(
                style: CupertinoActionStyle.tinted,
                large: true,
                icon: action.icon,
                label: action.text,
                onPressed: action.onPressed,
              ),
      ],
    );
    final gap = fluent ? 10.0 : 14.0;
    // 窄窗口里，封面旁边只放作品名；其他情况封面在整块信息的左边。
    // 封面与详情页一样大、按图片的真实比例，最多占内容宽的 40%。
    final horizontal = fluent ? videoFluentMargin : 24.0;
    final available = width - 2 * horizontal;
    Size sizeOf(double? ratio) {
      final size = switch (style) {
        AppPlatformStyle.fluent => fluentCoverSize(
          ratio,
          data.coverShape,
          available,
        ),
        AppPlatformStyle.material => materialCoverSize(ratio, data.coverShape),
        AppPlatformStyle.cupertino => cupertinoCoverSize(
          ratio,
          data.coverShape,
          pad: true,
        ),
      };
      final most = available * .4;
      return size.width <= most ? size : size * (most / size.width);
    }

    final cover = loading
        ? SkeletonBox(
            width: sizeOf(null).width,
            height: sizeOf(null).height,
            radius: _coverRadius(context),
          )
        : data.cover == null
        ? null
        : _Cover(data, sizeOf: sizeOf);
    Widget beside(Widget child) => cover == null
        ? child
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              cover,
              Expanded(child: child),
            ],
          );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        if (narrow) ...[
          beside(head),
          actions,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Expanded(child: head),
              actions,
            ],
          ),
        if (loading)
          DefaultTextStyle.merge(
            style: fluentTheme?.typography.body ?? _descriptionStyle(context),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: double.infinity),
                SkeletonLine(width: 240),
              ],
            ),
          )
        else if (fluent) ...[
          if (data.detail!.tags.isNotEmpty) _Tags(data.detail!.tags),
          if (data.description case final text?) _ExpandableText(text),
          if (data.detail!.links.isNotEmpty)
            DetailLinks(
              sourceId: data.sourceId,
              detail: data.detail!,
              padding: EdgeInsets.zero,
              onOpen: data.onLeave,
            ),
        ] else ...[
          if (data.description case final text?)
            material ? _ExpandableText(text) : CupertinoDescription(text),
          ..._tagsAndLinks(data),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontal,
        vertical: style == AppPlatformStyle.cupertino ? 20 : 16,
      ),
      child: narrow ? info : beside(info),
    );
  }
}

/// 最多 3 行，点一下展开或收起。
class _ExpandableText extends StatefulWidget {
  const _ExpandableText(this.text);

  final String text;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final material = _isMaterial(context);
    final text = Text(
      widget.text,
      maxLines: _expanded ? null : 3,
      overflow: _expanded ? null : TextOverflow.ellipsis,
      style: material ? _descriptionStyle(context) : null,
    );
    if (!material) {
      return f.HoverButton(onPressed: _toggle, builder: (_, _) => text);
    }
    return AppFocusRing(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: _toggle,
        child: text,
      ),
    );
  }
}

/// iOS：点整块文字，按下时变淡。
class CupertinoTapArea extends StatefulWidget {
  const CupertinoTapArea({super.key, required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<CupertinoTapArea> createState() => _CupertinoTapAreaState();
}

class _CupertinoTapAreaState extends State<CupertinoTapArea> {
  bool _down = false;

  void _set(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onTapDown: (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    child: Opacity(opacity: _down ? .35 : 1, child: widget.child),
  );
}

/// 面板右上角的关闭圆钮，外观同底部表单的（ios.md §4.7）。
class CupertinoCloseButton extends StatelessWidget {
  const CupertinoCloseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoSheetButton(
    label: context.l10n.close,
    icon: Icons.close_rounded,
    onPressed: onPressed,
  );
}
