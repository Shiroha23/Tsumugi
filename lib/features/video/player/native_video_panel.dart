import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/export/export_models.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../common/source_session.dart';
import '../../common/detail/detail_parts.dart';
import '../../common/native_items.dart';
import '../../common/source_app_link.dart';
import 'video_page_data.dart';

/// 剧集每次多描述这么多集，理由同作品详情。
const _batch = 120;

/// iPhone 竖屏与 iPad 竖屏时在画面下方，iPad 横屏时是右栏：作品名、收藏与下载、选集；只有一集时直接是详情
/// （docs/design/ios.md §13）。
class NativeVideoPanel extends ConsumerStatefulWidget {
  const NativeVideoPanel({super.key, required this.data});

  final VideoPageData data;

  @override
  ConsumerState<NativeVideoPanel> createState() => _NativeVideoPanelState();
}

class _NativeVideoPanelState extends ConsumerState<NativeVideoPanel> {
  bool _descending = false;
  int _shown = _batch;

  /// 打开时要滚到的一行；系统报告滚动后清掉，以后不再拉回来。
  String? _target;
  bool _revealed = false;

  VideoPageData get _data => widget.data;
  List<UnitGroup> get _lines => _data.playlist?.lines ?? const [];
  int get _line => _lines.isEmpty
      ? 0
      : (_data.current?.line ?? 0).clamp(0, _lines.length - 1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        _panel(context, box.maxWidth - 2 * nativePageInset),
  );

  Widget _panel(BuildContext context, double width) {
    final loading = _data.detail == null;
    return BloomNativeView(
      child:
          BloomNativeScrollView(
            targetId: _target,
            anchor: BloomNativeScrollAnchor.center,
            onTargetChanged: (_) => _target = null,
            child: BloomNativeLazyVStack(
              children: [
                BloomNativeSpacer(key: 'top').frame(height: 4),
                nativeInset(width, _work(context)),
                if (loading)
                  BloomNativeProgress(key: 'loading').padding(24)
                else if (_data.single)
                  ...nativeVideoDetail(
                    context,
                    ref,
                    _data,
                    host: context,
                    width: width,
                    onLink: (open) => open(),
                  )
                else
                  ..._episodes(context, width),
                BloomNativeSpacer(key: 'bottom').frame(height: 16),
              ],
            ),
          ).colorScheme(
            Theme.of(context).brightness == Brightness.dark
                ? BloomNativeColorScheme.dark
                : BloomNativeColorScheme.light,
          ),
    );
  }

  BloomNativeNode _work(BuildContext context) {
    final l10n = context.l10n;
    BloomNativeNode round(String label, String icon, VoidCallback? onPressed) =>
        BloomNativeButton(
          key: icon.split('.').first,
          label: label,
          style: BloomNativeButtonStyle.bordered,
          shape: BloomNativeButtonShape.circle,
          size: BloomNativeControlSize.large,
          onPressed: onPressed,
          child: BloomNativeSymbol(icon, size: 17).accessibility(label: label),
        );
    final meta = _data.detail == null ? '' : _metaOf(_data, l10n);
    return BloomNativeRow(
      key: 'work',
      children: [
        BloomNativeColumn(
          spacing: 2,
          children: [
            BloomNativeText(
              _data.title ?? '',
              key: 'title',
              style: BloomNativeTextStyle.title2,
              bold: true,
              maxLines: 2,
            ),
            if (meta.isNotEmpty)
              BloomNativeText(
                meta,
                key: 'meta',
                style: BloomNativeTextStyle.subheadline,
                secondary: true,
                maxLines: 1,
              ),
            if (_data.detail != null && !_data.single)
              BloomNativeButton(
                key: 'details',
                label: l10n.details,
                style: BloomNativeButtonStyle.automatic,
                onPressed: _showDetail,
              ),
          ],
        ),
        BloomNativeSpacer(),
        round(
          _data.inLibrary ? l10n.removeFromLibrary : l10n.addToLibrary,
          _data.inLibrary ? 'bookmark.fill' : 'bookmark',
          _data.onLibrary,
        ),
        round(l10n.download, 'arrow.down', _data.onDownload),
      ],
    );
  }

