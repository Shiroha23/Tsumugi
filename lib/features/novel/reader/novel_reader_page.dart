import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../app/window_chrome.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/image/source_image.dart';
import '../../../shared/novel/novel_document.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/widgets/source_error_view.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../common/cupertino_media_controls.dart';
import '../../common/cupertino_reader.dart';
import '../../common/native_media_controls.dart';
import '../../common/material_reader.dart';
import '../../common/open_detail.dart';
import '../../common/reading_order.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/bold_text.dart';
import '../novel_routes.dart';
import 'cupertino_novel_settings.dart';
import 'novel_layout.dart';
import 'novel_reader_preferences.dart';
import 'novel_reader_sheet.dart';
import 'novel_reader_providers.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/ui/native/native_image.dart';
import '../../../shared/ui/native/native_text.dart';
import '../../../shared/ui/native/native_ui.dart';

/// 小说阅读器。
///
/// - 正文来自 `Source.content(unitId)`，按 `nextPageId` 拼接章节内分页（[novelReaderChapterProvider]）。
/// - 两种模式：上下滚动、左右翻页（按屏幕分页排版）。
/// - [initialPosition] 为章节内字符偏移（docs/source-spec.md §2.2.1）；进度通过 [onProgress]
///   报告，为 null 时使用 [novelReaderProgressSinkProvider]。
class NovelReaderPage extends ConsumerStatefulWidget {
  const NovelReaderPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    required this.unitId,
    this.initialPosition = 0,
    this.onProgress,
  });

  final String sourceId;
  final String itemId;
  final String unitId;
  final int initialPosition;
  final NovelProgressCallback? onProgress;

  @override
  ConsumerState<NovelReaderPage> createState() => _NovelReaderPageState();
}

enum _Step { previous, next }

enum _ReaderPane { contents, settings }

const _pageAnimation = Duration(milliseconds: 220);

/// 翻页模式下页眉 / 页脚的高度：系统字号不放大时为 28，放大后加上一行文字多出的高度。
double _marginExtent(BuildContext context, TextStyle style) {
  final merged = boldAwareStyle(
    context,
    DefaultTextStyle.of(context).style.merge(style),
  );
  double line(TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: '章', style: merged),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  return 28 +
      math.max(
        0,
        line(MediaQuery.textScalerOf(context)) - line(TextScaler.noScaling),
      );
}

/// 当前阅读位置（供进度条与页脚使用，滚动时不必重建整章）。
typedef _Progress = ({int position, bool atEnd});

extension on _Progress {
  int percentOf(int length) => atEnd || length == 0
      ? 100
      : (position * 100 / length).floor().clamp(0, 100);
}

class _NovelReaderPageState extends ConsumerState<NovelReaderPage> {
  late String _unitId = widget.unitId;

  /// 章节排版完成后要跳到的位置；-1 表示章节末尾。
  int? _pendingPosition;

  /// 当前位置（章节内字符偏移）。重新排版（改字号、改窗口大小）时据此保持位置。
  int _position = 0;
  final _progress = ValueNotifier<_Progress>((position: 0, atEnd: false));

  bool _showToolbar = false;
  _ReaderPane? _readerPane;
  NovelReaderMode? _mode;
  NovelReaderPreferences? _layoutPrefs;
  NovelReadingProgress? _lastReported;

  final _focusNode = FocusNode(debugLabel: 'NovelReader');

  // 翻页模式
  PageController? _pageController;
  List<NovelPage>? _pages;
  Object? _pagesKey;

  /// 滚动模式上次排版时的宽度与文字缩放；变化后（改窗口大小、旋转）按字符偏移恢复位置。
  (double, TextScaler, bool)? _scrollLayout;
  Size _pageArea = Size.zero;
  int _pageIndex = 0;
  bool _onTrailer = false;

  // 滚动模式
  ScrollController? _scrollController;
  final _contentKey = GlobalKey(debugLabel: 'novel-content');
  final _titleKey = GlobalKey(debugLabel: 'novel-title');
  List<GlobalKey> _blockKeys = const [];

