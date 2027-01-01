# fluent_ui 本地补丁

本目录源自 pub.dev 发布的 `fluent_ui` 4.18.1，许可证为 BSD-3-Clause。根 `pubspec.yaml` 通过 `dependency_overrides` 使用此副本。

## Acrylic 滤镜链

[`acrylic.dart`](lib/src/controls/surfaces/acrylic.dart) 中的 `_AcrylicGuts` 将 `BackdropFilter` 的混合模式从 `BlendMode.src` 改为 `BlendMode.srcOver`。Windows GPU 渲染器使用 `src` 合成完整的 Acrylic 滤镜链时，深色材质会变灰。滤镜链先用不透明的回退色通过 `dstOver` 填充背景，因此输出不透明，两种混合模式在正常渲染时视觉等价。

在 Windows GPU 渲染器上，当 `BlendMode.color` 的 `ColorFilter` 位于 `ImageFilter.compose` 的最外层时，除左上角一小块区域外，内层滤镜链的输出会被丢弃，着色层像 `srcOver` 一样直接叠到原始背景上。浅色浮出层接近背景加噪点（约 `#F1F1F1`），深色约为 `#232323`。现在第一个 `BackdropFilter` 依次应用回退色、模糊和明度滤镜，第二个从第一个的输出采样并应用着色。着色不透明度为 0 时直接跳过第二个滤镜。真实 Windows 窗口验证中，拆开后的浅色为 `#FBFBFB`，深色为 `#2C2C2C`，与 WinUI 公式一致。

## 浮出层阴影

[`flyout_content.dart`](lib/src/controls/flyouts/flyout_content.dart) 中的 `FlyoutContent` 用 `CustomPaint` 将阴影裁剪到浮出层形状的外侧。原先 `PhysicalModel` 将透明遮挡体的阴影也绘制在表面下方，Acrylic 的 `BackdropFilter` 会把这部分阴影采样进材质，导致浅色浮出层变灰、深色浮出层略暗。

## Compact 覆盖式窗格

[`view.dart`](lib/src/controls/navigation/navigation_view/view.dart) 中 LeftCompact 点汉堡按钮临时展开的窗格，原先是不透明的 `Mica`（`overlayBackgroundColor`）。WinUI 的覆盖式窗格底为 `NavigationViewDefaultPaneBackground` = `AcrylicInAppFillColorDefaultBrush`，与 LeftMinimal 相同，因此改用同一个 `_wrapWithAcrylic`、右侧圆角 8、`cardStrokeColorDefault` 描边和 elevation 10 阴影。两种覆盖式窗格的阴影都交给 `Acrylic` 的 `elevation` 只画在形状外侧，不再用外层 `BoxDecoration.boxShadow`，原因同「浮出层阴影」一节：阴影画在材质下方会被 `BackdropFilter` 采样，使窗格发暗。

## Windows 控件细节

导航项间隔为 4（WinUI 上下外边距各 2），展开窗格搜索框使用上 6、框高 32、下 8 的布局。滚动条默认隐藏拇指，继续使用 Flutter 的悬停、滚动与淡出行为。滑块可用 `showTickMarks` 控制刻度绘制，分段步长照常生效。尺寸及取舍见 [Windows 设计文档](../../docs/design/windows.md)。

## Compact 窗格覆盖展开

[`view.dart`](lib/src/controls/navigation/navigation_view/view.dart) 中的 `NavigationView` 新增 `compactPaneUsesOverlay`。原版在窗口宽度大于展开窗格宽的 2.5 倍时，会把 Compact 窗格推开内容展开；设为 `true` 时始终覆盖在内容上方展开，与 WinUI `LeftCompact` 及 Windows 设计文档 §2.1 一致。

## Compact 窗格搜索行对齐