  Future<void> _showDetail() async {
    final host = context;
    // 先收起表单再打开别的页面。
    final open = await showAppForm<VoidCallback>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) => NativeSheet(
          title: context.l10n.details,
          cancelLabel: context.l10n.close,
          body: nativeScrollPage([
            ...nativeVideoDetail(
              context,
              ref,
              _data,
              host: host,
              width: nativeSheetWidth(context),
              header: true,
              onLink: (open) => Navigator.of(context).pop(open),
            ),
          ]),
        ),
      ),
    );
    if (mounted) open?.call();
  }

  List<BloomNativeNode> _episodes(BuildContext context, double width) {
    final l10n = context.l10n;
    final lines = _lines;
    final line = _line;
    final units = lines.isEmpty ? const <Unit>[] : lines[line].units;
    final heading = nativeInset(
      width,
      BloomNativeRow(
        key: 'heading',
        children: [
          BloomNativeText(
            '${l10n.episodes}  ${units.length}',
            style: BloomNativeTextStyle.title3,
            bold: true,
            maxLines: 1,
          ),
          BloomNativeSpacer(),
          if (lines.length > 1)
            BloomNativePicker(
              key: 'line',
              label: l10n.route,
              style: BloomNativePickerStyle.menu,
              options: [
                for (final (i, group) in lines.indexed)
                  group.name.isEmpty
                      ? l10n.routeNumber(i + 1)
                      : groupText(l10n, group.name),
              ],
              selectedIndex: line,
              onSelected: (i) {
                if (i == line) return;
                setState(() => _shown = _batch);
                _data.onSwitchLine?.call(i);
              },
            ),
          if (units.length > 1)
            BloomNativeButton(
              key: 'order',
              label: _descending ? l10n.ascending : l10n.descending,
              style: BloomNativeButtonStyle.automatic,
              onPressed: () => setState(() {
                _descending = !_descending;
                _shown = _batch;
              }),
            ),
        ],
      ),
    );
    if (units.isEmpty) {
      return [
        heading,
        BloomNativeContentUnavailable(
          title: l10n.noEpisodes,
          systemImage: 'list.bullet',
        ),
      ];
    }
    final columns = AppEpisodeCell.columnsFor(
      context,
      width,
      units.map((unit) => unit.title),
      min: 82,
      style: DefaultTextStyle.of(context).style
          .merge(const TextStyle(fontSize: 17)),
    );
    final cell = (width - 8 * (columns - 1)) / columns;
    if (!_revealed) {
      _revealed = true;
      final row = (_data.current?.index ?? 0) ~/ columns;
      // 前几行本来就看得见。
      if (row > 3) {
        _shown = row * columns + _batch;
        _target = 'episodes-$row';
      }
    }
    final count = units.length < _shown ? units.length : _shown;
    int indexAt(int i) => _descending ? units.length - 1 - i : i;
    return [
      heading,
      for (var row = 0; row * columns < count; row++)
        BloomNativeScrollTarget(
          key: 'episodes-$row',
          id: 'episodes-$row',
          child: nativeInset(
            width,
            BloomNativeRow(
              spacing: 8,
              children: [
                for (
                  var i = row * columns;
                  i < (row + 1) * columns && i < count;
                  i++
                )
                  _episode(context, units[indexAt(i)], indexAt(i), cell),
              ],
            ),
          ),
        ),
      if (count < units.length)
        nativeOnVisible(
          id: 'more-$line-$_descending-$_shown',
          onVisible: () => setState(() => _shown += _batch),
          child: BloomNativeProgress().padding(12),
        ),
    ];
  }

  BloomNativeNode _episode(
    BuildContext context,
    Unit unit,
    int index,
    double width,
  ) {
    final l10n = context.l10n;
    final playing =
        _data.current?.line == _line && _data.current?.index == index;
    final seen = _data.read.contains(unit.id);
    final downloaded = _data.downloaded.contains(unit.id);
    final label = playing
        ? l10n.unitPlayingLabel(unit.title)
        : seen
        ? l10n.unitWatchedLabel(unit.title)
        : unit.title;
    return BloomNativeButton(
      key: '$index',
      label: downloaded ? l10n.unitDownloadedLabel(label) : label,
      style: playing
          ? BloomNativeButtonStyle.borderedProminent
          : BloomNativeButtonStyle.bordered,
      size: BloomNativeControlSize.large,
      sizing: BloomNativeButtonSizing.flexible,
      onPressed: () {
        if (!playing) _data.onOpen?.call((line: _line, index: index));
      },
      child: BloomNativeRow(
        spacing: 4,
        children: [
          BloomNativeText(
            unit.title,
            maxLines: 1,
            secondary: seen && !playing,
            // 按钮里的文字默认是强调色，剧集用正文的颜色。
            color: playing
                ? Colors.white
                : seen
                ? null
                : CupertinoColors.label.resolveFrom(context),
          ),
          if (downloaded) BloomNativeSymbol('arrow.down.circle.fill', size: 11),
        ],
      ),
    ).frame(width: width);
  }
}

