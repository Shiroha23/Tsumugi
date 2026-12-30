import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/cupertino_motion.dart';
import '../../common/cupertino_media_controls.dart';
import 'novel_reader_preferences.dart';
import '../../../l10n/l10n.dart';

/// 打开 iOS 的阅读设置（ios.md §5.22）；点「目录」时关闭并返回 true。
Future<bool?> showCupertinoNovelSettings(BuildContext context) =>
    showCupertinoGroupedSheet<bool>(
      context,
      // 改的就是后面的正文，要边调边看。
      dim: false,
      builder: (_) => const _Settings(),
    );

enum _Page {
  root,
  spacing,
  margin;

  String title(AppLocalizations l10n) => switch (this) {
    root => l10n.readingSettings,
    spacing => l10n.spacing,
    margin => l10n.pageMargins,
  };
}

class _Settings extends ConsumerStatefulWidget {
  const _Settings();

  @override
  ConsumerState<_Settings> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<_Settings> {
  _Page _page = _Page.root;

  static double _twentieth(double v) => (v * 20).roundToDouble() / 20;

  void _open(_Page page) => setState(() => _page = page);

  @override
  Widget build(BuildContext context) {
    final prefs =
        ref.watch(novelReaderSettingsProvider).value ??
        const NovelReaderPreferences();
    void change(NovelReaderPreferences next) =>
        ref.read(novelReaderSettingsProvider.notifier).change((_) => next);
    final body = CupertinoSheetBody(
      key: ValueKey(_page),
      title: _page.title(context.l10n),
      trailing: _page == _Page.root
          ? CupertinoSheetButton(
              label: context.l10n.contents,
              onPressed: () => Navigator.of(context).pop(true),
            )
          : null,
      leading: _page == _Page.root
          ? null
          : CupertinoSheetButton(
              label: context.l10n.back,
              icon: Icons.arrow_back_ios_new_rounded,
              onPressed: () => _open(_Page.root),
            ),
      children: switch (_page) {
        _Page.root => _root(prefs, change),
        _Page.spacing => [
          CupertinoGroup(
            children: [
              _SliderRow(
                label: context.l10n.lineSpacing,
                value: prefs.lineHeight,
                min: 1.2,
                max: 2.6,
                divisions: 28,
                format: (v) => v.toStringAsFixed(2),
                onChanged: (v) =>
                    change(prefs.copyWith(lineHeight: _twentieth(v))),
              ),
              _SliderRow(
                label: context.l10n.paragraphSpacing,
                value: prefs.paragraphSpacing,
                min: 0,
                max: 2,
                divisions: 40,
                format: (v) => v.toStringAsFixed(2),
                onChanged: (v) =>
                    change(prefs.copyWith(paragraphSpacing: _twentieth(v))),
              ),
            ],
          ),
        ],
        _Page.margin => [
          CupertinoGroup(
            children: [
              _SliderRow(
                label: context.l10n.pageMargins,
                value: prefs.margin,
                min: 4,
                max: 64,
                divisions: 30,
                format: (v) => '${v.round()}',
                onChanged: (v) =>
                    change(prefs.copyWith(margin: v.roundToDouble())),
              ),
            ],
          ),
        ],
      },
    );
    return MediaQuery.disableAnimationsOf(context)
        ? body
        : AnimatedSize(
            alignment: Alignment.topCenter,
            duration: CupertinoMotion.settle,
            curve: CupertinoMotion.curve,
            child: body,
          );
  }

  List<Widget> _root(
    NovelReaderPreferences prefs,
    ValueChanged<NovelReaderPreferences> change,
  ) {
    // 两端的「A」只示意大小，不跟着系统字号变。
    Widget letter(double size) => ExcludeSemantics(
      child: Text(
        'A',
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size, letterSpacing: 0),
      ),
    );
    final margin = prefs.margin.round();
    return [
      CupertinoGroup(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: CupertinoGroup.inset,
              vertical: 8,
            ),
            child: Row(
              spacing: 12,
              children: [
                letter(15),
                Expanded(
                  child: CupertinoTrackSlider(
                    label: context.l10n.fontSize,
                    value: prefs.fontSize,
                    min: NovelReaderPreferences.minFontSize,
                    max: NovelReaderPreferences.maxFontSize,
                    divisions: 28,
                    thumb: 28,
                    format: (v) => '${v.round()}',
                    onChanged: (v) =>
                        change(prefs.copyWith(fontSize: v.roundToDouble())),
                  ),
                ),
                letter(22),
              ],
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            for (final theme in NovelReaderTheme.papers)
              _Swatch(
                label: theme.paperLabel(context.l10n),
                paper: theme.cupertinoPaper,
                selected: prefs.theme == theme,
                onTap: () => change(prefs.copyWith(theme: theme)),
              ),
          ],
        ),
      ),
      CupertinoGroup(
        children: [
          _choices(
            context.l10n.font,
            prefs.font.shortLabel(context.l10n),
            NovelFont.values,
            prefs.font,
            (font) => font.label(context.l10n),
            (font) => change(prefs.copyWith(font: font)),
          ),
          for (final (page, value) in [
            (_Page.spacing, null),
            (_Page.margin, margin == 24 ? context.l10n.standard : '$margin'),
          ])
            CupertinoGroupRow(
              title: Text(page.title(context.l10n)),
              value: value,
              disclosure: true,
              onTap: () => _open(page),
            ),
          _choices(
            context.l10n.pageTurning,
            prefs.mode.label(context.l10n),
            const [NovelReaderMode.paged, NovelReaderMode.scroll],
            prefs.mode,
            (mode) => mode.label(context.l10n),
            (mode) => change(prefs.copyWith(mode: mode)),
          ),
        ],
      ),
    ];
  }

  /// 选项少的行直接弹出菜单，不再进下一级（HIG「Pop-up buttons」）。
  Widget _choices<T>(
    String title,
    String current,
    List<T> values,
    T selected,
    String Function(T) label,
    ValueChanged<T> onPick,
  ) => AppMenuButton<T>(
    tooltip: title,
    items: [
      for (final value in values)
        AppMenuItem(
          value: value,
          label: label(value),
          selected: value == selected,
        ),
    ],
    onSelected: onPick,
    triggerBuilder: (open) => CupertinoGroupRow(
      title: Text(title),
      value: current,
      trailing: AppIcon(
        Icons.unfold_more_rounded,
        size: 16,
        color: CupertinoColors.tertiaryLabel.resolveFrom(context),
      ),
      onTap: open,
    ),
  );
}

