# Android 设计文档（Material 3 Expressive）

> 状态：设计已定（用户于 2026-12-23、2026-12-24 确认 §9.1 全部 10 项），尚未实现。数值取自画布「Android 定稿」五块画板，规范出处见 §12。标「待核实」的数值还没有在官方源码中找到，见 §9.3。
> 适用范围：`AppPlatformStyle.material`。
> 上位文档：[`docs/architecture.md`](../architecture.md) §4.8（各平台遵循自己的规范）与 §4.8.1（Android 的选型与决定）。本文把 §4.8.1 展开成可以照着实现和验收的规格。

## 0. 依据与优先级

冲突时按下列顺序取舍，上面的优先。§9.1 和 §9.2 已写明的决定除外：这些决定已经比较过画板与规范，直接照做。

1. **定稿画板**：画布「Android 定稿」的五块画板决定页面结构和数值。这五块画板是 Android-Final-1 到 Android-Final-5，编号见 §11。与草稿不同的 8 项已由用户确认，见 §9.1。
2. **Material 3 Expressive 规范**：画板未覆盖的状态、动效和令牌，参考 androidx Compose Material3 的令牌源码，以及 material-components-android（MDC）的源码。Compose 令牌文件头为 `VERSION: 41.1.19`，MDC 为 1.14.0。m3.material.io 的页面需要 JS 渲染，无法直接读取。用到 m3.material.io 的结论时，必须在 §12 注明是转述。
3. **本文**：记录规范未规定的实现决定，以及画板与规范之间的取舍（§9）。

Flutter 实现用官方 `material_ui` 包（§4.8.1）。`material_ui` 的默认值不能当规范，实现前先对照 Compose 令牌核对，不一致的以本文为准。核对 `material_ui` 时以项目实际依赖的版本为准，不看 GitHub 上的最新代码。

单位一律为 dp，字号为 sp。

## 1. 令牌

页面与组件只引用 `ColorScheme` 角色和字阶。不写死十六进制颜色。阅读器纸张色和视频浮层色例外，见 §5.9–5.10。

### 1.1 颜色

画板用的是一套固定的示意配色，种子色为紫色。实际配色有两种来源：

- **动态取色**：Android 12+ 默认使用壁纸颜色。
- **预设种子色**：关闭动态取色时，从预设种子色中选一个，用 `ColorScheme.fromSeed` 生成。

所以下表中的十六进制值只用于对照画板，不是实现常量。

| 用途 | 角色 | 浅色（画板） | 深色（画板） |
|---|---|---|---|
| 主按钮、链接、选中的剧集、焦点指示线 | `primary` / `onPrimary` | `#65558F` / `#FFFFFF` | `#D0BCFF` / `#381E72` |
| FAB、导航轨的搜索按钮、关于页图标底 | `primaryContainer` / `onPrimaryContainer` | `#E9DDFF` / `#21005D` | `#4F378B` / `#EADDFF` |
| 导航指示器、选中芯片、tonal 按钮、源图标底、当前章节行、进度条轨道 | `secondaryContainer` / `onSecondaryContainer` | `#E8DEF8` / `#4A4458` | `#4A4458` / `#E8DEF8` |
| 页面底 | `surface` | `#FEF7FF` | `#141218` |
| 主要文字 | `onSurface` | `#1D1B20` | `#E6E0E9` |
| 次要文字、未选中图标 | `onSurfaceVariant` | `#49454F` | `#CAC4D0` |
| 底部面板 | `surfaceContainerLow` | `#F7F2FA` | `#1D1B20` |
| 导航栏、卡片、设置分组、滚动后的顶栏 | `surfaceContainer` | `#F3EDF7` | `#211F26` |
| 搜索栏、对话框、阅读器控件条、未选中的按钮组项和剧集 | `surfaceContainerHigh` | `#ECE6F0` | `#2B2930` |
| 输入框、滚动后的搜索栏、骨架、关闭的开关轨道 | `surfaceContainerHighest` | `#E6E0E9` | `#36343B` |
| 关闭的开关描边与拇指 | `outline` | `#79747E` | `#938F99` |
| 分隔线、未选芯片描边、描边按钮 | `outlineVariant` | `#CAC4D0` | `#49454F` |
| 错误文字、危险操作 | `error` | `#B3261E` | `#F2B8B5` |
| 出错卡片 | `errorContainer` / `onErrorContainer` | `#F9DEDC` / `#410E0B` | `#8C1D18` / `#F9DEDC` |
| 提示条 | `inverseSurface` / `inverseOnSurface` / `inversePrimary`（操作） | `#322F35` / `#F5EFF7` / `#D0BCFF` | 由主题生成 |
| 遮罩 | `scrim`，不透明度 0.32 | `#000000` | `#000000` |

画板的配色与 Compose 基线配色（`ColorLightTokens`）有两处不同。这两处都只影响示意，不影响实现，因为实现从种子色生成：

- `primary`：画板为 `#65558F`，基线为 `#6750A4`。
- 浅色 `onSecondaryContainer`：画板为 `#4A4458`，基线为 `#1D192B`。

其余角色的值与基线一致。

### 1.2 层级与高度

M3 用 surface container 的色阶区分层级，阴影只用于浮在内容上方的组件。

| 组件 | 底色 | 高度 | 出处 |
|---|---|---|---|
| 页面 | `surface` | 0 | — |
| 顶栏（静止 / 内容滚到其下） | `surface` / `surfaceContainer` | 0 / Level2（3） | `AppBarTokens` |
| 搜索栏（静止 / 滚动后） | `surfaceContainerHigh` / `surfaceContainerHighest` | — | `SearchBarTokens`；`SearchBarDefaults.appBarWithSearchColors`（见 §9） |
| 底部导航栏 | `surfaceContainer` | Level2 | `NavigationBarTokens` |
| 导航轨（收起与常驻展开） | `surface` | 0 | `NavigationRailCollapsedTokens` / `NavigationRailExpandedTokens` |
| 底部面板 | `surfaceContainerLow` | Level1（1） | `SheetBottomTokens` |
| 对话框 | `surfaceContainerHigh` | Level3（6） | `DialogTokens` |
| 提示条 | `inverseSurface` | Level3 | `SnackbarTokens` |
| FAB | `primaryContainer` | Level3 | `FabPrimaryContainerTokens` |

Level0–5 依次为 0 / 1 / 3 / 6 / 8 / 12（`ElevationTokens`）。

### 1.3 字阶

字体用系统字体（Roboto / 系统中文黑体），见 §4.8.1。

| 用途 | 画板 | 对应字阶（字号 / 行高 / 字重） |
|---|---|---|
| 详情页作品名、对话框标题、导入源标题 | 24 | `headlineSmall` 24 / 32 / Regular |
| 顶栏标题、「我的」大标题、空状态标题、关于页应用名 | 22 Regular | `titleLarge` 22 / 28 / Regular |
| 页面级区块标题（「继续」） | 22 Medium | `titleLarge`，字重改为 Medium（本文决定，照画板） |
| 内容区块标题（各源分组、「本周热门」）、章节标题、对话框以外的卡片标题 | 16 Medium | `titleMedium` 16 / 24 / Medium |
| 列表主文字、输入内容、搜索栏文字 | 16 | `bodyLarge` 16 / 24 / Regular |
| 正文说明、对话框正文、简介、设置行的副文字 | 14 | `bodyMedium` 14 / 20 / Regular |
| 按钮、芯片、分组小标题（primary）、「全部 / 更多」链接 | 14 Medium | `labelLarge` 14 / 20 / Medium |
| 列表副文字、封面标题、元数据 | 13 | 无对应字阶（见 §9） |
| 导航标签、进度文字、浮动标签、说明文字 | 12 | `labelMedium` 12 / 16 / Medium；说明文字为 `bodySmall` 12 / 16 |

字阶数值出自 `TypeScaleTokens`。详情页作品名（24 / 30）和简介、许可证正文（14 / 21）的行高例外，见 §9.2。

