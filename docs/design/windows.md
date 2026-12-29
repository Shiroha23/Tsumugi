# Windows 设计文档（Fluent 2）

> 状态：已定（2026-12-17 用户确认以第六轮定稿画板为准，规范出处及取舍见 §9、§12），实现中。适用于 `AppPlatformStyle.fluent`。
> 上位文档：[`docs/architecture.md`](../architecture.md) §4.8（各平台遵循自己的规范）与 §4.8.2（Windows 的选型与决定）。本文把 §4.8.2 展开成可以照着实现和验收的规格。

## 0. 依据与优先级

冲突时按下列顺序取舍，上面的优先：

1. **定稿画板**：画布「第六轮：Windows 完整设计（定稿）」决定页面结构和数值。
2. **Fluent 2 / WinUI 3 规范**：画板未覆盖的状态、动效和令牌参考 Microsoft Learn、WinUI 3 源码与 Windows Community Toolkit。出处见 §12。
3. **本文**：记录规范未规定的实现决定，以及画板与规范的取舍（§9）。

`fluent_ui` 的令牌和度量以项目实际依赖的 4.18.1 源码为准（`lib/src/styles/color_resources.dart`、`typography.dart`、`controls/navigation/navigation_view/pane.dart` 等），不以 GitHub 上的最新代码为准。`fluent_ui` 与 WinUI 不一致的地方见 §9。§12 标「本文决定」的项目没有规范出处，是本文的取舍。

单位一律为有效像素（epx）。

## 1. 令牌

页面与组件通过令牌引用主题颜色。令牌来自 `FluentTheme.of(context).resources`（`ResourceDictionary`）与 `FluentTheme.of(context).accentColor`，深色和高对比度颜色由主题提供；漫画背景和视频浮层定稿色见 §5.9–5.10。

### 1.1 颜色

| 用途 | 令牌（`ResourceDictionary`） | 浅色 | 深色 |
|---|---|---|---|
| 主要文字 | `textFillColorPrimary` | `#E4000000` | `#FFFFFFFF` |
| 次要文字（说明、未选中项、元数据） | `textFillColorSecondary` | `#9E000000` | `#C5FFFFFF` |
| 第三级文字（占位、弱提示） | `textFillColorTertiary` | `#72000000` | `#87FFFFFF` |
| 窗口底（无 Mica 时的回退） | `solidBackgroundFillColorBase` | `#F3F3F3` | `#202020` |
| 内容 Layer（导航窗格右侧整块） | `layerFillColorDefault` | `#80FFFFFF` | `#4C3A3A3A` |
| 卡片底 | `cardBackgroundFillColorDefault` | `#B3FFFFFF` | `#0DFFFFFF` |
| 卡片悬停 | `cardBackgroundFillColorSecondary` | `#80F6F6F6` | `#08FFFFFF` |
| 卡片描边 | `cardStrokeColorDefault` | `#0F000000` | `#19000000` |
| 分隔线 | `dividerStrokeColorDefault` | `#0F000000` | `#15FFFFFF` |
| 透明控件悬停（导航项、文字按钮、列表行） | `subtleFillColorSecondary` | `#09000000` | `#0FFFFFFF` |
| 透明控件按下 | `subtleFillColorTertiary` | `#06000000` | `#0AFFFFFF` |
| 标准控件底（按钮、输入框） | `controlFillColorDefault` | `#B3FFFFFF` | `#0FFFFFFF` |
| 标准控件悬停 / 按下 | `controlFillColorSecondary` / `controlFillColorTertiary` | `#80F9F9F9` / `#4DF9F9F9` | `#15FFFFFF` / `#08FFFFFF` |
| 控件描边 | `controlStrokeColorDefault` | `#0F000000` | `#12FFFFFF` |
| 强调色（主按钮、选中竖条、开关、链接） | `accentColor`（系统强调色，经 `dynamic_color` 读取） | 强调色的 `.dark` 档 | 强调色的 `.lighter` 档 |
| 警告（InfoBar） | `systemFillColorCaution` / `systemFillColorCautionBackground` | `#9D5D00` / `#FFF4CE` | `#FCE100` / `#433519` |
| 错误（InfoBar、危险操作文字） | `systemFillColorCritical` / `systemFillColorCriticalBackground` | `#C42B1C` / `#FDE7E9` | `#FF99A4` / `#442726` |

- 强调色跟随 Windows 设置中的强调色（§4.8.2），不提供应用内选色。读取失败时用 Windows 默认蓝 `#0078D4` 生成 `AccentColor`。
- 封面、源图标块等「内容色」不是令牌：源图标块底色用 `controlFillColorSecondary`，文字用 `textFillColorPrimary`。

### 1.2 材质与层级

自下而上，与 Windows 11 设置相同：

1. **窗口底**：Mica（`DWMSBT_MAINWINDOW`，原生实现见 §4.8.2）；窗口圆角 8，最大化与贴靠时为 0（由系统处理）。标题栏和导航窗格直接画在 Mica 上，不加底色。不支持 Mica 时为 `solidBackgroundFillColorBase`。
2. **内容 Layer**：导航窗格右侧整块，`layerFillColorDefault`，左上角圆角 8，左边与上边 1 epx `cardStrokeColorDefault` 描边。LeftMinimal 时不画圆角和左描边。
3. **卡片**：在 Layer 上，`cardBackgroundFillColorDefault` + 1 epx `cardStrokeColorDefault`。设置卡片行照 `SettingsCard` 只有描边、没有阴影；内容卡片（「继续」「收藏中」）在浅色和深色均使用相同的描边规则，圆角 8，无阴影（照画板，见 §9）。
4. **轻触即关的弹出层**（`Flyout`、`MenuFlyout`、`ComboBox` 下拉，以及 LeftCompact / LeftMinimal 时覆盖式展开的导航窗格）：Acrylic，圆角 8（Learn「Materials」：Acrylic 只用于轻触即关的临时表面；WinUI 覆盖式窗格底为 `NavigationViewDefaultPaneBackground` = `AcrylicInAppFillColorDefaultBrush`，常驻展开的窗格为透明，直接透出 Mica）。`ToolTip` 圆角 4。
5. **`ContentDialog`**：不用 Acrylic。底 `solidBackgroundFillColorBase`、1 epx `surfaceStrokeColorDefault`、圆角 8，背后为 Smoke 遮罩（`smokeFillColorDefault`）。标题与正文区叠一层 `layerFillColorAlt`（浅色为白），底部按钮区保持底色，两区之间 1 epx `cardStrokeColorDefault` 分隔线（照 WinUI `ContentDialog` 的 TopOverlay 与画板「状态与弹出层」第 7 个窗口）；标题用 Subtitle（20 / 28 粗体）。

### 1.3 字阶

`FluentTheme.of(context).typography`，字体 Segoe UI Variable（中文回退微软雅黑 UI）：

| 名称 | 字号 / 行高 | 字重 | 用途 |
|---|---|---|---|
| Caption | 12 / 16 | Regular（Segoe UI Variable Small 字形；见 §9） | 说明文字、元数据、徽标 |
| Body | 14 / 20 | Regular | 正文、列表行、控件文字 |
| Body Strong | 14 / 20 | Semibold | 选中的选择栏项、分组标题 |
| Body Large | 18 / 24 | Regular | 不用 |
| Subtitle | 20 / 28 | Semibold | 区块标题（「继续」「章节（N）」「收藏中」） |
| Title | 28 / 36 | Semibold | 页面标题、面包屑 |
| Title Large / Display | 40 / 52、68 / 92 | Semibold | 不用 |

封面标题使用 13 / Regular（§2.3），与 Windows 媒体播放器、Microsoft Store 的封面网格一致。应用标志使用 §3 和 §5.7 的字号。小说正文字号由阅读设置决定，不属于字阶。

**各语言的字体**：西文一律 Segoe UI Variable；中文回退字体在繁体界面为 Microsoft JhengHei UI，其余为 Microsoft YaHei UI。

### 1.4 圆角、间距、尺寸

- **圆角**：控件、`ToolTip`、设置卡片行与滑块 4（`ControlCornerRadius`）；进度条照 WinUI 为 1.5（底轨 0.5）；弹出层、对话框、窗口 8（`OverlayCornerRadius`）；内容卡片、内容 Layer、横幅 8（本文决定）；封面 4。不使用其他值（源应用头部 32×32 的源图标块为 6，是放大的源图标，按比例取值）。
- **间距**（Learn「Content layout and spacing」）：按钮之间 8，控件与上方标题 8，控件与旁边标签 12，内容区块（卡片、表面）之间 12，表面到边缘 16。同一组设置卡片行之间 4、组与组之间 28（本文决定，照 Windows 11 设置）。
- **控件高度**：按钮内边距 11,5,11,6、描边 1，高度由内容决定（Body 文字时约 32）；`TextBox` 内边距 10,5,6,6；导航项高 36、相邻项间隔 2（行距 38，照画板）；设置卡片行与列表行最小 68。
- **点击区域**：鼠标最小 32×32；可能用触摸的控件（阅读器、播放控件）最小 40×40。
- **图标**：导航与按钮内 16；设置卡片 20；空状态 48。标题栏与关于页使用同一个强调色底、白色粗体 T 应用标志。用 Segoe Fluent Icons，即 `fluent_ui` 的 `WindowsIcons`（字体 SegoeIcons.ttf）；不用 `FluentIcons`，它是 Office / Windows 10 时期的 Fabric MDL2 Assets。Segoe Fluent Icons 没有的图标取意思最近的字形（如损坏图片用 Photo、排行用 AreaChart）；没有单个书签字形，「收藏」用 Windows 惯用的 FavoriteStar，已收藏与选中用 FavoriteStarFill。图标形状以 Segoe Fluent Icons 为准，画板上的图标只表示位置和尺寸（照用户决定）。

## 2. 布局与断点

### 2.1 NavigationView 三档

阈值与 WinUI `NavigationView` 默认值一致（`fluent_ui` 的 `kCompactModeThresholdWidth` = 640、`kExpandedModeThresholdWidth` = 1008）：

| 窗口宽度 | 模式 | 窗格 |
|---|---|---|
| ≥ 1008 | LeftExpanded | 展开宽 **280**（照画板；WinUI `OpenPaneLength` 默认 320，见 §9） |
| 641–1007 | LeftCompact | 图标条宽 48（WinUI `CompactPaneLength`）；汉堡按钮在标题栏（照画板，同 LeftMinimal），点开以覆盖方式临时展开，浮出的窗格为 Acrylic（同 LeftMinimal） |
| ≤ 640 | LeftMinimal | 只有标题栏里的汉堡按钮，点开为覆盖式窗格（Acrylic） |

