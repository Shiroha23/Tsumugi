# cupertino_native_better 本地补丁

本目录源自 pub.dev 发布的 `cupertino_native_better` 2.26.1，许可证为 MIT（见 [LICENSE](LICENSE)）。根 `pubspec.yaml` 通过 `dependency_overrides` 使用此副本。

只保留 `lib/`、`ios/`、`LICENSE` 和 `pubspec.yaml`。本项目没有 macOS 版，所以不带 `macos/`，并从 `pubspec.yaml` 去掉了 macOS 平台。原生代码没有改动。

2.26.2（2027-01-02 核对）的 `slice_bridge.dart` 与 2.26.1 相同，没有解决下面的问题；它另外改了图标颜色等外观，这次不一起升级。

## 换页期间的叠加层

改动几乎都在 [`slice_bridge.dart`](lib/utils/slice_bridge.dart)，代码里标 `Tsumugi patch`。要求见 [iOS 设计文档 §7](../../docs/design/ios.md#7-动效)。

**引擎的行为**（Flutter 3.47，`flow/view_slicer.cc`、`FlutterPlatformViewsController.mm`）：画在第 i 个原生视图后面的 Flutter 内容，只要碰到第 0 到 i 个原生视图中的任意一个，就单独放进一个叠加层；每个叠加层各取一张全屏大小的画面、各渲染一遍。

**原来的做法**：不透明的页面滑动时，只要别的页面里有两个以上的原生视图，本页的每个原生视图都在前面放一个盖住全屏的空视图（`CNSliceSentinel`），在后面画一条屏幕外的细线。细线让每个原生视图后面都「有内容」，所以有几个原生视图就多几个叠加层，即使那里什么都没画。

**现在的做法**：

- 一页的原生视图共用一个空视图，放在**最先绘制**的那个前面。它盖住全屏，后面的内容都碰得到它，效果与逐个放置相同。
- 哪个最先，在合成每一帧时决定（`_LeadingSentinelLayer`）：每个原生视图前面都留一个图层，图层按绘制次序加入场景，只有第一个真正放入空视图。不能在绘制时决定，因为 `RepaintBoundary` 后面的视图单独重绘，次序与画面上的不同。
- 空视图就绪后不再画细线（包括整页后面的那条），后面没有内容的原生视图就没有叠加层。就绪之前仍用细线兜底。
- 空视图优先取自包里为圆角裁剪准备的备用视图（备用数加 2），所以推入的第一帧就有；没有备用视图的引擎上，在页面静止时就先创建，不等第一次右滑返回。

**一组控件合成一层**：列表每行都有原生视图时（源管理每个源一个开关），后面一行的文字画在前一行的开关之后，只减空视图仍会每行一个叠加层。新增 `CNSliceGroup` 与 `CNSliverSliceGroup`，包住一组行：

- 换页期间，组里的原生视图在合成时挪到整组内容之后（`_DeferLayer`、`_GroupLayer`），原生视图之间就没有 Flutter 内容，整组只占一个叠加层。
- 挪动时照搬从组到原生视图之间的位移、变换与裁剪，画面不变。遇到半透明、滤镜等不能照搬的图层，或组的外面还有圆角裁剪时，不挪动，按原来的次序合成。
- 组里有原生视图在圆角裁剪内时，整组后面放一个空视图，代替每处裁剪后面各放一个。
- 使用条件：组里没有画在原生视图上面的 Flutter 内容，否则换页期间会被原生视图盖住。本项目用在 `CupertinoGroup` 与 `CupertinoSliverGroup`。

**透明的原生视图**：`CNContextMenu` 开启预览时，在内容上面盖一个透明的原生视图接长按，本项目每张封面都有一个，叠加层随封面数增加。`CNSliceBridge` 新增 `transparent`，[`context_menu.dart`](lib/components/context_menu.dart) 给这个视图标上；`CNSliceGroup(transparentOnly: true)` 包住整页，只挪动标了的视图。它们不显示内容，不受上面的使用条件限制，也不用照搬圆角裁剪。原生视图由离它最近的组挪动。

**没有改动**：被盖住的页在整页内容后面放的空视图与细线（#254）、圆角裁剪后面的空视图（#256）、读屏树的处理（#269，叠加用的 `OverlayPortal` 现在显示得更少）。

回归测试是 [`test/app/cupertino_slice_bridge_test.dart`](../../test/app/cupertino_slice_bridge_test.dart)，用替身视图核对每帧场景里空视图与细线的数量和次序。叠加层与真实画面只能在 iOS 上看。

## 升级步骤

1. 从新版 pub 缓存重新复制 `lib/`、`ios/`、`LICENSE` 和 `pubspec.yaml`，去掉 `pubspec.yaml` 里的 macOS 平台。
2. 看新版的 `slice_bridge.dart` 是否已经改为每页一个空视图；没有就重新应用标了 `Tsumugi patch` 的改动。更新根 `pubspec.yaml`、本页与 `docs/architecture.md` 里的版本。
3. 运行 `flutter pub get`、静态分析和全部测试，并在 iPhone 上看推入、返回、右滑返回、底部表单。
4. 新版已经解决，或 Flutter 引擎不再为每个原生视图各取一张全屏画面时，先用未打补丁的版本在 iPhone 上对比，通过后移除本副本与路径覆盖，同步更新文档。

真实的源应用页另有 [`cupertino_source_app_slices_test.dart`](../../test/features/source_app/cupertino_source_app_slices_test.dart)，核对封面的长按视图在右滑返回途中都挪到了整页内容之后。