### 1.4 形状、间距、尺寸

圆角档位出自 `ShapeTokens`：extraSmall 4、small 8、medium 12、large 16、largeIncreased 20、extraLarge 28、extraLargeIncreased 32、extraExtraLarge 48、full。

| 项目 | 画板 | 档位 / 出处 |
|---|---|---|
| 左右边距 | 16 | 本文决定（画板） |
| 封面圆角 | 12 | medium |
| 卡片、卡片行、「继续」卡片 | 16 | large |
| 设置分组的首尾 / 相接处 | 20 / 4 | largeIncreased / extraSmall（见 §9） |
| 芯片、按钮组内角 | 8 | small |
| 横幅、底部面板顶角、对话框 | 28 | extraLarge |
| 提示条、输入框上角 | 4 | extraSmall |
| 状态层（悬停 / 聚焦 / 按下 / 拖动） | 0.08 / 0.10 / 0.10 / 0.16 | `StateLayerTokens` |
| 禁用内容不透明度 | 0.38 | `StateLayerTokens.DisabledOpacity` |
| 最小触控目标 | 48 | MDC `mtrl_min_touch_target_size` |

## 2. 布局与断点

断点用 Jetpack WindowManager 的窗口宽度类：Compact < 600、Medium 600–839、Expanded 840–1199、Large 1200–1599、Extra-large ≥ 1600（`WindowSizeClass.kt`）。

| 宽度 | 导航 | 内容 | 画板 |
|---|---|---|---|
| < 600 | 底部导航栏，3 项（收藏、源、我的） | 单列，边距 16 | A1、A2、A3 |
| 600–839 | 收起的导航轨，宽 96 | 封面网格按可用宽度算列数（画板 720 宽时为 5 列） | A4-1 |
| ≥ 840 | 展开的导航轨，宽 280，含搜索、历史、下载、常用源（用户确认，2026-12-23，§9.1 第 4 项） | 封面网格按可用宽度算列数（画板 1280 宽时为 6 列）；详情用列表-详情两栏 | A4-2 至 A4-4 |

- **封面网格**：手机（390 宽）为 3 列，行距 14、列距 10，标题最多两行，用 `minmax(0, 1fr)` 均分。宽屏的行距和列距为 16 / 12。横排封面每格 104×139。列数由本文决定：max(下限, ⌊(可用宽 + 列距) ÷ (最小列宽 + 列距)⌋)，可用宽是窗口宽减去导航轨和左右边距。最小列宽在窗口 < 840 时为 104，≥ 840 时为 140（architecture.md §5.1.1 的宽屏最小列宽）。下限在窗口 360–599 时为 3：360 宽的手机也保持 3 列，这时每格约 103，是最小列宽 104 的唯一例外；其余宽度（含 < 360）下限为 2。例：1280 宽、导航轨 280、左右边距各 24 → 可用宽 952 → 6 列；840 宽时可用宽 512 → 3 列。
- **封面比例**：本文与画板的封面尺寸都是竖版（3:4）。源声明横版或方形时，格子比例、列宽和详情页封面的尺寸见 architecture.md §4.8.4「封面比例」。
- **列表-详情**（A4-3）：左栏宽 360，放作品信息和操作；右栏放章节，章节排成 3 列网格。两栏间距 24，左右边距 24。
  - 内容区（不含导航轨）不足 760 时仍排成一列：左栏 360 之外放不下两列章节。导航轨展开时，窗口要到 1040 才分两栏。章节每列至少 160（本文决定）。
  - 当前章节的「读到第 9 页」与标题一行放不下时移到标题下面（本文决定）。
- **横屏视频**（A2-17）：全屏，隐藏系统栏，控件浮在画面上。

## 3. 外壳

- **底部导航栏**（A1）：用 Expressive 短导航栏，容器高 64、`surfaceContainer`（用户确认，2026-12-23，§9.1 第 8 项）。
  - 高度不含系统手势条的留白，留白加在栏的下方，底色相同。
  - 各项等宽，均分整栏。项的上下内边距各 6，指示器 56×32、全圆角、`secondaryContainer`。
  - 图标 24，选中时用填充图标，颜色为 `onSecondaryContainer`。标签 12 / 16，在指示器下方，间距 4（6 + 32 + 4 + 16 + 6 = 64）。
- **导航轨，收起**（A4-1）：宽 96、`surface`，顶部留白 44。最上方依次为展开按钮（标准图标按钮 48）和搜索 FAB（56、圆角 16、`primaryContainer`）。导航项为竖排：指示器 56×32 在上，标签 12 在下，项之间间距 4。
- **导航轨，展开**（A4-2）：宽 280（规范范围 220–360），左右内边距 12，顶部留白 44。顶部依次为收起按钮和搜索栏（56、全圆角、`surfaceContainerHigh`）。导航项为横排，高 56、全圆角，选中时指示器铺满整行。项内图标 24，与文字间距 12，文字 14。
  导航项依次为：收藏、历史、下载、源、我的。下方是分组「常用源」：标题 14 Medium、`onSurfaceVariant`，每个源一行，图标为源图标 24、圆角 8。
- **导航轨的展开与收起**：
  - 600–839 点展开按钮，导航轨临时展开并盖在页面上：`surfaceContainer`、圆角 16、高度 3，页面上加遮罩（黑色 0.32）。选中一项、点遮罩、按返回键或 Esc 后收起。
  - ≥ 840 点收起按钮后变为收起的导航轨，内容区随之变宽；各页共用这个状态，重新启动后恢复为展开（本文决定）。
  - 收起时点搜索按钮打开搜索页（§5.2）；`Ctrl+K` 在有搜索栏时聚焦搜索栏，否则打开搜索页。
- **顶栏**：高 64。左侧为返回或关闭按钮（标准图标按钮 48，图标 24），右侧为操作按钮。
  - 标题为 22 Regular，或 18 加副标题 13 `onSurfaceVariant`（副标题的出处见 §9）。
  - 静止时为 `surface`，内容滚到其下时变为 `surfaceContainer`。
  - 顶层页（收藏、源）不放标题，第一行直接是搜索栏。「我的」用 64 高的大标题 22，没有返回按钮。
- **源应用**：顶栏左侧为源图标（32、圆角 10、`secondaryContainer`），标题为源名，副标题为类型。窄屏（< 840）底部换成源应用自己的标签栏（规格同底部导航栏，高 64），宽屏（≥ 840）改为顶部主标签栏（A4-4）。
- **系统栏**：边到边（edge-to-edge），状态栏透明、图标颜色跟随主题。导航栏用手势条，透明。视频横屏全屏时隐藏系统栏。画板手机的状态栏高 36，只用于示意。

## 4. 组件

每个组件列出各状态；未列出的状态按 Compose 令牌实现。控件总览见 A5。

### 4.1 按钮

| 类型 | 用途 | 尺寸 | 静止 | 禁用 |
|---|---|---|---|---|
| 填充 `filled` | 每页最多一个主操作：继续阅读、更新、全部更新、立即同步、保存、打开验证页、完成 | 小号：高 40、左右 16；中号：高 56、左右 24，详情页的「继续阅读」用中号 | `primary` 底、`onPrimary` 字 | `onSurface` 0.10 底、0.38 字 |
| 色调 `tonal` | 卡片行内的次要操作：继续、安装 | 高 40 | `secondaryContainer` 底、`onSecondaryContainer` 字 | 同上 |
| 描边 `outlined` | 测试连接、重试 | 高 40 | 1 px `outlineVariant` 描边，`primary` 字（画板） | `outlineVariant` 描边、0.38 字 |
| 文字 `text` | 对话框按钮、删除配置、排序模式的「完成」 | 高 40 | `primary` 字；危险操作用 `error` 字 | 0.38 字 |

- 全部按钮用圆形（`ContainerShapeRound` = full），按下时圆角变为 8（小号）/ 12（中号）。
- 字号：小号 `labelLarge` 14，中号 `titleMedium` 16。图标与文字间距 8，图标 20（小号）/ 24（中号）。
- 描边按钮的文字色：令牌为 `onSurfaceVariant`，画板用 `primary`，本文照画板（见 §9）。