窗格内容自上而下：搜索框 `TextBox` → 收藏 / 历史 / 下载 → 分隔线（`NavigationViewItemSeparator`）→ 源（按用户排序，最多 8 个）→ 弹性空白 → 底部（`FooterMenuItems`）「源管理」、「设置」（照画板）。窗格里的源由用户排序：顺序与源管理页相同（在源管理页拖动调整），取前 8 个；不按最近打开排序，点击某个源不会改变它的位置（照画板评论：源列表的排序由用户决定）。Compact 模式：源图标块接在分隔线后，「源管理」图标在底部「设置」上方。Compact 模式下搜索框收成放大镜图标，点击后展开窗格并聚焦搜索框。

### 2.2 内容区

- **内边距**：展开窗格时上 28、左右 36（照画板）；Compact 与 Minimal 时 24（画板窄窗口）。页面标题行高 36（Title 28/36，照画板；Learn 的 NavigationView Header 为 52），标题行留出 20 的间距；紧跟标题的选择栏放在这段间距内，余量留在栏下。页面头右侧的命令与标题垂直居中。
- **最大宽度**：设置类页面与列表页（历史、下载、源管理）内容最大宽 900（照画板；Learn「App settings」为约 1000–1100），左对齐，单列自上而下；窗口再宽时右侧留空，不拉长卡片；设置和列表的分组标题使用同一组件，采用 Body Strong（14 / 600）及 `textFillColorPrimary`；内容浏览页（收藏、源应用、搜索）铺满，不限宽。
- **页面头**：页面标题（Title）在左；页面操作在同一行靠右（`CommandBar` 的主要命令为文字按钮，次要命令收进「···」）。源管理、源应用和搜索的选择栏紧跟标题行，文字中线与标题文字中线相差 43（照画板）；其余页面标题下方按各页布局。

### 2.3 封面网格

- 列数 = max(2, ⌊(可用宽 + 16) ÷ 136⌋)，即最小列宽 120、列距 16；列宽随可用宽度伸缩，铺满内容区。
- 行距 18；封面 3:4、圆角 4；标题在封面下方 6，13 / Regular，最多两行。
- **封面比例**：源可以声明封面是竖版、横版或方形（source-spec §1 `coverShape`）。源自己的页面（封面网格、封面行、排行卡片、源内搜索）和搜索结果中该源那一组按声明排格子，其他页面（收藏等）一律 3:4：

  | 声明 | 格子 | 最小列宽 | 1200 宽窗口每行 |
  |---|---|---|---|
  | 竖版（缺省） | 3:4 | 120 | 6 |
  | 方形 | 1:1 | 120 | 6 |
  | 横版 | 16:9 | 184 | 4 |

  列数公式不变：max(2, ⌊(可用宽 + 16) ÷ (最小列宽 + 16)⌋)，列距、行距、标题相同；骨架与成品同一比例。
- **图片与格子不是同一类比例时**：图片按宽高比分为竖版（< 0.9）、方形（0.9–1.1）、横版（> 1.1）。与格子同类时铺满裁切；不同类时完整显示、在格子里居中，空处为 `subtleFillColorSecondary`（与缺图占位相同），只有格子有圆角，图片自身不加。适用于所有封面，包括历史、下载、「继续」卡片、「收藏中」和列表行的小封面；横幅不适用，始终铺满。不做瀑布流（用户 2026-12-23 确认）。
- 例：1280 宽、展开窗格 280、左右内边距 36 → 可用宽 928 → 6 列；900 宽、Compact、内边距 24 → 可用宽 804 → 6 列；640 宽、Minimal → 可用宽 592 → 4 列。

## 3. 外壳

- **标题栏**（Learn「Title bar」）：高 32，延伸到内容（`ExtendsContentIntoTitleBar` 的做法）。左起：返回按钮（需要时才出现；图标 16，距左边 16、距下一元素 16）、LeftCompact 与 LeftMinimal 时的汉堡按钮（照画板；WinUI 默认在窗格顶部，见 §9）、应用标志 16×16（圆角 4、字号 10 粗体；无返回时距左边 16）、标题文字（Caption 字阶，距图标 16）；右侧是系统的最小化 / 最大化 / 关闭按钮，尺寸由系统决定。窗口失去焦点时标题栏所有元素变为半透明（文字用 `textFillColorTertiary`）。标题栏中按钮以外的部分可拖动窗口。
- **返回**：只在标题栏，不放在页面内（Learn「Navigation history」：自定义标题栏时返回按钮放在标题栏）。出现条件：当前页不是窗格的一级目标（详情、设置子页、源应用的下级页、阅读器、播放页）。标题栏没有显示返回按钮、而页面自己能返回时（如系统不支持自定义标题栏），页头补一个箭头；只看页面自己能否返回，打开菜单或对话框时不出现。源应用主页面（`/source/:id`）是窗格的一级目标：从收藏、历史等页面点进来时虽然能返回，标题栏与页头也都不放返回按钮；`Alt+←`、鼠标侧键与 `Esc` 仍可返回。源应用的下级页、详情等照常显示。
- **导航项**：高 36、相邻项间隔 2（行距 38），Compact 图标项使用相同行距，图标 16。展开窗格与 Compact 图标条用同一个图标列：宽 40、距窗格左缘 4，图标在列中居中（16 的图标左缘在 x = 16，20 的源图标在 x = 14）；文字距窗格左缘 48（图标列后 4）。两种状态图标位置相同，收起时图标不横向移动（照 WinUI，见 §9）。悬停 `subtleFillColorSecondary`，按下 `subtleFillColorTertiary`；选中为 `subtleFillColorSecondary` 底 + 左侧 3×16、圆角 2 的竖条（`accentFillColorDefault`，垂直居中）+ 文字 Body Strong（本文决定）。
- **源图标块**：20×20、圆角 4，底 `subtleFillColorSecondary`（画板为 #E8E8E8；`controlFillColorSecondary` 在 Mica 上几乎看不出），源名首字 11 / Semibold。
- **分隔线**：收藏 / 历史 / 下载与常用源之间，1 px `dividerStrokeColorDefault`，左右各缩进 16、上下各 6（照画板）。不再有「源」分组标题和「管理」链接。
- **搜索框**：高 32、距标题栏底 6、距首个导航项 8、圆角 4，占位「搜索收藏和所有源」，放大镜在右；聚焦时底边 2 epx 强调色。搜索时关键词留在框内，聚焦时显示清除按钮（同 `TextBox`），窗格不选中任何项。`Ctrl+K` 聚焦，快捷键写在 `ToolTip` 里，不写在框内。Compact 图标条里搜索框收成放大镜项，放在与搜索框同一行：搜索区高 46（上 6、框 32、下 8），放大镜项垂直居中对准搜索框；搜索区上方（标题栏一行）两种状态同高。窗格展开或收起时，搜索与各导航项都不上下移动（照 WinUI：`PaneAutoSuggestButton` 与 `PaneAutoSuggestBoxPresenter` 同在 `AutoSuggestArea` 一行，`NavigationView.xaml`）。

## 4. 组件

每个组件列出各状态；未列出的状态按 `fluent_ui` 默认实现。

### 4.1 按钮

| 类型 | 用途 | 静止 | 悬停 | 按下 | 禁用 |
|---|---|---|---|---|---|
| 主按钮 `FilledButton` | 每页最多一个：继续阅读、导入源、立即同步、保存 | 强调色底、`textOnAccentFillColorPrimary` 字 | 强调色 90% 不透明 | 强调色 80%、字 `textOnAccentFillColorSecondary` | `accentFillColorDisabled` |
| 标准按钮 `Button` | 次要操作：已收藏、下载、测试连接、打开验证页、规则仓库 | `controlFillColorDefault` + 描边 | `controlFillColorSecondary` | `controlFillColorTertiary`、字次要色 | `controlFillColorDisabled` |
| 文字按钮（Subtle） | 页面头命令、「···」、清除全部 | 透明 | `subtleFillColorSecondary` | `subtleFillColorTertiary` | 字 `textFillColorDisabled` |
| 超链接按钮 | 全部历史、查看全部、倒序、管理 | 强调色文字 | 底 `subtleFillColorSecondary` | 底 `subtleFillColorTertiary` | 字 `textFillColorDisabled` |
| 危险操作 | 删除配置、清除全部、清空 | 页面头命令（清除全部、清空）与其他文字按钮相同，用默认文字色（照画板）；页面内删除单个对象的按钮（删除配置）用 `systemFillColorCritical` 字。点击后都必须经 `ContentDialog` 确认 | 同文字按钮 | 同文字按钮 | 同文字按钮 |

按钮内边距 11,5,11,6、圆角 4，图标与文字间距 8；相邻按钮间距 8。

### 4.2 卡片与列表行

- **内容卡片**（「继续」卡片、搜索的「收藏中」）：圆角 8、内边距 10；整卡可点击，悬停换 `cardBackgroundFillColorSecondary`。「继续」卡片宽 200：封面 42×56（圆角 4）、标题 Body Strong 一行、进度文字 Caption 次要色、3 epx `ProgressBar`。
- **设置卡片行**（设置各页、源管理）：照 Community Toolkit `SettingsCard`。最小高 68、内边距 16、圆角 4、描边 1；图标最大 20，图标与文字间距 20；标题 Body + 说明 12 次要色；右侧控件最小宽 120，可点击时末尾 `›` 图标 13；同组卡片间距 4；整行可点击时悬停换色。
- **列表行**（历史、下载）：设置卡片行的变体，最小高 68（同 `SettingsCard`，与画板一致）、内边距 16，左侧为封面 36×48（圆角 4）代替图标，封面与文字间距 16；标题 Body、说明 Caption 次要色；右侧时间 Caption 次要色，再右为 32×32 的删除按钮 ✕（一直显示，照画板）。
- **封面**：3:4（源声明了比例时见 §2.3）、圆角 4，无描边；图片与格子不是同一类比例时完整显示（§2.3）；缺图或加载失败时，保留封面尺寸，使用 `subtleFillColorSecondary` 底、圆角 4 及居中图标（含「继续」卡片的 42×56 封面）；悬停时叠 `subtleFillColorSecondary`；右键与长按弹出 `MenuFlyout`（同 `AppActionRegion`）。

### 4.3 选择栏（类型筛选、源应用分区、小说窗格的「目录 / 阅读设置」）

对应 WinUI 3 的 `SelectorBar`（Learn「Selector bar」）。`fluent_ui` 4.18.1 没有这个控件，按 WinUI 源码（`SelectorBar_themeresources.xaml`）在控件层实现（`FluentSelectorBar`）；不用 `ToggleButton` 或 `TabView` 代替。

- 文字项 Body，项内边距 12,10,12,7，项圆角 4（悬停底 `subtleFillColorSecondary`），整栏上下内边距 4，左对齐；紧跟页面标题时按 §2.2 定位。
- 未选项 Body Regular、`textFillColorSecondary`，选中项 Body Strong（600）、`textFillColorPrimary`；选中项底部为高 3 的 `accentFillColorDefault` 短条，宽约 16（WinUI 为宽 4 的短条横向放大 4 倍），圆角 1；切换时短条不在项之间移动，而是在新选中项上长出，见 §7。
- 键盘：整栏是一个 Tab 停靠点，左右方向键切换。

