import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/download/providers.dart';
import '../../shared/export/export_models.dart'
    show ExportRange, groupText, unitGroupsOf;
import '../../shared/library/library_item.dart';
import '../../shared/video/video_streams.dart';
import '../../sources/model/common.dart';
import '../../sources/model/content.dart';
import '../../sources/runtime/source_runtime.dart';
import '../../l10n/l10n.dart';
import '../sources/labels.dart';

/// 详情页「下载」：选择线路与章节范围（同导出），加入下载队列（architecture §4.5）。
/// 视频另选一个清晰度（architecture §4.5.1：`content.streams` 中非 DASH 的流，取自所选线路的第一集；
/// 下载每集时选同名的流，没有则第一个）。
///
/// 返回加入队列的章节数；取消时返回 null。
Future<int?> showDownloadDialog(
  BuildContext context, {
  required LibraryItem item,
  required Detail detail,
}) => showAppDialog<int>(
  context: context,
  form: true,
  builder: (_) => DownloadDialog(item: item, detail: detail),
);

class DownloadDialog extends ConsumerStatefulWidget {
  const DownloadDialog({super.key, required this.item, required this.detail});

  final LibraryItem item;
  final Detail detail;

  @override
  ConsumerState<DownloadDialog> createState() => _DownloadDialogState();
}

enum _RangeMode { all, span }

class _DownloadDialogState extends ConsumerState<DownloadDialog> {
  int _group = 0;
  _RangeMode _mode = _RangeMode.all;
  int _start = 0;
  int _end = 0;
  bool _busy = false;

  /// iOS：所选的都已下载或在队列中。
  bool _nothingNew = false;

  late final List<UnitGroup> _groups = unitGroupsOf(widget.detail);

  List<Unit> get _units => _groups[_group].units;

  bool get _video => widget.item.mediaType == MediaType.video;

  /// 视频：所选线路第一集的清晰度（null：正在获取；空：取不到，下载时用第一个）。
  List<String>? _qualities;
  String? _quality;
  int _qualityGeneration = 0;

  @override
  void initState() {
    super.initState();
    _end = (_units.length - 1).clamp(0, 1 << 30);
    if (_video) _loadQualities();
  }

  void _selectGroup(int group) {
    setState(() {
      _group = group;
      _start = 0;
      _end = (_units.length - 1).clamp(0, 1 << 30);
    });
    if (_video) _loadQualities();
  }

  Future<void> _loadQualities() async {
    final generation = ++_qualityGeneration;
    setState(() {
      _qualities = null;
      _quality = null;
    });
    var labels = const <String>[];
    try {
      final first = _units.firstOrNull;
      if (first != null) {
        final source = await ref.read(
          sourceInstanceProvider(widget.item.sourceId).future,
        );
        final content = await source.content(first.id);
        if (content is VideoContent) {
          final streams = playableStreams(content);
          labels = [
            for (var i = 0; i < streams.length; i++) streamLabel(streams, i),
          ];
        }
      }
    } on Object {
      labels = const [];
    }
    if (!mounted || generation != _qualityGeneration) return;
    setState(() {
      _qualities = labels;
      _quality = labels.firstOrNull;
    });
  }

  Future<void> _download() async {
    final range = ExportRange(
      group: _group,
      start: _mode == _RangeMode.span ? _start : null,
      end: _mode == _RangeMode.span ? _end : null,
    );
    final selected = range.select(widget.detail);
    final group = _groups[_group];
    final indexOf = {for (final (i, u) in group.units.indexed) u.id: i};
    setState(() {
      _busy = true;
      _nothingNew = false;
    });
    final n = await ref.read(downloadManagerProvider).enqueue(
      widget.item,
      widget.detail,
      [
        for (final u in selected)
          DownloadRequestUnit(
            u,
            groupName: group.name,
            index: indexOf[u.id] ?? 0,
            streamLabel: _video ? _quality : null,
          ),
      ],
    );
    if (!mounted) return;
    if (n == 0 && AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      // iOS 没有提示条，留在对话框里说明，可以改选范围。
      setState(() {
        _busy = false;
        _nothingNew = true;
      });
      return;
    }
    Navigator.of(context).pop(n);
  }

