import 'dart:async';
import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../shared/download/providers.dart';
import '../../../shared/image/image_providers.dart';
import '../../../shared/image/source_image_loader.dart';
import '../../../shared/image/source_image_provider.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/webview/providers.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../../sources/source.dart';
import '../../common/material_reader.dart';
import '../../common/open_detail.dart';
import '../detail/comic_routes.dart';
import 'reader_page_image.dart';
import 'reader_preferences.dart';
import 'reader_providers.dart';

/// 漫画阅读器。
///
/// - 章节图片来自 `Source.content(unitId)`，章节列表来自 `Source.detail(itemId)`（打开期间缓存）。
/// - [initialPage] 从 0 开始；超出范围时取最后一页。
/// - 进度通过 [onProgress] 报告；为 null 时使用 [comicReaderProgressSinkProvider]。
class ComicReaderPage extends ConsumerStatefulWidget {
  const ComicReaderPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    required this.unitId,
    this.initialPage = 0,
    this.onProgress,
  });

  final String sourceId;
  final String itemId;
  final String unitId;
  final int initialPage;
  final ComicProgressCallback? onProgress;

  @override
  ConsumerState<ComicReaderPage> createState() => _ComicReaderPageState();
}

/// 翻页意图。
enum _Step { previous, next }

/// 纵向模式下尚未取得图片尺寸时的默认宽高比。
const _defaultAspect = 0.7;
const _trailerExtent = 220.0;
const _pageAnimation = Duration(milliseconds: 220);
const _maxReaderScale = 4.0;
// InteractiveViewer also handles wheel signals directly in some Flutter versions.
// A factor of infinity makes its wheel scale change 1 and preserves pinch and pan.
const _disabledWheelScaleFactor = double.infinity;

class _ComicReaderPageState extends ConsumerState<ComicReaderPage> {
  late String _unitId = widget.unitId;

  /// 章节加载完成后要跳到的页；-1 表示最后一页。
  int? _pendingPage;
  int _page = 0;
  bool _atTrailer = false;
  bool _showToolbar = false;
  bool _toolbarHovered = false;
  bool _modeMenuOpen = false;
  Timer? _hideToolbar;
  Offset? _mousePosition;
  final _readingRegion = GlobalKey();
  final _toolbarRegion = GlobalKey();
  ReaderMode? _mode;
  ComicReadingProgress? _lastReported;

  final _focusNode = FocusNode(debugLabel: 'ComicReader');

  // 横向翻页
  PageController? _pageController;
  final _pageZoom = <int, TransformationController>{};
  bool _zoomed = false;

  // 纵向滚动
  ScrollController? _scrollController;
  final _verticalZoom = TransformationController();
  final _aspects = <int, double>{};
  double _viewportWidth = 0;
  ScrollDirection _userDirection = ScrollDirection.idle;

  Offset? _doubleTapPosition;

  @override
  void initState() {
    super.initState();
    _pendingPage = math.max(0, widget.initialPage);
    _verticalZoom.addListener(_onZoomChanged);
  }

