import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/image/cover_ratio_observer.dart';
import '../../sources/model/cover_shape.dart';
import 'cover_shape_records.dart';

/// 按最先加载好的几张封面决定一个列表的格子，每个列表最多换一次
/// （architecture §4.8.4「封面比例」）。
class AdaptiveCoverShape extends ConsumerStatefulWidget {
  const AdaptiveCoverShape({
    super.key,
    required this.sourceId,
    required this.list,
    this.revision,
    required this.hint,
    required this.hasItems,
    required this.builder,
  });

  final String sourceId;

  /// 在源内区分列表与筛选的值，能编码为 JSON；作为记录的键。
  final List<Object?> list;

  /// 变化时当作新的列表，但共用一条记录（搜索关键词）。
  final Object? revision;

  /// 源提示的格子，没有记录时先用它。
  final CoverShape hint;

  /// 条目清空（刷新）后当作新的列表。
  final bool hasItems;
  final Widget Function(BuildContext context, CoverShape shape) builder;

  @override
  ConsumerState<AdaptiveCoverShape> createState() => _AdaptiveCoverShapeState();
}

class _AdaptiveCoverShapeState extends ConsumerState<AdaptiveCoverShape>
    implements CoverRatioObserver {
  static const _samples = 5;
  static const _majority = 3;

  final _pending = <Object>{};

  /// 按加载完成的先后排列。
  final _loaded = <Object, CoverShape>{};
  late String _key;
  late CoverShape _shape;

  /// [_shape] 是否由图片得出；切换筛选时沿用。
  bool _judged = false;
  bool _decided = false;
  bool _scrolled = false;
  bool _scheduled = false;

  /// 列表外面的整页滚动（源应用的分区、搜索页的分组）；列表自己就是整页时为 null。
  ScrollPosition? _page;

  /// 第一张封面开始加载时整页的滚动位置。
  double? _pageStart;

  String get _recordKey => coverShapeRecordKey(widget.sourceId, widget.list);

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = Scrollable.maybeOf(context)?.position;
  }

  @override
  void didUpdateWidget(AdaptiveCoverShape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sourceId != oldWidget.sourceId) _judged = false;
    if (_recordKey != _key ||
        widget.hint != oldWidget.hint ||
        widget.revision != oldWidget.revision) {
      _start();
    } else if (oldWidget.hasItems && !widget.hasItems) {
      _decided = _scrolled = false;
    }
  }

  void _start() {
    final key = _key = _recordKey;
    _decided = _scrolled = false;
    final records = ref.read(coverShapeRecordsProvider);
    _shape = records.value?[key] ?? (_judged ? _shape : widget.hint);
    if (!records.hasValue) unawaited(_restore(key));
    _schedule();
  }

  /// 第一次打开列表时记录可能还没读完。
  Future<void> _restore(String key) async {
    final shape = (await ref.read(coverShapeRecordsProvider.future))[key];
    if (!mounted || shape == null || key != _key || _decided || _scrolled) {
      return;
    }
    setState(() => _shape = shape);
  }

  @override
  void coverLoading(Object cover) {
    if (_pending.isEmpty && _loaded.isEmpty) {
      _pageStart = _page?.hasPixels == true ? _page!.pixels : null;
    }
    _loaded.remove(cover);
    _pending.add(cover);
  }

  @override
  void coverLoaded(Object cover, double? aspectRatio) {
    _pending.remove(cover);
    if (aspectRatio != null) {
      _loaded[cover] = coverShapeForAspectRatio(aspectRatio);
    }
    _schedule();
  }

  @override
  void coverRemoved(Object cover) {
    _loaded.remove(cover);
    if (_pending.remove(cover)) _schedule();
  }

  /// 整页滚动后，换格子是否会让看得见的内容移位；还在视口下方的列表不会。
  bool get _pageScrolled {
    final page = _page;
    if (page == null || !page.hasPixels) return false;
    final box = context.findRenderObject()! as RenderBox;
    final top = box
        .localToGlobal(
          Offset.zero,
          ancestor: RenderAbstractViewport.maybeOf(box),
        )
        .dy;
    if (top >= page.viewportDimension - .5) return false;
    // 滚出上方并保留状态的列表算不出位置（NaN），同样不换。
    return !(top >= 0) || page.pixels != _pageStart;
  }

  /// 等本帧的封面都登记完再判断。
  void _schedule() {
    if (_scheduled || _decided || _loaded.isEmpty) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        if (mounted) _decide();
      })
      ..ensureVisualUpdate();
  }

  void _decide() {
    if (_decided || _loaded.isEmpty) return;
    final counts = <CoverShape, int>{};
    for (final shape in _loaded.values.take(_samples)) {
      counts.update(shape, (n) => n + 1, ifAbsent: () => 1);
    }
    final ranked = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    if (best.value < _majority &&
        _loaded.length < _samples &&
        _pending.isNotEmpty) {
      return;
    }
    _decided = true;
    // 并列时不换。
    if (ranked.length > 1 && ranked[1].value == best.value) return;
    unawaited(
      ref
          .read(coverShapeRecordsProvider.notifier)
          .remember(_key, best.key, widget.hint),
    );
    // 正在往下看时不换，留到下次打开。
    if (_scrolled || _pageScrolled) return;
    _judged = true;
    if (best.key != _shape) setState(() => _shape = best.key);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 && notification.metrics.pixels > 0) {
            _scrolled = true;
          }
          return false;
        },
        child: CoverRatioScope(
          observer: this,
          child: widget.builder(context, _shape),
        ),
      );
}