**图标按钮**：

| 类型 | 用途 | 规格 |
|---|---|---|
| 标准 | 顶栏操作 | 容器 48，图标 24，`onSurfaceVariant` |
| 列表行尾 | 历史「⋮」、已下载章节的删除 | 容器 40，图标 20 |
| 色调 | 下载页暂停、重试 | 40，`secondaryContainer` |
| 色调方形 | 详情页的收藏、下载 | 56、圆角 16 |
| 色调 | 阅读器上一章 / 下一章 | 48，图标 20 |

- 已收藏时，收藏按钮用填充图标。
- 规范档位：小号 40、中号 56；方形圆角为 medium 12（小号）/ large 16（中号）（`IconButtonSmallTokens` / `IconButtonMediumTokens`）。
- 画板的标准图标按钮 48，是 40 的按钮加触控区（待核实）。

**FAB**：扩展 FAB 高 56、圆角 16、`primaryContainer`。图标 24，图标与文字间距 12，文字 16 Medium。左右内边距 16 / 20，位置为右 16、底部在导航栏上方 16。用于源管理的「导入源」和规则仓库的「添加仓库」。

### 4.2 卡片与列表行

- **「继续」卡片**（A1-1）：宽 190、圆角 16、`surfaceContainer`、内边距 10。封面 48×64、圆角 10，与文字间距 12。标题 15 Medium 一行，进度文字 12 `onSurfaceVariant`，下方为进度条（§4.5）。整卡可点击。
- **卡片行**（搜索的「收藏中」、规则仓库的更新卡片）：圆角 16、`surfaceContainer`、内边距 12 12 12 16。行尾按钮用 tonal 40。
- **设置分组**（我的、外观、源管理、规则仓库、下载、许可证）：一组行连成一块。
  - 每行为 `surfaceContainer`，首行上角和末行下角圆角 20，相接处圆角 4，行间距 2。
  - 内边距 14 16 或 16。行内图标 24 `onSurfaceVariant`，与文字间距 16。
  - 文字为主文字 16 加副文字：我的、外观、视频、同步、关于和阅读设置的副文字为 14，源管理、规则仓库、下载、导入预览为 13。
  - 行尾为开关、`›`（20）或外链图标。
  - 分组小标题为 14 Medium、`primary`，内边距 14 4 8。
- **普通列表行**（历史、详情章节）：
  - 历史行：高 72，封面 40×54、圆角 8。
  - 详情章节行：高 52，左右 20。当前章节铺 `secondaryContainer` 底，文字 600 `onSecondaryContainer`。已下载章节在行尾显示下载图标 18。
  - 宽屏的章节网格项：高 52、圆角 12、`surfaceContainer`。
- **排行行**（手机，以及只有排行的页面）：高 64，序号 18 Bold，前三名的序号用 `primary`。封面 39×52、圆角 8。
- **排行卡片**（宽屏，与其他内容分区同页时，见 §5.7）：与封面行同样的封面卡片，标题前显示名次。
  - 名次为 16 Bold，前三名用 `primary`，其余用 `onSurfaceVariant`。
  - 名次与标题首行基线对齐，间距 6；标题换行时与首行标题左对齐。
  - 名次不增加卡片高度，卡片与封面行等高。

### 4.3 选择类

- **筛选芯片** `FilterChip`：
  - 尺寸：高 32、圆角 8，文字 14 Medium，项间距 8。
  - 未选中：1 px `outlineVariant` 描边、`onSurfaceVariant` 字。
  - 选中：`secondaryContainer` 底、`onSecondaryContainer` 字，无描边。
  - 多选用的芯片（类型筛选、隐藏 NSFW）在选中时加 18 的对勾图标；单选组（源应用分类的题材、状态、排序）选中时不加对勾。
  - 带下拉的芯片（全部语言、宋体）在末尾加下拉图标。
  - 「全部」放在首位，默认选中。
- **连接式按钮组**（替代已弃用的分段按钮，见 §9）：
  - 高 40，触控区 48，项间距 2。文字放大时高度不变，放不下的文字缩小到完整显示。
  - 未选项为 `surfaceContainerHigh`。首项左侧、末项右侧为全圆角，其余角为 8。
  - 选中项变为全圆角，用 `primary` 底、`onPrimary` 字，**不加对勾**（用户确认，2026-12-22）。
- **开关** `Switch`：轨道 52×32、全圆角。
  - 开：`primary` 轨道，拇指 24 `onPrimary`，**不带图标**（用户确认，2026-12-22）。
  - 关：`surfaceContainerHighest` 轨道、2 px `outline` 描边，拇指 16 `outline`。
  - 按下时拇指 28。
  - 禁用：关着时轨道与描边 0.12、拇指 0.38；开着时整个开关（`primary` 轨道和 `onPrimary` 拇指）不透明度 0.38（画板 A5，§9.2）。
- **单选 / 复选**：单选图标 20，选中用 `primary`。复选框 18、圆角 2，描边 2；选中时用 `primary` 底、`onPrimary` 对勾。
- **滑块**（Expressive，阅读器用；用户确认，2026-12-23，§9.1 第 1 项）：
  - 轨道高 16、全圆角，已选段 `primary`，未选段 `secondaryContainer`。
  - 手柄 4×44 `primary`，与两侧轨道的间隙各 6，按下时手柄宽 2。
  - 末端有 4 的停止点，颜色为 `onSecondaryContainer`（用户确认，2026-12-23）。
  - 视频进度条不用这种滑块，见 §5.9。
- **主标签栏**（小说面板的「目录 / 阅读设置」、宽屏源应用的标签）：
  - 高 48，文字 14 Medium。选中项为 `primary`，未选中项为 `onSurfaceVariant`。
  - 选中指示线高 3、`primary`，顶角圆角 3。下方为 1 px `outlineVariant` 分隔线。
  - 指示线宽度：按文字宽度，最小 24（Compose `TabRow.kt`，与画板 A4-4 一致；A1-24 的 64 是示意）。

### 4.4 输入

- **填充式输入框**：
  - 尺寸与底色：高 56、上角圆角 4、`surfaceContainerHighest`，左右 16。
  - 文字：浮动标签 12（画板），内容 16。
  - 指示线：静止时 1 px `onSurfaceVariant`；聚焦时 2 px `primary`，标签也变为 `primary`；出错时 2 px `error`，标签和说明文字都为 `error`。
  - 说明文字 12，上方留 4。聚焦时底色不变（Compose 没有聚焦底色）。禁用时底色为 `onSurface` 0.04。
- **搜索栏**：
  - 尺寸与颜色：高 56、全圆角、`surfaceContainerHigh`，左右 16。前导图标与文字间距 12，文字 16，占位文字用 `onSurfaceVariant`。
  - 滚动后底色变为 `surfaceContainerHighest`（用户确认，2026-12-22；A2-16）。
  - 前导图标 24（画板与令牌一致）。
- **搜索视图**（搜索结果页 A1-2）：头部为 `surfaceContainerHigh`、高 64，带返回、输入内容和清除按钮，下方为 1 px `outlineVariant` 分隔线。分隔线的颜色令牌为 `outline`，本文照画板用 `outlineVariant`（见 §9）。

### 4.5 反馈

- **线性进度**（用户确认，2026-12-23，§9.1 第 2 项）：
  - 高 4。已完成段 `primary`，未完成段 `secondaryContainer`，两段之间留 4 的间隙。
  - 末端有 4 的停止点。
  - 不确定进度用波浪：振幅 3，波长 20。
  - 验证页的顶部页面加载条为 4 高的直线，不加停止点。