  @override
  void dispose() {
    _hideToolbar?.cancel();
    if (_modeMenuOpen) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackMenuMouse);
    }
    _focusNode.dispose();
    _pageController?.dispose();
    _scrollController?.dispose();
    _verticalZoom.dispose();
    _disposePageZoom();
    super.dispose();
  }

  void _disposePageZoom() {
    for (final c in _pageZoom.values) {
      _disposeLater(c);
    }
    _pageZoom.clear();
  }

  /// 控制器可能仍挂在本帧要被替换的组件上，等这一帧结束后再释放。
  void _disposeLater(ChangeNotifier? notifier) {
    if (notifier == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => notifier.dispose());
  }

  // ---------------------------------------------------------------------------
  // 数据

  String get _sourceId => widget.sourceId;

  List<Unit> get _chapters =>
      switch (ref.read(comicReaderDetailProvider(_sourceId, widget.itemId))) {
        AsyncData(:final value) => readingOrder(value, _unitId),
        _ => const [],
      };

  int get _chapterIndex => _chapters.indexWhere((u) => u.id == _unitId);

  Unit? _neighbor(int delta) {
    final chapters = _chapters;
    final i = _chapterIndex;
    if (i < 0) return null;
    final j = i + delta;
    return j >= 0 && j < chapters.length ? chapters[j] : null;
  }

  ComicReaderChapter? get _chapter => ref
      .read(comicReaderChapterProvider(_sourceId, widget.itemId, _unitId))
      .value;

  List<ImageRef>? get _images => _chapter?.images;

  SourceImageLoader get _loader => ref.read(sourceImageLoaderProvider);

  /// 第 [i] 页的图片：已下载的章节从本地文件加载，否则经统一图片加载器。
  ImageProvider _provider(ComicReaderChapter chapter, int i) =>
      switch (chapter.localFiles) {
        final files? => FileImage(files[i]),
        null => SourceImageProvider(
          sourceId: _sourceId,
          ref: chapter.images[i],
          loader: _loader,
        ),
      };

  /// 已报告过解码失败的章节（同一章多页失败时只处理一次）。
  final _brokenUnits = <String>{};

  /// 已下载的页无法解码：标为未下载并改从网络读取本章。
  void _onLocalPageError(String unitId) {
    if (!_brokenUnits.add(unitId)) return;
    final provider = comicReaderChapterProvider(
      _sourceId,
      widget.itemId,
      unitId,
    );
    ref
        .read(downloadLibraryProvider)
        .markBroken(_sourceId, widget.itemId, unitId, '页面无法解码')
        .whenComplete(() {
          if (mounted) ref.invalidate(provider);
        })
        .ignore();
  }

  ReaderPreferences get _prefs =>
      ref.read(readerSettingsProvider).value ?? const ReaderPreferences();

  // ---------------------------------------------------------------------------
  // 章节与页码

  void _openChapter(Unit unit, {int page = 0}) {
    setState(() {
      _unitId = unit.id;
      _pendingPage = page;
      _page = 0;
      _atTrailer = false;
      _resetControllers();
    });
  }

  void _resetControllers() {
    _disposeLater(_pageController);
    _pageController = null;
    _disposeLater(_scrollController);
    _scrollController = null;
    _disposePageZoom();
    _zoomed = false;
    _aspects.clear();
    _verticalZoom.value = Matrix4.identity();
  }

  /// 章节数据就绪后调用：确定起始页并创建控制器。
  void _ensureControllers(ReaderMode mode, int count) {
    if (_mode != mode) {
      _mode = mode;
      _disposeLater(_pageController);
      _pageController = null;
      _disposeLater(_scrollController);
      _scrollController = null;
      _disposePageZoom();
      _zoomed = false;
      _verticalZoom.value = Matrix4.identity();
      _pendingPage ??= _page;
    }
    if (_pendingPage case final pending?) {
      _pendingPage = null;
      _page = count == 0
          ? 0
          : (pending < 0 || pending >= count ? count - 1 : pending);
      _atTrailer = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _afterPageChanged();
        if (mode == ReaderMode.vertical) _jumpVertical(_page);
      });
    }
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (mode.isPaged) {
      // 从当前页开始，不恢复该方式之前存在 PageStorage 里的位置。
      _pageController ??= PageController(initialPage: _page, keepPage: !fluent);
    } else {
      _scrollController ??= ScrollController(keepScrollOffset: !fluent);
    }
  }

  void _setPage(int page, {bool trailer = false}) {
    if (page == _page && trailer == _atTrailer) return;
    setState(() {
      _page = page;
      _atTrailer = trailer;
    });
    _afterPageChanged();
  }

  void _afterPageChanged() {
    final images = _images;
    if (images == null) return;
    _reportProgress(images.length);
    if (_chapter?.localFiles != null) return; // 本地文件不需要预取。
    final n = _prefs.preloadPages;
    for (var i = _page + 1; i <= _page + n && i < images.length; i++) {
      _loader.prefetch(_sourceId, images[i]);
    }
  }

  void _reportProgress(int count) {
    // 起始页尚未应用（章节刚到达、还没构建）时不报告，避免先报一个错误的第 0 页。
    if (count == 0 || _pendingPage != null || _mode == null) return;
    final title = _chapters.where((u) => u.id == _unitId).firstOrNull?.title;
    final progress = ComicReadingProgress(
      sourceId: _sourceId,
      itemId: widget.itemId,
      unitId: _unitId,
      unitTitle: title,
      pageIndex: _page.clamp(0, count - 1),
      pageCount: count,
    );
    if (progress == _lastReported) return;
    _lastReported = progress;
    final ComicProgressCallback sink =
        widget.onProgress ?? ref.read(comicReaderProgressSinkProvider);
    sink(progress);
  }

  AsyncValue<Detail> get _detail =>
      ref.read(comicReaderDetailProvider(_sourceId, widget.itemId));

  void _retryChapters() =>
      ref.invalidate(comicReaderDetailProvider(_sourceId, widget.itemId));

  /// 章节列表不可用（加载中 / 失败）时提示并返回 true；失败时顺带重试。
  bool _chaptersUnavailable() {
    switch (_detail) {
      case AsyncError():
        _retryChapters();
        _toast('章节列表加载失败，正在重试');
        return true;
      case AsyncData():
        return false;
      default:
        _toast('正在获取章节列表');
        return true;
    }
  }

  /// 读到末尾后的“下一章”意图。
  void _nextChapterIntent({bool explicit = false}) {
    if (_chaptersUnavailable()) return;
    final next = _neighbor(1);
    if (next == null) {
      _toast('已经是最后一章');
      return;
    }
    if (explicit || _prefs.autoNextChapter) _openChapter(next);
  }

  void _previousChapter({bool toLastPage = true}) {
    if (_chaptersUnavailable()) return;
    final prev = _neighbor(-1);
    if (prev == null) {
      _toast('已经是第一章');
      return;
    }
    _openChapter(prev, page: toLastPage ? -1 : 0);
  }

  void _toast(String message) {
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
    final images = _images;
    if (images == null) return;
    final mode = _mode ?? ReaderMode.vertical;
    if (mode.isPaged) {
      final controller = _pageController;
      if (controller == null || !controller.hasClients) return;
      final current = _atTrailer ? images.length : _page;
      if (step == _Step.next) {
        if (current >= images.length) {
          _nextChapterIntent(explicit: true);
        } else {
          controller.animateToPage(
            current + 1,
            duration: _pageAnimation,
            curve: Curves.easeOut,
          );
        }
      } else {
        if (current == 0) {
          _previousChapter();
        } else {
          controller.animateToPage(
            current - 1,
            duration: _pageAnimation,
            curve: Curves.easeOut,
          );
        }
      }
    } else {
      final controller = _scrollController;
      if (controller == null || !controller.hasClients) return;
      final pos = controller.position;
      final delta = pos.viewportDimension * 0.85;
      if (step == _Step.next) {
        if (pos.pixels >= pos.maxScrollExtent - 1) {
          _nextChapterIntent(explicit: true);
        } else {
          controller.animateTo(
            math.min(pos.pixels + delta, pos.maxScrollExtent),
            duration: _pageAnimation,
            curve: Curves.easeOut,
          );
        }
      } else {
        if (pos.pixels <= pos.minScrollExtent + 1) {
          _previousChapter();
        } else {
          controller.animateTo(
            math.max(pos.pixels - delta, pos.minScrollExtent),
            duration: _pageAnimation,
            curve: Curves.easeOut,
          );
        }
      }
    }
  }

  /// 视觉方向“左 / 右”对应的翻页意图（右→左模式下左侧是下一页）。
  _Step _horizontal({required bool left}) {
    final rtl = _mode == ReaderMode.rightToLeft;
    return left != rtl ? _Step.previous : _Step.next;
  }

  void _jumpTo(int page) {
    final images = _images;
    if (images == null || images.isEmpty) return;
    page = page.clamp(0, images.length - 1);
    if ((_mode ?? ReaderMode.vertical).isPaged) {
      _pageController?.jumpToPage(page);
    } else {
      _jumpVertical(page);
      _setPage(page);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final paged = (_mode ?? ReaderMode.vertical).isPaged;
    _Step? step;
    if (key == LogicalKeyboardKey.arrowLeft) {
      step = paged ? _horizontal(left: true) : null;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      step = paged ? _horizontal(left: false) : null;
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp) {
      step = _Step.previous;
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown) {
      step = _Step.next;
    } else if (key == LogicalKeyboardKey.space) {
      step = shift ? _Step.previous : _Step.next;
    } else if (key == LogicalKeyboardKey.home) {
      _jumpTo(0);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.end) {
      _jumpTo(1 << 30);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.escape && _showToolbar) {
      setState(() => _showToolbar = false);
      return KeyEventResult.handled;
    }
    if (step == null) return KeyEventResult.ignored;
    _step(step);
    return KeyEventResult.handled;
  }

  void _onTapUp(TapUpDetails details) {
    final size = context.size;
    if (size == null) return;
    final paged = (_mode ?? ReaderMode.vertical).isPaged;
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
    final first = fraction <= 1 / 3;
    _step(
      paged ? _horizontal(left: first) : (first ? _Step.previous : _Step.next),
    );
  }

  void _onDoubleTap() {
    final controller = (_mode ?? ReaderMode.vertical).isPaged
        ? _pageZoom[_page]
        : _verticalZoom;
    final at = _doubleTapPosition;
    if (controller == null || at == null) return;
    if (controller.value.getMaxScaleOnAxis() > 1.01) {
      controller.value = Matrix4.identity();
    } else {
      const s = 2.5;
      controller.value = Matrix4.identity()
        ..translateByDouble(-at.dx * (s - 1), -at.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
  }

  void _onZoomChanged() {
    final controller = (_mode ?? ReaderMode.vertical).isPaged
        ? _pageZoom[_page]
        : _verticalZoom;
    final zoomed = (controller?.value.getMaxScaleOnAxis() ?? 1) > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  TransformationController _zoomFor(int page) => _pageZoom.putIfAbsent(
    page,
    () => TransformationController()..addListener(_onZoomChanged),
  );

  // ---------------------------------------------------------------------------
  // 纵向模式的几何

  /// 纵向模式每页下方的间距（安卓为 4，黑底露出来）。
  double _pageGap = 0;

  double _extentOf(int index, int count) {
    if (index >= count) return _trailerExtent;
    final w = _viewportWidth;
    if (w <= 0) return 400;
    return w / (_aspects[index] ?? _defaultAspect) + _pageGap;
  }

  double _offsetOf(int page, int count) {
    var y = 0.0;
    for (var i = 0; i < page && i < count; i++) {
      y += _extentOf(i, count);
    }
    return y;
  }

  void _jumpVertical(int page) {
    final c = _scrollController;
    final images = _images;
    if (c == null || !c.hasClients || images == null) return;
    c.jumpTo(
      _offsetOf(page, images.length).clamp(0, c.position.maxScrollExtent),
    );
  }

  void _onAspect(String unitId, int index, double aspect, int count) {
    if (unitId != _unitId) return;
    // 缓存命中时图片可能在列表布局过程中同步就绪，此时不能 setState，推迟到帧末。
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.idle &&
        phase != SchedulerPhase.postFrameCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onAspect(unitId, index, aspect, count);
      });
      return;
    }
    final old = _aspects[index];
    if (old != null && (old - aspect).abs() < 1e-3) return;
    final c = _scrollController;
    // 位于视口上方的页高度变化时，保持当前看到的内容不跳动。
    var shift = 0.0;
    if (c != null && c.hasClients && _viewportWidth > 0) {
      final end = _offsetOf(index + 1, count);
      if (end <= c.offset) {
        shift =
            _viewportWidth / aspect - _viewportWidth / (old ?? _defaultAspect);
      }
    }
    setState(() => _aspects[index] = aspect);
    if (shift != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (c!.hasClients) c.jumpTo(c.offset + shift);
      });
    }
  }

  bool _onVerticalScroll(ScrollNotification n, int count) {
    if (n.depth != 0) return false;
    if (n is UserScrollNotification) {
      _userDirection = n.direction;
    } else if (n is ScrollUpdateNotification) {
      // 当前页 = 视口顶部往下 1/4 处所在的页。
      final probe = n.metrics.pixels + n.metrics.viewportDimension * 0.25;
      var y = 0.0;
      var page = count;
      for (var i = 0; i < count; i++) {
        y += _extentOf(i, count);
        if (probe < y) {
          page = i;
          break;
        }
      }
      final trailer = page >= count;
      _setPage(trailer ? count - 1 : page, trailer: trailer);
    } else if (n is OverscrollNotification &&
        n.overscroll > 0 &&
        _userDirection == ScrollDirection.reverse) {
      _nextChapterIntent();
    }
    return false;
  }

  void _onVerticalWheel(PointerSignalEvent e) {
    final c = _scrollController;
    if (e is! PointerScrollEvent || c == null || !c.hasClients) return;
    if (e.kind == PointerDeviceKind.mouse &&
        HardwareKeyboard.instance.isControlPressed) {
      return;
    }
    if (e.scrollDelta.dy > 0 && c.position.extentAfter < 1) {
      _nextChapterIntent();
    }
  }

  void _onPagedWheel(double dy) => _step(dy > 0 ? _Step.next : _Step.previous);

  // ---------------------------------------------------------------------------
  // 构建

  final _detailNavigation = DetailNavigation();

  void _openDetail() => _detailNavigation.open(
    context,
    location: ComicRoutes.detail(_sourceId, widget.itemId),
    pattern: ComicRoutes.detailPattern,
    sourceId: _sourceId,
    itemId: widget.itemId,
    prepare: () {
      // 滚动和翻页时页码已即时更新。
      if (_images case final images?) _reportProgress(images.length);
      return ref.read(comicReaderProgressRecorderProvider).flush();
    },
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readerSettingsProvider);
    final chapter = ref.watch(
      comicReaderChapterProvider(_sourceId, widget.itemId, _unitId),
    );
    final detail = ref.watch(
      comicReaderDetailProvider(_sourceId, widget.itemId),
    );
    // 章节列表晚于内容到达时，补报带标题的进度。
    ref.listen(comicReaderDetailProvider(_sourceId, widget.itemId), (_, next) {
      if (next is AsyncData && _images != null) {
        _reportProgress(_images!.length);
      }
    });

    final chapters = switch (detail) {
      AsyncData(:final value) => readingOrder(value, _unitId),
      _ => const <Unit>[],
    };
    final unit = chapters.where((u) => u.id == _unitId).firstOrNull;

    final Widget body;
    if (settings case AsyncData(value: final prefs)) {
      body = switch (chapter) {
        AsyncData(:final value) => _buildReader(prefs, value),
        AsyncError(:final error) => _ErrorView(
          error: error,
          sourceId: _sourceId,
          onRetry: () => ref.invalidate(
            comicReaderChapterProvider(_sourceId, widget.itemId, _unitId),
          ),
        ),
        _ => const _Loading(),
      };
    } else {
      body = const _Loading();
    }

    final images = chapter.value?.images;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final title = [
        detail.value?.title,
        unit?.title,
      ].whereType<String>().join(' · ');
      final hasCaption = WindowCaptionScope.maybeOf(context)?.caption != null;
      final prefs = settings.value ?? const ReaderPreferences();
      final dark = const f.ResourceDictionary.dark();
      return WindowCaptionContent(
        title: title.isEmpty ? '漫画阅读' : title,
        onDetail: _openDetail,
        child: f.FluentTheme(
          data: buildFluentTheme(
            Brightness.dark,
            null,
            MediaQuery.highContrastOf(context),
          ),
          child: Scaffold(
            backgroundColor: const Color(0xFF1C1C1C),
            body: Focus(
              focusNode: _focusNode,
              autofocus: true,
              onKeyEvent: _onKey,
              child: Column(
                children: [
                  if (!hasCaption)
                    Row(
                      children: [
                        AppIconButton(
                          label: '返回',
                          icon: Icon(
                            Icons.arrow_back,
                            color: dark.textFillColorPrimary,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        Expanded(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: dark.textFillColorPrimary),
                          ),
                        ),
                        if (MediaQuery.sizeOf(context).width >=
                            windowDetailMinWidth)
                          WindowCaptionButton(
                            label: '详情',
                            onPressed: _openDetail,
                          ),
                      ],
                    ),
                  Expanded(
                    child: MouseRegion(
                      key: _readingRegion,
                      cursor: _showToolbar || chapter.hasError
                          ? MouseCursor.defer
                          : SystemMouseCursors.none,
                      onEnter: (event) => _mousePosition = event.position,
                      onHover: (event) {
                        _mousePosition = event.position;
                        _revealFluentToolbar();
                      },
                      onExit: (_) {
                        if (_modeMenuOpen) return;
                        _mousePosition = null;
                        _toolbarHovered = false;
                        _hideToolbar?.cancel();
                        if (_showToolbar) setState(() => _showToolbar = false);
                      },
                      child: Stack(
                        children: [
                          Positioned.fill(child: body),
                          if (_showToolbar || chapter.hasError)
                            Positioned(
                              left: 12,
                              right: 12,
                              bottom: 16,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 560,
                                  ),
                                  child: MouseRegion(
                                    key: _toolbarRegion,
                                    onEnter: (_) {
                                      _toolbarHovered = true;
                                      _hideToolbar?.cancel();
                                    },
                                    onExit: (_) {
                                      _toolbarHovered = false;
                                      _scheduleToolbarHide();
                                    },
                                    child: _BottomBar(
                                      page: _page,
                                      count: images?.length ?? 0,
                                      rtl: prefs.mode == ReaderMode.rightToLeft,
                                      hasPrevious:
                                          _neighbor(-1) != null ||
                                          detail is AsyncError,
                                      hasNext:
                                          _neighbor(1) != null ||
                                          detail is AsyncError,
                                      onJump: _jumpTo,
                                      onPrevious: () =>
                                          _previousChapter(toLastPage: false),
                                      onNext: () =>
                                          _nextChapterIntent(explicit: true),
                                      modeMenu: AppMenuButton<Object>(
                                        tooltip: '翻页方式',
                                        onOpenChanged: _onModeMenuChanged,
                                        items: [
                                          for (final mode in ReaderMode.values)
                                            AppMenuItem(
                                              value: mode,
                                              label: mode.label,
                                              selected: prefs.mode == mode,
                                            ),
                                          AppMenuItem(
                                            value: #autoNext,
                                            selected: prefs.autoNextChapter,
                                            dividerBefore: true,
                                            label: '自动进入下一章',
                                          ),
                                        ],
                                        onSelected: (value) {
                                          final notifier = ref.read(
                                            readerSettingsProvider.notifier,
                                          );
                                          if (value is ReaderMode) {
                                            notifier.setMode(value);
                                          } else {
                                            notifier.change(
                                              (p) => p.copyWith(
                                                autoNextChapter:
                                                    !p.autoNextChapter,
                                              ),
                                            );
                                          }
                                        },
                                        child: Text(prefs.mode.label),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final count = images?.length ?? 0;
      return MaterialReaderFrame(
        background: Colors.black,
        pageTheme: materialThemeOf(context, Brightness.dark),
        focusNode: _focusNode,
        onKeyEvent: _onKey,
        // 没有图片可点时控件常驻，保证能返回、换章或打开目录。
        showControls:
            _showToolbar || chapter.hasError || images?.isEmpty == true,
        title: detail.value?.title ?? '',
        subtitle: unit?.title ?? '',
        onContents: _showContents,
        onSettings: () => showAppSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => const _SettingsSheet(),
        ),
        badge: count == 0
            ? null
            : _PageBadge(text: _atTrailer ? '本章完' : '${_page + 1} / $count'),
        controls: ReaderControlBar(
          value: _page.toDouble(),
          max: count - 1.0,
          divisions: count > 1 ? count - 1 : null,
          rtl: _mode == ReaderMode.rightToLeft,
          sliderLabel: '漫画页码',
          caption: count == 0 ? '' : '${_page + 1} / $count',
          captionOf: (v) => '${v.round() + 1} / $count',
          onSeek: (v) => _jumpTo(v.round()),
          // 章节列表失败时保持可点，点击即重试。
          onPrevious: _neighbor(-1) != null || detail is AsyncError
              ? () => _previousChapter(toLastPage: false)
              : null,
          onNext: _neighbor(1) != null || detail is AsyncError
              ? () => _nextChapterIntent(explicit: true)
              : null,
        ),
        body: body,
      );
    }
    return Theme(
      data: ThemeData(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        brightness: Brightness.dark,
        platform: Theme.of(context).platform,
        colorSchemeSeed: Theme.of(context).colorScheme.primary,
        fontFamilyFallback: platformCjkFontFallback,
        extensions: [AppColors.of(context)],
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Stack(
            children: [
              Positioned.fill(child: body),
              if (images != null && images.isNotEmpty && !_showToolbar)
                Positioned(
                  right: 12,
                  bottom: 8,
                  child: SafeArea(
                    child: _PageBadge(
                      text: _atTrailer
                          ? '本章完'
                          : '${_page + 1} / ${images.length}',
                    ),
                  ),
                ),
              if (_showToolbar) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _TopBar(
                    title: unit?.title ?? '',
                    subtitle: detail.value?.title,
                    prefs: settings.value ?? const ReaderPreferences(),
                    onBack: () => Navigator.of(context).maybePop(),
                    onMode: (m) =>
                        ref.read(readerSettingsProvider.notifier).setMode(m),
                    onAutoNext: (v) => ref
                        .read(readerSettingsProvider.notifier)
                        .change((p) => p.copyWith(autoNextChapter: v)),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _BottomBar(
                    page: _page,
                    count: images?.length ?? 0,
                    rtl: _mode == ReaderMode.rightToLeft,
                    // 章节列表失败时保持可点，点击即重试。
                    hasPrevious: _neighbor(-1) != null || detail is AsyncError,
                    hasNext: _neighbor(1) != null || detail is AsyncError,
                    onJump: _jumpTo,
                    onPrevious: () => _previousChapter(toLastPage: false),
                    onNext: () => _nextChapterIntent(explicit: true),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showContents() async {
    final chapters = _chapters;
    if (chapters.isEmpty) {
      _chaptersUnavailable();
      return;
    }
    final picked = await showAppSheet<Unit>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReaderSheetTitle('目录（${chapters.length}）'),
          Flexible(
            child: ReaderContentsList(
              chapters: chapters,
              current: _chapterIndex,
              onPick: Navigator.of(context).pop,
            ),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _showToolbar = false);
    if (picked.id != _unitId) _openChapter(picked);
  }

  void _revealFluentToolbar() {
    if (!_showToolbar) {
      _toolbarHovered = false;
      setState(() => _showToolbar = true);
    }
    _scheduleToolbarHide();
  }

  void _scheduleToolbarHide() {
    _hideToolbar?.cancel();
    if (_modeMenuOpen || _toolbarHovered) return;
    _hideToolbar = Timer(const Duration(seconds: 3), () {
      if (mounted && _showToolbar) setState(() => _showToolbar = false);
    });
  }

  // 菜单弹层会挡住阅读区的鼠标事件，打开期间自行记录鼠标位置。
  void _trackMenuMouse(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    _mousePosition = event is PointerRemovedEvent ? null : event.position;
  }

  bool _mouseInside(GlobalKey key) {
    final position = _mousePosition;
    final box = key.currentContext?.findRenderObject();
    return position != null &&
        box is RenderBox &&
        box.hasSize &&
        box.size.contains(box.globalToLocal(position));
  }

  void _onModeMenuChanged(bool open) {
    if (!mounted) return;
    _modeMenuOpen = open;
    final router = GestureBinding.instance.pointerRouter;
    if (open) {
      router.addGlobalRoute(_trackMenuMouse);
      _hideToolbar?.cancel();
      if (!_showToolbar) setState(() => _showToolbar = true);
      return;
    }

    router.removeGlobalRoute(_trackMenuMouse);
    _focusNode.requestFocus();
    _toolbarHovered = _mouseInside(_toolbarRegion);
    if (_mouseInside(_readingRegion)) {
      _scheduleToolbarHide();
    } else if (_showToolbar) {
      setState(() => _showToolbar = false);
    }
  }

  Widget _endOfChapter(String message) => _EndOfChapter(
    message: message,
    // 列表项在布局阶段构建，不能 watch；build 已 watch 详情，变化时列表会整体重建。
    chapters: _detail,
    next: _neighbor(1),
    onNext: () => _nextChapterIntent(explicit: true),
    onRetryChapters: _retryChapters,
  );

  Widget _buildReader(ReaderPreferences prefs, ComicReaderChapter chapter) {
    final images = chapter.images;
    _ensureControllers(prefs.mode, images.length);
    if (images.isEmpty) {
      return _endOfChapter('本章没有图片');
    }
    final reader = prefs.mode.isPaged
        ? _buildPaged(prefs.mode, chapter)
        : _buildVertical(chapter);
    return Semantics(
      label: '漫画阅读区',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _onTapUp,
        onDoubleTapDown: (d) => _doubleTapPosition = d.localPosition,
        onDoubleTap: _onDoubleTap,
        child: reader,
      ),
    );
  }

  Widget _buildPaged(ReaderMode mode, ComicReaderChapter chapter) {
    final count = chapter.images.length;
    final unitId = _unitId;
    return PageView.builder(
      key: ValueKey('paged-$_unitId-${mode.name}'),
      controller: _pageController,
      reverse: mode == ReaderMode.rightToLeft,
      physics: _zoomed
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      itemCount: count + 1,
      onPageChanged: (i) {
        _pageZoom[_page]?.value = Matrix4.identity();
        _setPage(math.min(i, count - 1), trailer: i >= count);
        if (i >= count && _prefs.autoNextChapter && _neighbor(1) != null) {
          _nextChapterIntent();
        }
      },
      itemBuilder: (context, i) {
        if (i >= count) {
          // 章末页同样用滚轮前后翻页。
          return _WheelCatcher(
            onWheel: _onPagedWheel,
            child: _endOfChapter('本章完'),
          );
        }
        final zoom = _zoomFor(i);
        return _WheelCatcher(
          onWheel: _onPagedWheel,
          zoom: zoom,
          child: InteractiveViewer(
            transformationController: zoom,
            maxScale: _maxReaderScale,
            scaleFactor: _disabledWheelScaleFactor,
            child: ReaderPageImage(
              key: ValueKey('page-$_unitId-$i'),
              image: _provider(chapter, i),
              pageNumber: i + 1,
              onError: chapter.localFiles == null
                  ? null
                  : () => _onLocalPageError(unitId),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVertical(ComicReaderChapter chapter) {
    final count = chapter.images.length;
    final unitId = _unitId;
    final style = AppPlatformStyle.of(context);
    final fluent = style == AppPlatformStyle.fluent;
    _pageGap = style == AppPlatformStyle.material ? 4 : 0;
    return Builder(
      builder: (viewportContext) {
        final column = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: fluent ? 520 : double.infinity,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                _viewportWidth = constraints.maxWidth;
                return NotificationListener<ScrollNotification>(
                  onNotification: (n) => _onVerticalScroll(n, count),
                  child: _VerticalReaderList(
                    key: ValueKey('vertical-$_unitId'),
                    zoom: _verticalZoom,
                    zoomViewport: viewportContext,
                    controller: _scrollController,
                    physics: const ClampingScrollPhysics(),
                    scrollCacheExtent: const ScrollCacheExtent.viewport(1),
                    itemCount: count + 1,
                    itemExtentBuilder: (i, _) => _extentOf(i, count),
                    itemBuilder: (context, i) {
                      if (i >= count) {
                        return _endOfChapter('本章完');
                      }
                      final page = ReaderPageImage(
                        key: ValueKey('page-$_unitId-$i'),
                        image: _provider(chapter, i),
                        pageNumber: i + 1,
                        onError: chapter.localFiles == null
                            ? null
                            : () => _onLocalPageError(unitId),
                        fit: BoxFit.fitWidth,
                        onAspectRatio: (a) => _onAspect(unitId, i, a, count),
                      );
                      return _pageGap == 0
                          ? page
                          : Padding(
                              padding: EdgeInsets.only(bottom: _pageGap),
                              child: page,
                            );
                    },
                  ),
                );
              },
            ),
          ),
        );
        return Listener(
          onPointerSignal: _onVerticalWheel,
          child: InteractiveViewer(
            transformationController: _verticalZoom,
            maxScale: _maxReaderScale,
            scaleFactor: _disabledWheelScaleFactor,
            // The list handles wheel events over the column first. This
            // catcher also handles wheel events in the side margins.
            child: fluent
                ? _WheelCatcher(
                    zoom: _verticalZoom,
                    zoomViewport: viewportContext,
                    onWheel: (dy) {
                      final controller = _scrollController;
                      if (controller != null && controller.hasClients) {
                        controller.position.pointerScroll(dy);
                      }
                    },
                    child: column,
                  )
                : column,
          ),
        );
      },
    );
  }
}

// Put the Ctrl+wheel listener inside the Scrollable, across the whole viewport.
class _VerticalReaderList extends ListView {
  _VerticalReaderList({
    super.key,
    super.controller,
    super.physics,
    super.scrollCacheExtent,
    required super.itemCount,
    required super.itemExtentBuilder,
    required super.itemBuilder,
    required this.zoom,
    required this.zoomViewport,
  }) : super.builder();

  final TransformationController zoom;
  final BuildContext zoomViewport;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => _WheelCatcher(
    zoom: zoom,
    zoomViewport: zoomViewport,
    child: super.buildViewport(context, offset, axisDirection, slivers),
  );
}

class _WheelCatcher extends StatelessWidget {
  const _WheelCatcher({
    this.onWheel,
    this.zoom,
    this.zoomViewport,
    required this.child,
  });

  final ValueChanged<double>? onWheel;
  final TransformationController? zoom;
  final BuildContext? zoomViewport;
  final Widget child;

  void _zoomAt(BuildContext context, PointerScrollEvent event) {
    final controller = zoom;
    if (controller == null || event.scrollDelta.dy == 0) return;
    final current = controller.value.getMaxScaleOnAxis();
    final factor = math.exp(
      -event.scrollDelta.dy / kDefaultMouseScrollToScaleFactor,
    );
    final scale = (current * factor).clamp(1.0, _maxReaderScale);
    if (scale == current) return;

    final viewport = (zoomViewport ?? context).findRenderObject()! as RenderBox;
    final focalPoint = viewport.globalToLocal(event.position);
    final scenePoint = controller.toScene(focalPoint);
    // Keep the point under the cursor fixed as far as the viewport bounds allow.
    final translation = focalPoint - scenePoint * scale;
    controller.value = Matrix4.identity()
      ..translateByDouble(
        translation.dx.clamp(viewport.size.width * (1 - scale), 0.0),
        translation.dy.clamp(viewport.size.height * (1 - scale), 0.0),
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerSignal: (event) {
      if (event is! PointerScrollEvent ||
          event.kind != PointerDeviceKind.mouse) {
        return;
      }
      final resolver = GestureBinding.instance.pointerSignalResolver;
      if (HardwareKeyboard.instance.isControlPressed) {
        resolver.register(event, (_) => _zoomAt(context, event));
      } else if (onWheel case final onWheel? when event.scrollDelta.dy != 0) {
        resolver.register(event, (_) => onWheel(event.scrollDelta.dy));
      }
    },
    child: child,
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Center(child: AppProgressRing(color: Colors.white54));
}

class _ErrorView extends ConsumerWidget {
  const _ErrorView({
    required this.error,
    required this.sourceId,
    required this.onRetry,
  });

  final Object error;
  final String sourceId;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needsVerification = switch (error) {
      SourceException(
        code: SourceErrorCode.challenge || SourceErrorCode.loginRequired,
      ) =>
        true,
      _ => false,
    };
    final message = switch (error) {
      SourceException(code: SourceErrorCode.challenge) =>
        '站点要求人机验证，请打开验证页手动完成后重试',
      SourceException(code: SourceErrorCode.loginRequired) => '需要登录',
      SourceException(code: SourceErrorCode.hostNotAllowed) => '源请求了白名单外的地址',
      SourceException(:final message?) => message,
      _ => '$error',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(Icons.error_outline, color: Colors.white54, size: 40),
            const SizedBox(height: 12),
            Text(
              '章节加载失败\n$message',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                if (needsVerification)
                  AppButton(
                    variant: AppButtonVariant.secondary,
                    onPressed: () async {
                      try {
                        final done = await ref
                            .read(sourceVerificationProvider)
                            .verifySource(sourceId);
                        if (done && context.mounted) onRetry();
                      } on Object catch (e) {
                        if (context.mounted) {
                          showAppMessage(context, content: Text('无法打开验证页：$e'));
                        }
                      }
                    },
                    child: const Text('打开验证页'),
                  ),
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: onRetry,
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EndOfChapter extends StatelessWidget {
  const _EndOfChapter({
    required this.message,
    required this.chapters,
    required this.next,
    required this.onNext,
    required this.onRetryChapters,
  });

  final String message;
  final AsyncValue<Detail> chapters;
  final Unit? next;
  final VoidCallback onNext;
  final VoidCallback onRetryChapters;

  @override
  Widget build(BuildContext context) {
    final next = this.next;
    // 安卓：white38 在黑底上的对比度只有 3.3 : 1（android.md §8）。
    final hint = TextStyle(
      color: AppPlatformStyle.of(context) == AppPlatformStyle.material
          ? Colors.white54
          : Colors.white38,
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          if (chapters is AsyncError) ...[
            Text('章节列表加载失败', style: hint),
            const SizedBox(height: 8),
            AppButton(
              variant: AppButtonVariant.secondary,
              onPressed: onRetryChapters,
              child: const Text('重试获取章节'),
            ),
          ] else if (chapters is! AsyncData)
            Text('正在获取章节列表…', style: hint)
          else if (next != null)
            AppButton(
              variant: AppButtonVariant.secondary,
              onPressed: onNext,
              child: Text('下一章：${next.title}'),
            )
          else
            Text('已经是最后一章', style: hint),
        ],
      ),
    );
  }
}

class _PageBadge extends StatelessWidget {
  const _PageBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
    ),
  );
}

/// 安卓的阅读设置（画板 A2-14）。
class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet();

  static const _modes = [
    (ReaderMode.rightToLeft, '右→左', '从右往左翻页'),
    (ReaderMode.leftToRight, '左→右', '从左往右翻页'),
    (ReaderMode.vertical, '纵向滚动', '纵向滚动'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs =
        ref.watch(readerSettingsProvider).value ?? const ReaderPreferences();
    final notifier = ref.read(readerSettingsProvider.notifier);
    return SingleChildScrollView(
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ReaderSheetTitle('阅读设置'),
            const AppGroupTitle(
              '翻页方式',
              // 按钮组的触控区上下各多出 4。
              padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: AppSegmented<ReaderMode>(
                expand: true,
                segments: [
                  for (final (mode, label, spoken) in _modes)
                    AppSegment(
                      value: mode,
                      label: Text(label, semanticsLabel: spoken),
                    ),
                ],
                selected: prefs.mode,
                onChanged: notifier.setMode,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: AppSettingsGroup(
                children: [
                  AppSwitchTile(
                    title: const Text('自动进入下一章'),
                    subtitle: const Text('读到本章末尾后继续翻页即可'),
                    value: prefs.autoNextChapter,
                    onChanged: (v) =>
                        notifier.change((p) => p.copyWith(autoNextChapter: v)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.prefs,
    required this.onBack,
    required this.onMode,
    required this.onAutoNext,
  });

  final String title;
  final String? subtitle;
  final ReaderPreferences prefs;
  final VoidCallback onBack;
  final ValueChanged<ReaderMode> onMode;
  final ValueChanged<bool> onAutoNext;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black87,
    child: SafeArea(
      bottom: false,
      child: Row(
        children: [
          AppIconButton(
            label: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: onBack,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle case final s?)
                  Text(
                    s,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          AppMenuButton<Object>(
            tooltip: '阅读设置',
            icon: const Icon(Icons.tune),
            onSelected: (v) => switch (v) {
              final ReaderMode m => onMode(m),
              _ => onAutoNext(!prefs.autoNextChapter),
            },
            items: [
              for (final m in ReaderMode.values)
                AppMenuItem(
                  value: m,
                  selected: prefs.mode == m,
                  label: m.label,
                ),

              AppMenuItem(
                value: #autoNext,
                selected: prefs.autoNextChapter,
                dividerBefore: true,
                label: '自动进入下一章',
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.page,
    required this.count,
    required this.rtl,
    required this.hasPrevious,
    required this.hasNext,
    required this.onJump,
    required this.onPrevious,
    required this.onNext,
    this.modeMenu,
  });

  final Widget? modeMenu;
  final int page;
  final int count;
  final bool rtl;
  final bool hasPrevious;
  final bool hasNext;
  final ValueChanged<int> onJump;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    if (modeMenu != null) {
      final theme = f.FluentTheme.of(context);
      return f.Acrylic(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: DefaultTextStyle.merge(
            style: theme.typography.caption,
            child: Row(
              spacing: 4,
              children: [
                AppButton(
                  variant: AppButtonVariant.subtle,
                  onPressed: hasPrevious ? onPrevious : null,
                  child: const Text('上一章'),
                ),
                if (count > 0) Text('${page + 1} / $count'),
                Expanded(
                  child: count > 1
                      ? Directionality(
                          textDirection: rtl
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          child: _PageSlider(
                            page: page,
                            count: count,
                            onJump: onJump,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                AppButton(
                  variant: AppButtonVariant.subtle,
                  onPressed: hasNext ? onNext : null,
                  child: const Text('下一章'),
                ),
                SizedBox(
                  height: 20,
                  child: VerticalDivider(
                    width: 8,
                    thickness: 1,
                    color: theme.resources.dividerStrokeColorDefault,
                  ),
                ),
                ?modeMenu,
              ],
            ),
          ),
        ),
      );
    }
    return Material(
      color: Colors.black87,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            AppIconButton(
              label: '上一章',
              icon: const Icon(Icons.skip_previous),
              onPressed: hasPrevious ? onPrevious : null,
            ),
            Expanded(
              child: count > 1
                  ? Directionality(
                      textDirection: rtl
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: _PageSlider(
                        page: page,
                        count: count,
                        onJump: onJump,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            SizedBox(
              width: 64,
              child: Text(
                count == 0 ? '' : '${page + 1} / $count',
                textAlign: TextAlign.center,
              ),
            ),
            AppIconButton(
              label: '下一章',
              icon: const Icon(Icons.skip_next),
              onPressed: hasNext ? onNext : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 拖动时只更新标签，松手后才跳页。
class _PageSlider extends StatefulWidget {
  const _PageSlider({
    required this.page,
    required this.count,
    required this.onJump,
  });

  final int page;
  final int count;
  final ValueChanged<int> onJump;

  @override
  State<_PageSlider> createState() => _PageSliderState();
}

class _PageSliderState extends State<_PageSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final max = (widget.count - 1).toDouble();
    final value = (_dragging ?? widget.page.toDouble()).clamp(0.0, max);
    return AppSlider(
      semanticLabel: '漫画页码',
      value: value,
      max: max,
      divisions: widget.count - 1,
      semanticFormatterCallback: (value) => '${value.round() + 1}',
      onChanged: (v) => setState(() => _dragging = v),
      onChangeEnd: (v) {
        setState(() => _dragging = null);
        widget.onJump(v.round());
      },
    );
  }
}