### 4.4 输入与选择

- `TextBox` / `AutoSuggestBox`：高 32、圆角 4；静止时底边 1 epx `controlStrongStrokeColorDefault`，聚焦时 2 epx 强调色；清除按钮只在聚焦且有内容时显示，失焦后即使有内容也隐藏（WinUI `TextBox` 的 `CanInvokeDeleteButton`）。
- `ComboBox`：最小宽 160、高 32；下拉为 Acrylic 弹出层。
- `ToggleSwitch`：轨道 40×20，拇指 12（悬停 14）；显示「开 / 关」文字（Learn「Toggle switches」：尽量用默认的 On / Off 文字）。WinUI 默认文字在开关右侧；放在设置卡片行右端时文字在开关左侧（本文决定，照 Windows 11 设置）。
- `Slider`：轨道 4、拇指 20（内圈强调色）；数值显示在标签行右侧，不用悬停气泡。
- `RadioButton` / `Checkbox`：20，与文字间距 8。
- 小号切换按钮（源应用 · 分类的筛选项）：`ToggleButton`，高 28、左右内边距 10、圆角 4、项间距 6。选中为 `accentFillColorDefault` 底、`textOnAccentFillColorPrimary` 字，未选中为标准按钮样式。

### 4.5 反馈

- **InfoBar**（Learn「InfoBar」）：内嵌在布局里，不浮在内容上；圆角 4，撑满可用内容宽，最大 900（照画板）。用于应用状态，不用来直接回应用户刚做的操作。Warning 显示「需要验证」和手动完成验证的说明，提供标准按钮「打开验证页」及文字按钮「重试」；Error 显示「加载失败」和具体原因，提供标准按钮「重试」；不可忽略的状态设为不可关闭。标题、说明与按钮在同一行，按钮靠右（照画板）；InfoBar 可用宽度小于 600 时改为 WinUI 的 `IsLong` 排法：标题、说明上下排列，按钮换到下方一行，保证窄列里按钮仍完整可点。「测试连接」这类操作的结果不用 InfoBar，在按钮行旁以带图标的 Caption 文字显示。源的导入 / 安装对话框和规则仓库页里的提示也用 InfoBar（不用 Material 的彩色容器）：清单校验失败、安装失败、仓库检查失败、更新需要再次确认权限为 Error；清单里有客户端不支持的设置等提示为 Warning；不可关闭，多条消息逐行列出。
- **临时提示**（复制成功等直接回应用户操作的一句话反馈，照定稿画板「状态与弹出层」第 9 个窗口）：不用 InfoBar（上一条：InfoBar 内嵌、不回应用户操作；其信息底色 `systemFillColorAttentionBackground` 半透明，浮在内容上会透出阴影而发灰）。改用与 `MenuFlyout` 相同的浮出层表面：Acrylic、圆角 8、1 px 浮出层描边与浮出层阴影，深色同样沿用 `MenuFlyout` 的深色表面。位置在内容区底部水平居中、距底 24；高 48，左 16 右 8，内容依次为 16 的强调色信息图标、Body Strong 文字、32×32 的关闭按钮（✕）。显示 3 秒后自动消失，也可点 ✕ 关闭；出现与消失用 §7「浮出层」的动画。同一时刻只显示一条，新的替换旧的。
- **骨架**：与成品同尺寸、同圆角，底 `subtleFillColorSecondary`，透明度 1.2 s 呼吸；「减弱动态效果」开启时静止。
- **ProgressRing**：页面级刷新放在页面标题右侧，16；按钮内的等待替换按钮图标，16。
- **ProgressBar**（WinUI 源码 `ProgressBar_themeresources.xaml`）：进度条高 3（`ProgressBarMinHeight`）、圆角 1.5，强调色；底轨是一条居中的 1 px 细线（`ProgressBarTrackHeight`，圆角 0.5），颜色 `ControlStrongStrokeColorDefault`（浅色 #72000000、深色 #8BFFFFFF）。底轨不与进度条同粗。
- **空状态**：内容区水平居中、图标顶部距内容 Layer 顶部约 236（照画板）：48 线性图标（`textFillColorSecondary`）、Subtitle 标题、Body 次要色说明、主按钮。
- **ContentDialog**（Learn「Dialogs」与 WinUI 源码）：用于确认用户操作。宽度随内容，最小 420（照画板「状态与弹出层」第 7 个窗口；WinUI 默认最小 320）、最大 548，内边距 24、按钮间距 8。按钮顺序照 WinUI：主按钮（强调色）在左、文字写明动作（如「删除配置」），次按钮（如「恢复默认」）在中，关闭按钮「取消」在右；危险操作不设 `DefaultButton`，回车不会触发删除。
- **表单字段的标题**（WinUI TextBox / ComboBox / ToggleSwitch 的 `Header`）：三种控件用同一种标题，正文字号、主文字色、标题在控件上方、间距 8；ToggleSwitch 在开关右侧显示状态文字「开」/「关」。对话框里的设置项（如源设置）按此排列；设置页的卡片行仍用 SettingsCard。

## 5. 页面

每页对应画布上的一个窗口（括号内为画板编号，见 §11）；页面结构与数值都以画板为准，§1–§4 记录画板的值及画板没画到的部分。

### 5.1 收藏（r4-1；空状态 r6-8、深色 r6-9、窄窗口 r6-10）

页面标题「收藏」→「继续」区块（Subtitle + 右侧超链接「全部历史」；一行「继续」卡片，放不下的不显示）→ 类型选择栏（全部 / 漫画 / 小说 / 视频 / 已下载）→ 封面网格。点「继续」卡片直接接着看，右键菜单为「继续」「查看详情」，与历史（§5.4）打开方式相同。没有收藏时为空状态：标题「还没有收藏」，说明「先导入一个源，或把源清单文件拖进窗口。」，主按钮「导入源」。

### 5.2 搜索结果（r4-3）

窗格搜索框回车后打开。标题「“关键词”的搜索结果」→ 紧跟标题行的类型选择栏（§2.2）→「收藏中」区块（内容卡片宽 300（照画板），右侧标准按钮「继续」）→ 每个源一个区块（Subtitle 源名 + 右侧「查看全部」，封面网格只显示一行）。每个源独立显示状态：加载中为骨架；需要验证和出错时使用 §4.5 的 InfoBar，验证按钮为「打开验证页」；没有结果的源折叠到末尾一行「N 个源没有结果」，点击展开。

### 5.3 详情（r5-1）

返回在标题栏；窗格保持进入前的选中项。

- 头部：封面圆角 8，按图片的真实比例显示、不裁切。宽度按图片的类别（§2.3）固定，高度随比例、取整到 1：竖版 160（3:4 时为 160×213；可用内容宽小于 360 时缩至 92）、方形 213、横版 284（16:9 时为 284×160），方形与横版最多占内容宽的 40%。宽高比限制在 0.5–2.4，超出时按限值取格子、图片完整显示。没有封面或加载失败时用源声明的比例（缺省 3:4）。加载中也用源声明的比例占位，图片到达后换成真实比例；图片已在内存里时（如从网格点进来）直接按真实比例，不变形。右侧 Title 标题、Caption 次要色「作者 · 源名 · 状态」、标签（`controlFillColorSecondary` 底、圆角 4、Caption）、简介（Body，3 行截断，点击展开）；封面始终与信息列顶部对齐：信息列比封面矮时，按钮行贴底并与封面底边对齐；信息列更高时（标题、标签很多或简介展开），封面留在顶部不动，按钮行跟在内容后面。按钮行：主按钮「继续阅读 · 第 N 话」（无进度时「开始阅读」）、标准按钮「已收藏 / 收藏」与「下载」，已有的「···」菜单同排。加载骨架与成品同一结构，封面、标题、章节的位置不变；进度环在标题行右侧。
- 视频（没收藏也没看过时先到这里，2026-12-29 用户确认）：结构相同，「章节」写「剧集」，主按钮写「开始观看」「继续观看 · 第 N 集」，当前集写「看到 12:04」。
- 章节：Subtitle「章节（N）」+ 右侧「倒序」；章节为扁平行，展开窗格时 4 列、Compact 3 列、Minimal 2 列；行高 36、`cardBackgroundFillColorDefault`、圆角 4、间距 4；当前章左侧强调色竖条 + 右侧 Caption「读到第 N 页」；已下载的章节右侧 Caption「已下载」。

### 5.4 历史（r5-2）

标题「历史」+ 右侧文字按钮「清除全部」（带图标，需确认）。按日分组（Body Strong：今天 / 昨天 / 日期）；每条为列表行：标题 Body、Caption 次要色「源名 · 章节 · 页 / 时间点」、右侧时间 Caption 次要色与删除按钮 ✕（一直显示）。

- **点一行**：漫画、小说、视频都直接打开阅读器 / 播放页，从记录的位置接着看。已看完的视频位置记为 0，从头播放同一集（与详情页的「继续」相同）。视频那一集已不在作品的剧集列表里、也没有下载时，改开详情页。
- **点左侧封面**：进入作品详情页（鼠标为手形，`ToolTip`「查看详情」）。
- **右键菜单**：「继续」「查看详情」「删除记录」。

### 5.5 下载（r5-3）

标题「下载」+ 右侧文字按钮「全部暂停」「清空」（需确认）。存储卡片（照画板：内边距 16，文字行与进度条间距 10）：「已占用 X · 共 N 部」+ 右侧 Caption 次要色「磁盘剩余 X」（下载目录所在磁盘对当前用户可用的空间）+ `ProgressBar`，值为已占用 ÷（已占用 + 磁盘剩余），即下载最多还能用到的空间里已用掉的比例。读不到磁盘剩余时不显示「磁盘剩余」和进度条。分组「正在下载」与「已下载」使用 §4.2 的历史列表行样式（高 68，封面 36×48 与文字间距 16）。正在下载行的进度条随行内空间伸展、最大宽 360，右侧为标准按钮「暂停 / 继续」。已下载行右侧为 `›`，进入该作品的已下载章节。

**某部作品的已下载章节**（「已下载」或「正在下载」行进入；画板没有这一页，以下为本文决定，沿用本节和 §5.7 已有的组件）：