- **加载指示器**（形状变形）：容器 48，形状 38。下拉刷新时加容器。容器为 48、全圆角、`primaryContainer`，形状为 `onPrimaryContainer`；不带容器时形状为 `primary`。颜色出自 MDC `m3_comp_loading_indicator_*`，与画板一致。
- **骨架**：与成品同尺寸，`surfaceContainerHighest`，文字骨架高 10–16、全圆角。
- **提示条** `Snackbar`：
  - 外形：最小高 48、圆角 4、`inverseSurface`，左右离屏幕 16，位置在导航栏上方 16。
  - 文字：14 `inverseOnSurface`；操作按钮为 `inversePrimary`。
  - 用于短通知（已复制链接、已删除 1 条记录 · 撤销）。
- **对话框**：
  - 外形：圆角 28、`surfaceContainerHigh`、内边距 24，左右离屏幕至少 32。
  - 内容：可带 24 的图标，颜色为 `secondary`。标题 24 / 32，正文 14 / 20 `onSurfaceVariant`。
  - 按钮：用文字按钮，靠右，间距 8。危险操作的确认按钮用 `error` 字。
  - 只用于需要确认的操作，例如清除全部历史、删除配置。
- **底部面板**：
  - 外形：顶角 28、`surfaceContainerLow`。拖动条 32×4、`onSurfaceVariant`，透明度 0.4（待核实），上下留白 22 / 18。
  - 遮罩为 `scrim` 0.32。
  - 面板内列表行高 56、左右 24，图标与文字间距 16。危险项用 `error`。
  - 用于长按菜单、源操作、导入预览、阅读设置。
- **信息卡片**（需要验证、有更新、同步状态）：圆角 16、内边距 16，`secondaryContainer`（出错时为 `errorContainer`）。图标 22，标题 16 Medium，正文 14，下方为按钮。

### 4.6 实现来源

官方 `material_ui` 有的控件用官方的；没有的优先用第三方包 `material_3_expressive`（选型见 architecture.md §4.8.1）；包达不到本文要求的才自行实现。
以下按第三方包 1.2.5、`material_ui` 1.13.0 的源码与逐帧截图核对（2026-12-24）：

| 控件 | 来源 | 说明 |
|---|---|---|
| 按钮、图标按钮、滑块、直线进度、标签栏、对话框、底部面板、输入框 | `material_ui` | 参数按本文传入 |
| 加载指示器 | 第三方包 | 时长、弹簧、转角改为 §7 的值，关掉包另加的缩放脉动。包把变形进度限制在 0–1，因此没有 0.6 阻尼的轻微回弹（转角最多差约 9°） |
| 波浪进度 | 第三方包 | 振幅 3、波长 20、间隙 4 |
| 短导航栏 | 第三方包 | 未选中项在悬停、按下、获得焦点时，包显示整块 `secondaryContainer`，不是只叠一层状态层；没有参数可改。选中时图标与文字颜色直接切换，没有过渡。包另加的图标缩放已关掉 |
| 导航轨 | 第三方包；展开、收起的动画自行实现 | 状态颜色同短导航栏。包要等宽度到位才一次换成展开的内容，所以收起与展开各用一个固定的导航轨，由本应用改变宽度并淡出淡入。临时展开用独立的路由：包在页面内拦截返回键，在二级页上会先退出页面，而不是先收起导航轨 |
| 下拉刷新 | 官方 `RefreshIndicator` 的手势 + 包的加载指示器 | 包的下拉刷新会把内容往下推，关不掉；画板 A2-5 是浮在内容上方 |
| 开关 | `material_ui` 的 `Switch` | 颜色在主题里设置，外面补触感、焦点环和打开且禁用时的整体减淡。移动用官方的 `easeOutBack` 曲线、300 ms，不是 Fast Spatial 弹簧；移动途中拇指先拉长成 34×22 的胶囊形再收圆 |
| 连接式按钮组 | 第三方包 | `material_ui` 没有这个控件。外面补触控区（包只有 40）、单选组语义、14 号字与内边距（包固定用 12 号字）、放大文字时的缩小适配、「移除动画」和方向键移动焦点（包在组内拦掉了方向键）；焦点环改为画在边缘以内 |
| 筛选芯片 | 自行实现 | 官方 `FilterChip` 的对勾是逐笔画出的线条，比图标粗，文字放大时随之变大；Compose 的 `FilterChip` 用 18 的普通图标，横向展开并淡入。官方控件还要另写代码抵消描边占尺寸、禁用时描边画两遍、宽度来回变，代码更多。第三方包的芯片触控区只有 32 高，对勾出现时没有动画（用户确认自行实现，2026-12-24） |

## 5. 页面

页面编号见 §11。浅色为 A1，深色为 A3，两者同页同号。

### 5.1 收藏（A1-1；空状态 A2-1；长按 A2-9；提示条 A2-10；滚动后 A2-16；宽屏 A4-1、A4-2）

页面依次为：

1. 搜索栏，占位文字为「搜索收藏和所有源」。
2. 「继续」区块：标题 22 Medium，右侧为链接「全部历史」。
3. 「继续」卡片横排，间距 10。宽屏改为等分。
4. 类型筛选芯片：全部、漫画、小说、视频、已下载。
5. 封面网格。

上下各区之间间距 14，顶部内边距 4。

- 长按封面打开底部面板（用户确认，2026-12-23，§9.1 第 7 项）。面板顶部是作品信息（封面和「源 · 进度」），下方是操作列表。
- 滚动后，顶栏区变为 `surfaceContainer`，搜索栏变为 `surfaceContainerHighest`。

### 5.2 搜索结果（A1-2）

- 头部为搜索视图（§4.4）。下方依次为类型芯片和「收藏中」卡片行，然后各源分成若干块，每块独立显示自己的状态：
  - 有结果：横排封面。
  - 加载中：骨架。
  - 需要验证：信息卡片，带「打开验证页」和「重试」。
- 底部为「N 个源没有结果」，可展开。

### 5.3 详情（A1-3；宽屏 A4-3）

- 顶栏只有返回、分享和「⋮」，没有标题。
- 头部左侧为封面 112×150、圆角 12。右侧依次为作品名 24 / 30、作者 14、源名、状态 13 和标签。标签高 28、圆角 8，带描边。
- 源名「漫画样例 ›」用 `primary` 14 Medium，点击进入该源（用户确认，2026-12-23，§9.1 第 6 项）。
- 操作行：主按钮「继续阅读」，中号 56、全圆角，第二行显示进度 12。右侧为色调方形图标按钮「收藏」「下载」，各 56。
- 简介 14 / 21，最多 3 行。章节标题行右侧为「倒序」，然后是章节列表（§4.2）。

- 取消收藏后显示提示条，可以撤销。各媒体额外的操作（小说的「导出」）放在「⋮」里；没有额外操作时不显示「⋮」。
- 标签多于 4 个时放到封面下方（本文决定）。
- 「分享」尚未实现（architecture.md 列入后续里程碑），顶栏暂不显示。

### 5.4 源（启动台，A1-4）

- 页面依次为：搜索栏（尾部为「源管理」按钮）、类型芯片、源图标网格、折叠卡片。
- 源图标网格为 4 列：图标 64、圆角 20，名称 13 Medium，类型 12。网格行距 16、列距 8。
- 折叠卡片为「仅支持搜索（N）」。

### 5.5 源管理与规则仓库（A1-5 至 A1-8；A2-11 至 A2-13）

- **源管理**：
  - 按类型分组。每行依次为源图标（40、圆角 12）、名称、版本 · 类型 · 域名，行尾为开关。停用的源文字为 0.6。
  - 顶栏有「排序」和「规则仓库」。FAB 为「导入源」。
- **点源**：打开底部面板（A2-11），列出更新、设置、停用、卸载等操作。卸载用 `error`。
- **排序模式**（A2-12）：
  - 行尾显示拖动图标。被拖起的行用 `surfaceContainerHigh`、圆角 16，并加阴影。
  - 顶栏为「完成」。
- **导入源**（A2-13）：用底部面板预览，依次显示：
  - 源信息
  - 访问的域名
  - 需要的权限
  - 不支持的设置提示