/// 名称与数值在上，滑块在下。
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
    final type = AppTypography.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CupertinoGroup.inset,
        11,
        CupertinoGroup.inset,
        4,
      ),
      child: Column(
        children: [
          // 名称与数值已由滑块读出。
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(child: Text(label, style: type.body)),
                Text(
                  format(value),
                  style: type.body.copyWith(
                    color: AppColors.of(context).textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          CupertinoTrackSlider(
            label: label,
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            thumb: 28,
            format: format,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// 直径 44 的背景色圆点；选中时外面留 2 的空隙，再一圈 2 的系统蓝。
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.paper,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final NovelPaper paper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sheet = CupertinoColors.systemGroupedBackground.resolveFrom(context);
    // 与表单底色接近的那一个要描边才看得见：浅色外观的白、深色外观的深色。
    final outline =
        !selected &&
        (paper.background == Colors.white ||
            // [sheet] 是动态颜色，类型不同，直接用 == 总是不相等。
            paper.background.toARGB32() == sheet.toARGB32());
    return Semantics(
      label: label,
      button: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: paper.background,
            border: outline
                ? Border.all(
                    color: CupertinoColors.systemGrey4.resolveFrom(context),
                  )
                : null,
            boxShadow: [
              if (selected) ...[
                BoxShadow(color: AppColors.of(context).accent, spreadRadius: 4),
                BoxShadow(color: sheet, spreadRadius: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