String _metaOf(VideoPageData data, AppLocalizations l10n) => [
  ?data.author,
  ?data.sourceName,
  ?seriesStatusLabel(data.detail!.status, l10n),
].join(' · ');

/// 封面、简介、标签与链接。[header] 时带作品名；打开别的页面都经过 [onLink]，
/// 由 [host] 所在的页面打开。
List<BloomNativeNode> nativeVideoDetail(
  BuildContext context,
  WidgetRef ref,
  VideoPageData data, {
  required BuildContext host,
  required double width,
  bool header = false,
  required void Function(VoidCallback open) onLink,
}) {
  final l10n = context.l10n;
  final detail = data.detail!;
  final source = findInstalledSource(
    ref.watch(installedSourcesProvider()).value ?? const [],
    data.sourceId,
  );
  final links = [
    if (source != null)
      for (final item in detail.links)
        if (canFollowSourceAppLink(source, item.link)) item,
  ];
  final status = [
    ?seriesStatusLabel(detail.status, l10n),
    if (data.unitCount > 0) l10n.unitCount('episode', data.unitCount),
  ].join(' · ');
  BloomNativeNode fact(String text) => BloomNativeText(
    text,
    style: BloomNativeTextStyle.subheadline,
    secondary: true,
    maxLines: 1,
  );
  return [
    if (data.cover != null || header || data.onSource != null)
      nativeInset(
        width,
        BloomNativeRow(
          key: 'facts',
          spacing: 16,
          children: [
            if (data.cover != null)
              nativeCover(
                context,
                ref,
                sourceId: data.sourceId,
                url: data.cover,
                headers: data.coverHeaders,
                width: 96,
                height: 128,
                radius: 10,
              ),
            BloomNativeColumn(
              spacing: 4,
              children: [
                if (header) ...[
                  BloomNativeText(
                    data.title ?? '',
                    style: BloomNativeTextStyle.headline,
                    maxLines: 3,
                  ),
                  if (data.author case final author?) fact(author),
                ],
                if (data.sourceName case final name?)
                  BloomNativeButton(
                    key: 'source',
                    label: name,
                    style: BloomNativeButtonStyle.automatic,
                    onPressed: switch (data.onSource) {
                      null => null,
                      final open => () => onLink(open),
                    },
                  ),
                if (header && status.isNotEmpty) fact(status),
              ],
            ),
            BloomNativeSpacer(),
          ],
        ),
      ),
    if (data.description case final description?)
      nativeInset(
        width,
        BloomNativeText(description, key: 'description', secondary: true),
      ),
    if (detail.tags.isNotEmpty)
      nativeShelf(
        spacing: 6,
        children: [
          for (final (i, tag) in detail.tags.indexed)
            BloomNativeText(tag, style: BloomNativeTextStyle.footnote)
                .padding(8)
                .background(
                  CupertinoColors.tertiarySystemFill.resolveFrom(context),
                )
                .clip(cornerRadius: 16)
                .accessibility(label: tag, identifier: 'tag-$i'),
        ],
      ),
    if (links.isNotEmpty)
      nativeChips([
        for (final item in links)
          (
            label: item.title,
            selected: false,
            onTap: () => onLink(() {
              data.onLeave?.call();
              followSourceAppLink(host, source!, item.link);
            }),
          ),
      ]),
  ];
}