  @override
  void initState() {
    super.initState();
    _pendingPosition = math.max(0, widget.initialPosition);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _pageController?.dispose();
    _scrollController?.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _disposeLater(ChangeNotifier? notifier) {
    if (notifier == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => notifier.dispose());
  }

  // ---------------------------------------------------------------------------
  // 数据

  String get _sourceId => widget.sourceId;

  AsyncValue<Detail> get _detail =>
      ref.read(novelReaderDetailProvider(_sourceId, widget.itemId));

  List<Unit> get _chapters => switch (_detail) {
    AsyncData(:final value) => readingOrder(value, _unitId),
    _ => const [],
  };

  Unit? _neighbor(int delta) {
    final chapters = _chapters;
    final i = chapters.indexWhere((u) => u.id == _unitId);
    if (i < 0) return null;
    final j = i + delta;
    return j >= 0 && j < chapters.length ? chapters[j] : null;
  }

  NovelChapter? get _chapter => ref
      .read(novelReaderChapterProvider(_sourceId, widget.itemId, _unitId))
      .value;

  NovelReaderPreferences get _prefs =>
      ref.read(novelReaderSettingsProvider).value ??
      const NovelReaderPreferences();

  NovelReaderMode get _currentMode => _mode ?? _prefs.mode;

  // ---------------------------------------------------------------------------
  // 章节与位置

  void _openChapter(Unit unit, {int position = 0}) {
    setState(() {
      _unitId = unit.id;
      _pendingPosition = position;
      _position = 0;
      _onTrailer = false;
      _resetControllers();
    });
    _progress.value = (position: 0, atEnd: false);
  }

  void _resetControllers() {
    _disposeLater(_pageController);
    _pageController = null;
    _disposeLater(_scrollController);
    _scrollController = null;
    _pages = null;
    _pagesKey = null;
    _scrollLayout = null;
    _pageIndex = 0;
  }

  void _setPosition(int position, {required bool atEnd}) {
    _position = position;
    _progress.value = (position: position, atEnd: atEnd);
    _report();
  }

  void _report() {
    final chapter = _chapter;
    if (chapter == null || _pendingPosition != null || _mode == null) return;
    final title = _chapters.where((u) => u.id == _unitId).firstOrNull?.title;
    final p = _progress.value;
    final progress = NovelReadingProgress(
      sourceId: _sourceId,
      itemId: widget.itemId,
      unitId: _unitId,
      unitTitle: title,
      position: p.position.clamp(0, chapter.length),
      length: chapter.length,
      atEnd: p.atEnd,
    );
    if (progress == _lastReported) return;
    _lastReported = progress;
    final NovelProgressCallback sink =
        widget.onProgress ?? ref.read(novelReaderProgressSinkProvider);
    sink(progress);
  }

  final _detailNavigation = DetailNavigation();

  void _openDetail() => _detailNavigation.open(
    context,
    location: NovelRoutes.detail(_sourceId, widget.itemId),
    pattern: NovelRoutes.detailPattern,
    sourceId: _sourceId,
    itemId: widget.itemId,
    prepare: () {
      // 滚动更新和停止时都已即时计算字符位置。
      _report();
      return ref.read(novelReaderProgressRecorderProvider).flush();
    },
  );

  void _retryChapters() =>
      ref.invalidate(novelReaderDetailProvider(_sourceId, widget.itemId));

  bool _chaptersUnavailable() {
    switch (_detail) {
      case AsyncError():
        _retryChapters();
        _toast(context.l10n.chapterListRetrying);
        return true;
      case AsyncData():
        return false;
      default:
        _toast(context.l10n.chapterListLoading);
        return true;
    }
  }

  void _nextChapter() {
    if (_chaptersUnavailable()) return;
    final next = _neighbor(1);
    if (next == null) {
      _toast(context.l10n.alreadyLastChapter);
      return;
    }
    _openChapter(next);
  }

  void _previousChapter({bool toEnd = true}) {
    if (_chaptersUnavailable()) return;
    final prev = _neighbor(-1);
    if (prev == null) {
      _toast(context.l10n.alreadyFirstChapter);
      return;
    }
    _openChapter(prev, position: toEnd ? -1 : 0);
  }

  /// iOS 没有提示条（ios.md §4.6）：首末章由不可点的按钮与末页表示；章节列表
  /// 取不到时显示控件，状态写在章节名的位置（[readerChapterStatus]）。
  void _toast(String message) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      if (_detail is! AsyncData && !_showToolbar) {
        setState(() => _showToolbar = true);
      }
      return;
    }
    showAppMessage(
      context,
      replace: true,
      content: Text(message),
      duration: const Duration(seconds: 1),
    );
  }

  // ---------------------------------------------------------------------------
  // 导航（键盘 / 点击区域 / 滚轮 / 工具栏共用）

  void _step(_Step step) {
    if (_chapter == null) return;
    if (_currentMode == NovelReaderMode.paged) {
      final c = _pageController;
      final pages = _pages;
      if (c == null || !c.hasClients || pages == null) return;
      final current = _onTrailer ? pages.length : _pageIndex;
      if (step == _Step.next) {
        if (current >= pages.length) {
          _nextChapter();
        } else {
          c.animateToPage(
            current + 1,
            duration: _pageAnimation,
            curve: Curves.easeOut,
          );
        }
      } else if (current == 0) {
        _previousChapter();
      } else {
        c.animateToPage(
          current - 1,
          duration: _pageAnimation,
          curve: Curves.easeOut,
        );
      }
      return;
    }
    final c = _scrollController;
    if (c == null || !c.hasClients) return;
    final pos = c.position;
    final delta = pos.viewportDimension * 0.85;
    if (step == _Step.next) {
      if (pos.pixels >= pos.maxScrollExtent - 1) {
        _nextChapter();
      } else {
        c.animateTo(
          math.min(pos.pixels + delta, pos.maxScrollExtent),
          duration: _pageAnimation,
          curve: Curves.easeOut,
        );
      }
    } else if (pos.pixels <= pos.minScrollExtent + 1) {
      _previousChapter();
    } else {
      c.animateTo(
        math.max(pos.pixels - delta, pos.minScrollExtent),
        duration: _pageAnimation,
        curve: Curves.easeOut,
      );
    }
  }

  /// 跳到章节开头 / 末尾。
  void _jumpToEdge({required bool end}) {
    if (_currentMode == NovelReaderMode.paged) {
      final pages = _pages;
      if (pages == null || pages.isEmpty) return;
      _pageController?.jumpToPage(end ? pages.length - 1 : 0);
    } else {
      final c = _scrollController;
      if (c == null || !c.hasClients) return;
      c.jumpTo(end ? c.position.maxScrollExtent : 0);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    _Step? step;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp) {
      step = _Step.previous;
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown) {
      step = _Step.next;
    } else if (key == LogicalKeyboardKey.space) {
      step = shift ? _Step.previous : _Step.next;
    } else if (key == LogicalKeyboardKey.home) {
      _jumpToEdge(end: false);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.end) {
      _jumpToEdge(end: true);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.escape && _readerPane != null) {
      setState(() => _readerPane = null);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.escape && _showToolbar) {
      setState(() => _showToolbar = false);
      return KeyEventResult.handled;
    }
    if (step == null) return KeyEventResult.ignored;
    _step(step);
    return KeyEventResult.handled;
  }

  /// [size] 是阅读区（手势区域）本身的尺寸：宽窗口下阅读区比整页窄。
  void _onTapUp(TapUpDetails details, Size? size) {
    if (size == null) return;
    final paged = _currentMode == NovelReaderMode.paged;
    final pos = details.localPosition;
    final fraction = paged ? pos.dx / size.width : pos.dy / size.height;
    if (fraction > 1 / 3 && fraction < 2 / 3) {
      setState(() => _showToolbar = !_showToolbar);
      return;
    }
    if (_showToolbar) {
      setState(() => _showToolbar = false);
      return;
    }
    _step(fraction <= 1 / 3 ? _Step.previous : _Step.next);
  }

  /// 进度条：翻页模式为页码，滚动模式为滚动比例。
  void _seek(double value) {
    if (_currentMode == NovelReaderMode.paged) {
      _pageController?.jumpToPage(value.round());
    } else {
      final c = _scrollController;
      if (c == null || !c.hasClients) return;
      c.jumpTo(value * c.position.maxScrollExtent);
    }
  }

  // ---------------------------------------------------------------------------
  // 滚动模式的位置

  /// 视口顶部所在的字符偏移，以及是否已看到章节末尾。
  _Progress? _scrollProgress(NovelChapter chapter) {
    final c = _scrollController;
    final content = _contentKey.currentContext?.findRenderObject();
    if (c == null || !c.hasClients || content is! RenderBox) return null;
    final top = c.offset;
    final bottom = top + c.position.viewportDimension;
    int? position;
    var lastBottom = 0.0;
    for (var i = 0; i < chapter.blocks.length && i < _blockKeys.length; i++) {
      final box = _blockKeys[i].currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero, ancestor: content).dy;
      lastBottom = y + box.size.height;
      if (position == null && lastBottom > top + 1) {
        var offset = 0;
        final block = chapter.blocks[i];
        if (block is NovelParagraph && box is RenderParagraph && top > y) {
          final indent = NovelTextStyles.indented(block, 0)
              ? novelIndent.length
              : 0;
          final p = box.getPositionForOffset(Offset(0, top - y));
          offset = (p.offset - indent).clamp(0, block.length);
        }
        position = top <= 1 ? 0 : chapter.startOf(i) + offset;
      }
    }
    return (
      position: position ?? chapter.length,
      atEnd: lastBottom <= bottom + 1,
    );
  }

  void _jumpScrollTo(NovelChapter chapter, int position) {
    final c = _scrollController;
    final content = _contentKey.currentContext?.findRenderObject();
    if (c == null || !c.hasClients || content is! RenderBox) return;
    final max = c.position.maxScrollExtent;
    if (position < 0) {
      c.jumpTo(max);
      return;
    }
    if (position == 0 || chapter.blocks.isEmpty) {
      c.jumpTo(0);
      return;
    }
    final (i, offset) = chapter.locate(position);
    final box = _blockKeys[i].currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    var y = box.localToGlobal(Offset.zero, ancestor: content).dy;
    final block = chapter.blocks[i];
    if (block is NovelParagraph && box is RenderParagraph) {
      final indent = NovelTextStyles.indented(block, 0)
          ? novelIndent.length
          : 0;
      y += box
          .getOffsetForCaret(
            TextPosition(offset: offset == 0 ? 0 : offset + indent),
            Rect.zero,
          )
          .dy;
    }
    c.jumpTo(y.clamp(0, max));
  }

  bool _onScroll(ScrollNotification n, NovelChapter chapter) {
    if (n.depth != 0 || _pendingPosition != null) return false;
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      if (_scrollProgress(chapter) case final p?) {
        _setPosition(p.position, atEnd: p.atEnd);
      }
    }
    return false;
  }

  /// 滚动模式：排版完成后应用待跳转的位置。
  void _applyScrollPending(NovelChapter chapter) {
    final pending = _pendingPosition;
    if (pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingPosition != pending) return;
      if (_chapter != chapter) return;
      _jumpScrollTo(chapter, pending);
      _pendingPosition = null;
      if (_scrollProgress(chapter) case final p?) {
        // 恢复到的位置以记录值为准（视口顶部取到的偏移可能落在行首）。
        _setPosition(
          pending >= 0 && !p.atEnd ? pending : p.position,
          atEnd: p.atEnd,
        );
      }
    });
  }

  // ---------------------------------------------------------------------------
  // 翻页模式

  List<NovelPage> _paginate(
    NovelChapter chapter,
    NovelTextStyles styles,
    Size area,
  ) {
    final key = (
      chapter,
      styles.prefs.fontSize,
      styles.prefs.lineHeight,
      styles.prefs.paragraphSpacing,
      styles.prefs.margin,
      styles.prefs.font,
      styles.textScaler,
      styles.boldText,
      area,
    );
    _pageArea = area;
    final cached = _pages;
    if (cached != null && key == _pagesKey) return cached;
    final pages = paginateNovel(chapter, styles, area);
    _pages = pages;
    _pagesKey = key;
    final pending = _pendingPosition;
    final target = pending == null
        ? novelPageOf(pages, _position)
        : (pending < 0 ? pages.length - 1 : novelPageOf(pages, pending));
    _pageIndex = math.max(0, target);
    _onTrailer = false;
    final c = _pageController;
    if (c == null) {
      _pageController = PageController(initialPage: _pageIndex);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && c.hasClients) c.jumpToPage(_pageIndex);
      });
    }
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pendingPosition != pending || _pages != pages) return;
        _pendingPosition = null;
        final start = pages.isEmpty ? 0 : pages[_pageIndex].start;
        _setPosition(
          pending > 0
              ? math.max(start, math.min(pending, chapter.length))
              : start,
          atEnd: _pageIndex >= pages.length - 1,
        );
      });
    }
    return pages;
  }

  void _onPageChanged(int i, List<NovelPage> pages, NovelChapter chapter) {
    if (_pendingPosition != null) return;
    if (i >= pages.length) {
      _onTrailer = true;
      _setPosition(chapter.length, atEnd: true);
      if (_detail is AsyncData && _neighbor(1) != null) _nextChapter();
      return;
    }
    _onTrailer = false;
    _pageIndex = i;
    _setPosition(pages[i].start, atEnd: i >= pages.length - 1);
  }

  // ---------------------------------------------------------------------------
  // 构建

  void _ensureMode(NovelReaderPreferences prefs) {
    if (_mode != prefs.mode) {
      if (_mode != null) _pendingPosition ??= _position;
      _mode = prefs.mode;
      _resetControllers();
    }
    final layout = _layoutPrefs;
    if (layout != null &&
        !layout.sameLayout(prefs) &&
        prefs.mode == NovelReaderMode.scroll) {
      _pendingPosition ??= _position;
    }
    _layoutPrefs = prefs;
    if (prefs.mode == NovelReaderMode.scroll) {
      _scrollController ??= ScrollController();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(novelReaderSettingsProvider);
    final detail = ref.watch(
      novelReaderDetailProvider(_sourceId, widget.itemId),
    );
    final chapterAsync = ref.watch(
      novelReaderChapterProvider(_sourceId, widget.itemId, _unitId),
    );
    // 章节列表晚于正文到达时，补报带标题的进度。
    ref.listen(novelReaderDetailProvider(_sourceId, widget.itemId), (_, next) {
      if (next is AsyncData) _report();
    });

    final prefs = settings.value ?? const NovelReaderPreferences();
    final theme = prefs.theme;
    final chapters = switch (detail) {
      AsyncData(:final value) => readingOrder(value, _unitId),
      _ => const <Unit>[],
    };
    final unit = chapters.where((u) => u.id == _unitId).firstOrNull;
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    final material = style == AppPlatformStyle.material;
    final cupertino = style == AppPlatformStyle.cupertino;
    final paper = switch (style) {
      AppPlatformStyle.material => theme.materialPaper,
      AppPlatformStyle.cupertino => theme.cupertinoPaper,
      AppPlatformStyle.fluent => theme.paper,
    };
    // iOS 的正文开头与页眉带书名。
    final heading = cupertino
        ? [detail.value?.title, unit?.title].whereType<String>().join(' · ')
        : unit?.title ?? '';
    final styles = NovelTextStyles(
      prefs,
      paper: paper,
      titleStyle: material
          ? Theme.of(context).textTheme.bodyMedium!
                .copyWith(fontSize: 13, color: paper.muted)
          : cupertino
          ? TextStyle(
              fontSize: 13,
              color: paper.muted,
              fontFamily: prefs.font.families?.first ?? appleSystemFont,
              fontFamilyFallback: prefs.font.families,
              fontWeight: systemWeight(context, null),
            )
          : null,
      textScaler: MediaQuery.textScalerOf(context),
      boldText: MediaQuery.boldTextOf(context) || SystemBoldText.of(context),
      systemFont: cupertino ? appleSystemFont : null,
      explicitBold: SystemBoldText.explicitOf(context),
      fontFallback: fluent
          ? [
              'Segoe UI Variable',
              ...windowsCjkFontFallback(Localizations.maybeLocaleOf(context)),
            ]
          : const [],
    );

    final Widget body;
    if (settings is AsyncData) {
      body = switch (chapterAsync) {
        AsyncData(:final value) => _buildReader(styles, value, heading),
        AsyncError(:final error) => SourceErrorView(
          error: error,
          sourceId: _sourceId,
          onRetry: () => ref.invalidate(
            novelReaderChapterProvider(_sourceId, widget.itemId, _unitId),
          ),
        ),
        _ => const Center(child: NativeSpinner(child: AppProgressRing())),
      };
    } else {
      body = const Center(child: NativeSpinner(child: AppProgressRing()));
    }

    final chapter = chapterAsync.value;
    // 正文无法显示（加载中 / 失败 / 空章节）时没有点击区域可以呼出工具栏，
    // 始终显示工具栏，保证能返回、换章或打开目录。
    final readable =
        settings is AsyncData &&
        chapter != null &&
        chapter.blocks.isNotEmpty &&
        chapterAsync is AsyncData;
    final showToolbar = _showToolbar || !readable;
    if (fluent) {
      final title = [
        detail.value?.title,
        unit?.title,
      ].whereType<String>().join(' · ');
      final nativeCaption =
          WindowCaptionScope.maybeOf(context)?.caption != null;
      void toggleSettings() => setState(() {
        _readerPane = _readerPane == _ReaderPane.settings
            ? null
            : _ReaderPane.settings;
      });
      return WindowCaptionContent(
        title: title.isEmpty ? context.l10n.novelReading : title,
        onDetail: _openDetail,
        onSettings: toggleSettings,
        settingsSelected: _readerPane != null,
        child: Scaffold(
          backgroundColor: theme.background,
          body: Focus(
            focusNode: _focusNode,
            autofocus: true,
            onKeyEvent: _onKey,
            child: Column(
              children: [
                if (!nativeCaption)
                  Row(
                    children: [
                      AppIconButton(
                        label: context.l10n.back,
                        icon: Icon(Icons.arrow_back, color: theme.foreground),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.foreground),
                        ),
                      ),
                      if (MediaQuery.sizeOf(context).width >=
                          windowDetailMinWidth) ...[
                        WindowCaptionButton(
                          label: context.l10n.details,
                          onPressed: _openDetail,
                          foreground: theme.foreground,
                        ),
                        const SizedBox(width: 8),
                      ],
                      WindowReadingSettingsButton(
                        onPressed: toggleSettings,
                        selected: _readerPane != null,
                        foreground: theme.foreground,
                      ),
                    ],
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final paneInset =
                          constraints.maxWidth >= 650 && _readerPane != null
                          ? 320.0
                          : 0.0;
                      return Stack(
                        children: [
                          Positioned.fill(
                            right: paneInset,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: 640 + styles.padding.horizontal,
                                ),
                                child: SizedBox.expand(child: body),
                              ),
                            ),
                          ),
                          if (showToolbar)
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: paneInset,
                              child: _BottomBar(
                                progress: _progress,
                                chapterLength: chapter?.length ?? 0,
                                pageCount: prefs.mode == NovelReaderMode.paged
                                    ? _pages?.length
                                    : null,
                                pageIndex: () => _pageIndex,
                                scrollFraction: _scrollFraction,
                                hasPrevious:
                                    _neighbor(-1) != null ||
                                    detail is AsyncError,
                                hasNext:
                                    _neighbor(1) != null ||
                                    detail is AsyncError,
                                onSeek: _seek,
                                onPrevious: () =>
                                    _previousChapter(toEnd: false),
                                onNext: _nextChapter,
                              ),
                            ),
                          if (_readerPane case final pane?)
                            Align(
                              alignment: Alignment.centerRight,
                              child: SizedBox(
                                key: const ValueKey('novel-reader-pane'),
                                width: 320,
                                height: double.infinity,
                                child: ColoredBox(
                                  color: f.FluentTheme.of(context)
                                      .resources
                                      .solidBackgroundFillColorBase,
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: 8,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: FluentSelectorBar(
                                                selected: pane,
                                                segments: [
                                                  AppSegment(
                                                    value: _ReaderPane.contents,
                                                    label: Text(
                                                      context.l10n
                                                          .contentsCount(
                                                            chapters.length,
                                                          ),
                                                    ),
                                                  ),
                                                  AppSegment(
                                                    value: _ReaderPane.settings,
                                                    label: Text(
                                                      context
                                                          .l10n
                                                          .readingSettings,
                                                    ),
                                                  ),
                                                ],
                                                onChanged: (value) => setState(
                                                  () => _readerPane = value,
                                                ),
                                              ),
                                            ),
                                            AppIconButton(
                                              key: const ValueKey(
                                                'novel-reader-pane-close',
                                              ),
                                              label: context
                                                  .l10n
                                                  .collapseReadingPane,
                                              icon: const Icon(
                                                Icons.close,
                                                size: 14,
                                              ),
                                              onPressed: () => setState(
                                                () => _readerPane = null,
                                              ),
                                            ),
                                          ],
                                        ),
                                        Expanded(
                                          child: pane == _ReaderPane.settings
                                              ? _SettingsSheet(
                                                  onMouseModeSelected:
                                                      _focusNode.requestFocus,
                                                )
                                              : _Contents(
                                                  chapters: chapters,
                                                  current: chapters.indexWhere(
                                                    (u) => u.id == _unitId,
                                                  ),
                                                  onPick: (picked) {
                                                    setState(
                                                      () => _readerPane = null,
                                                    );
                                                    if (picked.id != _unitId) {
                                                      _openChapter(picked);
                                                    }
                                                  },
                                                ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (material) {
      final pages = prefs.mode == NovelReaderMode.paged ? _pages?.length : null;
      return MaterialReaderFrame(
        background: paper.background,
        pageTheme: appThemeOf(context, paper.brightness),
        focusNode: _focusNode,
        onKeyEvent: _onKey,
        showControls: showToolbar,
        title: detail.value?.title ?? '',
        subtitle: unit?.title ?? '',
        onContents: () => _showSheet(chapters, 0),
        onSettings: () => _showSheet(chapters, 1),
        controls: ValueListenableBuilder(
          valueListenable: _progress,
          builder: (context, p, _) => ReaderControlBar(
            // 整章一屏放得下时没有滚动距离，按已读完显示。
            value: pages != null
                ? _pageIndex.toDouble()
                : p.atEnd
                ? 1
                : _scrollFraction(),
            max: pages == null ? (readable ? 1 : 0) : pages - 1,
            divisions: pages != null && pages > 1 ? pages - 1 : null,
            sliderLabel: context.l10n.chapterProgress,
            caption: readable ? '${p.percentOf(chapter.length)}%' : '',
            captionOf: (v) => pages == null
                ? '${(v * 100).round()}%'
                : '${v.round() + 1} / $pages',
            onSeek: _seek,
            // 章节列表失败时保持可点，点击即重试。
            onPrevious: _neighbor(-1) != null || detail is AsyncError
                ? () => _previousChapter(toEnd: false)
                : null,
            onNext: _neighbor(1) != null || detail is AsyncError
                ? _nextChapter
                : null,
          ),
        ),
        body: SafeArea(child: body),
      );
    }
    final pages = prefs.mode == NovelReaderMode.paged ? _pages?.length : null;
    final glass = paper.brightness == Brightness.dark
        ? CupertinoGlassStyle.dark
        : CupertinoGlassStyle.light;
    return CupertinoReaderFrame(
      background: paper.background,
      pageTheme: appThemeOf(context, paper.brightness),
      glass: glass,
      focusNode: _focusNode,
      onKeyEvent: _onKey,
      showControls: showToolbar,
      title: detail.value?.title ?? '',
      subtitle: unit?.title ?? readerChapterStatus(detail, context.l10n),
      settingsIcon: Icons.format_size_rounded,
      onContents: () => _showContents(chapters),
      onSettings: () async {
        if (await showCupertinoNovelSettings(context) == true && mounted) {
          await _showContents(chapters);
        }
      },
      controls: (glass) => ValueListenableBuilder(
        valueListenable: _progress,
        builder: (context, p, _) => CupertinoReaderBar(
          glass: glass,
          tinted: true,
          // 整章一屏放得下时没有滚动距离，按已读完显示。
          value: pages != null
              ? _pageIndex.toDouble()
              : p.atEnd
              ? 1
              : _scrollFraction(),
          max: pages == null ? (readable ? 1 : 0) : pages - 1,
          divisions: pages != null && pages > 1 ? pages - 1 : null,
          sliderLabel: context.l10n.chapterProgress,
          start: !readable
              ? ''
              : pages == null
              ? '${p.percentOf(chapter.length)}%'
              : '${_pageIndex + 1}',
          startOf: (v) =>
              pages == null ? '${(v * 100).round()}%' : '${v.round() + 1}',
          end: readable && pages != null ? '$pages' : '',
          widest: pages == null ? '100%' : '$pages',
          captionOf: (v) => pages == null
              ? '${(v * 100).round()}%'
              : '${v.round() + 1} / $pages',
          onSeek: _seek,
          // 章节列表失败时保持可点，点击即重试。
          onPrevious: _neighbor(-1) != null || detail is AsyncError
              ? () => _previousChapter(toEnd: false)
              : null,
          onNext: _neighbor(1) != null || detail is AsyncError
              ? _nextChapter
              : null,
        ),
      ),
      body: SafeArea(child: body),
    );
  }

  double _scrollFraction() {
    final controller = _scrollController;
    if (controller == null ||
        !controller.hasClients ||
        !controller.position.hasContentDimensions) {
      return 0;
    }
    final max = controller.position.maxScrollExtent;
    return max <= 0 ? 0 : (controller.offset / max).clamp(0, 1);
  }

  Widget _buildReader(
    NovelTextStyles styles,
    NovelChapter chapter,
    String heading,
  ) {
    _ensureMode(styles.prefs);
    if (chapter.blocks.isEmpty) {
      _pendingPosition = null;
      return _endOfChapter(styles, context.l10n.chapterEmpty);
    }
    final reader = styles.prefs.mode == NovelReaderMode.paged
        ? _buildPaged(styles, chapter, heading)
        : _buildScroll(styles, chapter, heading);
    return Semantics(
      label: context.l10n.novelReadingArea,
      customSemanticsActions:
          AppPlatformStyle.of(context) == AppPlatformStyle.cupertino &&
              !_showToolbar
          ? {
              CustomSemanticsAction(label: context.l10n.showControls): () =>
                  setState(() => _showToolbar = true),
            }
          : null,
      child: Builder(
        builder: (area) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _onTapUp(details, area.size),
          child: reader,
        ),
      ),
    );
  }

  Widget _endOfChapter(NovelTextStyles styles, String message) {
    final end = _EndOfChapter(
      message: message,
      color: styles.paper.muted,
      chapters: _detail,
      next: _neighbor(1),
      onNext: _nextChapter,
      onRetryChapters: _retryChapters,
    );
    if (AppPlatformStyle.of(context) != AppPlatformStyle.fluent) return end;
    // 按钮画在阅读背景上，配色跟阅读背景的明暗走，而不是跟应用主题：
    // 应用为深色、阅读背景为白色时，按钮文字不能是白色。
    return f.FluentTheme(
      data: buildFluentTheme(
        styles.prefs.theme.brightness,
        null,
        MediaQuery.highContrastOf(context),
      ),
      child: end,
    );
  }

  Widget _block(
    NovelTextStyles styles,
    NovelChapter chapter,
    int i, {
    Key? key,
  }) {
    return switch (chapter.blocks[i]) {
      final NovelParagraph p => _ghost(
        RichText(
          key: key,
          text: styles.paragraph(p),
          textScaler: styles.textScaler,
        ),
      ),
      final NovelImage img => KeyedSubtree(
        key: key,
        child: switch (chapter.localImages) {
          // 已下载的章节：只从本地文件加载，没有的显示占位，不发起网络请求（architecture §4.5）。
          final local? => _LocalNovelImageView(
            path: local[img.url],
            alt: img.alt,
          ),
          null => _NovelImageView(
            sourceId: _sourceId,
            image: ImageRef(url: img.url, headers: chapter.imageHeaders),
            alt: img.alt,
          ),
        },
      ),
      NovelDivider() => SizedBox(
        key: key,
        height: styles.dividerExtent,
        child: nativeShellOf(context)
            ? null
            : Center(child: AppDivider(color: styles.paper.muted)),
      ),
    };
  }

  Widget _buildScroll(
    NovelTextStyles styles,
    NovelChapter chapter,
    String heading,
  ) {
    if (_blockKeys.length != chapter.blocks.length) {
      _blockKeys = [
        for (var i = 0; i < chapter.blocks.length; i++)
          GlobalKey(debugLabel: 'novel-block-$i'),
      ];
    }
    final gap = styles.paragraphGap;
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = (
          constraints.maxWidth,
          styles.textScaler,
          styles.boldText,
        );
        if (_scrollLayout != null && _scrollLayout != layout) {
          _pendingPosition ??= _position;
        }
        _scrollLayout = layout;
        _applyScrollPending(chapter);
        return _scrollView(styles, chapter, heading, gap);
      },
    );
  }

  Widget _scrollView(
    NovelTextStyles styles,
    NovelChapter chapter,
    String heading,
    double gap,
  ) {
    final native = nativeShellOf(context);
    final title = TextSpan(text: heading, style: styles.chapterTitle);
    final controller = _scrollController!;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _onScroll(n, chapter),
      child: SingleChildScrollView(
        key: ValueKey('scroll-$_unitId'),
        controller: _scrollController,
        child: _scrollPieces(
          native ? controller : null,
          styles,
          chapter,
          title,
          Padding(
            key: _contentKey,
            padding: styles.padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 章节列表晚到时标题行也已占位，正文不会因此下移。
                _ghost(
                  RichText(
                    key: _titleKey,
                    text: title,
                    textScaler: styles.textScaler,
                  ),
                ),
                SizedBox(
                  height: styles.titleStyle == null
                      ? gap + styles.prefs.fontSize
                      : 14,
                ),
                for (var i = 0; i < chapter.blocks.length; i++) ...[
                  if (i > 0) SizedBox(height: gap),
                  _block(styles, chapter, i, key: _blockKeys[i]),
                ],
                const SizedBox(height: 32),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 160),
                  child: _endOfChapter(styles, context.l10n.chapterEnd),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// iOS 26 起正文由系统画（docs/design/ios.md §13）：[child] 只负责排版。
  Widget _scrollPieces(
    ScrollController? controller,
    NovelTextStyles styles,
    NovelChapter chapter,
    TextSpan title,
    Widget child,
  ) => controller == null
      ? child
      : NativeScrollPieces(
          controller: controller,
          blocks: [
            _titleKey,
            for (final (i, block) in chapter.blocks.indexed)
              block is NovelImage ? null : _blockKeys[i],
          ],
          piecesOf: (i, width) => i == 0
              ? _lines(styles, title, width)
              : _pieces(styles, chapter.blocks[i - 1], width),
          child: child,
        );

  Widget _ghost(Widget child) =>
      nativeShellOf(context) ? NativeTextGhost(child: child) : child;

  List<NativePiece> _lines(
    NovelTextStyles styles,
    TextSpan span,
    double width, {
    double top = 0,
  }) => nativeTextLines(
    span,
    width: width,
    textScaler: styles.textScaler,
    family: styles.prefs.font.families?.first,
    top: top,
  );

  /// 段落 [start]–[end] 或分隔线；图片另外显示。
  List<NativePiece> _pieces(
    NovelTextStyles styles,
    NovelBlock block,
    double width, {
    double top = 0,
    int start = 0,
    int? end,
  }) => switch (block) {
    final NovelParagraph p => _lines(
      styles,
      styles.paragraph(p, start, end),
      width,
      top: top,
    ),
    NovelDivider() => [
      (
        top: top + styles.dividerExtent / 2,
        left: 0,
        width: width,
        height: 1,
        node: BloomNativeSpacer(minLength: 0)
            .frame(width: width, height: 1)
            .background(styles.paper.muted),
      ),
    ],
    NovelImage() => const [],
  };

  /// 翻页模式的一页：页眉、正文与页码都由系统画，[page] 只负责排版。
  Widget _nativePage(
    NovelTextStyles styles,
    NovelChapter chapter,
    NovelPage page, {
    required TextStyle header,
    required String heading,
    required double headerExtent,
    required TextStyle footer,
    required String number,
    required double footerExtent,
    required Widget child,
  }) {
    final pad = styles.padding;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - pad.horizontal;
        var y = pad.top + headerExtent;
        final body = <NativePiece>[];
        for (final (k, f) in page.fragments.indexed) {
          if (k > 0) y += styles.paragraphGap;
          final block = chapter.blocks[f.block];
          body.addAll(
            _pieces(styles, block, width, top: y, start: f.start, end: f.end),
          );
          y += switch (block) {
            final NovelParagraph p => _heightOf(
              styles,
              styles.paragraph(p, f.start, f.end),
              width,
            ),
            NovelDivider() => styles.dividerExtent,
            NovelImage() => _pageArea.height,
          };
        }
        final end = TextPainter(
          text: TextSpan(text: number, style: footer),
          textDirection: TextDirection.ltr,
          textScaler: styles.textScaler,
        )..layout();
        final right = width - end.width;
        end.dispose();
        BloomNativeNode line(String text, TextStyle style) =>
            BloomNativeRichTextEditor(
              readOnly: true,
              selectable: false,
              runs: [
                BloomNativeRichTextRun(
                  text: text,
                  fontSize: styles.textScaler.scale(style.fontSize ?? 12),
                  fontWeight: (style.fontWeight ?? FontWeight.normal).value,
                  color: style.color,
                ),
              ],
            );
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            NativePieces([
              if (heading.isNotEmpty)
                (
                  top: pad.top,
                  left: pad.left,
                  // 放不下时由系统截断。
                  width: width,
                  height: headerExtent,
                  node: line(heading, header),
                ),
              for (final piece in body)
                (
                  top: piece.top,
                  left: pad.left + piece.left,
                  width: piece.width,
                  height: piece.height,
                  node: piece.node,
                ),
              (
                top: box.maxHeight - pad.bottom - footerExtent,
                left: pad.left + right,
                width: null,
                height: footerExtent,
                node: line(number, footer),
              ),
            ]),
          ],
        );
      },
    );
  }

  double _heightOf(NovelTextStyles styles, TextSpan span, double width) {
    final painter = styles.painter(span, width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  Widget _buildPaged(
    NovelTextStyles styles,
    NovelChapter chapter,
    String heading,
  ) {
    final pad = styles.padding;
    final muted = TextStyle(color: styles.paper.muted, fontSize: 12);
    final headerExtent = _marginExtent(context, styles.titleStyle ?? muted);
    final footerExtent = _marginExtent(context, muted);
    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Size(
          constraints.maxWidth - pad.horizontal,
          constraints.maxHeight - pad.vertical - headerExtent - footerExtent,
        );
        final pages = _paginate(chapter, styles, area);
        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) {
              return;
            }
            GestureBinding.instance.pointerSignalResolver.register(
              event,
              (e) => _step(
                (e as PointerScrollEvent).scrollDelta.dy > 0
                    ? _Step.next
                    : _Step.previous,
              ),
            );
          },
          child: PageView.builder(
            key: ValueKey('paged-$_unitId'),
            controller: _pageController,
            itemCount: pages.length + 1,
            onPageChanged: (i) => _onPageChanged(i, pages, chapter),
            itemBuilder: (context, i) {
              if (i >= pages.length) {
                return _endOfChapter(styles, context.l10n.chapterEnd);
              }
              final page = Padding(
                padding: pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: headerExtent,
                      child: _ghost(
                        Text(
                          heading,
                          style: styles.titleStyle ?? muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          maxHeight: double.infinity,
                          child: _pageContent(styles, chapter, pages[i]),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: footerExtent,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: _ghost(
                          Text('${i + 1} / ${pages.length}', style: muted),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              if (!nativeShellOf(context)) return page;
              return _nativePage(
                styles,
                chapter,
                pages[i],
                header: styles.titleStyle ?? muted,
                heading: heading,
                headerExtent: headerExtent,
                footer: muted,
                number: '${i + 1} / ${pages.length}',
                footerExtent: footerExtent,
                child: page,
              );
            },
          ),
        );
      },
    );
  }

  Widget _pageContent(
    NovelTextStyles styles,
    NovelChapter chapter,
    NovelPage page,
  ) {
    final children = <Widget>[];
    for (final (k, f) in page.fragments.indexed) {
      if (k > 0) children.add(SizedBox(height: styles.paragraphGap));
      final block = chapter.blocks[f.block];
      children.add(switch (block) {
        final NovelParagraph p => _ghost(
          RichText(
            text: styles.paragraph(p, f.start, f.end),
            textScaler: styles.textScaler,
          ),
        ),
        NovelImage() => SizedBox(
          height: _pageArea.height,
          child: _block(styles, chapter, f.block),
        ),
        NovelDivider() => _block(styles, chapter, f.block),
      });
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  // ---------------------------------------------------------------------------
  // 目录与设置

  Future<void> _showContents(List<Unit> chapters) async {
    if (chapters.isEmpty) {
      _chaptersUnavailable();
      return;
    }
    final current = chapters.indexWhere((u) => u.id == _unitId);
    final picked = await showCupertinoReaderContents(
      context,
      chapters: chapters,
      current: current,
    );
    if (picked != null && mounted) {
      setState(() => _showToolbar = false);
      if (picked.id != _unitId) _openChapter(picked);
    }
  }

  /// 安卓的目录与阅读设置在同一个面板里（画板 A1-24）；[tab] 为先显示的一页。
  Future<void> _showSheet(List<Unit> chapters, int tab) async {
    if (tab == 0 && chapters.isEmpty) {
      _chaptersUnavailable();
      return;
    }
    final picked = await showAppSheet<Unit>(
      context: context,
      isScrollControlled: true,
      builder: (context) => NovelReaderSheet(
        chapters: chapters,
        current: chapters.indexWhere((u) => u.id == _unitId),
        initialTab: tab,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _showToolbar = false);
    if (picked.id != _unitId) _openChapter(picked);
  }
}

class _NovelImageView extends StatelessWidget {
  const _NovelImageView({
    required this.sourceId,
    required this.image,
    required this.alt,
  });

  final String sourceId;
  final ImageRef image;
  final String? alt;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 120),
    child: Center(
      child: nativeShellOf(context)
          ? Consumer(
              builder: (context, ref, _) => NativeImageView(
                image: ref.sourceImage(sourceId, image),
                color: CupertinoColors.systemGrey,
                semanticLabel: alt,
              ),
            )
          : SourceImage(
              sourceId: sourceId,
              image: image,
              fit: BoxFit.contain,
              semanticLabel: alt,
            ),
    ),
  );
}

/// 已下载章节中的正文图片：本地文件，缺失或无法解码时显示与导出相同的「［图片：alt］」占位。
class _LocalNovelImageView extends StatelessWidget {
  const _LocalNovelImageView({required this.path, required this.alt});

  final String? path;
  final String? alt;

  @override
  Widget build(BuildContext context) {
    final placeholder = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        alt == null
            ? context.l10n.imagePlaceholder
            : context.l10n.imagePlaceholderAlt(alt!),
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
    final path = this.path;
    if (nativeShellOf(context)) {
      final missing = alt == null
          ? context.l10n.imagePlaceholder
          : context.l10n.imagePlaceholderAlt(alt!);
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 120),
        child: Center(
          child: NativeImageView(
            image: path == null ? null : FileImage(File(path)),
            color: CupertinoColors.systemGrey,
            semanticLabel: alt,
            missing: missing,
          ),
        ),
      );
    }
    if (path == null) return Center(child: placeholder);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 120),
      child: Center(
        child: Image.file(
          File(path),
          fit: BoxFit.contain,
          semanticLabel: alt,
          errorBuilder: (_, _, _) => placeholder,
        ),
      ),
    );
  }
}