- **规则仓库**：
  - 顶部为更新卡片。仓库分组中，检查失败的仓库图标和副文字用 `error`。
  - 底部有说明「仓库只是分发渠道……」。FAB 为「添加仓库」。
- **某个仓库**：
  - 顶栏副标题为仓库域名。筛选为芯片，第二行是「隐藏 NSFW」。
  - 行尾依次可能为：安装（tonal）、更新（filled）、已安装或不可用（灰字）。

### 5.6 验证 / 登录（A1-8）

- 顶栏为关闭、标题「验证 / 登录」、副标题域名，右侧为「刷新」和主按钮「完成」。
- 顶栏下为 4 高的页面加载条，然后是说明信息卡片。
- 下方是 WebView 区：圆角 16、1 px `outlineVariant` 描边，边距 12 16 16。
- 验证由用户在网页中手动完成，客户端不做任何自动处理（CLAUDE.md 红线）。

### 5.7 源应用（首页 A1-9；分类 A1-10；加载 A2-4；刷新 A2-5；需要验证 A2-6；失败 A2-7；宽屏 A4-4）

- **首页**：按源声明的顺序排列，画板依次为横幅、「本周热门」横排封面、「人气排行」。各分区占满内容宽、上下排，不左右并排（用户确认，2026-12-24）。
  - 横幅：高 180、圆角 28，底部有渐变压暗，左下为标题 18 Medium 白字，右下为页点。
  - 手机（< 600）的排行为列表（§4.2「排行行」）。
  - 宽屏（≥ 600）时横幅高 220，分区之间 16，分区标题到内容 12。
  - 宽屏的**封面行**（如「本周热门」）：
    - 列宽、列距（12）与封面网格（§2）相同，静止在起点时逐列对齐。
    - 横向列表的可视区延伸到内容区的左右边缘，页边距 24 作为列表首尾的内边距，因此右侧页边距里会露出下一张（A4-4 为 12 宽），提示可以继续滑动；滑到末尾时，最后一张对齐内容右边缘。
    - 条目不足一行时，卡片宽不变，靠左排。
  - 宽屏的**网格分区**（`grid`；用户确认，2026-12-24，§9.1 第 10 项）：
    - 页面的内容分区（`banner` / `row` / `grid` / `list` / `ranking`，`links` 不算）有两个或以上时，与 `row` 完全相同，用一行封面行。条数仍按 `grid` 自己的 `limit`，都能横向滑到。
    - 页面只有这一个内容分区时，仍用多行的封面网格（§2）。
    - 按页面声明的分区类型判断，不随加载结果变化。手机不变，仍为多行网格。
  - 宽屏的**排行**（用户确认，2026-12-24，§9.1 第 9 项）：
    - 页面里除排行外还有其他内容分区（`banner` / `row` / `grid` / `list`，`links` 不算）时，用排行卡片（§4.2）横排，布局和滑动与封面行相同。
    - 页面的内容分区全是排行时（例如单独的「排行」标签），仍用列表。
    - 按页面声明的分区类型判断，不随加载结果变化。
  - **横向滑动**：用 Android 自己的触摸滑动，带惯性，两端为拉伸效果，松手后不吸附到卡片。不显示滚动条，也不加箭头按钮。竖向滑动仍滚动整页。键盘或 TalkBack 移到未完全显示的卡片时，自动滑到可见。
- **分类**：
  - 每组筛选一行，行首为组名，宽 36、14 Medium。组内为单选芯片。
  - 组名超过两个字时，组名列按最长的组名加宽（最多 112），各行对齐。芯片高 32，触控区高 48，因此行距为 48（画板为 40）。
  - 下方是「更多筛选 · N」芯片和「共 N 部」，再下方是封面网格。「共 N 部」未实现：源规范的分页结果没有总数。
- **顶栏**：「刷新」放在「⋮」菜单里，页面本身用下拉刷新。宽屏（≥ 840）为 40 的源图标、22 的源名和 300×48 的「在此源中搜索」，不写类型；从导航轨进入时没有返回按钮，从别的页面打开时有。
- **横幅自动翻页**：每 5 秒一次；减弱动态效果或读屏打开时不自动翻页。
- **加载**：骨架与成品同尺寸。宽屏时封面行（含改为一行的网格分区）和排行卡片的骨架与成品同宽、同高、同张数（含右侧露出的一张），排行卡片在标题前留出名次的位置。画板只画了手机的加载态（A2-4）。
- **下拉刷新**：带容器的加载指示器，距顶 112。
- **需要验证 / 加载失败**：
  - 居中排列：图标容器 72（圆角 24、`surfaceContainer`）、标题 22、说明 14，下方为按钮。
  - 需要验证时，按钮为「打开验证页」和「重试」；加载失败时为「重试」。

### 5.8 我的与设置（A1-11 至 A1-20）

- **我的**：大标题「我的」，分组「记录」（历史、下载）和「设置」（外观、视频、WebDAV 同步、关于 Tsumugi）。
- **二级页显示底部导航栏**（用户确认，2026-12-23，§9.1 第 5 项）。
- **历史**：
  - 按日期分组。每行依次为封面、标题、「源 · 进度」、时间 12，行尾为「⋮」。
  - 删除单条放在「⋮」菜单里，不用滑动删除（用户确认，2026-12-23，§9.1 第 3 项）。
  - 顶栏「清除全部」点击后弹出对话框确认（A2-8）。
- **下载**：
  - 页面依次为：存储卡（已占用、剩余、进度条）、分组「正在下载」（行尾为暂停按钮）、分组「已下载」。
  - 某部作品的已下载章节页分「未完成」「已下载」两组，行尾按钮为暂停 / 重试和删除。失败的原因用 `error`。
- **外观**：
  - 主题用按钮组，高 40，选项为浅色、深色、跟随系统。
  - 颜色分组依次为「使用壁纸颜色」开关和预设色块。色块为 44×44、圆角 14；动态取色开着时，色块为 0.38 禁用态。
- **视频**：一个开关「后台继续播放」，副文字说明生效时机。
- **WebDAV 同步**：
  - 页面依次为：同步状态卡片、「自动同步」开关、分组「服务器」（四个输入框）、按钮行、同步范围说明。
  - 按钮行依次为测试连接、保存，右侧为文字按钮「删除配置」，用 `error`。
- **关于**：
  - 应用图标 72、圆角 24、`primary`，下方为应用名 22 和版本 · 许可证 14。
  - 下方是链接分组，最后是 GPL 说明。
- **第三方许可证 / 许可证详情**：
  - 许可证列表的行高 56，行尾为条数和 `›`。
  - 详情页的许可证正文放在 `surfaceContainer` 卡片里，圆角 20、内边距 16，文字 14 / 21。

### 5.9 视频播放（A1-21；出错 A2-15；横屏 A2-17）

- **竖屏**：
  - 顶栏为标题和集数，右侧为字幕和「⋮」。
  - 画面区高为屏宽 × 9 / 16。控件显示时画面压暗 0.35，中间依次为上一集、暂停、下一集。暂停按钮 64、圆角 20、黑底 0.45。
  - 底部为进度条和时间，右侧为全屏按钮。
- **进度条**用细条，不用 Expressive 滑块（用户确认，2026-12-23，§9.1 第 1 项）：
  - 轨道高 6，已播放段为浮层强调色，未播放段为白色 0.3。
  - 手柄 4×20，与两侧留 4 的间隙。
- **浮层颜色**：视频浮层固定用深色方案。
  - 强调色固定为深色方案的 `primary`（画板 `#D0BCFF`）。
  - 文字和图标为白色。
- **画面下方**依次为：
  - 「选集」标题
  - 线路按钮组，高 40
  - 剧集网格：4 列、项高 44、圆角 12、间距 8；当前集用 `primary` 底，其余用 `surfaceContainerHigh`
- **出错**：画面区为黑底，显示出错说明和重试按钮。重试按钮用浮层强调色。
- **横屏全屏**：
  - 顶部 64 高为返回和标题。
  - 中间依次为上一集、暂停（72）、下一集。
  - 底部为进度条，左右边距 24。

