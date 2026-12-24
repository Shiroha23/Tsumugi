import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../sources/model/common.dart';
import '../../common/material_reader.dart';
import 'novel_reader_preferences.dart';

/// 安卓小说阅读器的底部面板：目录与阅读设置（画板 A1-24）。选中章节时带着它关闭。
class NovelReaderSheet extends StatefulWidget {
  const NovelReaderSheet({
    super.key,
    required this.chapters,
    required this.current,
    required this.initialTab,
  });

  final List<Unit> chapters;
  final int current;
  final int initialTab;

  @override
  State<NovelReaderSheet> createState() => _NovelReaderSheetState();
}

class _NovelReaderSheetState extends State<NovelReaderSheet>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: 2,
    initialIndex: widget.initialTab,
    vsync: this,
  )..addListener(_changed);

  late int _index = widget.initialTab;

  void _changed() {
    if (_tabs.index != _index) setState(() => _index = _tabs.index);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _index == 0
        ? ReaderContentsList(
            chapters: widget.chapters,
            current: widget.current,
            onPick: Navigator.of(context).pop,
          )
        : const _Settings();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabBar(
          controller: _tabs,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          tabs: [
            Tab(height: 48, text: '目录（${widget.chapters.length}）'),
            const Tab(height: 48, text: '阅读设置'),
          ],
        ),
        Flexible(
          child: MediaQuery.disableAnimationsOf(context)
              ? page
              : AnimatedSize(
                  alignment: Alignment.topCenter,
                  duration: const Duration(milliseconds: 300),
                  curve: Easing.standard,
                  child: page,
                ),
        ),
      ],
    );
  }
}

class _Settings extends ConsumerWidget {
  const _Settings();

  static double _tenth(double v) => (v * 10).roundToDouble() / 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(novelReaderSettingsProvider).value ??
        const NovelReaderPreferences();
    final notifier = ref.read(novelReaderSettingsProvider.notifier);
    void change(NovelReaderPreferences next) => notifier.change((_) => next);
    return SingleChildScrollView(
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            _SliderRow(
              label: '字号',
              value: prefs.fontSize,
              min: NovelReaderPreferences.minFontSize,
              max: NovelReaderPreferences.maxFontSize,
              divisions: 28,
              format: (v) => '${v.round()}',
              onChanged: (v) =>
                  change(prefs.copyWith(fontSize: v.roundToDouble())),
            ),
            _SliderRow(
              label: '行距',
              value: prefs.lineHeight,
              min: 1.2,
              max: 2.6,
              divisions: 14,
              format: (v) => v.toStringAsFixed(1),
              onChanged: (v) => change(prefs.copyWith(lineHeight: _tenth(v))),
            ),
            _SliderRow(
              label: '段距',
              value: prefs.paragraphSpacing,
              min: 0,
              max: 2,
              divisions: 20,
              format: (v) => v.toStringAsFixed(1),
              onChanged: (v) =>
                  change(prefs.copyWith(paragraphSpacing: _tenth(v))),
            ),
            _SliderRow(
              label: '页边距',
              value: prefs.margin,
              min: 4,
              max: 64,
              divisions: 30,
              format: (v) => '${v.round()}',
              onChanged: (v) =>
                  change(prefs.copyWith(margin: v.roundToDouble())),
            ),
            const AppGroupTitle(
              '背景',
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      for (final theme in NovelReaderTheme.papers)
                        AppColorSwatch(
                          label: theme.materialPaper.label,
                          color: theme.materialPaper.background,
                          selected: prefs.theme == theme,
                          onTap: () => change(prefs.copyWith(theme: theme)),
                        ),
                    ],
                  ),
                  AppMenuChip<NovelFont>(
                    label: prefs.font.shortLabel,
                    semanticLabel: '字体：${prefs.font.label}',
                    selected: false,
                    items: [
                      for (final font in NovelFont.values)
                        AppMenuItem(
                          value: font,
                          label: font.label,
                          selected: font == prefs.font,
                        ),
                    ],
                    onSelected: (font) => change(prefs.copyWith(font: font)),
                  ),
                ],
              ),
            ),
            Padding(
              // 按钮组的触控区上下各多出 4。
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: AppSegmented<NovelReaderMode>(
                expand: true,
                segments: [
                  for (final mode in const [
                    NovelReaderMode.paged,
                    NovelReaderMode.scroll,
                  ])
                    AppSegment(value: mode, label: Text(mode.label)),
                ],
                selected: prefs.mode,
                onChanged: (mode) => change(prefs.copyWith(mode: mode)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // 名称与数值已由滑块读出。
    Widget text(String value, double width, TextAlign align) =>
        ExcludeSemantics(
          child: SizedBox(
            width: MediaQuery.textScalerOf(context).scale(width),
            child: Text(value, textAlign: align, maxLines: 1, style: style),
          ),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          spacing: 12,
          children: [
            text(label, 56, TextAlign.start),
            Expanded(
              child: AppSlider(
                semanticLabel: label,
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                semanticFormatterCallback: format,
                onChanged: onChanged,
              ),
            ),
            text(format(value), 32, TextAlign.end),
          ],
        ),
      ),
    );
  }
}