class _EndOfChapter extends StatelessWidget {
  const _EndOfChapter({
    required this.message,
    required this.color,
    required this.chapters,
    required this.next,
    required this.onNext,
    required this.onRetryChapters,
  });

  final String message;
  final Color color;
  final AsyncValue<Detail> chapters;
  final Unit? next;
  final VoidCallback onNext;
  final VoidCallback onRetryChapters;

  @override
  Widget build(BuildContext context) {
    final next = this.next;
    if (nativeShellOf(context)) {
      final l10n = context.l10n;
      return Center(
        child: NativeEndOfChapter(
          message: message,
          dark: color.computeLuminance() > .4,
          hint: switch (chapters) {
            AsyncError() => null,
            AsyncData() when next == null => l10n.alreadyLastChapter,
            AsyncData() => null,
            _ => l10n.chapterListLoadingEllipsis,
          },
          action: chapters is AsyncError
              ? (label: l10n.retryChapterList, onPressed: onRetryChapters)
              : chapters is AsyncData && next != null
              ? (label: l10n.nextChapterTitle(next.title), onPressed: onNext)
              : null,
        ),
      );
    }
    final muted = TextStyle(color: color);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: muted),
          const SizedBox(height: 12),
          if (chapters is AsyncError)
            ReaderEndButton(
              label: context.l10n.retryChapterList,
              onPressed: onRetryChapters,
            )
          else if (chapters is! AsyncData)
            Text(context.l10n.chapterListLoadingEllipsis, style: muted)
          else if (next != null)
            ReaderEndButton(
              label: context.l10n.nextChapterTitle(next.title),
              onPressed: onNext,
            )
          else
            Text(context.l10n.alreadyLastChapter, style: muted),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.progress,
    required this.chapterLength,
    required this.pageCount,
    required this.pageIndex,
    required this.scrollFraction,
    required this.hasPrevious,
    required this.hasNext,
    required this.onSeek,
    required this.onPrevious,
    required this.onNext,
  });

  final ValueListenable<_Progress> progress;
  final int chapterLength;

  /// 翻页模式的页数；滚动模式为 null。
  final int? pageCount;
  final int Function() pageIndex;
  final double Function() scrollFraction;
  final bool hasPrevious;
  final bool hasNext;
  final ValueChanged<double> onSeek;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SafeArea(
      top: false,
      child: Row(
        children: [
          AppIconButton(
            label: context.l10n.previousChapter,
            icon: const Icon(Icons.skip_previous),
            onPressed: hasPrevious ? onPrevious : null,
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: progress,
              builder: (context, p, _) {
                final pages = pageCount;
                final percent = p.percentOf(chapterLength);
                return Row(
                  children: [
                    Expanded(
                      child: pages != null
                          ? (pages > 1
                                ? _SeekSlider(
                                    value: pageIndex().toDouble(),
                                    max: (pages - 1).toDouble(),
                                    divisions: pages - 1,
                                    label: (v) => '${v.round() + 1} / $pages',
                                    onSeek: onSeek,
                                  )
                                : const SizedBox.shrink())
                          : _SeekSlider(
                              value: scrollFraction(),
                              max: 1,
                              label: (v) => '${(v * 100).round()}%',
                              onSeek: onSeek,
                            ),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text('$percent%', textAlign: TextAlign.center),
                    ),
                  ],
                );
              },
            ),
          ),
          AppIconButton(
            label: context.l10n.nextChapter,
            icon: const Icon(Icons.skip_next),
            onPressed: hasNext ? onNext : null,
          ),
        ],
      ),
    ),
  );
}