### 5.10 阅读器（漫画 A1-22、设置 A2-14；小说 A1-23、目录与设置 A1-24）

- **控件显示时**：
  - 顶部为状态栏和顶栏，右侧为目录和阅读设置；底部为控件条。两者都用 `surfaceContainerHigh`。
  - 控件条内边距 12 16 28，依次为上一章（色调 48）、滑块和页码 12、下一章。
  - 控件条中的滑块用 Expressive 滑块（用户确认，2026-12-23，§9.1 第 1 项）。
- **漫画**：
  - 页面背景为黑，页间距 4。
  - 阅读设置用底部面板（A2-14），内容依次为：
    - 标题 22
    - 「翻页方式」按钮组，高 40，选项为右→左、左→右、纵向滚动
    - 「自动进入下一章」开关
- **小说**：
  - 正文用衬线中文字体 18、行高 1.85，首行缩进 2em，左右 24。
  - 纸张背景和文字色由用户选择，不随主题。画板中，纸张背景为 `#F5EFE0`，文字为 `#3B352A`。
  - 顶栏文字固定用 `onSurface`，不继承纸张文字色。
- **小说的目录与阅读设置**：底部面板，顶部为主标签栏（目录 / 阅读设置），阅读设置页依次为：
  - 字号、行距、段距、页边距四个滑块行，行高 52。
  - 背景色块：48、圆角 24，选中时圆角变为 16，并加 3 的 `primary` 外框。
  - 字体下拉芯片。
  - 「左右翻页 / 上下滚动」按钮组，高 40。

## 6. 交互

- **长按与源操作**用底部面板，**需要确认的操作**用对话框，**短通知**用提示条（用户确认，2026-12-23，§9.1 第 7 项）。
  - 删除和清除类操作：可以撤销的，用提示条提供「撤销」；不能撤销的，先弹对话框确认。
- **下拉刷新**：源应用首页和分类、源管理。
- **返回**：支持系统的预测性返回手势，二级页和底部面板都跟随手势。返回到顶层页后，再返回即退出应用。
- **越界滚动**：用 Android 的拉伸效果（stretch overscroll）。
- **触感反馈**：按系统设置。长按、开关、拖动排序时触发。
- **键盘与鼠标**（平板 / ChromeOS）：所有可点击项都有聚焦态，焦点指示线为 `secondary`、粗 2，画在控件边缘（Compose `Ripple.kt` 的 `InsetRing`；Compose 默认只用 0.10 状态层，本文两者都用，键盘操作更容易看清）。悬停用状态层 0.08。

## 7. 动效

M3 Expressive 的动效用弹簧。Compose 的 `MotionScheme` 分为空间（位移、缩放、形状）和效果（透明度、颜色）两类，每类有快、默认、慢三档。

| 弹簧 | Expressive：阻尼 / 刚度 | Standard：阻尼 / 刚度 |
|---|---|---|
| Fast Spatial | 0.6 / 800 | 0.9 / 1400 |
| Default Spatial | 0.8 / 380 | 0.9 / 700 |
| Slow Spatial | 0.8 / 200 | 0.9 / 300 |
| Fast Effects | 1.0 / 3800 | 1.0 / 3800 |
| Default Effects | 1.0 / 1600 | 1.0 / 1600 |
| Slow Effects | 1.0 / 800 | 1.0 / 800 |

本应用用 Expressive 方案。数值出自 `ExpressiveMotionTokens` / `StandardMotionTokens`。

| 场景 | 动效 | 出处 |
|---|---|---|
| 按钮按下时的圆角变化 | Default Effects（源码注明有意不用空间弹簧，避免回弹） | Compose `Button.kt` |
| 按钮组选中项变全圆角、按下时内角变化 | Fast Spatial | Compose `ToggleButton.kt` |
| 开关拇指的移动与缩放（16 → 24，按下时 28） | 用官方控件的动画：300 ms、`easeOutBack`（Compose 为 Fast Spatial，差异见 §4.6） | `material_ui` `switch.dart` |
| 芯片选中时对勾横向展开并淡入、文字右移；取消时反向 | Default Effects | Compose `Chip.kt`（`expandHorizontally` + `fadeIn`） |
| 导航指示器出现（横向展开） | Default Spatial；颜色用 Default Effects | Compose `NavigationItem.kt` |
| 导航轨常驻展开、收起时的宽度 | Default Spatial | Compose `WideNavigationRail.kt` |
| 导航轨临时展开、收起时的宽度 | Fast Spatial；遮罩用 Default Effects | Compose `WideNavigationRail.kt` |
| 导航轨展开、收起时内容的更换 | 旧内容在前 35% 淡出，之后新内容淡入 | 本文决定（比例同顶层页之间切换） |
| 主标签栏指示线的移动与宽度 | Default Spatial | Compose `TabRow.kt` |
| 底部面板的进入与退出 | 进入 Default Spatial，退出 Fast Effects；遮罩用 Default Effects | Compose `BottomSheet.kt`、`ModalBottomSheet.kt` |
| 对话框的进入与退出 | 沿用 `material_ui` 的默认转场（Compose 的对话框由系统窗口做动画，没有令牌） | 本文决定 |
| 顶层页之间切换 | 淡出淡入（fade through）：450 ms、强调曲线；前 35% 旧页淡出，之后新页淡入并从 0.92 放大到 1 | MDC `MaterialFadeThrough`、`FadeThroughProvider` |
| 进入详情和下级页 | 横向共享轴（shared axis X）：450 ms、强调曲线、位移 30；前 35% 旧页淡出，之后新页淡入 | MDC `MaterialSharedAxis`、`mtrl_transition_shared_axis_slide_distance` |
| 预测性返回 | 手势中页面缩小并跟随手势；松手后完成或回弹 | 待核实 |
| 加载指示器 | 7 个形状循环变形（SoftBurst、Cookie9Sided、Pentagon、Pill、Sunny、Cookie4Sided、Oval），每 650 ms 换一个，弹簧 0.6 / 200；每次变形转 90°，另有 4666 ms 一圈的匀速旋转 | Compose `LoadingIndicator.kt` |

旧的时长与曲线令牌（`MotionTokens`）只在需要固定时长时使用：

- 时长：短 50–200 ms，中 250–400 ms，长 450–600 ms。
- 强调曲线 (0.2, 0, 0, 1)；强调减速 (0.05, 0.7, 0.1, 1)；强调加速 (0.3, 0, 0.8, 0.15)。

系统开启「移除动画」时，弹簧和转场都改为直接切换（本文决定）。

## 8. 无障碍

- 触控目标至少 48×48。小于 48 的按钮（列表行尾 40 的图标按钮、芯片）要扩展触控区。
- 文字缩放：支持系统字体缩放到 200%。封面标题和列表文字可以换行，固定高度的地方（导航标签、芯片）可以截断，但要有内容描述。
- 每个图标按钮都有内容描述，与画板中按钮的 `aria-label` 一致（例如返回、更多、清除）。
- 颜色对比度：颜色全部用 `ColorScheme` 角色生成，正文对比度不低于 4.5 : 1。禁用态（0.38）不受此限制。
- TalkBack：
  - 封面网格项读作「标题，源，进度」；排行卡片在前面加名次，读作「第 1 名，标题，源」。
  - 开关行整行可点，读作开关。
  - 按钮组读作单选组。

## 9. 用户决定、已知差异与待核实

### 9.1 已确认的决定

前 7 项来自画板便签，第 8 项是写本文时发现的问题，用户于 2026-12-23 确认全部按建议定。第 9、10 项由用户于 2026-12-24 决定。