- 留在外壳里：显示导航窗格，「下载」保持选中；返回用标题栏的返回键，页面内不放返回箭头。不占满窗口（占满窗口只用于播放页与阅读器，§5.9、§5.10）。
- 标题：面包屑「下载 › 作品名」，与 §5.7 子页标题同一组件（Title 字阶；「下载」次要色、可点击回到下载页，「›」三级文字色，作品名主文字色）。
- 标题行右侧文字按钮（同下载页）：有排队或下载中的章节时「全部暂停」，有已暂停或失败的章节时「全部继续」，以及「删除全部」（需确认，阅读进度保留）。
- 内容最大宽 900、左对齐（§2.2 列表页）。整个源因验证或源不可用而暂停时，列表上方一条 InfoBar 说明原因，验证类错误带「打开验证页」按钮。
- 每章 / 每集一张 §4.2 列表行（最小高 68、内边距 16、行间距 4），没有封面：标题 Body（章名），说明 Caption 次要色：已下载为「已下载 · 大小」，其余为状态（下载中 · 文件数 · 大小 / 排队中 / 已暂停 / 失败：原因）；同一作品有多个分组（线路）时说明前加「分组名 · 」。下载中且多于一个文件时，说明下方为进度条（随行内空间伸展、最大宽 360，同下载页）。
- 行右侧：未完成的章节先放标准按钮「暂停」/「继续」/「重试」，最右为 32×32 的删除按钮 ✕（一直显示，同 §4.2 列表行）。已下载的行可点击，打开阅读器或播放页；其余的行不可点击。右键菜单与现有一致（打开 / 暂停 / 继续 / 重试 / 删除）。

### 5.6 源管理（r5-4，原「全部源」）

窗格底部的「源管理」进入此页（在此页时「源管理」显示选中竖条）。标题「源管理」+ 右侧：筛选输入框（宽 200）、主按钮「导入源」、标准按钮「规则仓库」、「···」。类型选择栏（全部 / 漫画 / 小说 / 视频 / 音乐）紧跟标题行（§2.2）。按类型分组（Body Strong「漫画（2）」）；每个源一个设置卡片行：源图标块、名称、Caption 次要色「版本 · 类型 · 域名」，右侧「开 / 关」+ `ToggleSwitch` +「···」（`MenuFlyout`，内容为该源现有的操作）。

**规则仓库**（画板 19–21）：源管理页头「规则仓库」进入，是应用内页面，返回在标题栏（内容区不放返回箭头），窗格保持「源管理」选中。

- **仓库列表**：面包屑「源管理 › 规则仓库」；标题行右侧标准按钮「检查更新」（Refresh E72C）与强调按钮「添加仓库」（Add E710）。有可更新的源时，列表上方一条信息色 InfoBar「有更新　N 个源可更新。」，右侧标准按钮「全部更新」。每个仓库一张 68 高卡片行：Package（E7B8）图标、仓库名、Caption「地址 · N 个源 · 上次检查 时间」（检查失败时为「检查失败：原因」），右侧「···」菜单（退订）与 ChevronRight；点击进入该仓库。列表下方 Caption 说明。
- **空状态**：照空状态规范：48 Package 图标、Subtitle「还没有订阅任何仓库」、Body 次要色「仓库只是分发渠道，只订阅你信任的仓库。」、强调按钮「添加仓库」。
- **某个仓库**：面包屑「源管理 › 规则仓库 › 仓库名」，标题行右侧筛选框（宽 200，按源名过滤）。下面一行：左侧类型选择栏（全部 + 仓库里出现的类型），右侧语言 `ComboBox`（全部语言）与 `CheckBox`「隐藏 NSFW」。每个源一张 60 高卡片行：首字图标、源名、Caption「版本 · 类型 · 语言」（有更新时「v旧 → v新」）；右侧按钮：未安装「安装」（标准按钮）、有更新「更新」（强调按钮）、已安装与不可用为禁用的文字按钮。上次检查失败时，列表上方为错误色 InfoBar。

**验证 / 登录**（画板 22，WebView）：没有窗格的任务页（同播放器），标题栏标题「验证 / 登录 · 域名」，返回在标题栏，等于取消；Esc 同样取消。顶部命令栏高 56、左右 16、底边细分隔线：左侧 Body Strong 标题（源给的标题或网页标题，没有时为「验证 / 登录」）+ Caption 次要色域名；右侧标准按钮「刷新」（Refresh E72C）与强调按钮「完成」（Accept E73E）。加载中命令栏底边显示 ProgressBar。命令栏下方留 12，信息色 InfoBar（不可关闭，最大宽 900）说明「请在下方页面中手动完成验证或登录，然后点「完成」。」；设了完成地址时改为「…完成后将自动关闭。」。WebView 四周留 16，圆角 4、细描边。

### 5.7 设置（根页 r5-5；外观 r4-2；WebDAV 同步 r6-4；关于 r6-5）

- **根页**：标题「设置」；卡片行从上到下为外观（主题与颜色）、WebDAV 同步、关于 Tsumugi，右侧 `›`。没有「视频」：Android / iOS 上它是「后台播放」开关，Windows 上始终在后台继续播放、没有系统媒体控件，没有可设置的内容；WinUI 设置页只列用户能改的项，所以 Windows 不显示这个入口，`/me/video` 也不再从这里进入。
- **子页标题**：`BreadcrumbBar`「设置 › 外观」，Title 字阶；「设置」为次要色、可点击返回，「›」为三级文字色，当前页为主文字色。页面内不放返回箭头（标题栏的返回仍在）。
- **外观**：卡片行「主题」，说明「更改应用的浅色或深色外观」，右侧 `ComboBox`（使用系统设置 / 浅色 / 深色）。
  下面一行「语言」（没有画板，本文决定），说明「更改应用界面的显示语言」，右侧 `ComboBox`（跟随系统 / 简体中文 / 繁體中文 / English）；三种语言的名称始终用它自己的文字写。确定语言的规则见 architecture §4.9。
- **WebDAV 同步**：状态卡片（同步图标、「上次同步：…」、说明「启动、回到前台、以及本地有改动后 2 分钟内自动同步」、右侧主按钮「立即同步」）；「自动同步」卡片（同步图标、说明「启动、回到前台、以及本地有改动后 2 分钟内」、右侧 `ToggleSwitch`）；「服务器」卡片（左侧标签宽 100 + `TextBox` 最大宽 460：WebDAV 地址（下方 Caption 次要色「只支持 https」）、用户名、密码（已配置时留空，下方说明「留空则保留已保存的密码（仅限同一服务器与用户名）」）、远端目录；下方按钮行从卡片左边开始：标准按钮「测试连接」、主按钮「保存」、危险文字按钮「删除配置」）；底部 Caption 次要色三行：同步的内容、不同步的内容、同步文件不加密的说明（照画板）。现有页面的全部字段、校验与提示保留，只改排布。
- **关于**：头部卡片（共用应用标志 40×40、圆角 8、字号 20 粗体、Subtitle「Tsumugi」、Caption「版本 · GPL-3.0-or-later」）；链接卡片行：源码仓库、发布与原生组件源码包（右侧 OpenInNewWindow E8A7，打开浏览器）；第三方许可证（右侧 ChevronRight E76C，进入应用内页面）；底部 Caption 许可说明。
- **第三方许可证**（画板 16、17）：不用 Flutter 自带的 Material 许可证页。列表页面包屑「设置 › 关于 › 第三方许可证」，标题行右侧 200 宽的筛选框（按包名过滤）；标题下 Caption 说明；每个包一张 48 高的卡片行（包名，右侧 Caption「N 条」与 ChevronRight），按包名排序。详情页面包屑「关于 › 第三方许可证 › 包名」，下方 Caption「N 条许可证」，每条许可证一张卡片（内边距 16，正文可选中复制）。返回都由标题栏负责，内容区不放返回按钮。数据与 Material 版相同：Flutter 自动收集的 Dart 包与引擎许可证，加上 `native_licenses.dart` 登记的原生组件。

### 5.8 源应用（首页 r4-5；分类 r5-6）

头部一行：源图标块 32×32（圆角 6）、源名 Title、右侧「在此源中搜索」`AutoSuggestBox`（宽 240）、「···」（刷新与该源现有的操作）。分区选择栏（按源声明：首页 / 分类 / 排行 / 更新…）紧跟标题行（§2.2）。源应用主页面的页头不放返回箭头，加载中、源内搜索时也一样，新旧标题栏相同（用户 2026-12-23 确认）；从源应用打开的下级页，旧标题栏下仍有页内箭头。

- **首页**：横幅（高 220、圆角 8，底部渐变上叠 Subtitle 白字标题与页码点）；各分区都占满内容宽、上下排，不左右并排（用户 2026-12-23 确认）。各分区标题（含「查看全部」那一行）到内容一律 10，不分横排、网格、排行（同画板）；分区内有切换按钮（`switch`，如日榜 / 周榜）时，标题到按钮行、按钮行到内容也都是 10，内容、骨架、加载失败、「暂无内容」相同，切换时内容位置不跳。
  - **封面行**（`row`，如「本周热门」）：卡片与封面网格（§2.3）用同一算法：列宽、列距 16、封面与标题的尺寸都相同，静止在起点时每一列与各页面的封面网格（分类、「查看全部」等）对齐。横向列表的可视区延伸到内容 Layer 的左右边缘，页边距（36 / 24）算作列表首尾的内边距，因此整数列正好占满内容宽，右侧页边距里露出下一张的一条（展开窗格时 20，窄窗口时 8）作为「还能往右滑」的提示；滑到末尾时最后一张对齐内容右边缘。条目不足以占满时卡片宽不变，靠左排。标题行「查看全部」的文字右边缘与内容右边缘对齐，按钮的悬停底向外伸进页边距（照画板）。
  - **网格**（`grid`）：页面的内容分区（`banner` / `row` / `grid` / `list` / `ranking`；`links` 不算）有两个或以上时，与 `row` 完全相同，用一行封面行；条数仍按 `grid` 自己的 `limit`，都能横向滑到。页面只有这一个内容分区时仍用多行的封面网格。按页面声明的分区类型判断，不随加载结果变化（用户 2026-12-23 确认）。
  - **排行**（`ranking`，如「人气排行」）：页面里除排行外还有其他内容分区（`banner` / `row` / `grid` / `list`；`links` 不算）时，用与封面行同样的封面卡片，标题前显示名次：16 / 700，与标题同一行、基线对齐、间距 6，前三名用强调色，其余用次要色；标题换行时与首行标题左对齐；名次不增加卡片高度，与封面行等高。页面的内容分区全是排行时（一个或多个榜单，如单独的「排行」标签）仍用列表：行距 56，封面 33×44、圆角 4，标题 Body 14，已有副标题（如作者或状态）使用一行次要色 Caption，名次样式同上。按页面声明的分区类型判断，不随加载结果变化。
  - **横向滑动**：封面行与排行卡片放不下时可以横向滑动，不显示滚动条。鼠标移到行上时，还能滑动的一侧出现箭头按钮，滑到头的一侧不显示；点一下滑过一屏（一屏的列数，停在卡片与内容左边缘对齐处，不越过两端）。也可用鼠标按住拖动、Shift + 滚轮、触控板或触摸滑动，拖动松手后不打开作品；竖向滚轮仍滚动整页，不被这一行截走。箭头照 WinUI `FlipView`：16×38、外边距 1、圆角 4，贴内容宽的左右边缘内侧（不放在页边距里，以免与整页滚动条重叠），在封面高度内垂直居中，Acrylic 底，图标 EDD9 / EDDA 字号 8，静止 `controlStrongFillColorDefault`，悬停与按下 `textFillColorSecondary`，按下时图标缩放 0.875；不参与 `Tab` 顺序。键盘 `Tab` 与方向键在卡片间移动时自动滑到当前卡片。
  - 加载骨架与成品同宽、同高、同张数（含右侧露出的一张），排行卡片的骨架在标题前留出名次的位置。