[`pane.dart`](lib/src/controls/navigation/navigation_view/pane.dart) 中，带搜索入口的 Compact 图标条沿用展开窗格的标题行高度和按钮内边距。收起时和展开初期的窄窗格共用 46 px 搜索区，放大镜垂直对准搜索框中心。搜索框仍按上 6、框高 32、下 8 排布，导航项在展开和收起的各帧都保持原来的纵向位置。布局约定见 [Windows 设计文档 §3](../../docs/design/windows.md#3-外壳)。

## Compact 覆盖式窗格收起动画

[`view.dart`](lib/src/controls/navigation/navigation_view/view.dart) 和 [`pane.dart`](lib/src/controls/navigation/navigation_view/pane.dart) 在 Compact 浮层收起时保留 Acrylic、阴影、描边和展开的导航项布局。浮层宽度逐帧缩到 48 px，超出当前宽度的内容由浮层裁剪，搜索行按展开宽度布局、保持搜索框，不在收起中途换成放大镜。宽度动画结束后切换到同宽的 Mica 图标条。零时长时立即切换。对应 [Windows 设计文档 §7](../../docs/design/windows.md#7-动效) 的 `OpenCompactOverlayLeft` → `ClosedCompactLeft`。

## 常驻展开窗格收成图标条

[`view.dart`](lib/src/controls/navigation/navigation_view/view.dart) 中，显示模式由 `expanded` 直接换成 `compact` 且 `compactPaneUsesOverlay` 为 `false` 时，收窄期间保留展开的导航项布局，由窗格逐帧裁剪，宽度动画结束后再换成图标条；内容区跟着窗格变宽。原版在第一帧就换成图标条。`compactPaneUsesOverlay` 改变时（窗口跨过 1008），临时展开的窗格随之关闭。对应 [Windows 设计文档 §3](../../docs/design/windows.md#3-外壳) 宽窗口的导航切换按钮。动画时长为零（减弱动态效果）时，结束回调在构建途中触发，改为下一帧再重建。

## 控件数值照 WinUI 3

库里写死、主题改不到的数值，照 WinUI 3 源码改（核对日期 2027-01-01，代码里标 `Tsumugi patch`；取值见 [Windows 设计文档 §4](../../docs/design/windows.md)）：

- [`combo_box.dart`](lib/src/controls/form/combo_box.dart)：下拉项高 32、外边距 5,2、内边距 11,5,11,7、圆角 3，列表上下 4，弹出层圆角 8；选中项用底色和 3×16 竖条表示，没有对勾；悬停不改文字色，按下为次要色，竖条 167 ms 缩到 10；箭头 12；展开动画的裁剪区给阴影留 32，原来阴影会被裁掉。
- [`scrollbar.dart`](lib/src/controls/utils/scrollbar.dart)：两端加箭头按钮（点一下滚 16，按住重复）；进入 400 ms 后展开、离开 500 ms 后收起，轨道与箭头 83 ms 淡入淡出；整条停 2 s 后 83 ms 淡出；鼠标在内容上移动就显示。
- [`text_box.dart`](lib/src/controls/form/text_box.dart)：未聚焦时底边 1（原为 1.25）。
- [`content_dialog.dart`](lib/src/controls/flyouts/content_dialog.dart)：只有一个按钮时占右半边。
- [`flyout_content.dart`](lib/src/controls/flyouts/flyout_content.dart)、[`menu_flyout.dart`](lib/src/controls/flyouts/menu_flyout.dart)：菜单项内边距 11,4,11,5，图标后 12，按下时文字色不变，分隔线上下各 1。
- [`slider.dart`](lib/src/controls/inputs/slider.dart)：已选段与轨道同粗，内圈缩放的时长与曲线。
- [`radio_button.dart`](lib/src/controls/inputs/radio_button.dart)：文字距圆圈 8。
- [`pane_items.dart`](lib/src/controls/navigation/navigation_view/pane_items.dart)：导航项左右外边距 4。

## 升级步骤

1. 从新版 pub 缓存重新复制 `lib/`、`assets/`、`fonts/`、`LICENSE`、`pubspec.yaml` 和 `l10n.yaml`，并检查包是否新增了运行所需的资源。
2. 复查本页列出的控件和材质实现，重新应用新版仍需要的改动。更新根 `pubspec.yaml` 中的版本和本页的来源版本，然后运行 `flutter pub get`。
3. 运行 `flutter analyze` 和 `flutter test`，并在真实 Windows 窗口中验证浅色与深色 Acrylic 浮出层。
4. 若新版 `fluent_ui` 已修复此问题，或 Flutter 渲染器已修复且项目支持的 Windows 环境已用上修复，先用未打补丁的版本在真实 Windows 窗口中验证。通过后移除本地副本及路径覆盖，同步更新架构文档和回归测试，再运行 `flutter pub get` 和全量检查。