| # | 项目 | 决定 | 理由 | 状态 |
|---|---|---|---|---|
| 1 | 阅读器的滑块 | 漫画和小说的控件条、小说设置面板用 Expressive 滑块（轨道 16、手柄 4×44）；视频进度条仍用细条 | 视频画面上的进度条需要细而不挡画面，阅读器的控件条有空间放大滑块 | 已确认（2026-12-23） |
| 2 | 线性进度 | 高 4，两段之间留 4 的间隙，末端有停止点；下载页的进度条由 6 改为 4 | 与规范一致（MDC 线性进度的轨道 4、间隙 4、停止点 4） | 已确认（2026-12-23） |
| 3 | 历史的删除 | 去掉滑动删除，删除放进「⋮」菜单 | 滑动删除没有可见入口；改为菜单后，TalkBack 和键盘也能操作 | 已确认（2026-12-23） |
| 4 | 宽屏导航 | ≥ 840 用展开导航轨（280），600–839 用收起导航轨 | 展开轨能放下「常用源」，与 Windows 的侧栏一致。M3 对展开导航轨适用宽度的说明在 m3.material.io，无法直接读取，待核实 | 已确认（2026-12-23） |
| 5 | 设置二级页的底部导航栏 | 外观、历史、下载等二级页都显示底部导航栏 | 可以一步回到其他顶层页。对照的系统应用（Google 文件、Play 图书）是否这样做，尚未核对 | 已确认（2026-12-23） |
| 6 | 详情页的源名 | 「漫画样例 ›」可点，点击进入该源 | 照画板 | 已确认（2026-12-23） |
| 7 | 弹出层的分工 | 长按和源操作用底部面板，确认用对话框，短通知用提示条 | 照画板 | 已确认（2026-12-23） |
| 8 | 底部导航栏高度 | 64 的短导航栏，画板已由 80 改为 64；源应用的底部标签栏相同 | §4.8.1 已写明用「Expressive 短导航栏」。Compose 的 `ShortNavigationBar` 用 `NavigationBarTokens.ContainerHeight` 64，非 Expressive 的 `NavigationBar` 用 `TallContainerHeight` 80 | 已确认（2026-12-23） |
| 9 | 宽屏源应用首页的人气排行 | 各分区占满整行、上下排；排行改为可横向滑动的封面卡片，标题前显示名次。手机仍为列表 | 与 Windows 一致（用户决定） | 已确认（2026-12-24） |
| 10 | 宽屏源应用的网格分区 | 与其他内容分区同页时改为横向一行，与封面行相同；页面只有这一个内容分区时仍为多行网格。手机不变 | 与 Windows 一致（用户决定） | 已确认（2026-12-24） |
| 11 | 连接式按钮组的高度 | 统一为 40。画板中外观主题（A1-15）与漫画翻页方式（A2-14）原为 48，改为 40 | Compose 只有 `ConnectedButtonGroupSmallTokens`（40） | 已确认（2026-12-24） |

### 9.2 画板与规范的差异

| 项目 | 规范 | 画板 | 本文决定 |
|---|---|---|---|
| 按钮组还是分段按钮 | MDC `ButtonGroup.md`、`ToggleButtonGroup.md`：Expressive 更新起弃用分段按钮，改用连接式按钮组 | 连接式按钮组 | 连接式按钮组 |
| 按钮组选中项的对勾 | 规范未要求加对勾 | 原有对勾，已移除 | 不加（用户确认，2026-12-22） |
| 开关选中时拇指里的图标 | 令牌有图标规格（16），是否显示由使用方决定 | 原有对勾，已移除 | 不带图标（用户确认，2026-12-22） |
| 禁用且打开的开关 | `SwitchTokens`、MDC：轨道 `onSurface` 0.12，拇指 `surface`、不透明度 1 | `primary` 轨道和 `onPrimary` 拇指，整体 0.38 | 照画板（2026-12-24） |
| 滚动后的搜索栏颜色 | Compose `appBarWithSearchColors` 默认 `AppBarTokens.SearchOnScrollContainerColor` = `surfaceContainerHighest`；MDC Views 的 `AppBarWithSearch` 静止时为 `surfaceContainer` | 静止 `surfaceContainerHigh`，滚动后 `surfaceContainerHighest` | **照 Compose**（用户确认，2026-12-22） |
| 卡片颜色与圆角 | `FilledCardTokens`：`surfaceContainerHighest`、圆角 12 | `surfaceContainer`、圆角 16 | 照画板 |
| 设置分组 | `ListTokens`：分组圆角 16，相接处 4，间距 2，分段项底色 `surface` | 首尾圆角 20，相接处 4，间距 2，`surfaceContainer` | 照画板 |
| 导航栏选中标签 | `NavigationBarTokens`：`secondary`、Medium | `onSurface`、600 | 照画板 |
| 顶栏副标题 | `AppBarSmallTokens.SubtitleFont` = `labelMedium` 12 | 13 `onSurfaceVariant` | 照画板 |
| 列表副文字、封面标题 | 字阶没有 13（`bodySmall` 12、`bodyMedium` 14） | 13 | 照画板，用 `bodyMedium` 改字号 |
| 详情页作品名的行高 | `headlineSmall` 24 / 32 | 24 / 30 | 照画板，只用于详情页；对话框等其余 24 的标题仍为 24 / 32 |
| 简介、许可证正文的行高 | `bodyMedium` 14 / 20 | 14 / 21 | 照画板，只用于这两处；其余 14 的正文仍为 14 / 20 |
| 扩展 FAB 的文字 | `ExtendedFabSmallTokens`：`labelLarge` 14 | 16 Medium | 照画板 |
| 描边按钮的文字色 | `OutlinedButtonTokens`：`onSurfaceVariant` | `primary` | 照画板 |
| 深色信息卡片里描边按钮的描边（「需要验证」的「重试」） | `OutlinedButtonTokens`：`outlineVariant` | `outlineVariant` | 用 `outline`：深色时 `outlineVariant` 与卡片的 `secondaryContainer` 几乎同色，看不出描边。浅色照画板 |
| 搜索视图的分隔线 | `SearchViewTokens.DividerColor` = `outline` | `outlineVariant` | 照画板 |
| 滑块末端的停止点 | 两份官方实现不一致：Compose 令牌 `SliderTokens.StopIndicatorColor` 与 MDC 1.14.0（令牌和绘制）为 `onSecondaryContainer`；Compose `Slider.kt` 实际绘制用 `activeTrackColor`（`primary`），没有用该令牌 | 原为 `primary`，已改为 `onSecondaryContainer` | **照令牌与 MDC**（用户确认，2026-12-23） |
| 配色的十六进制值 | `ColorLightTokens` 基线 | 见 §1.1 | 实现从种子色生成，不写死 |
| 状态栏高度 | 由系统决定 | 36 | 由系统决定 |

### 9.3 待核实

以下数值在官方源码中还没有找到依据：

- 底部面板拖动条的透明度 0.4：`SheetBottomTokens` 与 `DragHandleTokens` 都没有透明度，MDC 1.14.0 的拖动条颜色也没有设透明度。
- 预测性返回的跟手缩放数值（§7）。

以下两点由本文先定，等用户确认：

- 宽屏封面行里横版封面与网格同宽（最小列宽 220），手机横排仍为 200（architecture.md §4.8.4）。
- 排行与网格分区从窗口宽 600 起改为一行，源应用的顶部主标签栏仍从 840 起（600–839 用底部标签栏）。

## 10. 验收

- **截图**：§5 的每一页在真机或 Android 模拟器上截图，浅色和深色都要截，宽度取 390（手机）、720（Medium）、1280（Expanded）。
- **用 integration_test 截图**，不靠手动测试。
- **逐页对照**：结构对照画板，数值对照本文。再与 Google 文件、Play 图书、系统设置（Android 16）并排比较导航、顶栏、控件、间距、字体、图标和转场。
- **动画按帧验收**（CLAUDE.md）：用测试时钟逐帧截图，检查以下关键时刻：
  - 按钮组选中项的圆角
  - 开关拇指的尺寸与位置
  - 底部面板的位移
  - 导航指示器的宽度
- **检查清单**：
  - 每个交互控件都有按下、聚焦、禁用三种状态。
  - 空状态、出错、加载三态都看过。
  - 只有阅读器纸张和视频浮层使用固定颜色，其余都用 `ColorScheme` 角色。
  - 动态取色开和关都看过。
  - 字体放大到 200% 时没有文字重叠。