- **分类**：每组一行：左侧组名（Body 次要色，宽 44）+ 小号切换按钮，组名与按钮间距 6；组与组（含选中项展开的下一级行）间距 8，筛选区与下方封面网格相距 18（同画板）；Compact 与 Minimal 时第 4 组起收进「更多筛选」`Flyout`；下方封面网格。一组放不下时这一行横向滑动（用户 2026-12-18 确认，不换行）：不显示滚动条（用户 2026-12-18 确认）；可用鼠标按住拖动、Shift + 滚轮、触控板或触摸横向滑动；竖向滚轮仍滚动整页，不被这一行截走。

### 5.9 视频播放（r4-4）

占满窗口、不带导航窗格；标题栏显示返回与「作品 · 集」，右侧为「详情」按钮（§5.10「标题栏的「详情」」）。窗口宽 ≥ 900 时剧集窗格在右侧，宽 300；窄于 900 时剧集列表移到视频下方：视频占满宽度、16:9，剧集窗格占下方剩余高度，至少 144（标题、线路与一行剧集，本文决定）。窗口太矮、满宽 16:9 的视频下方留不出 144 时，仍用右侧窗格的排法，不缩小视频（缩小后底部控件卡片会比视频还高、遮住进度条）（画板「窄窗口（补充页面）」，2026-12-18 决定：600 宽时右侧窗格会把视频挤到一半宽）。剧集窗格：Subtitle「剧集」、线路 `ComboBox`、剧集为导航项样式（选中有竖条）。底部浮动控件卡片（左、右、下各留 16，圆角 8；浅色 `rgba(249,249,249,.92)`、阴影 `0 8 24 rgba(0,0,0,.25)`、文字和图标用主文字色；深色沿用现有外观）：内边距上 10、左右 16、下 8（照画板）。进度条一行，两端 Caption 时间，时间与进度条间距 12。下一行与进度条相隔 6、高 40：左侧「字幕」，中间上一集 / 播放（40 圆形主按钮）/ 下一集（间距 8），右侧清晰度、倍速、音量、全屏（间距 4）。所有按钮都是无底色无边框的 subtle 按钮（同 WinUI MediaTransportControls 的 AppBarButton），高 32；文字按钮左右内边距 10，图标按钮宽 40；图标 16。倍速写作「1.0×」。上一集、播放 / 暂停、下一集用 Fluent UI System Icons 的 Filled 16（`previous_16_filled`、`play_16_filled` / `pause_16_filled`、`next_16_filled`），与 Windows 11「媒体播放器」一致；Segoe Fluent 只有实心播放（PlaySolid），没有实心暂停和上一集 / 下一集，空心字形在强调色圆形按钮里偏弱（照画板评论）。音量 Volume（E995）、全屏 FullScreen（E740）、字幕 CC（E7F0）仍用 Segoe Fluent Icons。全屏时窗口不显示标题栏（照 WinUI `AppWindow` 的 FullScreen 呈现方式，整窗给视频），全屏按钮换成「退出全屏」BackToWindow（E73F），与 MediaTransportControls 一致。鼠标静止 3 秒或移出窗口后控件与光标一起淡出，移动即出现。清晰度、倍速、字幕菜单打开期间控件不淡出，关闭后重新计时。

**出错**（画板 18）：视频区保持黑色，不换成浅色面；错误用 InfoBar 内嵌在视频区顶部，四周留 16（与控件卡片的边距相同），最大宽 900、靠左（照 Learn「InfoBar」：内嵌在内容区顶部）。需要验证用警告色并给「打开验证页」「重试」，其他错误用错误色只给「重试」，与源应用出错相同。出错时不显示播放控件；右侧剧集窗格照常，可直接换一集。

**播放中途出错**（已经开始播放后解码或网络出错）：同一位置叠一条错误色 InfoBar，标题「播放出错」、说明为原因、右侧标准按钮「重试」，排法与画板 18 相同；画面与播放控件保留，不换成黑底。

#### 合并后的视频页（画板 Video-Windows；布局 2026-12-28 用户确认）

播放页同时显示作品详情。打开规则见 `architecture.md` §5.2「视频详情与播放」：没收藏也没看过的作品先到详情页（§5.3，与漫画、小说同一页面），收藏过或看过的直接到这里（2026-12-29 用户确认）。本节的布局取代上文的布局和 §5.10 中视频的「详情」按钮；出错的 InfoBar 与菜单内容不变，播放控件换成下一节的样式。下列数值取自画板 Video-Windows，另注的除外。

- **标题栏**：返回与「作品 · 集」；剧集还没确定时只有作品名。没有「详情」按钮。
- **底色**：整页不叠内容 Layer 的 `layerFillColorDefault` 与描边，直接透出窗口底，与标题栏同一底色（画板如此；2026-12-29 用户确认）。只有视频页这样，其他页面不变。
- **宽 ≥ 900**：左侧上为播放器（16:9），下为信息，两者一起滚动（2026-12-29 用户确认）；右侧剧集窗格宽 300，单独滚动。
- **宽 < 900**：播放器、信息与剧集从上到下，一起滚动，左右边距与信息区相同。
- **画面圆角**：8，与封面相同（WinUI `OverlayCornerRadius`；2026-12-29 用户要求圆角，数值为本文决定）。黑边、控件的压暗和出错提示一起裁切；全屏时为直角。
- **左右边距**：画面左右各留 12，信息（窄窗口里还有剧集）的左右边距相同，与画面对齐。右边这条空处放滚动条（WinUI `ScrollBarSize` 12，悬停时宽 6、两边各 3），不盖在画面上（2026-12-29 用户确认）。
- **窗口很矮**：画面最高到窗口底部以上 56，露出作品名（上边距 16 加行高 36，取整），不低于 200；超出时左右留黑边（本文决定）。
- **点剧集**：页面滚回顶部，250 ms、曲线 (0.55, 0.55, 0, 1)，与封面行滑动相同；「减弱动态效果」时直接到位（本文决定）。
- **信息**：内边距上下 16、左右 12。左侧为封面，尺寸、比例与圆角同详情页的头部（§5.3：竖版 160 宽，3:4 时 160×213），离右侧文字 16；没有封面时文字占满（2026-12-29 用户确认）。窗口窄于 480 时，封面旁边只放作品名与下面一行，其余在封面下方。文字各部分间距 10，依次为：
  - 作品名 Title（28 / 36 Semibold），右侧「收藏」「下载」标准按钮，高 32、间距 8
  - 「作者 · 源名 · 状态」Caption 次要色，与作品名相距 2，源名为超链接
  - 标签高 24、圆角 4、间距 6
  - 简介 Body，最多 3 行，放不下时可展开
- **剧集窗格**：没有底色和边线，与信息区同一底色（2026-12-29 用户确认，取代画板原来的 `layerFillColorDefault`）。标题右侧为「倒序」超链接。剧集行高 36；右侧 Caption 次要色写「看到 12:04」或「已下载」，两者都有时写前者（本文决定）；看过的集用次要色。；一行放不下时（大字号的英文），排序按钮放到标题下面（本文决定）
- **正在打开**：播放器位置黑底，中央为 48 的进度环；信息与剧集为骨架，作品名先显示。
- **深色**：信息区与窗格用现有令牌，不新增颜色。
- **历史与「继续」**：视频条目的右键菜单没有「查看详情」；历史里点左侧封面与点整行相同，都是接着播（取代 §5.1、§5.4 中对视频的说明）。

#### 播放控件：贴底、没有卡片（画板 Video-Windows-Controls 4 号；2026-12-28 用户选定）

取代上文的底部浮动控件卡片，竖向排列、窄窗口与全屏都用这一种。浅色与深色主题下样子相同，一律用深色主题的令牌。

- **底部压暗**：贴着画面左、右、下边，高 160，自下而上为黑色 .75 → 一半高度处 .55 → 透明。没有底板、圆角、描边和阴影。
- **进度条**：在按钮上方，占满宽度，左右距画面边 20；控件高 32，轨道高 4，滑块 18；已播放段与滑块用深色主题的强调色（画板 #60CDFF），其余为白色 .4。
- **按钮行**：左右、下边距画面 12、12、8；按钮高 40，图标按钮宽 40，文字按钮左右内边距 10；白色，无底色无边框，悬停与按下用 subtle 填充。
  - 左：播放 / 暂停（图标 20）、上一集、下一集、音量（图标 16），然后是「12:04 / 24:10」Caption
  - 右：字幕（只有图标，没有可选字幕时不显示）、清晰度、倍速、全屏
- **画面宽 < 640**：字幕、清晰度、倍速收进「更多」（E712）菜单（本文决定）。
- **字形**沿用上文：播放、暂停、上一集、下一集用 Fluent UI System Icons 的 Filled，其余用 Segoe Fluent Icons。
- **显示与隐藏**：时机与上文相同。进度条与按钮沿用 §7「视频播放控件卡片」的动画；压暗层只变透明度，不移动（本文决定）。
- **字幕**：底部字幕离画面下边至少 88，即控件高 80 再留 8，控件显示时也不会压到进度条（本文决定）。
- **弹出的菜单与音量**：用深色主题（本文决定）。
- **高对比度**：压暗层换成系统窗口色的实底，只铺到控件的高度，文字、图标用系统颜色（本文决定）。
- **出处**：按钮 40、进度条控件高 32 见 WinUI `CommonStyles/MediaTransportControls_themeresources.xaml`；轨道 4、滑块 18 见 `CommonStyles/Slider_themeresources.xaml`；看视频用深色、两行排列见 Learn「Media players」。压暗的高度与浓度、按钮的排列、播放图标 20 官方没有对应样式，照画板。

### 5.10 阅读器（漫画 r6-1；小说 r6-2）

都占满窗口、不带导航窗格，返回与「作品 · 章节」在标题栏。

- **标题栏的「详情」**（漫画、小说相同；视频页没有，见 §5.9）：标题栏右侧高 32 的 Subtle 按钮，样式同「Aa 阅读设置」；小说里在它左边，相隔 8。按钮不属于标题栏的拖动区。标题过长时省略标题，不挤按钮；窗口窄于 400 时不显示「详情」（小说的两个按钮已放不下）。Windows 10 等使用系统标题栏时，按钮在页面自己的标题行右端，顺序相同。全屏时没有标题栏，不另设入口。
  - 菜单、浮出层或对话框打开期间，标题栏的标题与按钮保持不变，不变回「Tsumugi」；只有打开别的页面时才换掉。此时点标题栏的「详情」或「Aa 阅读设置」只关闭浮出层（轻触关闭），再点一次才执行；不能点外部关闭的对话框则不响应（本文决定）。
  - 点击后先保存进度，再离开。紧挨着的上一页就是这部作品的详情页时，直接返回到它；否则用详情页替换当前页，再返回回到进入前的页面（历史、收藏、下载）。
  - 离线时照常打开详情页，由详情页显示出错与「重试」（§5.3）。