  @override
  Widget build(BuildContext context) {
    final units = _units;
    final theme = Theme.of(context);
    final count = _mode == _RangeMode.all
        ? units.length
        : (_end - _start).abs() + 1;
    return AppDialog<int>(
      title: Text(context.l10n.download),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_groups.length > 1) ...[
              Text(context.l10n.route, style: theme.textTheme.labelLarge),
              AppDropdown<int>(
                isExpanded: true,
                value: _group,
                items: [
                  for (final (i, g) in _groups.indexed)
                    AppDropdownItem(
                      value: i,
                      label: context.l10n.groupUnitCount(
                        unitKind(widget.item.mediaType),
                        groupText(context.l10n, g.name),
                        g.units.length,
                      ),
                    ),
                ],
                onChanged: (v) => v == null ? null : _selectGroup(v),
              ),
              const SizedBox(height: 8),
            ],
            Text(context.l10n.range, style: theme.textTheme.labelLarge),
            AppRadioGroup<_RangeMode>(
              value: _mode,
              onChanged: (v) => setState(() => _mode = v ?? _mode),
              options: [
                AppRadioOption(
                  value: _RangeMode.all,
                  label: _video
                      ? context.l10n.allEpisodes(units.length)
                      : context.l10n.allChapters(units.length),
                ),
                AppRadioOption(
                  value: _RangeMode.span,
                  label: _video
                      ? context.l10n.episodeRange
                      : context.l10n.chapterRange,
                ),
              ],
            ),
            if (_mode == _RangeMode.span && units.isNotEmpty) ...[
              _unitPicker(
                context.l10n.from,
                _start,
                (v) => setState(() => _start = v),
              ),
              _unitPicker(
                context.l10n.to,
                _end,
                (v) => setState(() => _end = v),
              ),
            ],
            if (_video) ..._qualityPicker(theme),
            const SizedBox(height: 8),
            if (_nothingNew) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _video
                      ? context.l10n.episodesAllQueuedSentence
                      : context.l10n.chaptersAllQueuedSentence,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              _video
                  ? context.l10n.downloadEpisodesNote(
                      count,
                      _backgroundNote(context.l10n),
                    )
                  : context.l10n.downloadChaptersNote(
                      count,
                      _backgroundNote(context.l10n),
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction<int>(onPressed: () => null, label: context.l10n.cancel),
        AppDialogAction<int>.stayOpen(
          isDefault: true,
          onPressed: units.isEmpty || _busy || (_video && _qualities == null)
              ? null
              : _download,
          label: context.l10n.startDownload,
        ),
      ],
    );
  }

  List<Widget> _qualityPicker(ThemeData theme) {
    final qualities = _qualities;
    return [
      const SizedBox(height: 8),
      Text(context.l10n.quality, style: theme.textTheme.labelLarge),
      if (qualities == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: AppProgressBar(),
        )
      else if (qualities.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            context.l10n.qualityUnavailable,
            style: theme.textTheme.bodySmall,
          ),
        )
      else
        AppDropdown<String>(
          key: const ValueKey('download-quality'),
          isExpanded: true,
          value: _quality,
          items: [
            for (final q in {...qualities}) AppDropdownItem(value: q, label: q),
          ],
          onChanged: (v) => setState(() => _quality = v ?? _quality),
        ),
    ];
  }

  Widget _unitPicker(String label, int value, ValueChanged<int> onChanged) =>
      Row(
        children: [
          SizedBox(width: 32, child: Text(label)),
          Expanded(
            child: AppDropdown<int>(
              key: ValueKey('download-range-$label'),
              overflow: TextOverflow.ellipsis,
              isExpanded: true,
              value: value.clamp(0, _units.length - 1),
              items: [
                for (final (i, u) in _units.indexed)
                  AppDropdownItem(value: i, label: '${i + 1}. ${u.title}'),
              ],
              onChanged: (v) => v == null ? null : onChanged(v),
            ),
          ),
        ],
      );
}

/// 切到后台后的下载行为只在手机上说明（architecture §4.5.1）；桌面没有这个限制。
String _backgroundNote(AppLocalizations l10n) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.android => l10n.downloadContinuesInBackground,
      TargetPlatform.iOS => l10n.downloadBackgroundLimited,
      _ => '',
    };