## 11. 画板编号

实现和验收时，对照画布中的五块 Android 定稿画板：

| 编号 | 画板 | 内容 |
|---|---|---|
| A1-1 … A1-24 | Android-Final-1 | 全部页面，浅色。1 收藏、2 搜索结果、3 详情、4 源、5 源管理、6 规则仓库、7 某个仓库、8 验证 / 登录、9 源应用首页、10 源应用分类、11 我的、12 历史、13 下载、14 已下载章节、15 外观、16 视频设置、17 WebDAV 同步、18 关于、19 第三方许可证、20 许可证详情、21 视频播放、22 漫画阅读、23 小说阅读、24 小说目录与阅读设置 |
| A2-1 … A2-17 | Android-Final-2 | 状态与弹出层。1–3 空状态（收藏、历史、下载）、4 加载骨架、5 下拉刷新、6 需要验证、7 加载失败、8 清除全部对话框、9 长按封面、10 提示条、11 点源、12 排序模式、13 导入源、14 漫画阅读设置、15 视频出错、16 收藏滚动后、17 视频横屏全屏 |
| A3-1 … A3-24 | Android-Final-3 | 深色，页序同 A1 |
| A4-1 … A4-4 | Android-Final-4 | 宽屏。1 收起导航轨 720×600、2 展开导航轨 1280×800、3 列表-详情、4 源应用首页（1280×1000，画出整页） |
| A5 | Android-Final-5 | 控件状态总览，浅色与深色 |

## 12. 出处

核对日期为 2026-12-22；底部导航栏于 2026-12-23 按 `ShortNavigationBar.kt` 复核。

- **Compose 令牌**：androidx `androidx-main` 分支的 `compose/material3/material3/src/commonMain/kotlin/androidx/compose/material3/tokens/`，文件头为 `VERSION: 41.1.19`；颜色文件为 `v0_210`。
- **MDC**：material-components-android 1.14.0（标签 `1.14.0`，2026-12-23 按此版本逐项核对；此前误写为不存在的 v34.0.0）。

| 内容 | 出处 |
|---|---|
| 颜色角色的基线值 | Compose `ColorLightTokens` / `ColorDarkTokens` / `PaletteTokens` |
| 高度档位 | Compose `ElevationTokens` |
| 字阶 | Compose `TypeScaleTokens`、`TypefaceTokens` |
| 圆角档位 | Compose `ShapeTokens` |
| 间距档位（Space25 = 2、Space50 = 4、Space75 = 6、Space100 = 8、Space200 = 16、Space300 = 24） | Compose `MeasurementTokens` |
| 状态层不透明度 | Compose `StateLayerTokens` |
| 窗口宽度类 600 / 840 / 1200 / 1600 | androidx `window/window-core/.../layout/WindowSizeClass.kt` |
| 底部导航栏：高 64、项上下内边距 6、指示器 56×32、图标 24、指示器与标签间距 4、各项等宽、系统栏留白加在 64 之外、颜色 | Compose `NavigationBarTokens`（`ContainerHeight`）、`NavigationBarVerticalItemTokens`（`ContainerBetweenSpace` = Space75）、`ShortNavigationBar.kt`（`EqualWeight`、`windowInsetsPadding` 在 `defaultMinSize` 之前） |
| 导航轨：收起 96（窄 80）、展开 220–360、顶部留白 44、项间距 4、横排项高 56、颜色、临时展开时的颜色、圆角与高度 | Compose `NavigationRailCollapsedTokens`、`NavigationRailExpandedTokens`、`NavigationRailVerticalItemTokens`、`NavigationRailHorizontalItemTokens`；MDC 导航轨尺寸 |
| 顶栏：高 64、标题 `titleLarge`、颜色与滚动后的颜色、图标 24 | Compose `AppBarSmallTokens`、`AppBarTokens` |
| 搜索栏、搜索视图 | Compose `SearchBarTokens`、`SearchViewTokens`、`SearchBar.kt`（`appBarWithSearchColors`）；MDC `tokens.xml`（app bar、search） |
| 主标签栏 | Compose `PrimaryNavigationTabTokens` |
| 按钮 | Compose `ButtonSmallTokens`、`ButtonMediumTokens`、`FilledButtonTokens`、`FilledTonalButtonTokens`、`OutlinedButtonTokens`、`TextButtonTokens` |
| 图标按钮 | Compose `IconButtonSmallTokens`、`IconButtonMediumTokens`、`StandardIconButtonTokens`、`FilledTonalIconButtonTokens` |
| FAB | Compose `ExtendedFabSmallTokens`、`FabPrimaryContainerTokens` |
| 连接式按钮组：高 40、间距 2、内角 8、按下时内角 4、选中全圆角 | Compose `ConnectedButtonGroupSmallTokens`、`ButtonGroup.kt`（`ButtonGroupDefaults`） |
| 分段按钮弃用 | MDC `docs/components/ButtonGroup.md`、`ToggleButtonGroup.md` |
| 筛选芯片 | Compose `FilterChipTokens` |
| 开关 | Compose `SwitchTokens`；禁用且打开时的样式见画板 A5 |
| 滑块（Expressive） | Compose `SliderTokens`；停止点颜色另见 MDC `m3_comp_slider_inactive_stop_indicator_container_color` |
| 复选、单选 | Compose `CheckboxTokens`、`RadioButtonTokens` |
| 填充式输入框 | Compose `FilledTextFieldTokens`、`TextFieldDefaults`（`MinHeight` 56） |
| 线性进度、加载指示器 | MDC 线性进度与加载指示器的尺寸资源（轨道 4、间隙 4、停止点 4、波浪振幅 3、波长 40 / 20；指示器 38 / 48，颜色）。加载指示器的形状尺寸：`m3_loading_indicator_shape_size` 与文档为 38，Compose `LoadingIndicatorTokens.ActiveSize` 也是 38，但 MDC 默认样式设为 34；本文用 38，与画板一致 |
| 提示条 | Compose `SnackbarTokens` |
| 底部面板、遮罩 | Compose `SheetBottomTokens`、`ScrimTokens` |
| 对话框 | Compose `DialogTokens`；`AlertDialog.kt`（内边距 24、按钮间距 8、图标和标题下方间距 16） |
| 卡片 | Compose `FilledCardTokens` |
| 列表、分段列表 | Compose `ListTokens` |
| 排行卡片的名次：字号 16、与标题间距 6 | 字号同 `titleMedium`（Compose `TypeScaleTokens`）；间距为 Space75（Compose `MeasurementTokens`）。Bold 与前三名用 `primary` 沿用画板 A1-9 的排行行 |
| 封面行的横向滑动：带惯性、不吸附、拉伸越界 | Compose `LazyDsl.kt`（`LazyRow` 默认 `ScrollableDefaults.flingBehavior()` 与 `rememberOverscrollEffect()`，核对日期 2026-12-24） |
| 宽屏时网格分区改为一行、排行改为封面卡片 | 用户确认，2026-12-24（§9.1 第 9、10 项），与 `docs/design/windows.md` §5.8 一致 |
| 封面行的列宽、列距 12、页边距 24、标题到内容 12、分区间距 16 | 画板 A4-2、A4-4；≥ 840 的最小列宽 140 见 architecture.md §5.1.1 |
| 弹簧、时长与曲线 | Compose `ExpressiveMotionTokens`、`StandardMotionTokens`、`MotionSchemeKeyTokens`、`MotionTokens` |

**本文决定**（规范未规定）：

- 各页面的结构（来自画板）
- 左右边距 16
- 封面网格的列数规则与尺寸，封面行与网格同宽
- 排行卡片的名次样式
- 「继续」卡片的尺寸
- 封面标题和副文字用 13
- 阅读器纸张背景和文字色由用户选择
- 视频浮层固定用深色方案的颜色
- 「移除动画」时直接切换