- **漫画**：底色 `#1C1C1C`（不随主题）；单页居中、按窗口高度适配；翻页方式只有现有的三种（右→左、左→右、纵向滚动）。底部浮动控件卡片（宽 560、圆角 8、深色 Acrylic，距底 16）：白字文字按钮「上一章」、页码 Caption、`Slider`（多于 1 页时）、白字文字按钮「下一章」、竖分隔线、翻页方式 `ComboBox`、已有的全屏按钮。显示规则同播放页。翻页方式菜单打开期间同样不隐藏；选完后焦点回到阅读区，停在当前页。
- **小说**：底色与文字色取阅读设置的背景（白 / 米黄 / 浅绿 / 深色），不随应用主题。正文最大宽 640 居中，距顶 40。标题栏右侧高 32 的 Subtle 按钮「Aa 阅读设置」使用主文字色并完整显示；窗格打开时底色为 `subtleFillColorSecondary`。按钮开关右侧窗格（宽 320，可收起，记住开关状态）；窗格顶部选择栏「目录（N）/ 阅读设置」。阅读设置：字号、行距、段距、页边距四个 `Slider`（标签行右侧显示数值；实线轨道，已选段为强调色，未选段为 `controlStrongFillColorDefault`，无刻度点）、字体 `ComboBox`、背景 4 个 32×32 色块（选中加 2 epx 强调色描边）、翻页 `RadioButton`（左右翻页 / 上下滚动）。

## 6. 交互

- **键盘**（本文决定，Learn 未规定）：`Ctrl+K` 搜索；`Alt+←` 与鼠标侧键返回；`Esc` 先关闭弹出层，其次返回；`Ctrl+W` 关闭阅读器 / 播放页；`F5` 刷新；`F11` 全屏（阅读器、播放页）；阅读器 `←` `→` `PageUp` `PageDown` `Space` 翻页、`Home` `End` 首页 / 末页；播放页 `Space` 播放 / 暂停、`←` `→` 后退 / 前进 5 秒、`↑` `↓` 音量。按 `Alt` 显示访问键。
- **漫画的鼠标滚轮**（用户 2026-12-19 决定）：不按键时滚轮只用来移动——翻页模式下前后翻页，纵向滚动模式下上下滚动，滚到顶或底也不会变成缩放；按住 `Ctrl` 时滚轮才缩放（以鼠标位置为中心，最大 4 倍），此时不翻页、不滚动。纵向滚动模式下页面居中、最宽 520（沿用 #174 的实现，本文决定）；缩放作用于整个阅读区而不是这一列：放大后页面可以超出 520 铺到窗口两边，在两侧空白处用滚轮也照样滚动或缩放。触控板双指捏合照旧缩放。WinUI `ScrollPresenter` 把滚轮交给系统的 `InteractionTracker`，源码里没有规定何时缩放。
- **焦点**：`Tab` 顺序为标题栏返回 → 窗格 → 页面头命令 → 内容（自上而下、自左而右）；焦点框为 2 epx 外框 + 1 epx 内框（Learn「Reveal Focus」页的焦点框结构；颜色用 `focusStrokeColorOuter` / `focusStrokeColorInner`），只在键盘或手柄移动焦点时显示。
- **鼠标**：悬停态见 §4；`ToolTip` 只用于纯图标按钮和被截断的文字；右键与长按弹出同一个 `MenuFlyout`。
- **拖放**：把源清单文件拖进窗口即进入导入预览；拖入时内容 Layer 显示 2 epx 强调色虚线框与「松开以导入源」。
- **滚动**：WinUI 滚动条静止时隐藏，滚动时或鼠标靠近时显示细指示条，随后淡出，无越界效果，滚轮平滑滚动。滚动条贴内容区（Layer）右边缘：页面左右内边距放在滚动区域里面、随内容滚动，不在滚动区域外面再包一层，最大宽 900 的页面也一样（同 WinUI 页面把 Padding 放在 `ScrollViewer` 内容上、滚动条由 `ScrollViewer` 画在自身边缘；本文决定）。

## 7. 动效

时长按 Learn「Timing and easing」：`ControlFasterAnimationDuration` 83 ms、`ControlFastAnimationDuration` 167 ms、`ControlNormalAnimationDuration` 250 ms（Learn「Motion」的表中另有 333 ms，无名称）。曲线：进入 `Cubic(0, 0, 0, 1)`；退出 `Cubic(1, 0, 1, 1)`；已有元素点到点移动 `Cubic(0.55, 0.55, 0, 1)`；纯淡入淡出为线性 83 ms。

- 窗格一级目标之间切换（包括侧栏里从一个源切到另一个源）：页面刷新（Entrance）转场；进入详情与下级页：钻取（Drill In）转场，返回用钻出（Learn「Page transitions」）。
- 两种转场的数值照 WinUI `NavigationThemeTransition` 的实现（`dxaml/phone/lib/ThemeTransitions.cpp`），不用 `fluent_ui` 的 `EntrancePageTransition` / `DrillInPageTransition`（它们的距离、缩放、曲线都与 WinUI 不同，且没有旧页面的退出动画）。表中曲线为三次贝塞尔控制点 (x1, y1, x2, y2)，时间从导航开始算：

| 转场 | 页面 | 透明度 | 位移 / 缩放 |
|---|---|---|---|
| 页面刷新 | 旧页面 | 0–150 ms 由 1 到 0，曲线 (0.7, 0, 1, 0.5) | 不动 |
| 页面刷新 | 新页面 | 0–150 ms 隐藏，150 ms 起直接为 1 | 150–450 ms 由下方 140 上移到 0，曲线 (0.1, 0.9, 0.2, 1) |
| 钻取 | 旧页面 | 0–100 ms 由 1 到 0，曲线 (0.17, 0.17, 0, 1) | 0–100 ms 放大 1 → 1.04，曲线 (0.1, 0.9, 0.2, 1) |
| 钻取 | 新页面 | 0–333 ms 由 0 到 1，曲线 (0.17, 0.17, 0, 1) | 0–783 ms 缩放 0.94 → 1，曲线 (0.1, 0.9, 0.2, 1) |
| 钻出（返回） | 离开的页面 | 0–100 ms 由 1 到 0，曲线 (0.17, 0.17, 0, 1) | 0–100 ms 缩小 1 → 0.96，曲线 (0.1, 0.9, 0.2, 1) |
| 钻出（返回） | 回到的页面 | 0–333 ms 由 0 到 1，曲线 (0.17, 0.17, 0, 1) | 0–333 ms 缩放 1.06 → 1，曲线 (0.12, 0, 0, 1) |

- 缩放以页面中心为原点。动的只是页面内容：窗格、标题栏和内容区的 Layer（底色、描边、圆角）始终不动，与 WinUI 中 `Frame` 放在 NavigationView 内容区里一致。例外：进出视频页时，另一页的窗格与 Layer 跟着页面一起按上表淡出、淡入（视频页盖住整个窗口又没有底色，它们留在原处会透出来；2026-12-29 用户要求不留旧页面）。
- 旧页面必须在新页面进入前完成上表的退出动画，期间不能露出空白内容区；新旧页面不同时完全可见。
- 动画进行中再次导航：立即结束当前转场，从当前画面开始下一次转场（本文决定）。

控件动画同样照 WinUI 源码（曲线写法同上表）：

| 控件 | 动画 | 出处 |
|---|---|---|
| 导航选中竖条 | 共 600 ms。0–200 ms 竖条从旧位置拉长到覆盖新位置，曲线 (0.9, 0.1, 1, 0.2)；200–600 ms 收缩到新位置的 3×16，曲线 (0.1, 0.9, 0.2, 1)；WinUI 里旧竖条与新竖条同步拉长、收缩（同一位置、同一长度），并在 200 ms 后淡出、600 ms 时为 0，曲线 (0.1, 0.9, 0.2, 1)；因为它始终叠在新竖条上，看上去只有一根竖条伸过去再缩回，旧项原位不能留下正在淡出的竖条。只要两项缩进相同（本应用窗格没有子项，包括页脚「设置」在内都属此类）都用这个动画；缩进不同时 WinUI 改为旧竖条缩到 0、新竖条从 0 长出，各 600 ms | WinUI `NavigationView/NavigationView.cpp`（`PlayIndicatorAnimations`、`PlayIndicatorNonSameLevelAnimations`） |
| 选择栏短条 | 不在项之间移动。新选中项的短条横向放大 1 → 4（宽 4 → 16）并由透明到不透明，167 ms，曲线 (0, 0, 0, 1)；原选中项的短条立即消失 | WinUI `SelectorBar/SelectorBar.xaml`；时长 `ComboBoxItemScaleAnimationDuration`（`ComboBox_themeresources.xaml`） |
| 选择栏切换内容（收藏、搜索、源管理、源应用） | 照 Learn「Selector bar」示例的 `SlideNavigationTransitionInfo`，方向按新旧项的左右：切到右侧的项时新内容从右滑入（FromRight），切到左侧的项时从左滑入（FromLeft）。只动选择栏下方的内容，标题、选择栏和「继续」等其上方的区块不动。旧内容 0–150 ms 向反方向平移 150，曲线 (0.7, 0, 1, 0.5)，150 ms 时透明度由 1 直接变 0；新内容 0–150 ms 隐藏，150 ms 起透明度直接为 1，同时从切换方向一侧 200 处于 150–450 ms 平移到 0，曲线 (0.1, 0.9, 0.2, 1)。动画中再次切换：立即结束当前转场，从当前画面开始下一次（同页面转场）。「减弱动态效果」时只保留线性 83 ms 淡入淡出 | WinUI `dxaml/phone/lib/ThemeTransitions.cpp`（`SlideNavigationTransitionInfo::CreateStoryboards`）；用法见 Learn「Selector bar」 |
| 窗格展开 / 收起（紧凑与最小模式） | 展开 200 ms、收起 100 ms，曲线 (0, 0.35, 0.15, 1)。收起到 Compact 图标条时只有窗格宽度变化，图标不横向移动：图标条每项的图标列宽 40（`CompactPaneLength` 48 − 8）、居中，项外边距左 4，图标左缘固定在 x = 16（同画板 Compact 图标条），收起动画中各帧都在此位置。Compact 浮层收起时，整个动画中浮层仍是展开时的样子（Acrylic 背景、阴影、文字与搜索框），只是右缘向左裁到 48；动画结束后才换成 Mica 图标条，不能在第一帧就换掉 | WinUI `SplitView/SplitView_themeresources.xaml`（`OpenCompactOverlayLeft` → `ClosedCompactLeft`：`PaneRoot` 保持可见，`PaneClipRectangleTransform.TranslateX` 由 0 到 −(展开宽 − 图标条宽)）；图标列见 `NavigationView/NavigationView_themeresources.xaml`（`IconColumn`、`NavigationViewItemButtonMargin` 4,2）与 `NavigationViewItemPresenter.cpp`（`SmallerIconWidth` = 图标条宽 − 8） |
| 对话框 | 出现：缩放 1.05 → 1，250 ms，曲线 (0, 0, 0, 1)；透明度 0 → 1，线性 83 ms。关闭：缩放 1 → 1.05，167 ms，曲线 (0, 0, 0, 1)；透明度 1 → 0，线性 83 ms | WinUI `CommonStyles/ContentDialog_themeresources.xaml` |
| 开关 | 用 `fluent_ui` 的 `ToggleSwitch`，尺寸动画已一致（拇指悬停 12 → 14、按下拉宽到 17，均 83 ms），曲线改为 WinUI 的 (0, 0, 0, 1)（`fluent_ui` 默认为 `fastOutSlowIn`）；开关切换时拇指平移用系统的 `RepositionThemeAnimation`，数值不在公开源码中，沿用 `fluent_ui` | WinUI `CommonStyles/ToggleSwitch_themeresources.xaml` |
| 视频播放控件卡片 | 出现：透明度 0 → 1 并由下方 50 上移到 0，均 300 ms 线性；隐藏：透明度 1 → 0，700 ms 线性 | WinUI `CommonStyles/MediaTransportControls_themeresources.xaml`（`ControlPanelFadeIn` / `ControlPanelFadeOut`） |
| 弹出菜单（`MenuFlyout`，含右键菜单与「更多」菜单） | 打开：菜单内容从展开方向的反侧、菜单高度一半处向展开方向移动到 0，同时裁剪区随之展开、边框纵向缩放 0.5 → 1，均 250 ms，曲线 (0, 0, 0, 1)；关闭：透明度 1 → 0，线性 83 ms。（`fluent_ui` 默认为线性滑入 15% 高度、关闭无动画） | WinUI `dxaml/xcp/dxaml/lib/LayoutTransition_partial.cpp`（`MenuPopupThemeTransition`，时长见 `MenuPopupThemeTransition_Partial.h`）；`ClosedRatio` 0.5 见 `MenuFlyout_Partial.cpp` |
| 封面行箭头 | 出现、隐藏都直接切换，没有动画；按下时图标立即缩放到 0.875 | WinUI `dxaml/xcp/dxaml/lib/FlipView_Partial.cpp`（只切换 `Visibility`）；`CommonStyles/FlipView_themeresources.xaml` |
| 封面行点箭头滑一屏 | 250 ms，曲线 (0.55, 0.55, 0, 1)（已有元素点到点移动）；滑动中再点，从当前目标位置再滑一屏；「减弱动态效果」时直接跳到位 | 时长与曲线见 Learn「Timing and easing」；用于这里是本文决定（WinUI 滚动动画的数值不在公开源码中） |
| 浮出层、工具提示 | 用 `fluent_ui` 默认动画（WinUI 用 `PopupThemeTransition`，时长来自系统动画库 PVL，不在公开源码中） | — |
- 「减弱动态效果」开启时取消位移与缩放，只保留线性 83 ms 的淡入淡出（本文决定）。