/// 拖动时只更新标签，松手后才跳转。
class _SeekSlider extends StatefulWidget {
  const _SeekSlider({
    required this.value,
    required this.max,
    required this.label,
    required this.onSeek,
    this.divisions,
  });

  final double value;
  final double max;
  final int? divisions;
  final String Function(double) label;
  final ValueChanged<double> onSeek;

  @override
  State<_SeekSlider> createState() => _SeekSliderState();
}

class _SeekSliderState extends State<_SeekSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final value = (_dragging ?? widget.value).clamp(0.0, widget.max);
    return AppSlider(
      semanticLabel: context.l10n.chapterProgress,
      value: value,
      max: widget.max,
      divisions: widget.divisions,
      semanticFormatterCallback: widget.label,
      onChanged: (v) => setState(() => _dragging = v),
      onChangeEnd: (v) {
        setState(() => _dragging = null);
        widget.onSeek(v);
      },
    );
  }
}

class _Contents extends StatefulWidget {
  const _Contents({
    required this.chapters,
    required this.current,
    required this.onPick,
  });

  final List<Unit> chapters;
  final int current;
  final ValueChanged<Unit> onPick;

  @override
  State<_Contents> createState() => _ContentsState();
}

class _ContentsState extends State<_Contents> {
  static const _itemExtent = 48.0;
  late final _controller = ScrollController(
    initialScrollOffset: math.max(0, widget.current - 3) * _itemExtent,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _controller,
              itemExtent: _itemExtent,
              itemCount: widget.chapters.length,
              itemBuilder: (context, i) {
                final unit = widget.chapters[i];
                final current = i == widget.current;
                return AppListTile(
                  dense: true,
                  selected: current,
                  selectedColor: scheme.primary,
                  title: Text(
                    unit.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: current
                      ? Icon(
                          Icons.bookmark,
                          semanticLabel: context.l10n.currentChapter,
                        )
                      : null,
                  onTap: () => widget.onPick(unit),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet({this.onMouseModeSelected});

  final VoidCallback? onMouseModeSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(novelReaderSettingsProvider).value ??
        const NovelReaderPreferences();
    final notifier = ref.read(novelReaderSettingsProvider.notifier);
    Widget slider({
      required String label,
      required double value,
      required double min,
      required double max,
      required int divisions,
      required String Function(double) format,
      required NovelReaderPreferences Function(double) apply,
    }) {
      final control = AppSlider(
        semanticLabel: label,
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        showFluentTickMarks: false,
        semanticFormatterCallback: format,
        onChanged: (v) => notifier.change((_) => apply(v)),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(label), Text(format(value))],
          ),
          control,
        ],
      );
    }

    final sliders = [
      slider(
        label: context.l10n.fontSize,
        value: prefs.fontSize,
        min: NovelReaderPreferences.minFontSize,
        max: NovelReaderPreferences.maxFontSize,
        divisions: 28,
        format: (v) => '${v.round()}',
        apply: (v) => prefs.copyWith(fontSize: v.roundToDouble()),
      ),
      slider(
        label: context.l10n.lineSpacing,
        value: prefs.lineHeight,
        min: 1.2,
        max: 2.6,
        divisions: 14,
        format: (v) => v.toStringAsFixed(1),
        apply: (v) => prefs.copyWith(lineHeight: _round1(v)),
      ),
      slider(
        label: context.l10n.paragraphSpacing,
        value: prefs.paragraphSpacing,
        min: 0,
        max: 2,
        divisions: 20,
        format: (v) => v.toStringAsFixed(1),
        apply: (v) => prefs.copyWith(paragraphSpacing: _round1(v)),
      ),
      slider(
        label: context.l10n.pageMargins,
        value: prefs.margin,
        min: 4,
        max: 64,
        divisions: 30,
        format: (v) => '${v.round()}',
        apply: (v) => prefs.copyWith(margin: v.roundToDouble()),
      ),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        ...sliders,
        const SizedBox(height: 8),
        Text(context.l10n.font),
        AppDropdown<NovelFont>(
          semanticLabel: context.l10n.font,
          isExpanded: true,
          value: prefs.font,
          items: [
            for (final font in NovelFont.values)
              AppDropdownItem(value: font, label: font.label(context.l10n)),
          ],
          onChanged: (font) {
            if (font != null) notifier.change((p) => p.copyWith(font: font));
          },
        ),
        const SizedBox(height: 12),
        Text(context.l10n.background),
        Wrap(
          spacing: 8,
          children: [
            for (final theme in NovelReaderTheme.standard)
              f.Tooltip(
                message: theme.label(context.l10n),
                child: Semantics(
                  selected: prefs.theme == theme,
                  label: theme.label(context.l10n),
                  child: f.HoverButton(
                    onPressed: () =>
                        notifier.change((p) => p.copyWith(theme: theme)),
                    builder: (context, states) => Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: theme.background,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: prefs.theme == theme
                              ? f.FluentTheme.of(context).accentColor.normal
                              : f.FluentTheme.of(context)
                                    .resources
                                    .controlStrokeColorDefault,
                          width: prefs.theme == theme ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(context.l10n.pageTurning),
        RadioGroup<NovelReaderMode>(
          groupValue: prefs.mode,
          onChanged: (mode) {
            if (mode != null) notifier.change((p) => p.copyWith(mode: mode));
          },
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final mode in [
                NovelReaderMode.paged,
                NovelReaderMode.scroll,
              ])
                Listener(
                  onPointerUp: (event) {
                    if (event.kind != PointerDeviceKind.mouse ||
                        mode == prefs.mode ||
                        onMouseModeSelected == null) {
                      return;
                    }
                    // 单选项在这之后才处理抬起事件；确实选中了才把焦点还给阅读区。
                    Future.microtask(() {
                      if (context.mounted &&
                          ref.read(novelReaderSettingsProvider).value?.mode ==
                              mode) {
                        onMouseModeSelected!();
                      }
                    });
                  },
                  child: f.RadioButton(
                    value: mode,
                    content: Text(mode.label(context.l10n)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static double _round1(double v) => (v * 10).roundToDouble() / 10;
}
