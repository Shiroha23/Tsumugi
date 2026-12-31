import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../shared/ui/native/native_source_error.dart';
import '../../../shared/export/providers.dart';
import '../../../shared/widgets/source_error_view.dart';
import '../../../sources/model/common.dart';
import '../../../shared/source_error_text.dart';
import '../../../l10n/l10n.dart';
import '../../downloads/download_dialog.dart' show nativeUnitRange;
import '../../sources/native_source_preview.dart' show nativeErrors;

/// 打开小说导出对话框：选择格式与范围 → 逐章导出（进度、暂停 / 重试 / 跳过 / 取消）→ 保存。
Future<void> showNovelExportDialog(
  BuildContext context, {
  required String sourceId,
  required String itemId,
  required Detail detail,
  Headers? coverHeaders,
}) => showAppForm<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => NovelExportDialog(
    sourceId: sourceId,
    itemId: itemId,
    detail: detail,
    coverHeaders: coverHeaders,
  ),
);

class NovelExportDialog extends ConsumerStatefulWidget {
  const NovelExportDialog({
    super.key,
    required this.sourceId,
    required this.itemId,
    required this.detail,
    this.coverHeaders,
  });

  final String sourceId;
  final String itemId;
  final Detail detail;
  final Headers? coverHeaders;

  @override
  ConsumerState<NovelExportDialog> createState() => _NovelExportDialogState();
}

enum _RangeMode { all, span }

class _NovelExportDialogState extends ConsumerState<NovelExportDialog> {
  ExportFormat _format = ExportFormat.epub;
  int _group = 0;
  _RangeMode _mode = _RangeMode.all;
  int _start = 0;
  int _end = 0;
  bool _bom = false;

  NovelExportJob? _job;
  bool _saving = false;
  String? _savedTo;
  Object? _saveError;

  late final List<UnitGroup> _groups = unitGroupsOf(widget.detail);

  List<Unit> get _units => _groups[_group].units;

  @override
  void initState() {
    super.initState();
    _end = (_units.length - 1).clamp(0, 1 << 30);
  }

  @override
  void dispose() {
    _job?.dispose();
    super.dispose();
  }

  void _selectGroup(int group) => setState(() {
    _group = group;
    _start = 0;
    _end = (_units.length - 1).clamp(0, 1 << 30);
  });

  void _beginExport() {
    final range = ExportRange(
      group: _group,
      start: _mode == _RangeMode.span ? _start : null,
      end: _mode == _RangeMode.span ? _end : null,
    );
    final job = ref
        .read(novelExporterProvider)
        .create(
          NovelExportRequest(
            sourceId: widget.sourceId,
            itemId: widget.itemId,
            detail: widget.detail,
            units: range.select(widget.detail),
            format: _format,
            coverHeaders: widget.coverHeaders,
            txtBom: _bom,
          ),
        );
    job.addListener(_onJob);
    setState(() => _job = job);
    // 失败已反映在 status 中。
    job.run().ignore();
  }

  void _onJob() {
    if (mounted) setState(() {});
  }

