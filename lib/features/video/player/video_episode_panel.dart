import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../sources/model/common.dart';

import 'video_playlist.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/export/export_models.dart';

/// 播放页的选集面板：线路切换（多于一条时）、上一集 / 下一集与当前线路的剧集列表。
class VideoEpisodePanel extends StatelessWidget {
  const VideoEpisodePanel({
    super.key,
    required this.playlist,
    required this.current,
    required this.readUnitIds,
    required this.onOpen,
    required this.onSwitchLine,
    this.shrinkWrap = false,
  });

  final VideoPlaylist playlist;

  /// 正在播放的剧集；详情中找不到时为 null（只显示第一条线路，不高亮）。
  final EpisodeLocation? current;
  final Set<String> readUnitIds;
  final ValueChanged<EpisodeLocation> onOpen;
  final ValueChanged<int> onSwitchLine;

  /// 安卓：放在底部面板里时按内容取高。
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final lines = playlist.lines;
    final line = lines.isEmpty
        ? 0
        : (current?.line ?? 0).clamp(0, lines.length - 1);
    final units = lines.isEmpty ? const <Unit>[] : lines[line].units;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final resources = f.FluentTheme.of(context).resources;
      return ColoredBox(
        color: resources.layerFillColorDefault,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              FluentSectionHeading(context.l10n.episodes),
              if (lines.isNotEmpty)
                AppDropdown<int>(
                  value: line,
                  semanticLabel: context.l10n.route,
                  isExpanded: true,
                  items: [
                    for (final (index, group) in lines.indexed)
                      AppDropdownItem(
                        value: index,
                        label: group.name.isEmpty
                            ? context.l10n.routeNumber(index + 1)
                            : groupText(context.l10n, group.name),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null && value != line) onSwitchLine(value);
                  },
                ),
              Expanded(
                child: units.isEmpty
                    ? Center(child: Text(context.l10n.noEpisodes))
                    : ListView.separated(
                        itemCount: units.length,
                        separatorBuilder: (context, i) =>
                            const SizedBox(height: 4),
                        itemBuilder: (context, i) {
                          final unit = units[i];
                          final playing =
                              current?.line == line && current?.index == i;
                          return Semantics(
                            selected: playing,
                            child: f.HoverButton(
                              onPressed: () {
                                if (!playing) onOpen((line: line, index: i));
                              },
                              builder: (context, states) => Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  Container(
                                    alignment: Alignment.centerLeft,
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      color: playing || states.isHovered
                                          ? resources.subtleFillColorSecondary
                                          : null,
                                    ),
                                    child: Text(
                                      unit.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: playing
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color:
                                            !playing &&
                                                readUnitIds.contains(unit.id)
                                            ? muted
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (playing)
                                    Container(
                                      width: 3,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    }

    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, line, units);
    }

    return _cupertino(context, line, units);
  }

  /// iOS（ios.md §5.20）：标题、线路与剧集网格，间距 12。
  Widget _cupertino(BuildContext context, int line, List<Unit> units) {
    final lines = playlist.lines;
    final colors = AppColors.of(context);
    String nameOf(int i) => lines[i].name.isEmpty
        ? context.l10n.routeNumber(i + 1)
        : groupText(context.l10n, lines[i].name);
    void switchTo(int i) {
      if (i != line) onSwitchLine(i);
    }

    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(44.0, scaler.scale(15) * 20 / 15 + 14);
    const style = TextStyle(fontSize: 15, height: 20 / 15, letterSpacing: 0);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          // 标题行高 44，文字上下各多出约 9。
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
          sliver: SliverToBoxAdapter(
            child: CupertinoSectionHeader(title: context.l10n.episodes),
          ),
        ),
        if (lines.length > 1)
          SliverPadding(
            // 分段控件与按钮的触控区上下各多出 6–8。
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            sliver: SliverToBoxAdapter(
              child: lines.length <= 5
                  ? AppSegmented<int>(
                      segments: [
                        for (var i = 0; i < lines.length; i++)
                          AppSegment(value: i, label: Text(nameOf(i))),
                      ],
                      selected: line,
                      onChanged: switchTo,
                    )
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppMenuButton<int>(
                        tooltip: context.l10n.route,
                        icon: const Icon(Icons.unfold_more_rounded),
                        onSelected: switchTo,
                        items: [
                          for (var i = 0; i < lines.length; i++)
                            AppMenuItem(
                              value: i,
                              selected: i == line,
                              label: nameOf(i),
                            ),
                        ],
                        child: Text(nameOf(line)),
                      ),
                    ),
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 3)),
        if (units.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  context.l10n.noEpisodes,
                  style: style.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              18 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) => SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: AppEpisodeCell.columnsFor(
                    context,
                    constraints.crossAxisExtent,
                    units.map((unit) => unit.title),
                    min: 82,
                    // 带上主题的字体再量，与格子里实际显示的一致。
                    style: DefaultTextStyle.of(context).style.merge(
                      style.copyWith(
                        fontWeight: systemWeight(context, FontWeight.w600),
                      ),
                    ),
                  ),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  mainAxisExtent: height,
                ),
                itemCount: units.length,
                itemBuilder: (context, i) {
                  final unit = units[i];
                  final playing = current?.line == line && current?.index == i;
                  final read = readUnitIds.contains(unit.id);
                  return CupertinoEpisodeCell(
                    title: unit.title,
                    semanticLabel: playing
                        ? context.l10n.unitPlayingLabel(unit.title)
                        : read
                        ? context.l10n.unitWatchedLabel(unit.title)
                        : null,
                    muted: read,
                    selected: playing,
                    onTap: playing
                        ? null
                        : () => onOpen((line: line, index: i)),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  /// 安卓（画板 A1-21）：标题、线路与剧集网格。
  Widget _material(BuildContext context, int line, List<Unit> units) {
    const gap = 12.0;
    final lines = playlist.lines;
    String nameOf(int i) => lines[i].name.isEmpty
        ? context.l10n.routeNumber(i + 1)
        : groupText(context.l10n, lines[i].name);
    void switchTo(int i) {
      if (i != line) onSwitchLine(i);
    }

    final bottom = MediaQuery.paddingOf(context).bottom;
    return CustomScrollView(
      shrinkWrap: shrinkWrap,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, shrinkWrap ? 0 : 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Semantics(
              header: true,
              child: Text(
                context.l10n.selectEpisode,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        ),
        // 按钮组、芯片与剧集的占位都比外观高，间距相应减少。
        if (lines.length > 1 && lines.length <= 3)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, gap - 4, 16, gap - 6),
            sliver: SliverToBoxAdapter(
              child: AppSegmented<int>(
                expand: true,
                segments: [
                  for (var i = 0; i < lines.length; i++)
                    AppSegment(value: i, label: Text(nameOf(i))),
                ],
                selected: line,
                onChanged: switchTo,
              ),
            ),
          )
        else if (lines.length > 3)
          SliverPadding(
            padding: const EdgeInsets.only(top: gap - 8, bottom: gap - 10),
            sliver: SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < lines.length; i++)
                      AppChoiceChip(
                        label: Text(nameOf(i)),
                        selected: i == line,
                        onSelected: (_) => switchTo(i),
                      ),
                  ],
                ),
              ),
            ),
          )
        else
          const SliverPadding(padding: EdgeInsets.only(top: gap - 2)),
        if (units.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text(context.l10n.noEpisodes)),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) => SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: AppEpisodeCell.columnsFor(
                    context,
                    constraints.crossAxisExtent,
                    units.map((unit) => unit.title),
                  ),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 4,
                  mainAxisExtent: AppEpisodeCell.extentOf(context),
                ),
                itemCount: units.length,
                itemBuilder: (context, i) {
                  final unit = units[i];
                  final playing = current?.line == line && current?.index == i;
                  final read = readUnitIds.contains(unit.id);
                  return AppEpisodeCell(
                    title: unit.title,
                    semanticLabel: playing
                        ? context.l10n.unitPlayingLabel(unit.title)
                        : read
                        ? context.l10n.unitWatchedLabel(unit.title)
                        : null,
                    muted: read,
                    selected: playing,
                    onTap: playing
                        ? null
                        : () => onOpen((line: line, index: i)),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