## 8. 无障碍

- **对比度**：正文 ≥ 4.5:1，大字（≥ 18 Regular / 14 Semibold）与图标 ≥ 3:1。令牌组合本身满足；在 Mica 着色较深的壁纸下抽查。
- **高对比度**：Windows 高对比度主题开启时用系统高对比度颜色，去掉 Mica 与半透明。
- **读屏**：纯图标按钮都有中文标签；封面读作「作品名，源名，进度」，排行卡片前面加名次（「第 1 名，作品名，源名」）；封面行的箭头只供鼠标使用，不进读屏顺序（读屏与键盘直接在卡片间移动）；选择栏读出当前项与位置（「漫画，已选中，第 2 项，共 5 项」）。
- **文字缩放**：跟随 Windows「文本大小」；200% 时不截断关键操作，封面网格列数随之减少。

## 9. 已知差异与待定

| 项目 | 规范 / 系统应用 | 画板 | `fluent_ui` 4.18.1 | 本文决定 |
|---|---|---|---|---|
| 展开窗格宽度 | WinUI `OpenPaneLength` 默认 320（源码） | 280 | 320 | **280**（照画板） |
| Compact 图标条宽度 | WinUI `CompactPaneLength` 默认 48（源码） | 48 | 50 | 48（覆盖 `fluent_ui` 默认） |
| 导航项图标与文字位置 | WinUI 图标列宽 `CompactPaneLength` − 8 = 40、项外边距 4、文字前 4（源码），展开与 Compact 相同 | 展开时图标 22、文字 52；Compact 图标 16 | — | **照 WinUI**：图标 16、文字 48，展开与 Compact 一致，避免收起时图标跳动（用户确认，2026-12-18） |
| Compact 汉堡按钮位置 | WinUI `NavigationView` 的 `PaneToggleButton` 在窗格顶部（源码） | 标题栏，与 Minimal 相同 | 窗格顶部 | 标题栏（照画板评论，2026-12-18） |
| Caption 字重 | Learn 字阶表为「Small」字形；最小字号规则写「12px Regular」 | Regular | `w300` | Regular（覆盖 `fluent_ui` 默认） |
| 选择栏 | WinUI 3 `SelectorBar` | 文字 + 短条 | 无此控件 | 控件层自行实现（§4.3） |
| 设置与列表页内容最大宽 | Learn「App settings」约 1000–1100 | 900 | — | 900（照画板） |
| 列表行高（历史、下载） | Toolkit `SettingsCard` 最小高 68（源码） | 68，封面 36×48 | — | 68，封面 36×48 |
| 页面头的「清除全部」「清空」 | WinUI 的 `AppBarButton` 无危险色样式 | 默认文字色 | — | 默认文字色 |
| 页面内边距 | Learn「NavigationView」：24，Minimal 时 12 | 上 28、左右 36；窄窗口 24 | `ScaffoldPage` 24 / 12 | 照画板 |
| 列表行删除按钮 | — | 一直显示 | — | 一直显示（照画板） |
| 页面标题行 | Learn「NavigationView」Header 高 52 | 标题 28/36、下方 20 | — | 36 + 20（照画板） |
| 导航项行距 | WinUI 最小高 36、外边距 4,2（源码） | 项高 36、间隔 2、行距 38 | `kPaneItemMinHeight` 40 | 展开及 Compact 均按 38 排列（照画板） |
| 窗格搜索框 | WinUI `TextBox` 最小高 32（§12）；窗格内间距由应用决定 | 高 32、上 6、下 8 | — | 高 32、上 6、下 8（照画板） |
| 选择栏字重 | WinUI `SelectorBar`（§12） | 选中 600、未选中 Regular 次要色 | 无 | 按选中状态应用字重和颜色（照画板） |
| 标题与选择栏 | WinUI `SelectorBar` 由页面布局定位 | 文字中线相差 43 | 无 | 源管理、源应用、搜索均为 43（照画板） |
| 滚动条 | [Learn「Scroll viewer controls」](https://learn.microsoft.com/en-us/windows/uwp/controls-and-patterns/scroll-controls) 说明平移指示条及悬停滚动条 | 静止隐藏，滚动或鼠标靠近时显示 | 静止可见细线 | 仅交互时显示（照画板） |
| 源管理页头 | WinUI 提供标准 `Button`；输入框宽由应用决定 | 标准「规则仓库」按钮、筛选宽 200 | — | 标准按钮、筛选宽 200（照画板） |
| 源首页封面行 | 应用决定封面宽度 | 与封面网格同列宽，右侧页边距里露出下一张 | — | 与网格同一算法（用户 2026-12-23 指出两者大小不一致，照画板） |
| 分区内切换按钮 | 应用决定与内容的间距 | 标题到按钮行、按钮行到内容都是 10 | — | 10，与分区标题到内容一致 |
| 封面行箭头 | WinUI `FlipView`：指针移动时显示，静止 3 秒后隐藏 | 鼠标在行上时显示 | — | 尺寸与颜色照 `FlipView`；鼠标在行上时一直显示（用户 2026-12-23 确认） |
| 封面比例 | 应用决定 | 混放页面格子不变、图片完整显示；横版 16:9 每行 4 张，方形 1:1 每行 6 张；详情横版 284×160、方形 213×213（画板「封面比例」） | — | 照画板（用户 2026-12-23 确认方向） |
| 详情信息列高于封面 | 应用决定 | 封面留在顶部，按钮行跟在内容后面（画板 3 补充） | — | 照画板（用户 2026-12-23 反馈封面靠下） |
| 源首页网格分区 | 应用决定 | 与其他分区同页时为一行封面行（画板「窄窗口（补充页面）」的「最近更新」） | — | 与其他内容分区同页时改为一行封面行（用户 2026-12-23 确认） |
| 源首页排行 | 应用决定排行外观 | 与封面行相同的卡片，标题前名次 16 / 700，前三名强调色 | — | 与其他内容分区同页时用封面卡片（用户 2026-12-23 确认，照画板）；全是排行的页面用列表：行距 56、封面 33×44（沿用此前画板） |
| 小说阅读设置按钮 | WinUI 提供 Subtle 按钮样式 | 主文字色、高 32、完整文案、打开时 `subtleFillColorSecondary` | — | Subtle 按钮及选中底色（照画板） |
| 阅读器与播放页的「详情」按钮 | [Learn「Title bar」](https://learn.microsoft.com/windows/apps/design/basics/titlebar-design) 允许在标题栏放交互控件，位置由应用决定 | 标题栏右侧，高 32，左右内边距 10，与「Aa 阅读设置」相隔 8 | — | 照画板；内边距沿用 §4.1 的按钮；窄于 400 时隐藏（本文决定） |
| 小说设置滑块 | WinUI `Slider` 提供实线轨道及 [`TickPlacement`](https://learn.microsoft.com/en-us/windows/windows-app-sdk/api/winrt/microsoft.ui.xaml.controls.primitives.tickplacement) | 实线，强调色和 `controlStrongFillColorDefault`，无刻度点 | 有分段时显示刻度 | 实线且隐藏刻度（照画板） |
| 缺图封面占位 | 应用决定封面占位 | 原封面尺寸、`subtleFillColorSecondary`、圆角 4、居中图标 | — | 保留封面尺寸与底色（照画板） |
| 选择栏 | WinUI 项内边距 12,10,12,7，短条高 3 | 项间距 20、短条 16×3 | 无 | 按 WinUI |
| 测试连接结果 | Learn：InfoBar 不用于直接回应用户操作 | — | — | 按钮旁的 Caption 文字 |
| 窗格的源 | WinUI `NavigationView` 支持 `MenuItems` 分隔线与 `FooterMenuItems`；导航项顺序由应用决定 | 去掉「源」标题与「管理」，分隔线后接常用源，「源管理」在底部「设置」上方 | — | 照画板；源按用户在源管理页的排序，取前 8 个，点击不重排 |
| 临时提示（如「已复制」） | Learn：InfoBar 不用于直接回应用户操作；WinUI 无应用内浮动通知控件 | 内容区底部居中、距底 24，浮出层表面，圆角 8，3 秒后消失 | `displayInfoBar` 把半透明 InfoBar 浮在内容上，外包无圆角的 `PhysicalModel(elevation: 8)` | 照画板 |
| 标题栏应用标志 | [Learn「Title bar customization」](https://learn.microsoft.com/windows/apps/develop/title-bar) 示例为 16×16 应用图标 | 强调色 T 标志，16×16、圆角 4、字号 10 粗体 | — | 共用应用标志（照画板） |
| 内容卡片 | [Learn「Layering」](https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/layering) 的 Card elevation 8 | 1 epx 描边、圆角 8、无阴影 | — | 无阴影（照画板） |
| 列表分组标题 | Learn「App settings」推荐 Body Strong | 各列表统一 14 / 600 主文字色 | — | 复用分组标题（照画板） |
| 下载存储卡片进度 | 规范未指定；Windows「设置 › 存储」的进度条表示已用 ÷ 总量 | 「磁盘剩余」+ 进度条 | — | 已占用 ÷（已占用 + 磁盘剩余）（本文决定） |
| 下载行进度条 | 规范未指定应用内进度条长度 | 最大宽 360 | — | 最大宽 360（照画板） |
| 进度条底轨 | WinUI 源码：`ProgressBarTrackHeight` 1、`ProgressBarMinHeight` 3、底轨色 `ControlStrongStrokeColorDefault` | 1 px 细线，进度 3 | 底轨与进度同粗，底色 `inactiveBackgroundColor` | 按 WinUI（覆盖 `fluent_ui` 默认） |
| 设置根页 | 规范由应用决定入口及顺序；WinUI 设置页只列可设置的项 | 外观、WebDAV 同步、关于 Tsumugi | — | 三项依画板顺序排列（照画板） |
| 设置子页面包屑 | WinUI 提供 BreadcrumbBar；应用决定文字层级 | 父级次要色、分隔符三级色、当前页主色，Title 28/600 | — | Title 与三段颜色（照画板） |
| InfoBar | [Learn「InfoBar」](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/infobar) 提供内嵌标题、说明及操作 | 撑满最大 900，按状态显示说明与操作 | — | 撑满并限制为 900（照画板） |
| 分类筛选按钮 | WinUI ToggleButton 的选中态使用强调色资源 | 28 高、左右 10、圆角 4、间距 6、组名宽 44 | — | 紧凑尺寸与选中态（照画板） |
| 详情头部 | 规范未指定应用详情头部构图 | 160×213 封面，操作行贴信息列底部；小于 360 的内容宽沿用窄屏封面宽 92 | — | 与封面底边对齐（照画板） |
| 漫画阅读器 | 规范未指定应用阅读器背景和控制顺序 | #1C1C1C，白字章节按钮与竖分隔线 | — | 背景和控制顺序（照画板） |
| 浅色视频浮层 | WinUI MediaTransportControls 提供控件与动画 | rgba(249,249,249,.92)，圆角 8，阴影 0 8 24 rgba(0,0,0,.25)，边距 16，圆形播放键 40 | — | 浅色浮层尺寸与颜色（照画板） |
| 空状态位置 | 规范未指定图标垂直偏移 | 图标距内容区顶约 236 | — | 图标顶距 236（照画板） |

以上取值 2026-12-15 曾按规范取值；2026-12-17 用户决定**画板与规范不一致时以画板为准**，已改为画板的值，并同步 `architecture.md` §4.8.2 的「关键尺寸」。规范只用于画板没画到的部分（状态、动效、深色令牌等）。

## 10. 验收

- §5 的每一页在真实窗口中截图：1280 宽（展开）、900 宽（Compact）、600 宽（Minimal），浅色与深色，另开一次高对比度。
- 逐页对照：结构对照画板，数值对照本文；再与 Windows 11 设置、Microsoft Store、媒体播放器并排比较导航、标题栏、控件、间距、字体、图标与转场。
- 检查清单：标题与窗格选中项一致；所有交互控件有悬停、按下、聚焦、禁用态；键盘能走完每一页；空状态、出错、加载三态都看过；页面与组件使用主题颜色令牌，阅读器背景和视频浮层使用画板定稿色。

## 11. 画板编号

2026-12-17 起，实现与验收对照画布「第六轮：Windows 完整设计（定稿）」的五块画板：全部页面（浅色，16 个窗口）、状态与弹出层、深色、窄窗口、控件状态。下表是此前第四、五轮画板的编号，保留供旧 PR 查阅。

画布 Windows 行，按窗口顺序：

| 编号 | 页面 | 编号 | 页面 |
|---|---|---|---|
| r4-1 | 收藏 | r6-1 | 漫画阅读 |
| r4-2 | 设置 › 外观 | r6-2 | 小说阅读 |
| r4-3 | 搜索结果 | r6-3 | 设置 › 视频 |
| r4-4 | 视频播放 | r6-4 | 设置 › WebDAV 同步 |
| r4-5 | 源应用 · 首页 | r6-5 | 设置 › 关于 |
| r5-1 | 详情 | r6-6 | 加载中 |
| r5-2 | 历史 | r6-7 | 出错 |
| r5-3 | 下载 | r6-8 | 空状态 |
| r5-4 | 全部源 | r6-9 | 深色 · 收藏 |
| r5-5 | 设置根页 | r6-10 | 窄窗口 640 |
| r5-6 | 源应用 · 分类 | | |

第九轮「视频详情与播放合并」：`Video-Windows`，1 播放中、2 深色、3 需要验证、4 正在打开、5 窄窗口。它取代 r4-4 的布局。`Video-Windows-Controls` 比较四种播放控件，用户选定 4 号，1 号即 r4-4 的控件。

## 12. 出处

核对日期 2026-12-15。Learn 页面均在 `learn.microsoft.com/windows/apps/design/` 下；WinUI 源码为 microsoft-ui-xaml 主分支（控件在 `controls/dev/`，页面转场在 `dxaml/phone/lib/`）。

| 内容 | 出处 |
|---|---|
| 三档断点 640 / 641–1007 / ≥ 1008、内容边距 24 / 12、搜索框放在窗格 | Learn「NavigationView」 |
| 窗格展开 320、收起 48、断点阈值 641 / 1008 | WinUI `NavigationView/NavigationView.idl` |
| 导航项最小高 36、外边距 4,2、图标列宽 40（`SmallerIconWidth`）、文字外边距 4,-1,8,-1（`NavigationViewItemContentPresenterMargin`）、选中竖条 3×16 圆角 2、颜色 `AccentFillColorDefault`；覆盖式窗格为 Acrylic、常驻展开窗格透明 | WinUI `NavigationView/NavigationView_themeresources.xaml`（`NavigationViewDefaultPaneBackground`、`NavigationViewExpandedPaneBackground`） |
| 标题栏高 32、返回与图标的位置和间距、失焦半透明、标题用 Caption | Learn「Title bar」 |
| 标题栏「详情」按钮高 32、与「Aa 阅读设置」相隔 8 | 画板「全部页面」13–15、「补充页面」18、「窄窗口（补充页面）」视频播放；相邻按钮间距 8 见 Learn「Content layout and spacing」 |
| 返回按钮放在标题栏 | Learn「Navigation history and backwards navigation」 |
| 选择栏的用途与外观 | Learn「Selector bar」；WinUI `SelectorBar/SelectorBar_themeresources.xaml`、`SelectorBar.xaml` |
| 字阶 | Learn「Typography」 |
| 圆角 4 / 8 及各控件归属 | Learn「Geometry」；WinUI `CommonStyles/CornerRadius_themeresources.xaml` |
| 间距 8 / 12 / 16 | Learn「Content layout and spacing」 |
| 焦点框 2 + 1 | Learn「Reveal Focus」 |
| Mica、Acrylic、Smoke 的用途；Card elevation 8 | Learn「Materials」「Layering」 |
| 按钮与输入框内边距 | WinUI `CommonStyles/Button_themeresources.xaml`、`TextBox_themeresources.xaml`、`Common_themeresources.xaml` |
| `TextBox` 清除按钮只在聚焦且有内容时显示 | WinUI `dxaml/xcp/core/native/text/Controls/TextBox.cpp`（`CanInvokeDeleteButton`） |
| 简体、繁体中文的界面字体 | Learn「Typography in Windows」之「Fonts for non-Latin languages」（Microsoft YaHei UI、Microsoft JhengHei UI） |
| `ToggleSwitch` 尺寸与默认文字位置 | Learn「Toggle switches」；WinUI `CommonStyles/ToggleSwitch_themeresources.xaml` |
| 设置卡片行 | Windows Community Toolkit `SettingsControls/src/SettingsCard/SettingsCard.xaml` |
| 设置页最大宽、单列、分组标题 Body Strong、开关优先 | Learn「Guidelines for app settings」 |
| InfoBar 用法 | Learn「InfoBar」 |
| 对话框尺寸、按钮位置、默认按钮 | Learn「Dialogs」；WinUI `CommonStyles/ContentDialog_themeresources.xaml` |
| 封面行箭头的尺寸、图标、颜色、按下缩放、不参与 `Tab` | WinUI `CommonStyles/FlipView_themeresources.xaml`（`PreviousButtonHorizontal` / `NextButtonHorizontal`，核对日期 2026-12-23） |
| 动画时长与曲线、页面转场种类 | Learn「Motion」「Timing and easing」「Page transitions」 |
| 导航竖条、选择栏短条、窗格展开收起、对话框、开关、弹出菜单、视频控件的动画 | 见 §7 控件动画表的出处列 |
| 页面转场的位移、缩放、时长与曲线 | WinUI `dxaml/phone/lib/ThemeTransitions.cpp`（`EntranceNavigationTransitionInfo`、`DrillInNavigationTransitionInfo`）与 `ThemeTransitions.h` |
| 颜色令牌值 | `fluent_ui` 4.18.1 `styles/color_resources.dart`；2026-12-16 与 WinUI `CommonStyles/Common_themeresources_any.xaml` 的浅色、深色字典逐个比对，166 个值全部一致 |

**本文决定**（规范未规定）：封面网格公式与尺寸、封面比例的分类与各比例的尺寸、封面行与网格同宽、多分区页的网格改为一行、名次样式、内容卡片圆角 8 与尺寸、同组设置卡片间距 4 与组间距 28、导航项文字间距与选中字重、设置卡片内开关文字在左、空状态位置、骨架样式、键盘快捷键、「详情」按钮在窄于 400 时隐藏、减弱动态效果的处理、各页面的结构（来自画板）。