  Future<void> _save(ExportFile file) async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final where = await ref.read(exportSaverProvider).save(file);
      if (mounted && where != null) setState(() => _savedTo = where);
    } on Object catch (e) {
      if (mounted) setState(() => _saveError = e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _close() {
    _job?.cancel();
    Navigator.of(context).pop();
  }

  Widget _nativeOptions(BuildContext context) {
    final l10n = context.l10n;
    final units = _units;
    final count = _mode == _RangeMode.all
        ? units.length
        : (_end - _start).abs() + 1;
    return NativeSheet(
      title: l10n.exportNovel,
      action: (
        label: l10n.startExport,
        onPressed: units.isEmpty ? null : _beginExport,
      ),
      children: [
        BloomNativeSection(
          key: 'format',
          footer: _format == ExportFormat.txt ? l10n.addBomHint : null,
          children: [
            nativeSegments(
              label: l10n.format,
              options: [for (final f in ExportFormat.values) (f, f.label)],
              selected: _format,
              onSelected: (f) => setState(() => _format = f),
            ),
            if (_format == ExportFormat.txt)
              BloomNativeToggle(
                label: l10n.addBom,
                value: _bom,
                onChanged: (v) => setState(() => _bom = v),
              ),
          ],
        ),
        nativeUnitRange(
          context,
          groups: [
            for (final g in _groups)
              l10n.groupChapterCount(groupText(l10n, g.name), g.units.length),
          ],
          group: _group,
          onGroup: _selectGroup,
          all: l10n.allChapters(units.length),
          span: l10n.chapterRange,
          spanning: _mode == _RangeMode.span,
          onSpanning: (v) =>
              setState(() => _mode = v ? _RangeMode.span : _RangeMode.all),
          units: units,
          start: _start,
          end: _end,
          onStart: (v) => setState(() => _start = v),
          onEnd: (v) => setState(() => _end = v),
          footer: l10n.exportNote(count),
        ),
      ],
    );
  }

  Widget _nativeProgress(BuildContext context, NovelExportJob job) {
    final l10n = context.l10n;
    final s = job.status;
    final running = switch (s.phase) {
      ExportPhase.fetching ||
      ExportPhase.building ||
      ExportPhase.paused => true,
      _ => false,
    };
    final file = s.phase == ExportPhase.done ? s.file : null;
    BloomNativeNode button(String label, VoidCallback onPressed) =>
        BloomNativeButton(
          key: label,
          label: label,
          style: BloomNativeButtonStyle.automatic,
          onPressed: onPressed,
        );
    return NativeSheet(
      title: l10n.exportNovel,
      cancelLabel: running ? l10n.cancelExport : l10n.close,
      onCancel: _close,
      dismissible: !running,
      busy: _saving,
      action: file == null
          ? null
          : (
              label: _savedTo == null ? l10n.saveFile : l10n.saveAs,
              onPressed: () => _save(file),
            ),
      children: [
        if (_saveError case final e?)
          nativeErrors(context, [l10n.saveFailed(e)]),
        BloomNativeSection(
          key: 'status',
          footer: file == null
              ? null
              : [
                  file.fileName,
                  if (_savedTo case final where?) l10n.savedTo(where),
                ].join('\n'),
          children: [
            if (running)
              BloomNativeProgress(
                value: s.phase == ExportPhase.building
                    ? null
                    : s.fraction.clamp(0.0, 1.0),
              ),
            BloomNativeText(switch (s.phase) {
              ExportPhase.building => l10n.exportBuilding(_format.label),
              ExportPhase.fetching => l10n.exportProgress(
                s.completed + 1,
                s.total,
                s.current?.title ?? '',
              ),
              ExportPhase.paused => l10n.exportChapterFailed(
                s.current?.title ?? '',
                s.completed + 1,
                s.total,
              ),
              ExportPhase.done => l10n.exportDone(
                s.total - s.failures.length,
                s.total,
                _formatSize(s.file!.bytes.length),
              ),
              ExportPhase.failed =>
                s.error is NothingToExportException
                    ? l10n.exportNoChapters
                    : l10n.exportFileFailed(s.error!),
              ExportPhase.cancelled => l10n.exportCancelled,
            }),
          ],
        ),
        if (s.phase == ExportPhase.paused)
          BloomNativeSection(
            key: 'paused',
            children: [
              nativeSourceError(
                context,
                ref,
                error: s.error!,
                sourceId: widget.sourceId,
                onRetry: job.retry,
              ),
              button(l10n.skipChapter, job.skip),
              if (!describeSourceError(s.error!, l10n).needsVerification)
                button(l10n.skipAllFailed, () => job.skip(all: true)),
            ],
          ),
        if (s.failures.isNotEmpty)
          BloomNativeSection(
            key: 'failures',
            title: l10n.exportSkipped(s.failures.length),
            children: [
              for (final f in s.failures)
                BloomNativeText(
                  l10n.exportSkippedItem(
                    f.unit.title,
                    describeSourceError(f.error, l10n).title,
                  ),
                  key: f.unit.id,
                  secondary: true,
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    if (ref.watch(nativeShellProvider)) {
      return job == null
          ? _nativeOptions(context)
          : _nativeProgress(context, job);
    }
    return job == null ? _buildOptions(context) : _buildProgress(context, job);
  }

  // ---------------------------------------------------------------------------
  // 选项

  Widget _buildOptions(BuildContext context) {
    final units = _units;
    final theme = Theme.of(context);
    final count = _mode == _RangeMode.all
        ? units.length
        : (_end - _start).abs() + 1;
    return AppDialog<void>(
      title: Text(context.l10n.exportNovel),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.format, style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            AppSegmented<ExportFormat>(
              segments: [
                for (final f in ExportFormat.values)
                  AppSegment(value: f, label: Text(f.label)),
              ],
              selected: _format,
              onChanged: (s) => setState(() => _format = s),
            ),
            if (_format == ExportFormat.txt)
              AppSwitchTile(
                contentPadding: EdgeInsets.zero,
                value: _bom,
                onChanged: (v) => setState(() => _bom = v),
                title: Text(context.l10n.addBom),
                subtitle: Text(context.l10n.addBomHint),
              ),
            const SizedBox(height: 16),
            if (_groups.length > 1) ...[
              Text(context.l10n.route, style: theme.textTheme.labelLarge),
              AppDropdown<int>(
                isExpanded: true,
                value: _group,
                items: [
                  for (final (i, g) in _groups.indexed)
                    AppDropdownItem(
                      value: i,
                      label: context.l10n.groupChapterCount(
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
                  label: context.l10n.allChapters(units.length),
                ),
                AppRadioOption(
                  value: _RangeMode.span,
                  label: context.l10n.chapterRange,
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
            const SizedBox(height: 8),
            Text(
              context.l10n.exportNote(count),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction<void>(onPressed: () {}, label: context.l10n.cancel),
        AppDialogAction<void>.stayOpen(
          isDefault: true,
          onPressed: units.isEmpty ? null : _beginExport,
          label: context.l10n.startExport,
        ),
      ],
    );
  }

  Widget _unitPicker(String label, int value, ValueChanged<int> onChanged) =>
      Row(
        children: [
          SizedBox(width: 32, child: Text(label)),
          Expanded(
            child: AppDropdown<int>(
              key: ValueKey('export-range-$label'),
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

  // ---------------------------------------------------------------------------
  // 进度与结果

  Widget _buildProgress(BuildContext context, NovelExportJob job) {
    final s = job.status;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final children = <Widget>[];
    final actions = <AppDialogAction<void>>[];

    switch (s.phase) {
      case ExportPhase.fetching || ExportPhase.building:
        children.addAll([
          AppProgressBar(
            value: s.phase == ExportPhase.building ? null : s.fraction,
          ),
          const SizedBox(height: 12),
          Text(
            s.phase == ExportPhase.building
                ? context.l10n.exportBuilding(_format.label)
                : context.l10n.exportProgress(
                    s.completed + 1,
                    s.total,
                    s.current?.title ?? '',
                  ),
          ),
        ]);
        actions.add(
          AppDialogAction<void>.stayOpen(
            onPressed: _close,
            label: context.l10n.cancelExport,
          ),
        );
      case ExportPhase.paused:
        children.addAll([
          AppProgressBar(value: s.fraction),
          const SizedBox(height: 12),
          Text(
            context.l10n.exportChapterFailed(
              s.current?.title ?? '',
              s.completed + 1,
              s.total,
            ),
          ),
          SourceErrorView(
            error: s.error!,
            sourceId: widget.sourceId,
            onRetry: job.retry,
            inline: true,
          ),
        ]);
        final verify = describeSourceError(
          s.error!,
          context.l10n,
        ).needsVerification;
        actions.addAll([
          AppDialogAction<void>.stayOpen(
            onPressed: _close,
            label: context.l10n.cancelExport,
          ),
          AppDialogAction<void>.stayOpen(
            onPressed: job.skip,
            label: context.l10n.skipChapter,
          ),
          if (!verify)
            AppDialogAction<void>.stayOpen(
              onPressed: () => job.skip(all: true),
              label: context.l10n.skipAllFailed,
            ),
        ]);
      case ExportPhase.done:
        final file = s.file!;
        children.addAll([
          Text(
            context.l10n.exportDone(
              s.total - s.failures.length,
              s.total,
              _formatSize(file.bytes.length),
            ),
          ),
          const SizedBox(height: 4),
          Text(file.fileName, style: muted),
          if (_savedTo case final where?) ...[
            const SizedBox(height: 8),
            Text(context.l10n.savedTo(where)),
          ],
          if (_saveError case final e?) ...[
            const SizedBox(height: 8),
            Text(
              context.l10n.saveFailed(e),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ]);
        actions.addAll([
          AppDialogAction<void>.stayOpen(
            onPressed: _close,
            label: context.l10n.close,
          ),
          AppDialogAction<void>.stayOpen(
            isDefault: true,
            icon: Icons.save_alt,
            label: _savedTo == null
                ? context.l10n.saveFile
                : context.l10n.saveAs,
            onPressed: _saving ? null : () => _save(file),
          ),
        ]);
      case ExportPhase.failed:
        children.add(
          Text(
            s.error is NothingToExportException
                ? context.l10n.exportNoChapters
                : context.l10n.exportFileFailed(s.error!),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        );
        actions.add(
          AppDialogAction<void>.stayOpen(
            onPressed: _close,
            label: context.l10n.close,
          ),
        );
      case ExportPhase.cancelled:
        children.add(Text(context.l10n.exportCancelled));
        actions.add(
          AppDialogAction<void>.stayOpen(
            onPressed: _close,
            label: context.l10n.close,
          ),
        );
    }

    if (s.failures.isNotEmpty) {
      children.addAll([
        const SizedBox(height: 12),
        Text(
          context.l10n.exportSkipped(s.failures.length),
          style: theme.textTheme.labelLarge,
        ),
        for (final f in s.failures)
          Text(
            context.l10n.exportSkippedItem(
              f.unit.title,
              describeSourceError(f.error, context.l10n).title,
            ),
            style: muted,
          ),
      ]);
    }

    return AppDialog<void>(
      title: Text(context.l10n.exportNovel),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
      actions: actions,
    );
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
