# Tsumugi 架构设计（草案）

> 状态：草案，待评审。任何与此文档冲突的实现都应先更新此文档。

## 1. 目标与非目标

**目标**

- 一个跨平台（Windows / Android / iOS，后续可扩展 macOS / Linux）的媒体聚合客户端。
- 支持四种媒体：漫画（comic）、小说（novel）、视频（video）、音乐（music）。
- 内容全部来自用户导入的**第三方规则（源）**，客户端本身只是中立的引擎与阅读/播放器。
- 本地优先：书架、进度、历史、下载均存于本地，可选 WebDAV 同步。

**非目标**

- 不内置、不推荐、不托管任何真实站点的源。
- 不做 DRM 破解。
- 不提供账号体系 / 云服务。

## 2. 技术选型

| 领域 | 选型 | 备注 |
|---|---|---|
| 框架 | Flutter（stable） | 当前开发环境 Flutter 3.47 / Dart 3.13 |
| 状态管理 | Riverpod（含代码生成） | |
| 路由 | go_router | |
| 网络 | dio + cookie_jar；HTTP/2 用 [`http2`](https://pub.dev/packages/http2)（BSD-3，纯 Dart） | 每个源独立 Cookie 域与拦截器；HTTPS 经 ALPN 协商 HTTP/2，不支持时用 HTTP/1.1，三平台同一实现，见 §6.5 |
| HTML 解析 | `html`（CSS 选择器） + [`xml`](https://pub.dev/packages/xml)（XPath，MIT） | M1 选定，见 §6 风险 4 |
| JSON 路径 | [`json_path`](https://pub.dev/packages/json_path)（RFC 9535，MIT） | M1 选定，见 §6 风险 4 |
| JS 运行时 | [`qjs`](https://pub.dev/packages/qjs)（QuickJS-ng，MIT） | M0 已验证，三平台同一引擎；封装在 `core/engine/script`，见 §6.1 |
| 加密 | [`crypto`](https://pub.dev/packages/crypto)（BSD-3）+ [`pointycastle`](https://pub.dev/packages/pointycastle)（MIT） | 纯 Dart；`tsumugi.crypto` 的摘要 / HMAC 与 AES（CBC / ECB / GCM） |
| 数据库 | drift（SQLite） | |
| 音视频 | [`media_kit`](https://pub.dev/packages/media_kit)（MIT）+ 预编译 libmpv / FFmpeg（LGPL） | M4 已验证，视频与音乐共用；所有请求经本地媒体代理走源的网络层，见 §6.4 |
| WebView | [`flutter_inappwebview`](https://pub.dev/packages/flutter_inappwebview) 6.2.0-beta.3（Apache-2.0） | M3 选定：登录 / 人机验证（用户手动完成），见 §5.3 |
| 序列化 | freezed + json_serializable | |
| 文本编码 | 自实现 WHATWG Encoding 解码器（纯 Dart，无新依赖） | #22：GBK / GB18030 / Big5 / Shift_JIS / EUC-KR / 单字节编码，见 §6.3 |
| 压缩 / ZIP | [`archive`](https://pub.dev/packages/archive)（MIT） | M3 选定：生成 EPUB（OCF ZIP 容器），纯 Dart，三平台一致，见 §5.2「小说导出」 |
| 文件选择 / 保存 | [`file_picker`](https://pub.dev/packages/file_picker)（MIT） | M1 导入清单；M3 起 `saveFile` 用于保存导出文件 |
| 凭据存储 | [`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) 11.2.0（BSD-3，含各平台实现包） | M6：WebDAV 密码，见 §4.6；Android 7.0+（插件 minSdk 24；RSA OAEP + AES-GCM）、iOS 13+（Keychain）、Windows（DPAPI 加密的 JSON 文件，旧版凭据管理器数据经 C++ 插件兼容读取，构建需 VS 的 C++ ATL） |
| WebDAV | 自实现（基于 dio） | M6：只需 `PROPFIND` / `MKCOL` / `GET` / `PUT`，见 §4.6 |
| 界面风格 | 各平台遵循自己的规范：Android Material 3 Expressive（`material_ui`）、Windows Fluent 2（`fluent_ui`）、iOS HIG（`cupertino_ui` + 原生液态玻璃控件） | 2026-12 设计草稿，见 §4.8；取代方向 D |
| 本地化 | Flutter 官方 `gen_l10n` + `flutter_localizations`（SDK 自带，BSD-3）+ [`intl`](https://pub.dev/packages/intl) 0.20.3（BSD-3） | 简体中文、繁体中文、英文，见 §4.9；两个依赖原本就由 `material_ui` 带入，不增加新的第三方代码 |

依赖版本在引入时以 pub.dev 最新稳定版为准，并锁定在 `pubspec.lock`。

## 3. 分层

```
┌──────────────────────────────────────────────┐
│ features/  (UI：comic / novel / video / music │
│            / library / sources / settings)   │
├──────────────────────────────────────────────┤
│ shared/    (书架、历史、下载、同步 等跨媒体服务)  │
├──────────────────────────────────────────────┤
│ sources/   (源接口、源管理、仓库订阅)            │
├──────────────────────────────────────────────┤
│ core/      (规则引擎、JS 运行时、网络、存储、日志) │
└──────────────────────────────────────────────┘
```

依赖方向只能**自上而下**：`features → shared → sources → core`。
`core` 不得依赖 Flutter UI（便于纯 Dart 单元测试）。

## 4. 目录结构

```
lib/
  main.dart
  app/                    # App 根、路由、主题
  core/
    engine/
      declarative/        # 声明式规则解析与执行
      script/             # JS 运行时（QuickJS、worker isolate）、沙箱
        host/             # worker 内的宿主 API（crypto、HTML 句柄）与 tsumugi prelude
      expression/         # 选择器表达式（css/xpath/json/regex）
    network/              # HttpClient、Cookie、限速、重试、日志
      media/              # 本地媒体代理与 HLS 播放列表改写（音视频请求经源的网络层，§6.4）
    encoding/             # 响应文本的编码识别与解码（WHATWG Encoding，§6.3）
    storage/              # drift 数据库、KV 存储
    logging/
    text/                 # AppText：错误说明的编号与参数，不含文字（§4.9）
  l10n/                   # ARB 文件、生成的 AppLocalizations、错误说明的翻译（§4.9）
  sources/
    model/                # Source 清单、SearchItem、Detail、Content…
    source.dart           # 统一 Source 抽象接口
    declarative/          # engine=declarative 的 Source
    script/               # engine=script 的 Source、主 isolate 宿主 API、工厂
    registry/             # 已安装源管理、启用/禁用、排序
    runtime/              # 按 sourceId 缓存可运行的 Source 实例；错误归类
    repository/           # 规则仓库订阅、更新、校验
  shared/
    library/              # 书架
    history/              # 历史与进度
    image/                # 统一图片加载（M2）
    novel/                # 小说正文模型、HTML 白名单清洗、章节内分页拼接（阅读器与导出共用）
    export/               # 小说导出 TXT / EPUB（M3）
    webview/              # 人机验证 / 登录（M3）
    video/                # 播放器选项、按源建立代理会话（M4）
    download/             # 下载管理
    sync/                 # WebDAV 同步
    ui/adaptive/          # 控件层：按平台分派到 Material 3 Expressive / Fluent 2 / Cupertino（§4.8）
  features/
    comic/  novel/  video/  music/
    common/               # 各媒体共用的页面组件（作品详情、阅读顺序、列表条目行）
    library/  sources/  settings/  search/
    downloads/            # 下载对话框、「我的 › 下载」页与条目的章节状态页（§4.5）
    explore/              # 源启动台的数据：可逛的源、顺序规则与 `explore.json` 偏好（页面已并入 `sources/sources_launcher_page.dart`，§4.7）
    source_home/          # 源主页：单个源的分类、源内搜索与源菜单（§5.1.1，设计中）
    source_app/           # 源应用：按源声明的应用结构（标签、分区、筛选、跳转）渲染（§5.1.2，设计中）
test/
  fixtures/               # mock 页面与示例源（仅虚构站点）
  core/  sources/  shared/
tool/
  mock_server/            # 本地 mock HTTP 服务，供测试与规则调试
  encoding/               # 由 WHATWG 索引生成 lib/core/encoding/whatwg_indexes.dart
docs/
```

### 4.1 存储与源管理（M1）

- **数据库**：`core/storage/app_database.dart` 中的 `AppDatabase`（drift），文件为应用支持目录下的
  `tsumugi.sqlite`（`getApplicationSupportDirectory`，不放在用户“文档”目录），SQL 在后台 isolate 执行。
  通过 `appDatabaseProvider` 获取，测试中用内存 SQLite 覆盖。
- **迁移策略**：当前 `schemaVersion = 9`（v2 新增 `source_storage_entries`；v3 新增书架与进度三张表，见 §4.2；v4 为 `installed_sources` 新增 `settings_json`；v5 新增 `source_repositories` 与 `installed_sources.repository_url`，见 §4.4；v6 新增下载两张表，见 §4.5；v7 为 WebDAV 同步新增 `sync_state` / `sync_tombstones`、参与同步的表加 `modified_at` 与改动跟踪触发器，见 §4.6；v8 为 `download_units` 新增 `stream_label`（视频下载所选的清晰度），见 §4.5.1；v9 将远端同步快照迁入 `sync_remote_snapshots`，见 §4.6）。每次改表结构：`schemaVersion` 加一 →
  `dart run drift_dev make-migrations`（把新 schema 导出到 `drift_schemas/`，生成 steps 文件与
  `test/core/storage/migrations/` 下的迁移测试）→ 在 `onUpgrade` 中用 `stepByStep` 写每一步。
  已发布的 `drift_schemas/*.json` 不可修改。数据库版本高于客户端时拒绝打开（不支持降级）。
- **已安装源表** `installed_sources`：清单 JSON 原文是唯一事实来源；`name / type / version /
  apiVersion` 是冗余索引列，另有启用状态、排序值、安装 / 更新时间、来源（本地导入 / 仓库 URL）、
  清单原始字节的 sha256。
- **源注册表** `sources/registry/`：`SourceRegistry` 负责导入（文本 / 文件字节；剪贴板由 UI 读取）、
  校验（先判 `apiVersion`，再查必填字段，最后 `SourceManifest.validate()`）、升级（同 id 版本更高；
  保留启用状态与排序）、拒绝降级、启用 / 禁用、删除、组内重排、按 `MediaType` 过滤。
  导入分两步：`prepareImport` 生成预览（含将访问的主机 = baseUrl 主机 + allowedHosts、登录时读取的网页存储键
  `loginStorageKeys`、未知字段警告），用户确认后 `install`。
- **源设置**（source-spec §1.1）：用户修改过的值存为 `installed_sources.settings_json`（JSON 对象，只含改过的键；
  null 表示全部取默认），与清单在同一行，删除源时随行删除。`sources/model/source_settings.dart` 负责校验
  （`validateSettingDefinitions`，由 `SourceManifest.validate()` 调用）、按清单过滤保存的值（`sanitizeSettingValues`）
  与求有效值（`effectiveSettings`：保存的有效值，否则 `default`）。`install` 升级 / 覆盖时在同一事务中按新清单过滤旧值
  （丢弃已删除的键、与旧清单相比类型变化、或对新清单不再有效的值）；`SourceRegistry.setSettings` 写入前同样过滤。
  源页面菜单「源设置」（`features/sources/source_settings_dialog.dart`）按清单渲染 `select` / `switch` / `text`，
  没有可显示项的源不出现该菜单项。
- 注册表只管理清单。可运行的 `Source` 由按引擎注册的 `SourceFactory`（`sourceFactoriesProvider`）构造，
  声明式 / 脚本引擎各自实现并注册（`DeclarativeSourceFactory` 用 `SourceHttpFetcher` 把按源的
  `SourceHttpClient` 适配为引擎的 `Fetcher`；`ScriptSourceFactory`）。
- **源运行时** `sources/runtime/`：`SourceRuntime`（`sourceRuntimeProvider`）按 sourceId 缓存实例，自行订阅注册表；
  源被禁用 / 删除 / 升级（清单 sha256 变化）或源设置变化（有效值不同）时移出缓存并释放（脚本源的 worker、HTTP 客户端），
  下次 `get` 时以新的清单与设置重建（`SourceFactory.create(manifest, settings: …)`）；释放会中断进行中的调用（取消请求、结束脚本 worker），
  与升级时一致；
  创建失败不缓存。`sourceInstanceProvider(id)` 在实例被移除时自动失效，依赖它的 provider（如详情）随之重建。
  不直接用 stream provider 的 `.future`：Riverpod 3 会暂停没有监听者的 provider，`ref.read` 读取可能永远等不到值。
- **provider 不自动重试**：Riverpod 3 默认在 provider 失败后最多重试 10 次（指数退避），会把注定失败的请求反复发往站点。
  应用根的 `ProviderScope` 设 `retry: noRetry` 统一关闭（`sources/runtime/no_retry.dart`）；直接访问源的 provider
  （`sourceInstance`、`mediaDetail`、阅读器与播放器的详情等）再显式标注 `@Riverpod(retry: noRetry)`，测试中自建的容器同样生效。
  失败交给界面上的「重试」。
- **脚本存储表** `source_storage_entries`：`tsumugi.storage` 的按源 KV（主键 `(sourceId, key)`，值为 JSON 文本），
  经 `core/storage/source_storage.dart` 的 `SourceStorage` 访问；`SourceRegistry.remove` 在同一事务中删除该源的数据。
  用量按 Unicode 码点计（与 SQLite `length()` 一致）；`write(quota:)` 在一个 drift 事务中完成“算用量 → 查配额 → 写入”，
  `isCancelled` 用于丢弃已结束调用排队中的写操作。

### 4.2 书架、进度与历史（M2）

- **书架表** `library_entries`：主键 `(sourceId, itemId)`（`itemId` 即 `SearchItem.id`）；保存加入时的
  标题 / 封面 / 封面请求头（JSON 文本）/ `mediaType` 快照，以及加入时间、元数据更新时间、可选分类与手动排序值。
  源被删除或失效后书架仍可展示。列表顺序：`sortOrder` 升序，再按加入时间 `addedAt` 倒序（最近收藏的在前）。
  不用 `updatedAt`：它不参与同步，另一台设备上是同步进来的时间，顺序会不同。
- **条目进度表** `item_progress_entries`：主键 `(sourceId, itemId)`，每个条目只保留**最新**一条进度
  （unit id / 标题、漫画页码（从 0 开始）与总页数、预留给小说 / 视频 / 音乐的 `position`、更新时间），
  并带一份标题 / 封面快照。
- **快照的封面请求头**（#24）：阅读器 / 播放器的条目快照取自 `Detail`，而 `Detail` 没有 `coverHeaders`。
  `recordProgress` 把快照中为 null 的 `coverHeaders` 视为“调用方不知道”，依次沿用已有历史、书架条目中的值
  （都只在封面地址相同时采用），最后回退到调用方给出的 `defaultCoverHeaders`（源清单的默认 headers，与详情页一致）；
  快照自带的请求头优先。这样各阅读器不必各自查书架 / 历史，也不会把已知的请求头覆盖为空。
- **历史由条目进度表派生，不单独建表**：历史 = 按 `updatedAt` 倒序的条目进度（有索引）。理由：M2 只需要
  “最近读过什么、读到哪”，与“最新进度”是同一份数据；单独的历史表会带来两处写入与一致性问题。
  未来若需要逐次阅读日志（阅读时长统计等）再另加追加写的日志表。删除历史 = 删除条目进度
  （默认连同 unit 进度一起删，可选保留）。历史与书架相互独立：未加入书架的条目也有历史，移出书架不删进度。
- **unit 进度表** `unit_progress_entries`：主键 `(sourceId, itemId, unitId)`，记录每个 unit 自己的位置与已读标记。
  到达最后一页（`page >= pageCount - 1`）或调用方显式标记时置为已读，之后的进度不会清除已读，取消须显式调用。
- 访问层在 `shared/library/`（`LibraryRepository`）与 `shared/history/`（`HistoryRepository`），
  Riverpod provider 见各目录的 `providers.dart`。书架页点击条目通过可覆盖的 `openItemProvider`
  （`features/library/open_item.dart`）跳转，书架不直接依赖详情页路由。
- 数据库中 `mediaType` 为未知值（更高版本客户端写入）的行在读取时被跳过。

### 4.3 M6 总览：规则仓库订阅、下载管理、WebDAV 同步

> 状态：设计已定（2026-11-19）。规则仓库订阅（§4.4，v5）、下载管理第一期（§4.5，v6）、WebDAV 同步（§4.6，v7）均已实现。下列三项相互独立，可并行开发；各自新增的表在合并时按合并顺序
> 依次占用 `schemaVersion`（5、6、7…），后合并的 PR 在变基时重新生成迁移，已合并的 `drift_schemas/*.json` 不改。

已定的取舍（2026-11-19）：

| 项 | 决定 |
|---|---|
| 下载范围 | 第一期只做**漫画与小说**；视频下载与后台下载放到 M6 第二期（§4.5.1，2026-11-23 定） |
| 同步范围 | 书架、条目 / unit 进度（即历史）、已安装源（清单 + 用户改过的设置 + 启用与排序）、仓库订阅列表 |
| 不同步 | Cookie 与登录状态、脚本源的 `tsumugi.storage`、已下载的文件、阅读器 / 播放器偏好 |
| 源签名（#33） | **不做**作者 / 仓库签名；靠仓库索引中的 sha256、只允许 HTTPS、更新时主机变化必须单独确认 |
| 仓库更新 | 只提示“可更新”，由用户确认后安装；不自动更新 |

### 4.4 规则仓库订阅（M6，`sources/repository/`）

仓库格式与客户端规则见 source-spec §7，这里只写实现结构。

- **表** `source_repositories`（v5）：主键为规范化后的 `index.json` 地址；名称（取自索引）、加入时间、上次检查时间与结果
  （`last_error_code` 为 null 表示成功，否则为 `RepositoryErrorKind` 名称，另存中文说明）、上次成功取得的索引原文与其 sha256
  （离线时仍可浏览仓库列表；检查失败时保留）。`installed_sources.repository_url`（v5）记所属仓库，退订后保留原值。
- **代码结构**：`sources/repository/` 下 `RepositoryHttpClient`（网络）、`repository_index.dart`（地址规范化、索引解析与校验）、
  `RepositoryService`（订阅 / 退订 / 检查 / 准备安装预览，以及纯函数 `entryState`、`sourceRepositoryStatuses` 派生“可更新 / 仓库已移除”）、
  `providers.dart`（`repositoryUpdateSchedulerProvider` 由应用根组件监听，启动后检查一次并每 24 h 一次）；
  界面在 `features/sources/repository/`。
- **地址规范化**：去首尾空白与片段，协议与主机小写，去默认端口；路径为空或以 `/` 结尾时补 `index.json`；
  不允许 URL 中带用户信息（`user:pass@`）。
- **取索引与清单**：使用独立的 `RepositoryHttpClient`（dio），**不**经过任何源的网络层：无 Cookie、不带源的 headers、
  固定客户端 UA（`Tsumugi-Repository/1`）、单次获取（含全部重定向与读取响应体）15 s、索引不超过 2 MiB、清单不超过 4 MiB（与本地文件导入的上限相同）；只允许 `https`（测试用的回环地址
  `127.0.0.1` / `localhost` / `::1` 例外，可用 `http`；该例外由 `RepositoryHttpClient(allowLoopbackHttp: true)` 开启，只在测试中使用，
  应用中关闭——否则远程仓库可以用索引条目或重定向让客户端向本机端口发请求）；应用中指向本机的地址（`localhost` 及其子域、`127.0.0.0/8`、`0.0.0.0`、`::1`、`::`、`::ffff:127.*`）不论 `http` 还是 `https` 一律拒绝；重定向每一跳同样只能是 `https`（回环例外同上），最多 5 跳。
  连接阶段也受同一时限（`connectTimeout`），不会在超时后继续挂在后台。
- **安装**：从仓库安装复用 `SourceRegistry.prepareImportBytes` → 预览 → `install`；顺序为：条目 `apiVersion` 受支持 →
  同 id 已装源来自本仓库（否则不下载）→ 下载 → sha256（不符直接拒绝）→ 清单解析与校验（含拒绝降级）→ 清单 id / version /
  apiVersion 与条目一致。`installed_sources.originKind = repository`、`originUrl` 记清单的绝对地址、`repositoryUrl` 记所属仓库。
  `SourceRegistry.install` 在写入事务中再次检查：仓库来源的预览只能覆盖来自同一仓库的源（`SourceImportError.otherOrigin`）；
  用户从本地导入同 id 源则照常覆盖，来源变为本地。
- **更新检查**：应用启动时、运行中每 24 h、用户在仓库页下拉刷新时检查全部仓库（仓库之间串行，单个失败不影响其他）。
  只对“来自该仓库”的已装源比较版本（`version` 按语义化版本比较，见 `registry/version.dart`）；
  本地导入或来自其他仓库的同 id 源不会被这个仓库更新。结果只在源页面标“可更新”，不自动安装。
- **更新确认**：预览中照常列出将访问的主机；若新清单的主机集合（`baseUrl` 主机 + `allowedHosts`）**不是**旧集合的子集，
  新增的主机单独高亮列出，需要用户再确认一次（`ImportPreview.newHosts`，按小写后的字符串比较，不按通配符展开——
  旧集合为 `*.example.com` 时新出现的 `img.example.com` 也算新增，宁可多问）。旧清单无法解析时全部主机视为新增。
  `loginStorageKeys`（source-spec §5.1）同样处理：新增的键单独列出，与新增主机一并再次确认。
- **退订**：删除仓库记录，已装的源保留（变为不再检查更新的源，源页面显示“仓库已移除”）。
- **界面**：源页面增加「仓库」入口：添加（输入地址 → 取索引 → 展示仓库名与源数量 → 确认订阅）、列表、按类型 / 语言 / nsfw 过滤的
  源浏览、安装 / 更新按钮、“全部更新”（逐个弹出预览，不批量跳过确认）。

### 4.5 下载管理（M6，`shared/download/`）

第一期支持漫画（按章节下载全部页）与小说（按章节下载正文与正文图片）。下载用于**应用内离线阅读**，
与“导出”（§5.2，生成用户可带走的 TXT / EPUB）是两回事；导出以后可以优先读取已下载的章节，但不在第一期范围内。

> 状态：第一期（漫画 / 小说）已实现（2026-11）：`shared/download/`（`DownloadManager` 队列、`DownloadStore` 文件、
> `DownloadRepository` 表、`DownloadLibrary` 供阅读器读取）与 `features/downloads/`（下载对话框、「我的 › 下载」页、条目页）。

- **存储位置**：应用支持目录下的 `downloads/`（与数据库同一目录树，系统不会当作缓存清理；不放在用户文档目录）。
  路径一律由哈希与序号生成，**不使用源返回的任何字符串**（标题、id、URL）作为文件名：
  `downloads/<h(sourceId)>/<h(itemId)>/<h(unitId)>/`，`h` 为 sha256 的前 32 位十六进制（128 位）——完整的 64 位会使三段目录
  加上 Windows 的应用支持目录超过 `MAX_PATH`（260 字符，实测目录列举失败）。其中漫画页为 `0001.<ext>` 起编号，
  小说为 `chapter.json`（清洗后的 `NovelChapter` 序列化结果）与 `img-NNNN.<ext>`。扩展名按文件头识别（PNG / JPEG / GIF / WebP，
  与导出一致），识别不了的图片视为失败。
  每个 unit 目录有一份 `unit.json`：按序列出每个文件对应的**来源标识**（图片地址 + 请求头的规范化 JSON 的 sha256）与本地文件名。
  读取时严格校验：文件名必须是上面两种由客户端生成的形式（拒绝 `..`、分隔符等），否则整份记录视为损坏。
  小说正文中的图片在 `chapter.json` 里保留原地址，`unit.json` 给出“原地址 → 本地文件”的映射；离线阅读时阅读器按映射
  从本地文件加载（没有映射或文件缺失的图片显示与导出相同的「［图片：alt］」占位，不发起网络请求）。
- **表**：`download_items`（主键 `(sourceId, itemId)`：标题 / 封面 / 封面请求头 / `mediaType` 快照，以及下载时 `detail()` 结果的
  JSON 快照，用于离线打开目录）与 `download_units`（主键 `(sourceId, itemId, unitId)`：unit 标题、所在线路与序号、状态
  `queued / running / paused / failed / done`、已完成文件数 / 总数、已用字节、最近错误码、更新时间）。
- **取内容**：与阅读器相同的路径——源实例来自 `SourceRuntime`，漫画页经 `SourceImageLoader` 的**不写缓存**的下载入口
  （同样走该源的网络客户端：白名单、限速、Cookie、默认 headers、`ImageRef.headers`、`maxResponseBytes`），
  小说正文经 `loadNovelChapter`（分页拼接与白名单清洗与阅读器一致），正文图片的单张 / 合计上限沿用导出的默认值。
  先写临时文件、校验后再改名，目录内另写一个完成标记；没有完成标记的 unit 视为未下载。
  加载器的下载入口（`SourceImageLoader.download`）既不写也不读内存 / 磁盘缓存，也不与阅读器同一图片的请求合并；
  小说中超过单张 / 合计上限的图片不算失败，保留占位（与导出一致），其余图片失败或格式不认识时 unit 进入 `failed`。
  上限（下载目录不是缓存，不会被淘汰）：漫画一章最多 2000 页、合计 1 GiB，超过时 unit 以 `E_LIMIT` 失败；
  小说一章最多 500 张正文图片，之后的以及超过单张 / 合计上限的图片保留占位，并在 `unit.json` 中记为跳过，续传时不再请求。
  `unit.json` 每写完 10 个文件重写一次，出错、取消与结束时再写一次。
- **并发与续传**：一个全局队列；同一源一次只下载一个 unit（避免与浏览抢限速），不同源最多同时 2 个 unit；
  图片并发受加载器的全局上限（6）约束。续传以文件为粒度，不做 HTTP 区间续传：继续或重试时重新调用 `content()`，
  把新结果的来源标识列表与 `unit.json` 比较——完全一致才跳过已写完的文件；不一致（源换了图片、顺序或数量）时
  丢弃该 unit 已下载的文件，从头下载，避免新旧内容混在一起。
  暂停 / 删除不中断进行中的请求：当前的 `content()` 或图片请求结束后停止，结果丢弃；任务结束时只在 unit 仍为 `running`
  时写入结果（暂停与队列认领之间的竞态不会覆盖暂停）。下载调用的脚本若调用 `tsumugi.ui.openWebView`，与浏览时一样
  受 §5.3 的前台 / 单例 / 冷却限制，用户取消后该 unit 按 `E_CHALLENGE` 暂停整个源。
  应用退出时进行中的 unit 回到 `queued`，下次启动后继续。第一期不做后台下载（Android 前台服务 / iOS 后台任务），
  应用被系统挂起时暂停——后台下载见 §4.5.1（#74）。
- **错误**：单页 / 单图失败按网络层既有的重试后，unit 进入 `failed`，可单独重试；`E_CHALLENGE` / `E_LOGIN_REQUIRED`
  暂停**该源**的全部下载，下载页提供「打开验证页」，完成后自动继续；源被删除 / 禁用时该源的队列暂停。
  “源暂停”不单独存表：出错的 unit 记为 `paused` 并带错误码（`E_CHALLENGE` / `E_LOGIN_REQUIRED` / 内部的 `E_SOURCE_UNAVAILABLE`），
  队列不再为有这类 unit 的源开始新任务，重启后同样生效；恢复源时把这些 unit 改回 `queued`。
- **阅读器接入**：漫画 / 小说阅读器打开 unit 时先查 `download_units`，状态为 `done` 且完成标记存在则从本地读取，不调用 `content()`；
  文件缺失或损坏时回退到网络并把该 unit 标为未下载（`failed`，错误码 `E_FILES_MISSING`，删除残留文件，可在下载页重试）。
  漫画页在阅读器中解码失败时同样处理。离线时（详情取不到）可从「下载」页按快照打开目录与已下载章节：
  阅读器的详情取不到（任何错误）且该条目有下载时，改用下载时的 `detail()` 快照。进度照常写入 `HistoryRepository`。
- **删除**：按 unit / 条目删除，或在设置中查看总占用并清空；删除源时询问是否一并删除其下载（默认保留，标“源已删除”，仍可阅读）。
- **界面**：详情页「下载」（选择线路与章节范围，同导出）；书架新增「下载」页签（条目 → 章节状态、进度、暂停 / 继续 / 重试 / 删除）；
  章节列表上标出已下载。
- **安全**：下载的文件只作为图片解码或按 `NovelChapter` 结构反序列化，不交给任何 HTML / 脚本渲染器；
  路径不含外部字符串，不存在目录穿越。

### 4.5.1 视频下载与后台下载（M6 第二期）

> 状态：视频下载与离线回放已实现（2026-11）：`core/network/media/hls_download_plan.dart`（下载用的 HLS 解析与选择）、
> `aes128.dart`（与代理共用的解密）、`MediaProxy.openLocal`（本地来源会话）、`shared/download/video_downloader.dart`
> （`VideoDownloadTask`）与 `video_manifest.dart`（`video.json`、本地播放列表）；播放页对已下载剧集走本地会话。
> 后台下载（#74）也已实现：`shared/download/background_downloads.dart`（`BackgroundDownloadController`）与原生的
> `DownloadService.kt` / `MainActivity.kt`（Android）、`AppDelegate.swift`（iOS）。沿用 §4.5 的队列、表、目录规则与阅读器接入方式，这里只写视频特有的部分与后台下载。
>
> 实现细节（规范未写到的部分）：
> - 所选清晰度存为 `download_units.stream_label`（v8）。下载对话框的清晰度列表取自所选线路第一集的 `content()`（取不到时下载每集的第一个流）；
>   播放页的清晰度选择不持久化，因此默认取第一个。
> - `video.json` 存**结构**（每个轨道的分片时长、`DISCONTINUITY`、初始化分片与本地文件名），本地会话打开时由它重新生成 HLS（主播放列表
>   只含 `STREAM-INF`、音频 / 字幕的 `EXT-X-MEDIA`；子播放列表只含 `TARGETDURATION` / `MEDIA-SEQUENCE` / `PLAYLIST-TYPE` / `MAP` /
>   `DISCONTINUITY` / `EXTINF` / `ENDLIST`），源给出的名称 / 语言去掉引号与控制字符后才写入属性。字节区间引用的分片各自存为一个文件，
>   本地播放列表中不再有 `BYTERANGE`。同一子播放列表的代理地址扩展名取第一项的（FFmpeg 的扩展名检查，§6.4.3）。
> - 单文件下载直接写 `media.bin`（不经 `*.part`，以便跨重启续传），完成与否只看完成标记；HLS 分片与其他文件仍先写 `*.part` 再改名。
> - 外挂字幕：格式不可用（伪装成字幕的 HTML 等）与上游 4xx 的条目跳过（在线播放时它们同样只是“加载失败”），其他网络错误让剧集失败；
>   文件名序号与 `content.subtitles` 的下标对应。续传时 `lang` / `format` / `charset` 未变且文件仍在的沿用。
> - 暂停 / 删除视频剧集时**中止**进行中的分片请求（漫画 / 小说仍是当前请求结束后停止）。
> - 一个分片失败时其余并发请求随之中止，已写完的分片记入 `video.json`，重试时续传。`E_LIMIT` 时删除该剧集已写的全部文件。
> - 字节区间长度必须为正，起点加长度不得超过 2^53。分片与初始化分片的区间请求要求上游返回 206 且 `Content-Range`
>   的起止位置都一致，否则 `E_UNSUPPORTED`；响应体的字节数也必须等于请求的长度。
> - 播放列表：每个剧集的全部播放列表（主 / 子）合计不超过 16 MB，取一个播放列表或密钥不超过 60 s（从发出请求算起，含等响应头、挑战扫描与重试，不含限速排队）；
>   主播放列表的变体与媒体轨合计最多 1000 条。子播放列表只将初始化分片和完整分片计入剧集的 20000 个下载条目额度（含字幕分片）。
>   每个子播放列表另有 41000 个地址的解析上限，计数口径同 §6.4.3。主、子播放列表各自在解析地址前检查展开后地址总字节数，估算上限为 16 MiB。
>   `EXT-X-KEY` 的方式按播放列表**原文**检查（改写时会整行删掉带其他 `…URI=` 属性的标签，不能据改写结果判断没有加密）。
> - 分片与单文件开头的识别只看前 1 KB，与代理相同。`StreamRef.headers` 中的 `Range` / `If-Range` 不发送（清单 `headers` 中的仍会由网络层加上，但没有发区间请求的单文件与分片都必须返回 200，
>   不会存下不完整的内容）；单文件的首个请求必须返回 200。离线打开单文件时实际长度必须与记录的 `Content-Length` 一致。
>   单文件已写满但没有完成标记时，在元数据时限内读完最后 1 个字节的区间响应，响应体恰好 1 个字节且与本地末字节一致才确认完成，否则从头下载。
>   续传的 206 响应还要求 `Content-Range` 终点正确、响应带的 `ETag` / `Last-Modified`（若有）与记录一致，否则从头下载。
> - 单文件的外挂字幕在媒体响应体读完之后再取（不让媒体连接闲置）；续传时外挂字幕按地址的 sha256 判断能否沿用。不再引用的 `sub-NN.*`（格式变了、条目没了、上次中途失败留下的）在每次取完字幕后删除。
>   任何路径上的 `E_LIMIT`（含播放列表 / 分片数超限）都删除该剧集已写的全部文件；写入 `video.json` 的文字按读取时的长度上限截断（显示用）或不保存（`ETag` 等参与续传的）。

已定的取舍（2026-11-23）：

| 项 | 决定 |
|---|---|
| 存储方式 | HLS 按分片原样落盘 + 一份指向本地文件的播放列表；回放仍经本地媒体代理（§6.4.3），不合并成单个文件 |
| 加密内容 | AES-128 分片下载时解密，**存明文**（应用私有目录）；不存密钥 |
| 字幕 | 外挂字幕（`content.subtitles`）与 HLS 自带的 WebVTT 字幕轨都下载 |
| 后台下载 | 与视频下载一起做，覆盖漫画 / 小说 / 视频的同一个队列（#74） |

**下载什么**

- 用户在下载对话框中按剧集选择，并选一个清晰度（`content.streams` 中非 DASH 的流，与播放页的清晰度菜单相同）；
  默认选与播放页记住的清晰度标签相同的流，没有则取第一个。
- **HLS**：主播放列表中选 `BANDWIDTH` 最高的变体；该变体引用的音频组只取 `DEFAULT=YES`（没有则第一条）的轨道；
  字幕组（`TYPE=SUBTITLES`，WebVTT）全部下载。只有子播放列表时直接下载它。**直播**（子播放列表没有 `EXT-X-ENDLIST`）不能下载，
  以 `E_UNSUPPORTED` 失败；`SAMPLE-AES` 等代理不解密的方式同样不能下载。
- **单文件**（`mp4` / `auto` 且根地址不是播放列表）：整文件下载，按字节区间续传（见下）。与 HLS 同样以 16 GiB 为上限：
  声明的 `Content-Length` 超过上限时不开始下载，未声明或声明不实时按实际写入的字节计数，超过即中止，都以 `E_LIMIT` 失败并删除已写部分
  （`openStream` 不受 `maxResponseBytes` 约束，上限由下载器自己执行）。
- **外挂字幕**：全部条目按 §2.2（source-spec）的规则取回（4 MB、30 s、格式识别），按原样保存为 `sub-NN.<ext>`，离线时由 Dart 侧解析显示。

**怎么取**

- 复用代理已有的部件而不复用代理会话：`hls_playlist.dart` 解析与过滤标签、`media_signature.dart` 识别容器、代理的 AES-128 解密，
  请求经该源的 `SourceHttpClient.openStream`（白名单与每跳重定向、Cookie、默认 headers、`StreamRef.headers`）。
  播放列表计入 `rateLimit`，分片、密钥、单文件的区间请求计入媒体配额（突发 10、每秒 10），与播放时相同。
- 每个剧集同时最多 3 个分片请求；队列规则（同源一次一个 unit、不同源最多 2 个）不变。
- 分片必须通过与代理相同的容器识别，否则该剧集失败。带字节区间或共享头部的 HLS 字幕轨按 §6.4.7 的规则确认、取回并补齐
  WebVTT 头部和继承的时间映射，按可独立解析的分片保存。生成本地字幕播放列表时，直接引用这些文件；字幕初始化分片仍计入下载条目。
  无头正文不符合 §6.4.7 的结构时整集以 `E_PARSE` 失败；补头或补映射后的分片超限时以 `E_LIMIT` 失败并清理整集目录。
  单个分片沿用代理的上限（加密分片 64 MB），
  每个剧集最多 20000 个分片、合计不超过 16 GiB，超过以 `E_LIMIT` 失败。写入失败（磁盘满等）→ 该剧集 `failed`，错误码 `E_STORAGE`。

**怎么存**（目录规则同 §4.5：路径只由哈希与序号构成）

- 视频剧集目录下：`v/NNNNN.<ext>`（视频变体的分片与初始化分片，扩展名按代理“按内容命名”的规则）、`a/…`（音频轨）、
  `s<k>/NNNNN.vtt`（第 k 条 HLS 字幕轨）、`sub-NN.<ext>`（外挂字幕）、单文件为 `media.bin`。
- `video.json`：本地播放列表结构（由客户端重新生成的 HLS，只含代理会保留的标签；`EXT-X-KEY` 去掉，因为分片已是明文），
  每条地址换成本地文件名；字幕轨的名称 / 语言、外挂字幕的 `lang` / `format`；以及续传用的来源标识（见下）。
  读取前检查文件大小，上限为 4 MiB；解码时各轨道的分片合计不得超过下载上限（20000，含初始化分片与字幕分片）。
  超限视为清单损坏，续传时从头下载，离线打开时按 `E_FILES_MISSING` 处理。
- 不保存密钥、播放列表原文与任何上游地址以外的会话信息；上游地址只在 `video.json` 的来源标识中以哈希出现。

**续传**

- HLS 按分片续传。来源标识**不用完整的分片地址**（很多站点的分片地址带有每次都变的签名参数）：用所选流的序号与 `quality`、
  变体的 `BANDWIDTH` / `RESOLUTION`、`EXT-X-MEDIA-SEQUENCE`、分片数，以及每个分片（含 `EXT-X-MAP` 初始化分片、`EXT-X-BYTERANGE`）的
  `EXTINF` 时长与**去掉查询串和片段后的地址**（基于播放列表的最终地址解析为绝对地址后，只取协议、主机、端口与路径）。继续时重新调用 `content()` 并取播放列表，
  标识一致才跳过已写完的分片，否则丢弃该剧集已下载的文件从头下载（与 §4.5 一致）。站点把签名放在路径里时标识每次都不同，
  续传退化为从头下载——宁可重下，也不把两个版本的分片拼在一起。仍可能漏判的情形（站点原地替换内容且路径、时长都不变）作为已知限制写进文档。
- 单文件按字节区间续传：记录已写入的长度与上游的 `Content-Length`、`ETag` / `Last-Modified`（有的话）。
  **只有在有校验值时才续传**：续传请求带 `Range` 与 `If-Range`（强 `ETag` 优先，否则 `Last-Modified`；弱 `ETag` 视为没有校验值），
  上游返回 206 且 `Content-Range` 的起点与总长度都与记录一致才接在后面写；返回 200、长度或校验值变了，则从头下载。
  从头下载时重新发出完整请求，按源配额限速，并在元数据时限内识别内容及读取可能的播放列表。
  上游没有任何校验值时不发区间请求，直接从头下载，避免把新版本的后半段接到旧版本的前半段上。

**离线回放**

- 播放页打开已下载的剧集时，不调用 `content()`，而是建立一个**本地来源**的代理会话：代理按会话编号返回本地文件，
  播放器看到的仍是 `http://127.0.0.1:<port>/<token>/…`（`protocol_whitelist` 保持 `http,tcp`，播放器不接触文件路径）。
  本地会话照常做容器识别、按编号查找（只认 `video.json` 中登记的文件），支持 `Range` / `HEAD`；不发任何上游请求。
- 外挂字幕从本地文件读取并解析（与在线时相同的解析器与 4 MB 上限）；HLS 字幕轨由本地会话登记（同样不交给播放器），字幕层经本地会话取本地播放列表与分片，字幕菜单与显示与在线时一致。
- 清晰度菜单只列已下载的那一个；进度、换集、自动下一集照常（下一集没有下载且在线时按在线方式打开）。
- 文件缺失 / 识别失败时与 §4.5 相同：标为未下载（`E_FILES_MISSING`）并在在线时回退到网络。

**后台下载**（#74，漫画 / 小说 / 视频共用同一队列）

- **Android**：队列中有任务时启动前台服务（`foregroundServiceType="dataSync"`），常驻通知显示总进度与「暂停全部」；
  Android 13+ 首次下载时请求通知权限，拒绝时仍可下载（只是没有通知）。队列清空或全部暂停时停止服务。
  Android 15 起 `dataSync` 前台服务每天累计限 6 小时，超时被系统停止后队列暂停，回到前台继续。
  下载仍在 Dart 中执行（同一个 isolate 与网络层），服务只负责让进程保持在前台优先级。
- **iOS**：系统不允许任意时长的后台执行，后台 `URLSession` 又无法经过本项目的网络层（白名单、每源 Cookie、解密），因此只做
  “进入后台后用尽系统给的宽限时间”（`beginBackgroundTask`，通常约 30 s），到期前把进行中的任务记为 `queued` 并暂停，回到前台继续；
  文档与下载页说明这一限制。是否另用 `BGProcessingTask` 在充电 / 空闲时继续，留待实现时评估。
- **实现（2026-11）：不引入第三方插件**，用本项目自己的 `MethodChannel`（`io.github.tsumugi/background_download`）：
  Android 为 `DownloadService`（前台服务，系统通知 API，不依赖 androidx）与 `MainActivity` 中的通道，iOS 为 `AppDelegate` 中的
  `beginBackgroundTask`。需要的只是“启动 / 更新 / 停止一个前台服务”和“申请宽限时间”，几十行原生代码即可；现有插件
  （如 `flutter_foreground_task`、`flutter_background_service`）都另起 isolate 或后台引擎来执行任务，而这里的下载必须留在主 isolate
  （共用网络层、会话与数据库），用不上它们的主要功能，反而多一层原生依赖与许可证审查。Windows 不需要（桌面应用不会被挂起）。
  - Dart 一侧（`BackgroundDownloadController`）订阅 `download_units`：有 `queued` / `running` 时（每秒至多一次）更新通知，
    文字为“正在下载 n 项，剩余 m 项”，进度为下载中的 unit 已完成文件数之和 / 总数之和；第一次显示前请求通知权限。
  - 「暂停全部」→ 全部未完成的 unit 记为 `paused`。时限到或宽限时间将尽 → `DownloadManager.suspend()`：进行中的任务记为 `queued`
    （视频分片请求立即中止，漫画 / 小说的当前请求结束后丢弃结果），不开始新任务；回到前台 `resumeQueue()`。
    iOS 的宽限时间按 `backgroundTimeRemaining`（刚进入后台时可能仍为“无限”，按 25 s 计）提前 5 s 挂起。
    系统的到期回调先让 Dart 挂起队列，收到回复时在主线程尝试结束该任务，并安排约 1 s 后在主线程尝试结束该任务作为兜底。
    回到前台时把没有任务在跑的 `running` 改回 `queued`（进程在挂起写完前被冻结时的兜底）。
  - 从后台启动前台服务会被 Android 12+ 拒绝：服务只在应用在前台、队列开始有任务时启动，之后在后台只更新通知。
    启动失败、进入前台失败（`startForeground` 被拒）或时限已到时，本次进程内不再尝试，进入后台时与 iOS 一样挂起队列。
    Flutter 引擎销毁（界面被销毁、从最近任务划掉，`stopWithTask`）时停止服务，下载也随之停止。
  - 未做：`BGProcessingTask`（iOS 在充电 / 空闲时继续）——它在系统选定的时机冷启动或唤醒应用，下载需要的源实例、会话与数据库都要在没有界面的情况下
    重建，且同样有时限；收益不确定，留待需要时再评估。

**安全**

- 落盘的是解密后的第三方内容明文，只在应用私有目录；删除剧集 / 条目 / 源的下载时删除文件。崩溃留下的临时文件（`*.part`）在启动时清理。
- 回放仍经代理，播放器侧的深度防御（§6.4.3）不变；本地会话不能被用来读取下载目录之外的文件（只按编号查表，不接受路径）。

### 4.6 WebDAV 同步（M6，`shared/sync/`）

- **服务器配置**：地址、用户名、密码，以及远端目录（默认 `Tsumugi/`）。密码存系统安全存储
  （[`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage)，BSD-3：Android Keystore、iOS Keychain、
  Windows DPAPI），**不写入数据库或应用自己的任何文件**（Windows 上由插件写 DPAPI 加密的文件）。只允许 `https`（回环地址例外，用于测试）。
  WebDAV 客户端用 dio 自行实现所需的 `PROPFIND` / `MKCOL` / `GET` / `PUT`，不引入额外依赖。
- **数据文件**：远端一个 `sync-v1.json`（gzip 压缩，解压后不超过 20 MiB）。内容是按记录的集合：书架条目、条目进度、unit 进度、
  已安装源、仓库订阅；每条记录带 `modifiedAt`（UTC 毫秒）与写入设备的 `deviceId`，删除以墓碑记录（`deleted: true`）表示。
  文件头有 `syncVersion`，高于客户端支持的版本时拒绝同步并提示更新客户端。
- **本地改动记录**：新增 `sync_state`（本机 `deviceId`、上次同步时间与远端 ETag）与 `sync_tombstones`（被删除记录的表、主键、
  删除时间）；参与同步的表新增 `modifiedAt` 列（与业务上的 `updatedAt` 区分：例如书架的分类、排序变化也要更新 `modifiedAt`）。
- **合并**：按记录主键逐条比较，`modifiedAt` 大者胜；相同时按 `deviceId` 字典序决定（确定性，两台设备得到同一结果）。
  墓碑同样参与比较；unit 进度的已读标记与位置作为同一记录整体比较。
  - **远端没有的本地记录**：若该记录的 `modifiedAt` 不晚于本机上次**成功**同步的时间，说明它上次已上传、之后被别的设备删除
    （墓碑可能已清理），按删除处理；晚于上次同步时间的（本机之后新建或修改的）保留并上传。从未同步过的设备，本地记录全部保留。
    因此墓碑只是加速与保留删除时间的手段，保留 90 天后清理不会让长期离线设备把已删除的记录“复活”。服务器不支持条件写入时除外，见下。
  - “上次成功同步时间”只在 `PUT` 成功（或远端未变、无需写入）后更新；更换服务器地址或远端目录时清空，按从未同步处理。
  - **远端整个文件不存在**（被删除、换了目录）时也按从未同步处理，本地记录全部保留并重新上传，不会因为文件丢失而清空本地；
    远端文件中缺少某个集合时，该集合同样按从未同步处理。
- **写入**：先 `GET`（带上次 ETag，未变则跳过下载）→ 合并 → 写本地 → `PUT`：远端已有文件时带 `If-Match: <ETag>`，
  远端还没有文件（首次同步）时带 `If-None-Match: *`，避免两台设备同时首次同步时互相覆盖。收到 412 说明期间有别的设备写入，
  重新下载（不带 `If-None-Match`：首轮可能已把远端新版本写回本地，缓存快照已过时）、合并、再写，最多 3 次。服务器不返回（强）ETag 或不支持条件请求时退化为“读—合并—写”，并在设置中提示“服务器不支持并发保护”。
- **源的同步需要用户确认**：合并结果中**本机没有的源**或**清单有变化的源**，不直接安装，而是列出（名称、来源、将访问的主机，
  主机变化同 §4.4 高亮）等用户确认；未确认的保留在“待安装”列表里。理由：远端文件可能被他人修改，清单安装必须和本地导入一样经过预览。
  已有源的启用状态、排序与设置直接合并（设置写入前照常经 `sanitizeSettingValues` 过滤）。
- **触发**：手动「立即同步」；启用后在应用启动、回到前台、以及本地有改动后 2 min 内自动同步；同时只有一个同步在进行。
  失败只在设置页显示最近一次的错误，不打断阅读。
- **不同步的数据**：见 §4.3 的表。远端文件是明文 JSON（压缩），存放在用户自己的服务器上；设置页说明这一点。

**实现细节（M6 实现时补充）**

- **`modifiedAt` 由 SQLite 触发器维护**（`core/storage/sync_triggers.drift`），不在各仓库方法里手写：参与同步的表
  （`library_entries`、`item_progress_entries`、`unit_progress_entries`、`installed_sources`，以及 `source_repositories`）插入后、
  或参与同步的列变化后，把 `modified_at` 置为当前 UTC 毫秒；删除后在 `sync_tombstones` 记一条墓碑（仅在已配置服务器时记录，
  未启用同步的用户不会积累墓碑），重新插入同一主键时删除其墓碑。这样以后新增的写入路径也自动被跟踪。
  只改不参与同步的列不算改动：例如书架的 `updatedAt`（详情页每次刷新元数据都会写）、已安装源的冗余索引列与 `updatedAt`。
  同步把合并结果写回本地时置 `sync_state.applying = 1`（与写入在同一事务中），触发器据此不改 `modified_at`、不记墓碑。
- **记录格式**：`{"syncVersion": 1, "collections": {"library": [...], "itemProgress": [...], "unitProgress": [...],
  "sources": [...], "repositories": [...]}}`，每条 `{"key": [主键…], "modifiedAt": 毫秒, "deviceId": "…", "deleted": false, "data": {…}}`
  （墓碑没有 `data`）。不认识的集合与记录顶层的未知字段原样保留并写回；`data` 内的未知字段同样保留：本机胜出时按本机的列重建 `data`，再并入远端 `data` 中本客户端不认识的键（认识的键以本机为准，#79）；JSON 嵌套超过 64 层的文件按格式错误拒绝；`data` 不合法的记录不应用到本地，但仍保留在远端文件中。
  已安装源的 `data` 为 `manifest`（清单原文）、`enabled`、`sortOrder`、`settings`、`originKind`、`originUrl`（以及 m6-repo 的所属仓库地址）。
- **本地记录的 `deviceId` 不单独存列**：本地行与远端记录 `modifiedAt` 相同且内容相同，视为同一条（沿用远端的 `deviceId`）；
  内容不同则本地是本机写入的，`deviceId` 取本机。合并结果中本机胜出的记录写本机 `deviceId`。
- **“上次成功同步时间”取本地快照时刻减 1 ms**：快照在读本地数据的事务中取 SQLite 时钟 `T`，`PUT` 成功后记为 `T - 1`；
  这样快照之后（哪怕同一毫秒）的本地改动都晚于它，不会在下次同步被误判为“已上传后被删除”。
- **源的取舍**：本机已有、清单相同的源，远端胜出时直接合并启用状态、排序与设置（设置经 `sanitizeSettingValues` 按本机清单过滤）；
  来源（`originKind` / `originUrl`）不直接合并，也不参与“内容是否相同”的比较。远端胜出且本机没有或清单不同时进入“待安装”：
  本机行（若有）只合并启用 / 排序 / 设置，保持原 `modifiedAt`，下次同步远端仍胜出，结果稳定。用户在设置页逐个预览确认安装
  （`SourceRegistry.prepareImport`；安装后的来源一律记为本地来源“WebDAV 同步”——同步文件里的来源是远端声称的、未经验证，预览中标为“未验证”，不据此把源记为来自某个仓库），装好后把远端的启用 / 排序 / 设置与 `modifiedAt` 写入本机行。
  “待安装”列表存于 `sync_state.pending_sources_json`，合并后按结果重算；用户“忽略”的项在该记录的 `modifiedAt` 变化前不再出现。
- **仓库订阅**：记录主键为规范化后的 `index.json` 地址，`data` 只有 `addedAt`。名称与索引不同步，检查更新时刷新它们也不算改动；同步来的新订阅先以地址作名称、索引为空，等本机下次检查更新时取得（取索引照常经 `RepositoryHttpClient` 的全部限制）。地址必须通过 `normalizeRepositoryUrl` 且与规范化结果相同，否则该记录不应用。同步来的订阅只会让本机去取该仓库的索引并提示可更新，安装与更新仍须用户预览确认。退订同样同步；已装的源保留（显示“仓库已移除”）。
- **清单按版本取高者**：同一个源两边都有时，整条记录按 `modifiedAt` 决定启用 / 排序 / 设置，但清单取版本较高的一方（`RowRecords.newerManifest`）。否则还没更新的设备改一下启用状态，就会用旧清单覆盖远端，其他设备得到一个无法安装的“降级”。
- **时钟与篡改**：远端记录的 `modifiedAt` 比本机时钟晚 1 天以上时按“现在”处理，避免一条未来时间的记录或墓碑永远压过本机的修改。
- **服务器不支持条件写入时**（远端文件没有 ETag，或只有弱 ETag `W/…`）：“远端没有且不晚于上次同步时间的本地记录按删除处理”这条规则不生效，删除只靠墓碑传播——没有并发保护时，远端可能被别的设备的无条件写入覆盖，不能把“远端没有”当成“已被删除”。代价是删除只能靠墓碑传播，因此这种情况下墓碑不过期（本地与远端都保留）；服务器恢复返回 ETag 后照常按 90 天清理（#77）。没有采用 PROPFIND 的 getlastmodified 做弱校验：它不提供原子的条件写入，解决不了并发覆盖。
- **密码只用于同一服务器**：配置时密码留空表示沿用已保存的密码，但只限协议、主机、端口与用户名都没变；否则必须重新填写，并先删除旧密码再保存新配置（`sameCredentialScope`）。
- **远端快照缓存**：`sync_remote_snapshots` 单独保存上次远端文件的压缩字节与 ETag，状态查询无需跨 isolate 复制 BLOB，更新状态也无需重写快照。
  `sync_state` 保留 ETag，两个表中的 ETag 一致时才发条件 `GET`。`GET` 返回 304 且本地无改动时，跳过解码、合并和上传，
  沿用待安装列表和墓碑，以检查本地改动前的 SQLite 时钟减 1 ms 记录成功。若本地有改动，用缓存快照继续合并。
- **后台计算**：同步文档的解压、JSON 解码、合并、编码与压缩在后台 isolate 执行。本地数据的读取与合并结果的写回仍在同一数据库事务中。
- **代码结构**：`shared/sync/` 下 `webdav_client.dart`（地址校验与四个方法）、`sync_document.dart`（文件格式、gzip 限长解压）、
  `sync_merge.dart`（纯函数合并，单元测试覆盖合并规则）、`sync_records.dart` / `sync_store.dart`（表与记录的转换、在一个事务中
  读快照—合并—写回）、`sync_service.dart`（下载—合并—上传、412 重试、待安装源的预览与安装）、`sync_scheduler.dart`（自动触发）、
  `credential_store.dart`（`flutter_secure_storage`）；界面在 `features/settings/sync/`。mock 服务器的 `/dav/` 是测试用的最小 WebDAV。
- **客户端**：独立的 dio 实例，无 Cookie、固定 UA、不跟随重定向（3xx 视为错误，凭据不会被带到别的地址）、每个请求（含读完响应体）总时长 60 s，超时取消；不接受传输压缩（`Accept-Encoding: identity`，避免代理改写 ETag）；上传带 `Content-Length`；错误响应体最多读 64 KiB；
  只支持 Basic 认证（经 HTTPS）。地址中不允许带用户名 / 密码。下载的文件压缩后、解压后都不超过 20 MiB，单个源清单不超过 4 MiB。

### 4.7 界面结构：导航与信息架构（2026-12，设计）

> 状态：方向已定（2026-12-11，用户选定“方案 A：书架 + 源”），第 1–4 步已实现（外壳、「我的」与搜索入口；源启动台与源管理；宽屏内容区；书架与搜索的内容）。只定结构；导航控件的具体形态、颜色、字体与交互按平台见 §4.8（§4.7 中的「底部 NavigationBar」「侧栏」等指导航位置，具体控件以 §4.8 为准）。
> 本节取代 2026-12-07 方案（PR #116，已关闭）中“源管理移入设置页”的设想，以及 §5.1 中「发现」作为独立标签页的安排。

**起因**：此前几轮界面改造只换视觉，导航与跳转没变，用户的评价是“都差不多”。按代码梳理，结构上的问题是：

1. 「发现」和「源」都是源列表，点源都进入 `/source/:sourceId`；区别只是发现页过滤掉仅支持搜索的源、按最近打开排序。
2. 源应用（§5.1.2）让每个源成为一个有首页、排行、分类的“小 App”，但它在结构里只是列表后面的一层全屏页面，常逛的源每次都要“标签 → 列表 → 源”；
   全屏后又自带底栏 / 侧栏，与外壳的导航是两套。
3. 书架、历史、下载是书架页里三个平行标签，描述的却是同一批作品的不同状态；“继续上次读的”要切到历史标签找。
4. 搜索是一个标签，要先切过去才能搜，且不包含书架中已有的作品。
5. 宽屏与手机只差“底栏换侧栏”（单一断点 640），桌面的横向空间没有用来减少跳转。

**取舍**（三种结构，线框与比较在设计讨论中给用户看过）

| 方案 | 结论 |
|---|---|
| A. 书架 + 源：两个“地方”加全局搜索；源以“应用”身份进入导航，桌面侧栏直接列出常用源 | **采用**。每个入口只做一件事，源应用有了自己的位置；只重排现有页面，不需要新的数据或请求 |
| B. 首页信息流：把各源应用首页的横幅、封面行拼成统一首页 | 不采用：启动时并发请求多个源，受每源 2 并发、`rateLimit` 与人机验证影响，首页慢且常半空；客户端替用户排序、推荐不同源的内容，违背源的中立性 |
| C. 按媒体类型分区：漫画 / 小说 / 视频各一个区，每区有自己的书架和源 | 不采用：同一结构重复多遍，跨类型查找要切区，只装一种源时其余区为空、导航须随已装源动态变化 |

**顶层结构**

```
书架 /library        继续（横排）+ 书架网格；类型筛选含「已下载」；顶部全局搜索入口
     /library/history 从「全部历史」进入的历史记录，与 /me/history 同一页（Windows 没有）
源   /sources        源启动台：可逛的已启用源（发现页并入）；右上「管理」
     /sources/manage 源管理（原「源」页）：导入、规则仓库、启用、排序、更新、源菜单
我的 /me             历史、下载、播放（视频）、WebDAV 同步、关于（原设置页并入）
     /me/history  /me/downloads  /me/video  /me/sync  /me/about
     /me/downloads/:sourceId/:itemId  某作品的下载（旧地址 /downloads/... 重定向过来）

外壳之外（根导航器）：
  搜索       /search?q=&type=      从任意搜索入口进入
  源应用     /source/:sourceId      （§5.1.1 / §5.1.2，路由不变）
  详情       /comic|novel|video/... （路由不变）
  阅读器 / 播放器                    （路由不变，始终全屏）
```

- 外壳为 `StatefulShellRoute` 的 3 个分支：书架、源、我的。旧路径保留一个版本的重定向：`/explore` → `/sources`，`/settings` → `/me`，
  `/settings/about|sync|video` → `/me/about|sync|video`；`/search` 路径不变，但改为根导航器上的页面。
- 「我的」页分两组：「记录」（历史、下载）与「设置」（播放、WebDAV 同步、关于）。原设置页的「已下载内容」总占用与「清空」移到下载页顶部。
  外观、阅读等新的设置项不在本节范围，视觉设计时再加。

**按宽度分三档**（取代单一的 640 断点；平台差异只在输入方式与系统约定）

| 宽度 | 外壳导航 | 源应用的标签 | 详情、搜索、源应用的位置 |
|---|---|---|---|
| < 600 | 底部 `NavigationBar`：书架 · 源 · 我的 | 底部 `NavigationBar` | 全屏压栈（不显示外壳导航） |
| 600–839 | `NavigationRail`（图标 + 文字），3 项 | 底部 `NavigationBar` | 全屏压栈 |
| ≥ 840 | 展开侧栏（见下） | 顶部 `TabBar` | 侧栏右侧的内容区（侧栏保留） |

iOS / iPadOS 不按上表分档，以 [`design/ios.md`](design/ios.md) §2、§3 为准：iPhone 为底部标签栏；iPad 横屏为宽 320 的侧边栏、竖屏为顶部标签栏，没有导航轨；下面的桌面侧栏也不适用（2026-12-24 用户决定）。

- **桌面侧栏**（≥ 840，宽 232 左右）：顶部搜索框（`Ctrl+K` 聚焦，回车进入 `/search`，`Esc` 清空并失焦）；书架、历史、下载；
  「源」分组列出启动台中最近打开的前 8 个源（顺序与启动台相同），分组标题右侧「管理」，末尾「全部源（N）…」进入 `/sources`；底部「设置」进入 `/me`。
  历史、下载在侧栏是独立项（指向 `/me/history`、`/me/downloads`），窄屏上它们在「我的」里。
  选中态按当前地址计算：`/source/:id` 选中该源（不在列表中时不选中任何项）；详情、搜索不选中任何项。
- **内容区承载外壳之外的页面**：源应用、详情、搜索仍是根导航器上的路由（保持现有路由与“同一源可开多个会话”的语义），
  宽屏时页面自身用同一个侧栏组件包一层，因此视觉上侧栏不消失；这些路由在宽屏下不做整页转场动画，只淡入内容区。
  在侧栏点书架 / 某个源 / 设置等用 `go` 跳转，离开当前页面栈；源应用再次进入时照常恢复上次的标签（§5.1.2），不恢复滚动位置。
- **阅读器 / 播放器**在任何宽度下都盖住整个窗口（不带侧栏）。返回回到进入前的页面。
- Windows：侧栏与内容区始终显示滚动条；鼠标右键等同于长按。

**各页**

- **书架**：去掉「书架 / 历史 / 下载」标签，一页从上到下为：搜索入口（窄屏，点了进入 `/search`）、「继续」、类型筛选、书架网格。
  - 「继续」：最近 10 条历史的横排卡片（封面、标题、进度描述、进度条），右侧「全部历史 ›」在收藏标签内推入 `/library/history`（Windows 切换到 `/me/history`）；没有历史时不显示。
    一部都没收藏但有历史时照常显示，「还没有收藏」的提示放在它下面，类型筛选不显示（2026-12-29 用户确认）。
    点卡片**直接进入阅读器 / 播放器**并定位到记录的进度（与历史页“继续”相同的打开路径）；长按 / 右键进入详情。
    视频的长按 / 右键没有「查看详情」（§5.2「视频详情与播放」）。
  - 类型筛选：「全部」+ 书架中出现的类型 +「已下载」（只列有已下载章节的条目）。
  - 排序、多选等书架功能不在本节范围（另开 issue）。
- **源启动台**（`/sources`，原发现页并入，`features/explore/` 的页面删除，`explore.json` 偏好与顺序规则保留，见 §5.1「发现页」）：
  - 顶部搜索入口（窄屏），类型筛选（规则同发现页），源图块（图标格，按最小宽度自适应，最近打开的在前、其余按注册表顺序，不另分「最近打开」组）；
    每块为源名称首字的占位图标、名称、类型，有新版本时类型后标「可更新」（「需登录」没有可靠的判断依据，暂不显示）。源清单中的 `icon` 本阶段不加载（会对源站发请求，另行评估）。
  - 只提供搜索、没有分类也没有可用 `app` 的源折叠在末尾一组「仅支持搜索」，点开后可进入该源（与现在从「源」页进入相同）。
  - 点图块进入 `/source/:sourceId`。右上「管理」进入 `/sources/manage`，按钮上显示可更新数。
  - 空状态：没有已启用的源时，说明并给出「导入源」与「浏览规则仓库」两个按钮（直接进入管理页的对应流程）。
- **源管理**（`/sources/manage`，原 `SourcesPage`）：每行只保留启用开关（停用的源名称变灰并标「已停用」）；点击整行打开操作（安卓为底部面板，iOS 为菜单）：打开（已启用时）、更新（有新版本时）、源设置、登录 / 打开网页、清除 Cookie 与登录状态、删除。
  拖动柄只在“排序模式”（顶栏「排序」进入、「完成」退出）显示，此时开关隐藏、点行无效。检查更新、全部更新仍在规则仓库页；导入、规则仓库的入口不变。
- **搜索**（`/search`）：
  - 入口：书架与源启动台顶部的搜索入口、桌面侧栏搜索框与 `Ctrl+K`、源应用 / 源主页内的「在此源中搜索」仍是源内搜索，不变。
  - 结果顺序：「书架中」分组（书架条目标题包含关键词，本地匹配，每项带「继续」）在最前；然后各源分组，每组为封面卡片（`SearchItemCard`）：
    窄屏横向一行、宽屏为一行网格；组标题右侧「全部 ›」进入该源的源内搜索（`/source/:sourceId?search=<关键词>`）继续翻页。
  - 每个源独立显示加载、错误（含「去验证」）与结果；没有结果的源折叠为末尾一行，点开查看。类型筛选与并发规则不变（§5.1）。
- **详情**：结构不变（§5.2），宽屏时在内容区左右两栏：左栏封面、信息、主按钮与操作，右栏章节 / 剧集多列；源名称可点，进入该源。
  iPad 不分左右两栏：封面与信息在上，章节 3 列在下，见 `design/ios.md` §5.24（2026-12-24 用户决定）。

**为音乐（M5）预留**：窄屏底栏上方、宽屏侧栏底部预留“正在播放”条的位置，任何页面都能回到播放器；不为音乐增加顶层项。

**实现拆分**（每步一个 PR；界面改造由 Claude 设计并实现；每步附 Windows 宽 / 窄截图与 widget 测试，涉及设备流程的步骤更新 `integration_test/`）

1. （已实现）外壳与「我的」：3 个分支、三档宽度、桌面侧栏（不含源列表，暂以「源」一项进入启动台）、`/me` 及其子页（历史、下载移入，设置项迁入）、
   书架去掉标签（「继续」为历史前 10 条的横排卡片，点卡片从进度继续、长按进详情）、搜索改为根路由并加入各处入口与 `Ctrl+K`、旧路径重定向。
   「源」标签暂用原发现页的列表，顶栏「管理」进入 `/sources/manage`（原「源」页，标题改为「源管理」）。
   测试：三档宽度的导航形态、侧栏选中与跳转、重定向、各入口跳转、「继续」卡片。
2. （已实现）源启动台与源管理：`/sources` 启动台（发现页并入、删除 `features/explore/` 的页面）、`/sources/manage`（单开关行、操作面板、排序模式）、桌面侧栏的源列表与选中态。
   侧栏抽为 `AppSidebar`（`lib/app/sidebar.dart`），第 3 步的内容区页面复用；在 `/sources/manage` 时侧栏选中「全部源」。
   测试：启动台顺序与筛选（沿用发现页测试）、仅支持搜索组、空状态按钮、排序模式、侧栏源列表（前 8 个、顺序、跳转）。
3. （已实现）宽屏内容区：源应用、详情、搜索在 ≥ 840 时带侧栏、无整页转场；源应用宽屏标签改为顶部 `TabBar`；详情宽屏两栏。
   实现为 `FramedPage`（`lib/app/framed_page.dart`）：仍是根导航器上的路由，宽屏时页面内套 `AppSidebar`、只淡入；`Ctrl+K` 聚焦该页侧栏的搜索框。
   侧栏点源：外壳内压栈，外壳之外用 `go`；在搜索页再搜索时替换当前搜索页。详情两栏按内容区宽度（≥ 720，即带侧栏时窗口约 ≥ 960）切换，
   章节为多列网格；源名称可点等详情内容的改动不在此步。原 640 断点删除：源主页分类侧列、筛选展开、封面网格改为按 `WindowClass`（≥ 600）。
   测试：≥ 840 时这些页面可见侧栏且侧栏跳转正确，600–839 与 < 600 时全屏；宽屏 `Ctrl+K`；详情两栏与回到单栏。
4. （已实现）书架与搜索的内容：「已下载」筛选；搜索「书架中」分组、封面卡片分组、无结果折叠。
   书架类型筛选只列书架中出现的类型，「已下载」与类型筛选互斥。「书架中」按当前搜索类型匹配；点条目进入详情，有进度时「继续」从进度打开。
   源分组：窄屏横向滚动一行，其他宽度只显示一行放得下的卡片；只在有结果时显示「全部 ›」；全局搜索不再分页（「加载更多」去掉，出错时仍可重试），
   继续翻页经「全部 ›」进入源内搜索。没有结果的源折叠为末尾「N 个源没有结果」。搜索入口提示改为「搜索书架和所有源」。

完成后再进入视觉设计（颜色、字体、封面与组件样式），不与以上结构 PR 混在一起；视觉设计见 §4.8。

### 4.8 视觉与交互设计：各平台遵循自己的规范（2026-12，设计）

> 状态：设计已定（2026-12-14 用户确认画布示意图），尚未实现。目标由用户确定：Windows 按 Fluent 2、iOS 按 Apple Human Interface Guidelines（HIG）、Android 按 Material 3 Expressive，
> 不只是外观，还包括控件、导航与布局、交互与手势、系统集成（#168、#169、#170）。不改 §4.7 的信息架构与路由。
> 此前的「方向 D：三端统一」（#161–#167 已合并的第 1–6 步）是一次尝试，本节取代它；其中与平台无关的部分保留（见「沿用方向 D 的部分」）。

**取舍**（四轮，均在设计讨论中给用户看过）

| 方向 | 结论 |
|---|---|
| 第一轮：藍染与纸 / 夜幕影院 / 青瓷柔和（同一线框换三套配色与圆角） | 不采用：差别只在颜色 |
| 第二轮：内容统一、控件原生（#149–#159） | 撤销（#160）。问题见下「上一轮的教训」，不是方向错，是做法错 |
| 第三轮：方向 D，三端统一、不用原生控件（#161–#167） | 用户的尝试，最终不采用；已实现的与平台无关的部分保留 |
| 第四轮：各平台遵循自己的规范 | **采用**（本节） |

**上一轮的教训**（#149–#159 实机走查后撤销的原因，本节的做法据此制定）

1. 方向在中途反复（先原生，又部分改回统一），两种做法混在同一批页面里，哪个平台都不像。→ 本节一次定清三个平台各自的做法，不再混用；平台之间只共享 §4.7 的结构与内容。
2. 设计图画了实现不了或没去实现的效果（iOS 液态玻璃在预览图里有，代码里没有）。→ 设计图只画已经确认技术路径的东西；原生效果先做小样（spike）验证，再进设计图。
3. 只看测试截图就合并，真实窗口与真机没看；为赶合并把视觉细节放在最后。→ 每步在真实窗口 / 真机（或 CI 模拟器）上逐页看浅色、深色与各宽度，并与该平台的系统自带应用对照截图后才开 PR（见「验收」）。
4. 细节不统一（侧栏写「设置」进去是「我的」、缩进不齐、选中项像被禁用）。→ 每步附逐页检查清单。

**共同原则**

- **规范为准**：每个平台的控件、导航、页面结构、转场、滚动、图标、字体、配色体系都按该平台的规范与系统自带应用的做法；规范没有规定的，参照该平台的系统应用（见「对照应用」）。
- **命名**：顶层的「书架」在界面上改称「收藏」（2026-12-13 用户决定：内容包括视频与音乐，「书架」不贴切）。路由 `/library` 与代码标识符不变；
  「加入书架 / 移出书架」改为「收藏 / 取消收藏」，搜索的「书架中」分组改为「收藏中」，搜索提示改为「搜索收藏和所有源」。图标用各平台的书签图标（Android 用单个书签 `bookmark`、SF Symbols `bookmark`、Fluent `Bookmark`，选中时填充），不用星形（易与评分混淆）或爱心（表示喜欢）。§4.7 及更早的文字保留原称呼，以本条为准。
- **三端共享的**：§4.7 的信息架构（收藏 · 源 · 我的）与路由、页面上有哪些内容与操作、内容组件的信息（封面、标题、进度、源名称）、骨架占位的位置与尺寸。
- **按平台实现的**：外壳导航、页面框架（标题栏 / 应用栏 / 导航栏）、全部控件与弹出层、转场、滚动物理、图标、配色与字体、手势与快捷键、系统集成。
- **只认真原生或官方实现**：Android 用 Flutter 官方的 Material 库；iOS 用 Flutter 官方的 Cupertino 库，液态玻璃等 Flutter 画不出的系统材质用真正的 UIKit / SwiftUI 视图；
  Windows 用 `fluent_ui`（Fluent 2 的 Flutter 实现，没有官方库）。不用“模仿某平台的第三方皮肤”。系统集成（通知、分享、小组件、媒体控制）调用平台原生接口。
- **Flutter 的边界**：Tsumugi 的界面由 Flutter 绘制，除少数用原生视图嵌入的控件外，像素不是系统画的。目标是外观、尺寸、动效与交互都符合规范，用户看不出差别；做不到的写进「已知差距」，不假装做到。

**对照应用**（验收时并排截图对比）

| 平台 | 对照 |
|---|---|
| Android | Google 文件、Google Play 图书、系统设置（Android 16 起的 Material 3 Expressive 版本） |
| Windows | Windows 11 设置、Microsoft Store、媒体播放器 |
| iOS | 图书（Apple Books）、设置、音乐（iOS 26） |

#### 4.8.1 Android：Material 3 Expressive

> 完整规格（令牌、组件状态、断点、逐页规格、交互、动效、无障碍、验收）见 [`docs/design/android.md`](design/android.md)；本节保留选型与决定，两者冲突时以该文档为准。画板、规范与该文档之间的取舍按其 §0 的顺序。

- **库**：Flutter 官方 [`material_ui`](https://pub.dev/packages/material_ui)（flutter.dev，BSD-3-Clause；Flutter 3.47 起 Material 从框架拆出为此包，旧的 `package:flutter/material.dart` 已标记弃用），
  开启其 Material 3 Expressive 变体（`StyleVariant`）。截至 1.13.0 已有：Expressive 按钮（Filled / Tonal / Outlined / Elevated / Icon）、形状库与形状变形、Expressive 弹簧动效。
- **官方尚未提供的 Expressive 组件**：优先用第三方包 [`material_3_expressive`](https://pub.dev/packages/material_3_expressive)，不自己重写（2026-12-24 用户决定，取代原先「不引入社区 Expressive 包」的决定）。
  - 理由：组件覆盖全；支持 Windows / Android / iOS；读取现有的 `ColorScheme`，不用更换 `MaterialApp` 或主题；许可证为 MIT，内含的 AOSP（Apache-2.0）与 Flutter（BSD-3-Clause）代码都与 GPL-3.0 兼容。
  - 风险：主要由一人维护，仓库 2026-07 才建立，小版本里有过破坏性改动。所以锁定精确版本 1.2.5，升级时重跑截图与动画测试；
    只在控件层 `lib/shared/ui/adaptive/` 引用，页面不得直接 import（有测试检查）。官方 `material_ui` 提供同样的组件后再替换。
  - 包的默认值不能当规范，参数一律按 `docs/design/android.md` 传入。包不识别系统的「移除动画」，不确定的进度会读成「0%」，这两点由控件层处理。
  - 哪些控件用包、哪些仍自行实现及原因，见 `docs/design/android.md` §4.6。
- **配色**：Material 3 色彩体系（`ColorScheme`，色调调色板 + surface container 层级）。Android 12+ 默认「使用壁纸颜色」（动态取色），可关闭并从预设种子色中选；深浅色跟随系统。
- **字体**：系统字体（Roboto / 系统中文黑体），字号用 Material 3 Expressive 字阶（display / headline / title / body / label，含 emphasized 变体）。
- **图标**：`material_ui` 自带的 Material Icons 圆角（rounded）变体，选中项填充；不引入第三方 Material Symbols 包（2026-12-14 决定）。
- **导航与布局**（按窗口宽度，Material 的窗口尺寸类）：
  - < 600：底部导航栏（Expressive 短导航栏），3 项；页面顶部为应用栏：收藏、源、我的三个顶层页用顶部搜索栏或大标题；二级页（外观、历史、详情等）用小号顶部应用栏，返回按钮右边是页面标题。
  - 600–839：导航轨（收起态，图标 + 文字），可临时展开并盖在页面上。
  - ≥ 840：展开的导航轨（含 §4.7 侧栏的内容：搜索、历史、下载、常用源），可收起；详情等页面用「列表-详情」自适应布局。
  - 源应用的标签：窄屏底部导航栏，宽屏顶部主标签栏。
- **控件**：开关、滑块、连接式按钮组（Expressive 起替代已弃用的分段按钮）、选择框、单选、输入框（填充式）、对话框、底部动作条（bottom sheet）、菜单、提示条（snackbar）、筛选芯片（filter chip）、搜索栏 / 搜索视图、悬浮操作按钮（需要时）全部用 Material 3（Expressive）组件，带水波纹与状态层。
- **转场与动效**：页面之间用 Material 的共享轴（shared axis）/ 淡出淡入（fade through）转场，Expressive 弹簧动效；
  系统返回手势用**预测性返回**动画（返回时可看到上一页）。
- **滚动**：Android 拉伸式越界效果（stretch overscroll）。
- **交互**：长按条目弹出菜单（底部动作条或锚定菜单）；列表可下拉刷新（源列表、源主页）；触感反馈按系统设置。（收藏的多选、排序仍不在本节范围，见 §4.7。）
- **加载**：内容区沿用骨架占位（与成品同尺寸）；刷新、按钮与短操作用 Expressive 加载指示器（形状变形）。
- **系统集成**：系统分享面板与 Direct Share；下载进度通知；视频 / 音乐媒体通知与锁屏控制（§6.4.8）；视频画中画；应用快捷方式（长按图标：继续阅读、搜索）；
  桌面小部件「继续」（Jetpack Glance，原生 Kotlin，后期）；主题图标（单色图标）。

- **关键尺寸**（取自画布第四轮 Android 画板，单位 dp，390 宽手机；颜色写 ColorScheme 角色）：
  - 布局：左右边距 16。收藏页顶部不放大标题，直接是搜索栏：高 56、圆角 28、surfaceContainerHigh，占位「搜索收藏和所有源」。普通页顶栏高 64，标题 22 Regular。
  - 文字：页面级区块标题（「继续」）22 Medium；内容区块标题（各源分组、「本周热门」）16 Medium；设置与搜索的分组小标题 14 Medium、primary；「全部 / 更多」链接 14 Medium、primary。
  - 「继续」卡片：宽 190、圆角 16、surfaceContainer、内边距 10；封面 48×64、圆角 10；进度条高 4。
  - 筛选：FilterChip 高 32、圆角 8；「全部」在首位且默认选中。
  - 封面：网格 3 列，行距 14、列距 10；横排时每格 104×139。圆角 12、无描边；标题 13 Medium，最多两行。
  - 卡片行（「收藏中」）：圆角 16、surfaceContainer；行内按钮为 tonal，高 40、全圆角。
  - 信息卡片（需要验证、有更新、同步状态）：圆角 16、内边距 16、secondaryContainer（出错时为 errorContainer）；需要验证时主按钮「打开验证页」为 filled，「重试」为 outlined，高 40。
  - 设置：一组卡片首尾圆角 20、相接处圆角 4；多数行的内边距为上下 14、左右 16，外观页为 16。主题用连接式按钮组（浅色 / 深色 / 跟随系统），高 40、间距 2，选中项变为全圆角并用 primary 填充。预设颜色为 44×44、圆角 14 的色块。
  - 源应用：顶栏的源图标 32×32、圆角 10、secondaryContainer；横幅高 180、圆角 28；排行行高 64，前三名序号用 primary。宽屏时横幅高 220。所有宽度下各分区都占满整行、上下排；与其他内容分区同页时，网格分区与排行都改为可横向滑动的一行封面卡片，排行在标题前显示名次（见 `docs/design/android.md` §5.7）。
  - 导航栏：高 64（Expressive 短导航栏），选中指示器 56×32。播放页剧集 4 列，每格高 44、圆角 12；线路用按钮组，高 40。

#### 4.8.2 Windows：Fluent 2（WinUI 风格）

> 完整规格（令牌、组件状态、断点、逐页规格、交互、动效、无障碍、验收）见 [`docs/design/windows.md`](design/windows.md)；本节保留选型与决定，两者冲突时以该文档为准。画布画板是示意图，数值只作参照。

- **库**：[`fluent_ui`](https://pub.dev/packages/fluent_ui) 4.18.1（BSD-3-Clause），按 WinUI 3 的控件与度量实现；Windows 上整个应用用 `FluentApp` / `FluentTheme`，不混用 Material 控件。
  通过 `dependency_overrides` 使用 `third_party/fluent_ui` 的本地补丁版，见 [TSUMUGI_PATCHES.md](../third_party/fluent_ui/TSUMUGI_PATCHES.md)。
  图标用 Segoe Fluent Icons（`fluent_ui` 自带的 `WindowsIcons`；同包的 `FluentIcons` 是 Fabric MDL2 Assets，不用），缺的用微软官方 [`fluentui_system_icons`](https://pub.dev/packages/fluentui_system_icons)（MIT）。
- **配色**：Fluent 2 的中性色层级（窗口底、Layer、Card、描边、Subtle 填充）与系统强调色（一律跟随 Windows 强调色，不提供应用内选色，与 Windows 自带应用一致）；深浅色跟随系统；高对比度用系统高对比度主题。
- **字体**：Segoe UI Variable + 微软雅黑 UI，字阶用 Fluent 2 的 Caption / Body / Body Strong / Subtitle / Title / Display。
- **窗口材质与标题栏**（2026-12-13 用户决定改用 Mica，取代「第一阶段保留系统标题栏、不用 Mica」）：窗口底、标题栏与导航窗格用 Mica（随桌面壁纸淡淡着色），
  内容区为半透明的 Layer，卡片在其上；弹出菜单、`Flyout` 用 Acrylic。标题栏延伸到窗口内容（`ExtendsContentIntoTitleBar` 的做法），最小化 / 最大化 / 关闭按钮由应用画（2027-01-01 用户决定照 WinUI Gallery 与标题栏同高，取代「保留系统按钮」），保留系统的贴靠布局，播放页的返回按钮放进标题栏。
  实现（2026-12-15 小样实机通过）：不用第三方窗口插件，在 `windows/runner/window_chrome.*` 里直接调用 DWM——Windows build ≥ 22621 设 `DWMSBT_MAINWINDOW` 并延伸边框，处理 `WM_NCCALCSIZE` / `WM_NCHITTEST`（Flutter 子窗口在标题栏空白处和窗口按钮处返回 `HTTRANSPARENT`；父窗口对按钮返回 `HTMINBUTTON` / `HTMAXBUTTON` / `HTCLOSE`，把悬停、按下与最大化状态发给 Dart 侧绘制）。系统自己画的按钮高度改不了，所以去掉 `WS_SYSMENU` 让它们不显示，系统菜单改由应用弹出；
  Dart 侧经 `tsumugi/window` 通道登记标题栏高度（有全局搜索框时 48，否则 32）与可点击区域，标题栏一行始终透明以露出 Mica。关闭透明效果或省电时由 DWM 把 Mica 渲染为纯色。更早的版本（含 22000 与 Windows 10）保留系统标题栏、返回按钮放在页面内。
  选型时调研过的插件（`window_manager`、`flutter_acrylic`、`snap_layouts`、`caption_core`、`window_frame`、`bitsdojo_window` 等）都会接管整个窗口，支持贴靠布局的组合需叠加多个插件或要求 Flutter 3.50，故不采用（2026-12-15 用户确认）。
  旧版系统和无窗口装饰的截图中，窗口底与窗格统一使用浅色 #F3F3F3 / 深色 #202020，内容区用 Layer 合成后的实色，保留左上圆角和描边。
- **导航与布局**：`NavigationView`：
  - ≥ 1008：左侧展开窗格，可用标题栏的导航切换按钮收成图标窄条（搜索框在标题栏；收藏、历史、下载、「源」分组与常用源、底部「设置」）；
  - 641–1007：收起为图标窄条（Compact）；≤ 640：最少模式（汉堡按钮）。
  - 每页顶部为页面标题（Title 字阶）+ 右侧 `CommandBar`（页面操作）；设置类页面用 Windows 11 设置的「卡片行」样式（`Expander` / 设置卡）。
  - 源应用的标签用 `TabView` 风格的顶部选择栏（Pivot / SelectorBar）；首页各分区占满内容宽、上下排，封面行与排行卡片横向滑动（见 `docs/design/windows.md` §5.8）。
  - 播放页占满窗口（不带导航窗格），剧集列表放在右侧窗格（线路用 `ComboBox`），播放控件参照媒体播放器：上一集 / 播放 / 下一集居中，清晰度、倍速、音量、全屏在右。
  - 搜索结果页：关键词留在窗格的搜索框中；某个源需要验证时用 `InfoBar` 提示并给出「去验证」。
- **控件**：`ToggleSwitch`、`Slider`、`ComboBox`、`RadioButton`、`Checkbox`、`TextBox`、`Button` / `FilledButton`（强调色）、`ContentDialog`、`Flyout` / `MenuFlyout`、`InfoBar`、`ProgressRing` / `ProgressBar`、`TeachingTip`、`ToolTip`。
- **转场与动效**：导航窗格一级目标之间用 WinUI 的页面刷新（Entrance），进入详情用钻取（Drill In）、返回用钻出；数值照 WinUI 实现，见 `docs/design/windows.md` §7。
- **滚动**：WinUI 滚动条（细，悬停展开带箭头），无越界效果；鼠标滚轮平滑滚动。
- **交互**：右键菜单（`MenuFlyout`，与长按同内容）；悬停态与工具提示；键盘快捷键（`Ctrl+K` 搜索、`Esc` 返回 / 关闭、`Ctrl+W` 关闭阅读器、`F5` 刷新）与访问键（按 `Alt` 显示）；
  `Tab` 焦点遍历与焦点框；拖放导入源清单文件；鼠标侧键返回。
- **加载**：内容区沿用骨架占位；按钮与短操作用 `ProgressRing`。
- **系统集成**：系统分享（`share_plus`，Windows 共享协定）；下载完成的 Windows 通知；任务栏进度（下载）；跳转列表（最近阅读）；系统媒体传输控件 SMTC（视频 / 音乐，M5 起）。

- **关键尺寸**（取自画布第四轮 Windows 画板，单位为有效像素 epx，窗口 1200×760；与 `docs/design/windows.md` 不一致的以该文档为准；该文档自 2026-12-17 起以画板为准）：
  - 外壳：标题栏 48，全局搜索框在其中、相对窗口居中；占满窗口的页面没有搜索框，标题栏 32。导航窗格展开宽 320（WinUI 默认）；行高 36、行距 40，图标 16，图标与文字间距 14，左内边距 12；选中态为浅底加左侧 3×16 的强调色竖条。源图标 20×20、圆角 4 的浅灰方块；「源」分组标题 14 Semibold，「管理」13、强调色。窗格搜索框高 32、圆角 4，占位「搜索收藏和所有源」，放大镜在右；搜索时关键词留在这里，窗格不选中任何项。
  - 内容 Layer：左上圆角 8，内容左右边距 24，最窄档 12（WinUI NavigationView）；页面标题行高 52。
  - 字阶：页面标题 28 Semibold；区块标题 20 Semibold；正文 14；说明 12。
  - 「继续」卡片：宽 200、圆角 8、内边距 10；封面 56×56 方格；进度条高 3。
  - 选择栏（SelectorBar，用于类型筛选与源应用分区）：按 WinUI SelectorBar（项内边距 12,10,12,7，选中项下方高 3、宽约 16 的强调色短条，切换不改字重）；左对齐；未选项为次要色。
  - 封面网格：列宽随窗口伸缩，1200 宽时 6 列（搜索结果 7 列）；列距 16、行距 18；封面圆角 4；标题 13 Regular。
  - 设置：标题用面包屑「设置 › 外观」，不另放返回箭头。设置与列表页内容最大宽 1000、最小高 68、圆角 4、卡片间距 4，左侧图标 20；ComboBox 最小宽 160。
  - 搜索结果：标题「“关键词”的搜索结果」；「收藏中」卡片宽 420、圆角 8，右侧为标准按钮「继续」；需要验证时用 InfoBar。
  - 源应用：头部一行依次为源图标 32×32（圆角 6）、源名 28、「在此源中搜索」框（宽 240）、「···」；横幅高 220、圆角 8；封面行、人气排行和多分区页里的网格分区为整宽的一行封面卡片，与封面网格同列宽，右侧页边距里露出下一张。
  - 播放页：右侧剧集窗格宽 300；控件为浮动卡片，圆角 8，距窗口边 16；播放按钮 40 圆形。

#### 4.8.3 iOS：Apple Human Interface Guidelines（iOS 26 液态玻璃）

> 完整规格（令牌、组件、逐页规格、交互、动效、无障碍、验收、与规范的差异）见 [`docs/design/ios.md`](design/ios.md)；本节保留选型与决定，两者冲突时以该文档为准。

- **库**：Flutter 官方 [`cupertino_ui`](https://pub.dev/packages/cupertino_ui)（flutter.dev，BSD-3-Clause）实现大部分控件；
  官方包没有液态玻璃（截至 1.1.8），所以**系统材质所在的控件用原生 UIKit / SwiftUI 视图**嵌入（platform view）：标签栏、导航栏按钮、上下文菜单、菜单、工具栏、底部表单、开关 / 分段控件等，
  iOS 26 以下回退为传统样式。具体用哪个原生控件包由第一步小样决定（结论见下方「小样结论」），
  标准是：真机 / 模拟器上确为系统液态玻璃、可访问性（VoiceOver、粗体文本、降低透明度）正常、滚动性能可接受、维护活跃。小样不过关的控件用 Cupertino 绘制，并记入「已知差距」。
- **小样结论**（2026-12-25，CI 模拟器 iOS 26.5 与 18.6，用户 iPhone；**正式采用**）：
  - 选 `cupertino_native_better` 2.26.1（MIT，最低 iOS 15）：候选里控件最全、更新最勤。版本固定，只允许 `lib/shared/ui/adaptive/` 引用。
    通过 `dependency_overrides` 使用 `third_party/cupertino_native_better` 的本地补丁版（2027-01-02 起，减少换页期间的叠加层），见 [TSUMUGI_PATCHES.md](../third_party/cupertino_native_better/TSUMUGI_PATCHES.md)。
  - iOS 26 上，标签栏、导航栏按钮、警告框、操作表确实是系统的液态玻璃，深浅色、降低透明度、粗体文本、增强对比度都生效。
  - **只在 iOS 26 及以上使用**。更早的系统上，这个包退回自己用 Flutter 画的控件：主按钮的字看不见、分段控件是旧样式、最大字号时溢出、菜单的「取消」固定为英文。这些系统改用我们自己的 Cupertino 控件。
  - 包里没有的：iPad 的 `tabSidebar`（自己排版，见 `design/ios.md` §3.3）；上下圆角不同的玻璃底板（底部表单用，自己的原生视图在 `ios/Runner/AppDelegate.swift`，见 `design/ios.md` §4.7）。
  - 用户在 iPhone 上试用后确认：点按、菜单、长按菜单都有反应；滚动时最慢一帧 5.2 ms（控件打开）与 3.4 ms（控件关闭），这两个数的开关对应关系按试用步骤的顺序推定。机型与系统版本没有记录。
  - 仍未验证：VoiceOver 触摸浏览、iPad。
  - 读屏：包的说明写明，浮在 Flutter 滚动列表上的标签栏，用手指摸不到（引擎的读屏命中测试先返回列表）。处理办法见 `design/ios.md` §8「原生控件的读屏」。
- **配色**：iOS 系统颜色（systemBackground / secondarySystemGroupedBackground / label / separator 等语义色），强调色固定为系统蓝（应用色调 tint），不提供强调色选项（iOS 系统没有全局强调色，原生应用一般也不让用户换色）；深浅色跟随系统；支持「增强对比度」。
- **字体**：系统字体（SF Pro / 苹方），字阶用 iOS 的 Large Title / Title / Headline / Body / Callout / Footnote / Caption，支持动态字体（Dynamic Type）。
- **图标**：原生视图中用 SF Symbols；Flutter 绘制处用 `CupertinoIcons`（与 SF Symbols 字形尽量一致）。
- **导航与布局**：
  - iPhone：底部标签栏（液态玻璃，收藏 · 源 · 我的 · 搜索，搜索是普通标签，搜索框在页面顶部，2026-12-25 用户决定），四个标签的根页用大标题（滚动时收为行内标题），带返回按钮的页标题在导航栏中间（2026-12-25 用户决定）；设置类页面用分组列表（inset grouped）。
  - iPad（常规宽度）：侧边栏与顶部标签栏是同一套导航（行为照 `UITabBarController` 的 `tabSidebar` 模式；控件包没有这一项，由 Flutter 排版、底板用系统玻璃，见 `design/ios.md` §3.3），横屏默认侧边栏、竖屏默认标签栏。标签为收藏 · 源 · 我的 · 搜索；侧边栏为搜索、收藏、分组「源」（各个源、源管理）、分组「我的」（历史、下载、设置），不照搬 §4.7 的桌面侧栏（2026-12-22 用户决定）。
  - 类型筛选：分段控件。收藏为全部 / 漫画 / 小说 / 视频 / 已下载；源启动台没有「已下载」（2026-12-24 用户决定）。
  - 源应用的标签：iPhone 用液态玻璃标签栏（源支持搜索时最后一项是「搜索」，即「在此源中搜索」；2026-12-13 用户决定），iPad 用大标题下方的分段控件，主导航保持不变（2026-12-22 用户决定）。
  - 模态：底部表单（sheet，可拖动档位）、操作表（action sheet）、警告框（alert）按 HIG 使用场景。
- **控件**：开关、滑块、分段控件、选择器（picker / 菜单式）、步进器、文本框 / 搜索栏、按钮（填充 / 着色 / 玻璃）、上下文菜单（长按带预览）。
- **转场与动效**：标准推入转场（新页从右推入、旧页视差左移），从屏幕左边缘右滑交互式返回；模态从下方升起；弹簧动效按系统。
- **滚动**：回弹滚动（bouncing）；点状态栏回到顶部；滚动时导航栏 / 标签栏的边缘效果（iOS 26 scroll edge effect）。
- **交互**：长按上下文菜单（带预览）；列表左滑操作（历史、下载、源管理：删除等）；下拉刷新（`CupertinoSliverRefreshControl`）；触感反馈（选择、成功、警告）。
- **加载**：内容区沿用骨架占位；短操作用 `CupertinoActivityIndicator`。
- **系统集成**：系统分享面板；正在播放与锁屏控制、AirPlay（§6.4.8；iOS 不做画中画）；主屏幕 / 锁屏小组件「继续」（WidgetKit，原生 Swift 扩展，后期）；
  Spotlight 索引收藏条目与快捷指令（App Intents，后期）；下载的实时活动（后期评估）。

- **关键尺寸**（取自画布 iOS 画板，单位 pt，390 宽手机；与 `docs/design/ios.md` 不一致的以该文档为准）：
  - 布局：左右边距 16。大标题 34 Bold；区块标题 20 Semibold（「继续」22 Bold）；「全部 / 更多」17、系统蓝。导航按钮为 44 的圆形玻璃按钮，标题居中 17 Semibold。
  - 「继续」卡片：宽 190、圆角 12、内边距 10；封面 48×64、圆角 6；进度条高 4。
  - 筛选与线路：分段控件，高 32、胶囊形。
  - 封面：网格 3 列，行距 16、列距 12；横排时每格 104×139。圆角 10；标题 13。iPad 横屏 6 列、竖屏 4 列，行距 20、列距 16（`design/ios.md` §2）。
  - 卡片行（「收藏中」、需要验证）：圆角 12、secondarySystemBackground；行内按钮为 tinted 胶囊，高 30。
  - 设置：inset 分组，圆角 22，行高 48，分组标题 13、次要色。外观页的主题用勾选列表（自动 / 浅色 / 深色），不用分段控件。
  - 标签栏：浮动胶囊，高 62，距底 30、距左右 20；选中项 84×52；右侧搜索圆按钮 62。搜索时标签栏收起为 52 的圆按钮，旁边是搜索框。
  - 源应用：横幅高 180（iPad 220，占满内容宽）、圆角 16；排行卡片圆角 12，行高 64。首页各分区占满内容宽、上下排，与其他内容分区同页的排行用带名次的横向封面卡片、网格用一行封面行，手机与 iPad 相同（2026-12-25 用户决定，见 `design/ios.md` §5.17）。
  - 播放页：控件条高 34、胶囊形；中央播放按钮 60；剧集 4 列，每格高 44、圆角 10。

#### 4.8.4 实现方式

- **平台风格**：`AppPlatformStyle { material, fluent, cupertino }`，由 `defaultTargetPlatform` 决定（Android → material、Windows → fluent、iOS → cupertino；
  macOS / Linux 不是目标平台，CI 中的 Linux 测试走 material）。测试可注入风格，三种风格各有 widget 测试与截图。
- **控件层** `lib/shared/ui/adaptive/`：保留现有接口（`AppSwitch`、`AppSlider`、`AppSegmented`、`AppButton`、`AppTextField`、`showAppDialog`、`showAppSheet`、`showAppActionSheet`、`AppActionRegion` 等），
  内部按平台风格分派到 Material 3 Expressive / `fluent_ui` / Cupertino（及原生视图）实现；方向 D 的单一 Tsumugi 风格实现删除。页面代码不直接用任何平台的控件。
  补齐方向 D 留下的缺口：下拉选择（8 处）与单选（4 处）也进入控件层。
- **外壳与页面框架**：`lib/app/` 下三套外壳（`MaterialShell`：导航栏 / 导航轨；`FluentShell`：`NavigationView`；`CupertinoShell`：标签栏 / iPad 侧边栏），共用 §4.7 的分支与路由；
  页面用 `AppPage`（标题、操作、可选大标题 / 搜索）声明内容，由平台框架渲染为应用栏、`CommandBar` 或导航栏。
- **主题**：`AppColors` / `AppTypography` 改为按平台生成（Material `ColorScheme` + Expressive 字阶；Fluent 2 色板与字阶；iOS 语义色与字阶），内容组件（封面、卡片）从中取圆角与颜色：
  封面圆角 Android 12 / Windows 4 / iOS 10，卡片圆角 Android 16 / Windows 8 / iOS 12（以各平台系统应用实测为准，在第一步中定稿）。
- **封面比例**（三端相同的规则，格子尺寸按平台）：源可用 `coverShape`（source-spec §1）提示竖版 / 横版 / 方形，缺省竖版；实际格子按图片自动决定（用户 2027-01-02 决定）。
  - 图片按宽高比分为竖版（< 0.9）、方形（0.9–1.1）、横版（> 1.1）。与格子同类时铺满裁切；不同类时完整显示、居中，空处用同一张封面模糊后填满（模糊半径 8，本文决定）；源应用与源内搜索的封面例外，空处为该平台的缺图占位底色（用户 2027-01-01 决定）。横幅始终铺满。不做瀑布流。
  - 格子：竖版 3:4、横版 16:9、方形 1:1。源应用、源主页、源内搜索、搜索页的该源分组按下一条自动决定；收藏等混放多个源的页面一律为竖版格子；历史、下载、「继续」与「收藏中」的小封面为方格（用户 2027-01-01 决定）：Android / iOS 56×56，Windows 的历史与下载 48×48、「继续」与「收藏中」56×56；Android 的「继续」（48×64）与「收藏中」（40 宽）仍为竖版。iOS 源应用里的列表行也是 56×56 方格，空处模糊。
  - 自动决定格子（张数与判定方式由本文决定）：每个列表（封面网格，或一个分区的封面行 / 网格）统一用一种格子。
    - 初始：本机有这个列表的记录时用记录，否则用源的提示。切换筛选或 `switch` 而新选项没有记录时，沿用刚才判断出的格子。
    - 判断：看已经建出的封面卡片，取最先加载好的至多 5 张。有 3 张同类就用那一类；建出的封面都已加载完或失败时，用其中最多的一类，并列时不换。
    - 每个列表最多换一次，之后翻页不再变。已经滚动过的列表当时不换，只记录，下次打开时生效；源应用的分区与搜索页的分组还要看整页的滚动，但仍在视口下方的照常换。换关键词、筛选、`switch`、分类或刷新后是新的列表，重新判断。
    - 记录：应用支持目录 `cover_shapes.json`，键为源、页面（含参数）或分区、筛选或 `switch` 选中值的 SHA-256（不留可读的浏览内容），值为格子类别；最多 500 条，淘汰最久没有更新的。
      与源的提示相同且没有记录时不写。源内搜索与搜索页的该源分组共用一条，不含关键词。读写失败时当作没有记录。不同步、不导出。
  - 列宽：Windows 见 `docs/design/windows.md` §2.3。Android / iOS 的方形与竖版相同；横版的网格最小列宽窄屏 160、宽屏 220，源应用横排 200（Android 宽度 ≥ 600 时与网格同宽，最小 220，见 `design/android.md` §5.7），搜索结果横排窄屏 176、宽屏 224（都由本文决定）；iPad 的网格与横排见 `design/ios.md` §2。
  - 详情页按图片真实比例（限制在 0.5–2.4）显示，宽度按类别固定、高度取整：Android 竖版 112（3:4 时为 112×150）、方形 132、横版 160；iOS 见 `design/ios.md` §5.3；Windows 见 `windows.md` §5.3。图片到达前用源提示的比例占位。
- **转场、滚动**：三套 `PageTransitionsBuilder` 与 `ScrollBehavior`，替换方向 D 的统一转场与统一滚动。
- **原生视图**（iOS 液态玻璃控件、后期的小组件）放在 `ios/` 与对应插件中，Dart 侧只经控件层调用。
- **iOS 原生控件的开关**：`AppNativeControls.of(context)` 为 true 时用系统控件，否则用 `cupertino_ui` 绘制的控件，两套都在控件层里，页面不判断系统版本。
  缺省值为「平台风格是 cupertino 且系统为 iOS 26 及以上」；`AppNativeControlsScope` 可在子树里覆盖，测试用它分别走两条路径。
  从 Flutter 内部模拟点按的集成测试碰不到原生视图，所以设备流程测试固定走 Flutter 绘制的一套，原生控件另由模拟器外部的点按与截图核对。

**沿用方向 D 的部分**：骨架占位（§4.8 第 5 步）；「跟随系统颜色」的取色（Android 壁纸、Windows 强调色）改为各平台配色的默认来源；
右键菜单与长按共用操作列表（`AppActionRegion`）；快捷键（`AppShortcuts`）；高对比度、减弱动态效果、系统字号、中文读屏标签等无障碍处理；返回方式（iOS 边缘右滑、Android 系统返回、Windows `Esc` 与鼠标侧键）。

**依赖**（均与 GPL-3.0 兼容；版本为 2026-12-13 pub.dev 最新稳定版）

| 包 | 版本 / 许可 | 平台 | 用途 |
|---|---|---|---|
| [`material_ui`](https://pub.dev/packages/material_ui) | 1.13.0 / BSD-3-Clause | 全部（Android 主用） | Material 3 / Expressive；取代框架内置的 Material |
| [`material_3_expressive`](https://pub.dev/packages/material_3_expressive) | 1.2.5（锁定）/ MIT（含 Apache-2.0、BSD-3-Clause 移植代码） | 全部（只有 Android 使用） | 官方尚未提供的 Material 3 Expressive 组件（§4.8.1）；带入 `motor` 2.0.0、`material_new_shapes` 1.0.0、`fixed_ticker` 0.2.1，均为 MIT |
| [`cupertino_ui`](https://pub.dev/packages/cupertino_ui) | 1.1.8 / BSD-3-Clause | iOS | Cupertino 控件；取代框架内置的 Cupertino |
| [`fluent_ui`](https://pub.dev/packages/fluent_ui) | 4.18.1 / BSD-3-Clause | Windows | Fluent 2 控件与 `NavigationView`，通过 `dependency_overrides` 使用 `third_party/fluent_ui` 的本地补丁版（见 [TSUMUGI_PATCHES.md](../third_party/fluent_ui/TSUMUGI_PATCHES.md)） |
| [`fluentui_system_icons`](https://pub.dev/packages/fluentui_system_icons) | 1.1.273 / MIT | Windows | 补充图标（按需） |
| [`cupertino_native_better`](https://pub.dev/packages/cupertino_native_better) | 2.26.1（锁定）/ MIT；带入原生库 SVGKit 3.0.2（MIT）、CocoaLumberjack 3.9.1（BSD-3-Clause） | iOS | 液态玻璃控件，只在 iOS 26 及以上使用（§4.8.3「小样结论」）；通过 `dependency_overrides` 使用 `third_party/cupertino_native_better` 的本地补丁版（见 [TSUMUGI_PATCHES.md](../third_party/cupertino_native_better/TSUMUGI_PATCHES.md)） |
| [`dynamic_color`](https://pub.dev/packages/dynamic_color) | 2.1.0 / Apache-2.0（已引入） | Android、Windows | 壁纸取色 / 系统强调色 |
| [`share_plus`](https://pub.dev/packages/share_plus) | ^13.3.1 / BSD-3-Clause | 三端 | 系统分享 |

**验收**（每步都做，结果写进 PR）

- Android：手机上跑 `integration_test` 逐页截图；Windows：真实窗口逐页截图（宽 / 中 / 窄）；iOS：CI 模拟器逐页截图，阶段结束时请用户在 iPhone 上看一次。全部含浅色与深色。
- 每页先对照各平台设计文档（Windows 为 `docs/design/windows.md`）与画布画板逐项检查，再与「对照应用」并排比较：导航、标题栏、控件、间距、字体、图标、转场；逐页检查清单（文字与标题一致、对齐、选中态、空状态、错误页、加载态）。
- 设计文档的数值以平台官方源码或文档为出处（Windows：WinUI 源码 / Learn），第三方控件库的默认值先核对再用。
- 动画按帧验收：测试时钟下逐帧截图，在设计文档规定的关键时刻断言透明度、位移、缩放，并看帧序列图。
- 合并前在真实窗口 / 真机上跑截图测试；材质、模糊、混合模式只以真实渲染为准（软件渲染的测试截图可能不同）。
- 合并以视觉验收为前提，不为赶进度先合并后修。

**实现拆分**（合为 5 个 PR，连续进行、前一个合并后即开始下一个（2026-12-14 用户决定）：第 0 步、第 1–2 步、第 3–4 步、第 5–7 步、第 8 步各一个 PR。Claude 设计与验收、Codex 实现；先 Android，再 Windows，最后 iOS。第 3 步的 Mica 小样与第 5 步的 iOS 小样未通过时暂停，交用户决定；iOS 小样需用户在 iPhone 上安装一次测试包）

0. 基础：迁移到 `material_ui` / `cupertino_ui`（`dart fix --code=migrate_design_widgets`）；平台风格枚举与测试注入；控件层接口整理（补下拉与单选）；`AppPage`；验收截图工具（三平台逐页截图）；界面文字「书架」改称「收藏」（见「命名」）。
1. Android 主题与控件：Material 3 Expressive 配色（动态取色默认开）、字阶、图标；控件层 material 实现。
2. Android 外壳与页面框架：导航栏 / 导航轨 / 展开导航轨、可折叠大标题应用栏、列表-详情；共享轴转场与预测性返回；拉伸越界；下拉刷新、长按菜单。
3. Windows 主题与控件：Mica 小样（窗口材质、延伸标题栏、白屏与颜色一致性，2026-12-15 已通过）通过后，`fluent_ui`、Fluent 2 配色（系统强调色）、字阶、Segoe Fluent Icons；控件层 fluent 实现。
4. Windows 外壳：`NavigationView` 三档、页面标题 + `CommandBar`、设置卡片页；WinUI 转场与滚动条；访问键、拖放。
5. iOS 小样：原生液态玻璃控件包选型（标签栏、导航栏按钮、上下文菜单、开关），在 CI 模拟器与用户 iPhone 上验证；结论写回本节。
6. iOS 主题与控件：系统语义色、字阶、动态字体、SF Symbols / CupertinoIcons；控件层 cupertino 实现（含原生视图）。
7. iOS 外壳：液态玻璃标签栏、大标题导航栏、分组列表、iPad 侧边栏；推入转场、回弹、左滑操作、上下文菜单预览、下拉刷新。
8. 系统集成：分享（三端）、通知（Android / Windows）、Windows 任务栏进度与跳转列表、Android 应用快捷方式；小组件、Spotlight、实时活动等后期另行设计。

**已知差距**（随实现更新）

- Flutter 绘制的控件不是系统像素级渲染；iOS 原生视图之外的部分（列表、内容区）由 Cupertino 绘制。
- Android：官方 `material_ui` 尚未包含的 Expressive 组件用第三方包 `material_3_expressive`，包达不到要求的自行实现（§4.8.1），官方提供后替换。
- Windows：Mica 只是随壁纸着色，不透出背后的窗口；Windows 10 上没有 Mica，回退为纯色底。

### 4.9 本地化（简体中文 / 繁体中文 / 英文，2026-12）

**语言的确定**

- 默认跟随系统，「语言」里可以改为简体中文、繁體中文或 English，与主题一起存进 `appearance.json`（键 `language`），改了立即生效。
- 跟随系统时，从系统的首选语言列表里取第一个支持的：中文按文字区分，写明 `Hant` 或地区为 TW / HK / MO 的用繁体，
  其余中文用简体；任何英文用 English。
- 列表里一个都不支持时用 **English**：不读中文的人看英文的可能性更大，而会中文的人通常已把中文放进首选列表，会先匹配到。
- `lib/shared/appearance/app_locale.dart` 是唯一决定语言的地方：`appLocaleProvider` 给 `MaterialApp` / `FluentApp` 的 `locale`，
  `l10nProvider` 给没有 `BuildContext` 的代码（通知、锁屏控件、导出）。

**文字放在哪里**

- `lib/l10n/app_zh.arb`（简体，模板）、`app_zh_Hant.arb`、`app_en.arb`，键完全一致；`flutter pub get` 按 `l10n.yaml` 生成
  `lib/l10n/generated/`，不提交。
- 键用小驼峰英文，按含义命名：通用词用词本身（`cancel`、`retry`），页面专用的加页面前缀（`syncTestConnection`），
  错误说明以 `err` 开头并与 `AppTextId` 同名。同一段中文在两处含义不同、另外两种语言译法不同时，分成两个键。
- 数量用 ICU `plural`：中文只写 `other`，英文写 `=1` 与 `other`。日期用 `intl` 的 `DateFormat`，不手写拼接。
- 界面里写 `context.l10n.cancel`；没有挂代理时（单独渲染一个控件）按简体显示。

**新增一段文字**：三个 ARB 各加一条（带参数的在模板里写 `placeholders`）→ `flutter gen-l10n` → 用 `context.l10n.键名`。
漏翻、多余的键、参数不一致、`lib/` 里写死中文都会被 `test/l10n/` 的测试挡住；只写进日志的文字登记在该测试的例外表里。

**错误说明**：`core`、`sources` 与 `shared` 的服务不产生给用户看的文字，只给出 `AppText(编号, 参数)`
（`lib/core/text/app_text.dart`，不依赖 Flutter），由 `lib/l10n/app_text_l10n.dart` 翻译。`SourceException.message` 可以是
`AppText`，也可以是源脚本、网络库或系统给出的原文；原文照样显示，不翻译。要存进数据库的说明（同步、仓库的上次错误）存编号与参数，
换语言后也能正确显示；旧版本存下的文字按原样显示，直到下一次检查。错误码（source-spec §6）与宿主 API 不变。

**不翻译**：源的名称、内容、筛选项与脚本给出的提示；日志；许可证全文。

**各平台**

- **iOS**：`Info.plist` 的 `CFBundleLocalizations` 列出 `zh-Hans`、`zh-Hant`、`en`，系统才会把匹配的语言交给应用，「设置 → App → 语言」也才出现。
  `Text` 的 locale 取自当前语言（`zh-Hans` / `zh-Hant` / `en`），中文标点与字形随之变化。
- **Android**：`res/xml/locales_config.xml` 与 `android:localeConfig` 声明支持的语言，Android 13 起可在系统设置里单独为应用选语言。
  通知与媒体控件的文字由 Dart 传给服务，与应用内选择的语言一致。
- **Windows**：Flutter 引擎直接给出系统的首选语言，无需声明。中文回退字体按语言选：繁体用 Microsoft JhengHei UI，其余用 Microsoft YaHei UI。

**控件库自带的文字**：`material_ui`、`cupertino_ui` 与 `fluent_ui` 各自带三种语言的代理，`flutter_localizations` 提供
`WidgetsLocalizations`。简体沿用应用原来改过的几处用词；繁体取 `zh_Hant_TW` 的版本，因为不带地区的 `zh_Hant` 里夹有粤语。

## 5. 关键流程

### 5.1 搜索

```
UI(search) → SourceRegistry.enabled(type?) → 并发调用 source.search()
          → 结果按源分组流式返回（Stream），单源超时/失败不影响其他源
```

实现（M2）：`features/search/search_controller.dart` 的 `SourceSearchController` 对每个源独立发起
`SourceRuntime.get(id)` + `search()`（整体受 `searchTimeoutProvider` 限时，默认 30 s），各自回写所在分组；
新搜索递增代号，过时的结果被丢弃。分组保存已加载页、`hasMore` 与最近一次错误，「重试」请求下一页（全局搜索页只显示第 1 页，翻页经「全部 ›」进入源内搜索，§4.7）。
错误按 §6 错误码显示提示（`shared/source_error_text.dart`）；`E_CHALLENGE` 显示「需要验证」与
「去验证」入口（WebView 尚未接入，见 §5.3）。

> 导航调整（§4.7，设计已定、尚未实现）：搜索不再是外壳标签，改为根导航器上的 `/search`，从各处搜索入口进入，结果前加「书架中」分组；
> 发现页并入「源」标签的源启动台（`/sources`），下文的列表规则、顺序与 `explore.json` 偏好由启动台沿用。

**发现页**（#57；2026-12 改为源列表）：应用外壳的独立标签页「发现」（`/explore`，位于「搜索」与「源」之间）。
搜索是“输入关键词、对所有源并发”，发现是“挑一个源进去逛”。最初的发现页在一个标签页里用下拉框切换源、浏览分类，
源主页（§5.1.1）上线后两者重复，因此发现页只保留“挑源”这一步，浏览分类全部交给源主页。

```
UI(explore) → exploreSources（已启用、清单可用、提供分类或声明了可用 app）+ explore.json（最近打开）→ 源列表
           → 点源 → /source/:sourceId（恢复上次的分类或标签）
```

- 列表：所有媒体类型的、已启用且清单可用、提供分类或声明了可用 `app` 的源（`supportsExplore`：只看清单、不创建源实例；声明式为 `rules.explore` 非空，
  脚本为按 source-spec §4.1 静态识别到 `explore` 导出）。每行为类型图标、源名称，副标题「类型 · 语言」；
  点击进入源主页或源应用。仅提供搜索的源可从「源」页进入。
- 顺序：打开过的源按最近一次打开源主页的时间倒序排在前面（从任何入口打开都算），从未打开过的源按注册表顺序排在后面。
- 类型过滤：列表中的源有两种及以上媒体类型时，顶部显示「全部 / 漫画 / 小说 / 视频 / 音乐」（只列出现有的类型）的单选标签；
  所选过滤保存，过滤后为空时显示说明。只有一种类型时不显示过滤。
- 空状态：没有符合条件的源时提示「没有可以浏览的源」。
- **偏好** `explore.json`（应用支持目录，`explorePreferencesStoreProvider`，测试中用内存；读写失败时当作空，不影响浏览）：
  ```jsonc
  {
    "version": 2,
    "type": "comic",                       // 类型过滤；缺省为全部
    "recent": [                            // 最近打开的源，新的在前，最多 200 个
      { "sourceId": "com.example.comic", "categoryId": "latest", "tab": "browse", "openedAt": 1765238400000 }
    ]
  }
  ```
  旧格式（`{ "sourceId", "categoryId" }`，没有 `version`）读取时转成只有一项、`openedAt` 为 0 的 `recent`，下次写入时改为新格式。
  源被删除时不立即清理记录（列表只显示已安装的源）；超过 200 项时丢弃最旧的。不参与 WebDAV 同步（§4.3）。
- 实现：`features/explore/` 只剩源列表页与偏好；原 `ExploreController` 的选源 / 分类 / 列表逻辑删除（已由源主页覆盖），
  `supportsExplore`、`exploreSources`、`exploreTimeoutProvider` 保留（源主页使用）。
- 列表条目行与“按类型打开详情”是 `features/common/search_item_tile.dart`（搜索页），封面卡片与网格是 `search_item_card.dart` /
  `search_item_grid.dart`（源主页）。

#### 5.1.1 源主页（2026-12，设计）

> 状态：第 1 步已实现（#127）；第 2 步（发现页改为源列表、记住每个源上次的分类）设计已定（2026-12-09），尚未实现。在 2026-12-07 的方案（PR #116，已关闭）基础上修订：路由移出导航外壳，
> 去掉「发现改为源启动页」与「固定到导航栏」，分类内容改为封面网格。起因是用户提出的“插件”需求：确认后的含义是
> **每个源有一个独立页面**，界面上称「源主页」，“插件”一词留给将来可能出现的真正扩展机制。

**范围与边界**

- 每个已安装的源一个页面，路由 `/source/:sourceId`（`sourceId` 经 `Uri.encodeComponent`）。与详情页一样是外壳之外的全屏页面，
  不属于任何导航分支，因此与导航结构解耦：「搜索」「发现」是否合并、源管理移入设置页等调整都不影响它，只影响下文「入口」。
- 页面内容**只来自源已有的入口函数** `explore` / `exploreList` / `search`，以及已有的源菜单动作（登录 / 打开网页、源设置、清除 Cookie 与登录状态）。
  源清单格式、source-spec §4.2 宿主 API、沙箱限制、网络白名单**全部不变**，不需要改源规范，也没有新的安全面；
  页面不渲染源提供的任何 HTML / 布局描述，全部由客户端原生组件按 §2 数据模型绘制。
- 不做：源自定义页面布局（横幅、多分区、榜单等需要源提供页面描述，须先改 source-spec，留待有实际需求时再评估）；
  任何第三方可执行的“插件”代码；把源固定到导航栏（窄屏底栏只容得下一个，且需要动态导航项，收益小）。

**页面结构**（`features/source_home/`）

- 顶栏：源图标与名称（副标题为媒体类型），动作「源内搜索」，菜单「登录 / 打开网页」「源设置」（无可显示项时不出现，同 §4.1）
  「清除 Cookie 与登录状态」。菜单动作复用「源」页的实现，抽到可共用的位置，不复制。
- 正文：
  - 提供发现页的源（判定同发现页：声明式 `rules.explore` 非空，脚本源码中出现 `explore`）：分类为标签，窄屏用可横向滚动的 `TabBar`，
    宽屏（`AppShell.wideBreakpoint` 以上）改为左侧分类列表；每个分类是可翻页的**封面网格**，加载、出错、空状态、翻页失败重试与发现页一致。
  - 不提供发现页的源：正文直接是源内搜索框与结果网格。
  - 源内搜索：只对本源调用 `search(keyword, page)`，受 `searchTimeoutProvider` 限时，结果逐页追加；
    搜索状态与分类列表状态分开，退出搜索回到原分类且保留已加载的页与滚动位置。
- 封面网格：封面 3:4（源声明了其他比例时见 §4.8.4「封面比例」），最小列宽窄屏 104、宽屏 140（Android 宽屏一律为 120，横竖屏大小接近，见 `design/android.md` §2；iOS / iPadOS 的列数见 `design/ios.md` §2），标题最多两行；滚动接近底部时自动加载下一页，翻页失败保留已加载条目并在末尾显示「重试」。
  卡片是新的共用组件 `SearchItemCard`（`features/common/`，与 `SearchItemTile` 并列，复用 `CoverImage` 与 `openSearchItem`），
  以后搜索页、发现页改为网格时直接复用。
- 条目点击按类型打开详情（`openSearchItem`）；出错用 `SourceErrorView`
  （`E_CHALLENGE` / `E_LOGIN_REQUIRED` 可「打开验证页」，完成后自动重试），人机验证只能由用户在 WebView 中手动完成（§5.3）。
- 状态：按 sourceId 的 family 控制器 `SourceHomeController`，离开页面后释放（autoDispose）。分页列表的状态与“代号丢弃过时结果、
  取消进行中的调用、限时”的逻辑为 `features/common/paged_feed.dart` 的 `PagedFeed` / `PagedFeedCalls`（第 1 步从 `ExploreController` 中抽出）。
- 上次的分类（第 2 步）：进入源主页时记一次“打开”（更新 `explore.json` 中该源的 `openedAt`，见 §5.1「发现页」）；切换分类时保存该源的 `categoryId`；
  加载分类后优先选保存的分类，不存在时选第一个。源内搜索的关键词不保存。
- 源被禁用 / 删除 / 清单不可用：页面显示说明与「返回」；源升级或设置变化时 `sourceInstanceProvider` 失效，
  页面按新实例重新加载分类，当前分类不存在时选第一个。深链打开未安装的 id 显示“源不存在”。

**入口**

- 「发现」页（第 2 步起）：源列表，点源进入源主页（见 §5.1「发现页」）。第 1 步时发现页顶栏的「打开源主页」随之删除。
- 「源」页：点源行（开关与菜单以外的区域）进入该源的主页；已禁用或清单不可用的源行点击无效。按 §4.7，「源」页改为源管理（`/sources/manage`），点行打开操作面板，「打开」为第一项；源启动台与桌面侧栏是主要入口。

**平台**：纯 Flutter 界面，Windows / Android / iOS 一致，不涉及原生代码与新依赖，不改 `schemaVersion`。

**实现拆分**

1. （#127，已合并）抽出共用的分页控制器、`SearchItemCard`、源主页（分类、封面网格、源内搜索、源菜单）与路由，「源」页与发现页顶栏两个入口。
2. 发现页改为源列表（类型过滤、最近打开排前）、`explore.json` 改为新格式并兼容旧格式、源主页记住每个源上次的分类；删除 `ExploreController`
   中被源主页覆盖的逻辑与发现页顶栏的「打开源主页」。测试：列表顺序与过滤、旧格式读取、超过 200 项丢弃最旧、源主页恢复分类与分类不存在时回退、
   打开记录（从「源」页进入也计入）、禁用 / 删除的源不出现在列表中。

测试：widget 测试用假源（`test/fixtures/` 的虚构站点）覆盖分类切换、网格自动翻页与翻页失败重试、源内搜索与退出后恢复、出错与重试、
无发现页的源、源被禁用 / 删除 / 升级、宽窄屏两种分类布局、两个入口；发现页原有测试保持通过。验收时在 Windows 上生成桌面与手机尺寸的截图查看（不提交）。

#### 5.1.2 源应用（2026-12，设计）

> 状态：第 4 步已实现（2026-12），源应用全部完成。源规范见 source-spec §9。

用户试用源主页后的方向（2026-12-09）：每个源是那个网站的一个**原生 App**——有首页、分类、排行、更新等标签页，有横幅、封面行、榜单、
多级菜单与组合筛选，页面之间能跳转（作者页、专题页）。这正是最初“插件”需求的本意。源主页（§5.1.1）只有“分类 + 网格”，
不够表达；源自定义布局当时被列为“须先改 source-spec”，现在按 source-spec §9 做。

**取舍**

| 方案 | 结论 |
|---|---|
| A. 源声明结构，客户端用**固定的原生组件**渲染（source-spec §9） | **采用**。组件、跳转、筛选都由客户端实现，源只填数据；不渲染源的界面代码，安全边界不变 |
| B. 源提供 HTML / CSS，客户端在 WebView 中显示 | 不采用：等于运行站点自己的前端，白名单、Cookie 隔离、人机验证与“不执行源界面代码”的原则都难以保证，外观也与应用不一致 |
| C. 源脚本返回任意组件树（类似服务端驱动 UI） | 不采用：表达力更强，但组件嵌套与布局参数会变成一门界面语言，校验与限额难做；A 的固定组件已覆盖用户列出的场景，以后需要时可在 `app.version` 2 增加组件 |
| D. 第一版就支持站点账号写操作（收藏同步、评论、点赞） | 不做：需要“修改站点状态”的新能力与确认流程，单独评估（source-spec §8） |

**客户端结构**（`features/source_app/`，依赖 `features/common/` 的卡片、网格与 `PagedFeed`）

- 路由：`/source/:sourceId` 不变。源声明了可用的 `app` 时显示**源应用**，否则显示现在的源主页。
  子页面 `/source/:sourceId/page/:pageId?<参数>`（参数作为查询串，值经 URL 编码）；跳到标签页时只切换标签、带上参数，不压栈。子页面顶栏为返回、页面标题与「刷新」；`sections` 页与 `feed` 页都支持下拉刷新（重新取第 1 页 / 全部分区）。
- 外壳：顶栏（源名称、「在此源中搜索」、源菜单——与源主页共用 `SourceActions`）+ 正文 + 标签栏（< 840 为底部 `NavigationBar`，
  ≥ 840 为顶栏下的 `TabBar`，§4.7；只有 1 个标签时不显示）。标签页在**第一次被选中时才构建**，之后保留状态，切换不重新请求；未选中过的标签页不发任何请求。
- 页面：`sections` 页是一个 `CustomScrollView`，每个分区一个 sliver；`feed` 页是筛选栏 + `SearchItemGrid`（或列表）。
  - 筛选栏：组名与横向可滚动的 `ChoiceChip` 同行；有子选项时在下一行显示并递归选中第一个子选项（最多 3 级）。筛选栏跟随列表滚动。窄屏第 4 组起收进当前页的「更多筛选」模态底部面板，按钮显示偏离初始值的组数，面板内改动立即生效。页面失效时关闭面板。
  - 动态选项使用页面参数和当前静态筛选值，经应用队列加载。静态筛选值变化时，取消旧的动态选项请求并按新值重新获取全部动态组。刷新也会重新获取动态选项。动态选择仍存在时保留，否则按页面参数、组默认值、第一个选项的顺序初始化。所有动态选项结束后才从第 1 页加载列表。只改动态筛选时直接重载列表。失败显示「重试」并使用空值，空数组隐藏该组。
- 组件：`banner`（`PageView` + 指示点，5 s 自动轮播，用户拖动后暂停到下次空闲；高度不超过 360、宽屏居中（Android 手机高 180，宽度 ≥ 600 时高 220、占满整行，见 `design/android.md` §5.7；iOS / iPadOS 的尺寸见 `design/ios.md` §5.17、§5.24）；标题叠在图片底部，用与主题无关的深色渐变 + 白字）、`row`（横向 `ListView` + `SearchItemCard`）、
  `grid`（`SearchItemCard` 固定数量的网格；与其他内容分区同页时改用封面行）、`list`（`SearchItemTile`）、`ranking`（名次 + `SearchItemTile`，前三名用主题色强调；与其他内容分区同页时改用 `SearchItemCard` 封面行）、
  `links`（`Wrap` + `ActionChip`）。分区标题行右侧「更多 ›」。全部用应用主题色，不接受源的颜色、字体或尺寸。
- 状态：`SourceAppController`（按源与应用路由实例，autoDispose）持有已解析的结构与各页面的状态；分区独立保存加载状态、当前切换值与调用代号，`feed` 页用 `PagedFeed` / `PagedFeedCalls`。每个子页面路由注册独立实例，出栈销毁时注销；同一页面 id 可同时打开多次。
  同一源的所有会话共用一个请求队列，同时最多 2 个调用。只从最上层路由所属会话的当前页出队，页内按入队顺序。隐藏页面的排队调用保留位置，页面重新可见后继续；已开始的调用可以完成。
  脚本源和声明式源收到取消后都会中止进行中的请求，声明式源经 `SourceHttpFetcher` 将票据接到网络层的取消机制。
  被取消或超时的调用在底层调用结束时释放名额。
  因此快速连点 `switch` 或刷新也不会让同时进行的请求超过 2 个。
  分区进入可见页的滚动视口或一屏缓存范围才入队，下拉刷新会重新请求该页全部分区。应用数据每次调用经 `runSourceCall`，受 `exploreTimeoutProvider` 限时。
  切换分区 `switch`、改筛选、下拉刷新时取消受影响的调用并丢弃过时结果。离开子页面时取消该页的调用，关闭源应用会话时取消该会话的调用。
- 跳转：`Link` 由一个函数统一处理——`item` → `openSearchItem`，`page` → 标签切换或子页面路由，`search` → 源应用的搜索；
  详情页在简介下方显示 `Detail.links`。详情中的标签和搜索链接压栈进入 `/source/:sourceId`，查询串用 `tab` 或 `search` 指定入口，目标参数以 `param.<名称>` 传递并按目标页声明过滤。搜索入口仅在源支持搜索时显示。

**引擎侧**（`sources/`、`core/engine/`）

- 模型：`SourceManifest.app` 保留原始 JSON；`sources/model/app_structure.dart` 把它解析为 `AppStructure` / `AppPage` / `AppSection` / `AppFilter` / `Link` 等
  并做 §9.7 的校验，按清单对象缓存，由 `InstalledSource.appStructure` 与导入预览按需读取。`SourceManifest.validate()` **不**调用它：
  `app` 不合法只忽略 `app`，不影响安装。`Detail.links` 与 `SearchItem.link` 只在有可用 `app` 时解析，不写入快照。
- `Source` 接口新增 `appData(AppDataRequest request)`（请求含规则引用、`params`、`filters`、`page`），返回 `AppDataResult`
  （`items` / `hasMore` 或 `FilterOption[]`）。声明式源按规则执行（复用 `search` / `explore` 的请求与列表求值，新增 `link` 对象字段的求值）；
  脚本源调用 `appData(key, ctx)`，走现有入口调用路径（串行、限时、请求计数、取消）。没有 `app` 的源调用时报 `E_UNSUPPORTED`。
- 模板变量 `{{param.*}}` / `{{filter.*}}` 在 `core/engine/declarative` 的模板代入中实现：`url` / `body` 中 URL 编码；`url` 整个模板只有一个 `{{param.k}}` 时
  原样代入（与 `{{id}}` 同一条路径：基于 `baseUrl` 解析、只允许 http(s)、白名单检查）；`headers` 中按未定义处理。

**安全评估**（CLAUDE.md：新增模板变量须先改规范并做安全评估）

- 宿主 API 不变：脚本只是多了一个入口函数 `appData`，与 `search` 等同等受限（§4.4），不增加任何能力。
- 新模板变量的值来源（风险与已有的 `{{id}}` 等同，见下）：`filter.*` 来自清单中的选项或 `optionsFrom` 取到的站点内容，`param.*` 来自清单中的静态跳转或站点内容中的链接。
  都可能是站点可控的字符串，因此：URL 编码后代入（不能改变路径 / 查询结构）；唯一的原样代入是“整个 url 就是一个参数”，
  它与已有的 `{{id}}` 风险相同，且照常经白名单（含每一跳重定向）检查，不能连到新主机；禁止进入请求头（避免头注入）。
  注意：原样代入的地址可以由站点内容选择发往**哪一个白名单主机**的哪个路径，而同一规则的请求头可能带有 `{{login.*}}`，
  所以令牌可能被发往任一白名单主机——这与 `{{id}}` 现有的风险相同，令牌不会离开白名单。
- 界面：只有固定组件，所有字符串按纯文本显示；图片只接受 http(s) 且经白名单内的图片加载；跳转只能到本源内部，不能打开外部链接或客户端其他路由，
  所以源无法借界面伪装成客户端的其他页面（如设置、登录）去诱导用户。
- 资源：分区数、选项数、参数数与长度、每分区条目数都有上限（source-spec §9.1、§9.2）；分区懒加载、每个源应用 2 个并发、`rateLimit` 与脚本串行照常生效，
  分区多的源不会一次发出大量请求；结果只在内存，离开即释放。
- 人机验证：仍只能由用户在 WebView 中手动完成，完成后重试出错的分区，不自动绕过。
- 实现完成后，凡涉及模板代入、清单校验与 `appData` 的 PR 按安全相关改动处理（开 PR 前做只读审查）。

**兼容**

- `app` 是可选字段、不提升 `apiVersion`：旧客户端忽略它，源照常可用（搜索、`explore`）。建议源作者同时保留 `explore`，作为旧客户端与回退时的分类。
- `app.version` 高于客户端支持的版本时回退为源主页，不报错。
- 发现页（§5.1）列出“提供分类**或**声明了可用 `app`”的源，行的样式不变，点击按源清单进入源应用或源主页；源应用的“上次打开的标签”记在
  `explore.json` v2 中该源的 `recent` 记录里（`categoryId` 之外新增可选的 `tab`，值为页面 id；旧客户端忽略未知键）。切换标签时保存，进入时按路由指定标签、已保存且仍存在的标签、第一个标签的顺序选择。同 id 的标签取第一个；进入源应用只记录一次打开时间。

**实现拆分**（每步一个 PR；Codex 实现、Claude 验收，含 Windows 截图）

1. 模型与校验：`app` 结构、`Link`、`Detail.links` 的解析与 §9.7 校验；`test/fixtures/` 中新增虚构站点的示例源（声明式、脚本各一）。
2. 引擎：声明式数据规则（含 `link` 字段、`{{param.*}}` / `{{filter.*}}` 模板代入）与脚本 `appData`；`tool/mock_server/` 增加对应页面。安全相关，开 PR 前只读审查。
3. 源应用外壳：路由、底部标签、`sections` 页与 6 个组件、懒加载与并发、跳转、错误与验证页；没有可用 `app` 时回退源主页。`feed` 页支持分页和静态初始筛选值，本步不含筛选栏；动态选项不请求，其筛选值为空字符串。
4. `feed` 页与筛选：静态 / 动态选项、多级、组合、从跳转带入初始值；详情页显示 `Detail.links`；发现页纳入声明了 `app` 的源；保存上次打开的标签。

**必测的错误与边界**（除正常路径外；`core/engine` 的部分为单元测试，数据放 `test/fixtures/`）

- 模板代入：请求头中的 `{{param.*}}` / `{{filter.*}}` 代入为空（不能因为放进了同一个变量表就被头模板代入）；值含 `/ ? # & 空格 %` 时
  在 `url` 与 `body` 中都被编码；原样代入只在 `url` 恰好是 `{{param.k}}` 时生效——`" {{param.k}}"`、`"{{param.k}}x"`、`"{{baseUrl}}{{param.k}}"` 都按编码处理；
  原样代入的值为白名单外主机、`javascript:`、`//evil.example`，或重定向到白名单外时分别得到 `E_HOST_NOT_ALLOWED` / 被拒绝。
- 校验：名称格式与重复、`default` 不在选项中、选项 `value` 重复、未知分区 / 页面类型、跳到未声明页面；`app` 不合法时源仍可安装、`app` 被忽略并回退源主页。
- 上限：300 个选项 / 3 级、各分区显示上限、参数超过 1024 字符时丢弃该跳转、`Detail.links` 20 个、文字截断长度。
- 跳转只保留目标页声明的参数与筛选 `key`；`params.title` 优先于 `Link.title`。
- `app.version` 过高时回退；没有导出 `appData` 时 `E_UNSUPPORTED`；声明式 `fields.link` 是对象（不能复用要求字符串值的字段解析）。
- 并发与取消：打开源应用只请求当前标签的数据；同时最多 2 个调用；切换 `switch` / 筛选 / 刷新 / 离开页面后旧调用被取消、过时结果不显示，
  且不再占用该源的串行队列（之后的搜索不必等它们）。

漫画详情路由 `/comic/:sourceId/:itemId`，阅读器 `/comic/:sourceId/:itemId/read/:unitId`；`itemId` / `unitId`
通常本身是路径，作为单个路径段时经 `Uri.encodeComponent`（`ComicRoutes`）。`Detail` 没有 `coverHeaders`：
从搜索结果进入且封面相同则沿用该条目的 `coverHeaders`，否则使用源清单的默认 `headers`。
详情页本身是 `features/common/detail/MediaDetailPage`（漫画、小说共用），各媒体只提供阅读器地址与“上次读到”的文案。
小说详情路由 `/novel/:sourceId/:itemId`（`NovelRoutes`）。

### 5.2 打开内容

```
detail(id) → 章节/剧集/曲目列表 → content(itemId)
  comic : List<ImageRef(url, headers)> → 图片加载器（带 headers 与缓存）
  novel : 文本（可分页）             → 排版引擎
  video : StreamRef(url, headers, type) → 本地媒体代理（源的网络层）→ media_kit
  music : StreamRef + 可选歌词        → 本地媒体代理 → media_kit + 后台播放服务
```

**视频播放（M4，`features/video/`）**：播放页 `/video/:sourceId/:itemId/play?ep=<unitId>&pos=<毫秒>`（`VideoRoutes`，
见下文「视频详情与播放」）。流经 `openProxiedStreamProvider`（`shared/video/`）
建立代理会话后交给 media_kit；控件见下文「控件」。

- **线路与选集**：线路即 `unitGroupsOf(detail)`（`groups` 非空时为各线路，否则 `units` 为唯一一条）。播放页下方列出当前线路的剧集，
  多于一条线路时可切换；切换线路时取另一线路中**标题相同**的剧集，没有则取同一下标，并保持当前位置。
  上一集 / 下一集按当前线路的顺序；播放完成后自动播放下一集（最后一集停在结尾）。换集在页面内完成，不改变路由。
- **清晰度**：`content.streams` 中非 DASH 的流即可选的清晰度（标签为 `quality`，缺省为“流 n”），多于一个时在标题栏菜单中切换。
  切换时为新流建立代理会话，并以 `Media.start`（mpv `start`）从当前位置打开（Android 上见 §6.4.2 的重新打开）。换集时优先选与当前标签相同的流，否则取第一个。
- **进度**（`VideoProgressRecorder`）：`HistoryRepository.recordProgress(position:)`，`position` 为毫秒。播放中按条目节流（5 s），
  暂停、换集 / 换线路 / 换清晰度、离开页面时立即写入。播放完成或位置到达时长的 97% 时标记已读并把位置记为 0（再次打开从头播放）。
  打开时的起始位置：`?pos`（详情页“继续播放”）→ 该剧集的 unit 进度 → 0。
- **条目快照的封面请求头**（#24）：`Detail` 没有 `coverHeaders`，`videoItemSnapshot` 打开时依次取书架条目、
  已有历史中的值（封面地址相同时），最后回退到源清单的默认 headers；漫画 / 小说阅读器交给 `recordProgress` 解析（见 §4.2）。
- **控件**：按 `Theme.platform` 区分。桌面（Windows）沿用 media_kit 的 `MaterialDesktopVideoControls`：空格播放 / 暂停、
  左右方向键快退 / 快进、双击或按钮进入窗口全屏（media_kit 推入全屏路由），行为不变。
  Android / iOS 用自己的触控控件（`VideoTouchControls`，`Video` 本身不带控件），只经 `VideoPlayback` 接口操作播放器（便于 widget 测试）：
  - 单击显示 / 隐藏控件（播放中 3 s 无操作自动隐藏）；双击播放 / 暂停；横向拖动定位，拖动时在画面中央显示目标时间 /
    时长，松手才 seek（整屏宽度对应 90 s，不超过时长）；长按临时 2 倍速，松手恢复原倍速（暂停时不生效）。
  - 底栏为播放 / 暂停、进度条、时间与全屏按钮；全屏时顶栏为返回、标题与清晰度 / 倍速菜单；非全屏时画面上方为返回、字幕与「更多」，页面没有单独的标题栏。
  - 加载中（见 §6.4.2 的加载遮罩）不响应手势、不显示底栏；仍显示上方的返回按钮。
  - **上下滑动调亮度与音量**（2026-12-30 用户确认，只在全屏时；不全屏时上下滑动仍滚动页面）：从左半边开始调亮度，右半边调音量，
    向上变大，滑过整个画面高度对应 0–100%。从屏幕上下边缘 32 以内（或系统手势区内）开始的滑动留给系统。从按钮或进度条上开始的滑动由它们自己处理，与横向拖动定位相同。
    调节时控件与压暗层让开，上方显示图标与横条，松手即消失（数值与样式由本文定）。读屏时用音量键与系统的亮度设置。
    - 通道 `io.github.tsumugi/video_levels`（`PlatformVideoLevels`）：`read`、`write`、`reset`，数值 0–1；`read` 返回 null 时手势不起作用。没有引入新依赖。
    - Android：亮度用窗口的 `screenBrightness`，只影响本应用，不改系统设置，离开播放页时取消；音量用 `AudioManager` 的媒体音量，不弹系统面板。
      起始亮度取自系统设置的整数值，个别机型的范围不是 0–255，开始滑动时可能跳一下。
    - iOS：亮度用 `UIScreen.brightness`，它影响整个系统，所以离开播放页或切到后台时还原（期间用户在别处改过则不还原），回到前台再用调过的值。
      音量没有公开的设置接口（Apple 只允许用户经系统控件调节）：在窗口外临时放一个系统的 `MPVolumeView`，由手势带动里面的滑块。
      这依赖系统控件的内部结构，系统更新后可能失效；找不到滑块时手势不起作用，音量键不受影响。模拟器不能调音量，要在真机上验证。
- **移动端全屏**（`VideoFullscreenController`，只在 Android / iOS）：在同一页面内切换布局（不推新路由；播放器子树用 `GlobalKey`
  保留状态），隐藏标题栏与选集面板，系统栏进入 `immersiveSticky`。方向按视频宽高比：宽 ≥ 高（或尚不知道尺寸）时锁定横屏
  （左右两个方向），否则锁定竖屏。退出全屏时恢复系统栏（`edgeToEdge`），手机（最短边 < 600 dp）锁回竖屏、平板不限制方向；
  离开页面时恢复系统栏并解除方向限制。返回键 / 返回手势在全屏时只退出全屏（`PopScope`），再按才离开页面。用按钮进入的，出错时自动退出全屏。
  **手机横着就是全屏**（2026-12-29 用户确认，没有不全屏的横屏）：窗口占满屏幕且为横屏时进入全屏，不锁定方向，转回竖屏即退出。
  正在取详情、加载中、出错、没有剧集时也一样，画面区的内容铺满整屏；没有播放控件的顶栏时，左上角有返回按钮（本文决定）。
  平板与分屏不自动全屏。上面盖着菜单或别的页面时，等关闭后再隐藏系统栏。
  用按钮或返回退出时先锁回竖屏，否则手机还横着会立刻又进全屏；等手机竖起来一次就解除锁定，之后横过来又会自动全屏（2026-12-30 用户确认）。
  锁定期间界面方向不会变，所以由原生读加速度传感器判断：偏离竖直不超过 30° 并保持 500 ms 算竖起来，平放不算（数值由本文定）。
  通道 `io.github.tsumugi/posture`：Dart 调 `start` / `stop`，原生竖起后回调一次 `upright` 并自行停止；只在锁定期间且应用在前台时读，
  不需要权限。Android 用 `OrientationEventListener`，iOS 用 `CMMotionManager`（iOS 15 上强制转屏会改写 `UIDevice.orientation`，不能用它）。
  没有传感器时保持锁定，离开页面才解除。解除后仍遵从系统的方向锁定。
- **屏幕常亮**：用 media_kit `Video` 的 `wakelock`（经 `wakelock_plus`，按播放状态开关，`Video` 销毁时释放）：播放时常亮，
  暂停、播完、出错、离开页面时取消。全屏不另建 `Video`，不影响计数。
- **切到后台**（Android / iOS）：应用进入 `hidden` / `paused` 时暂停，回到前台不自动播放；正在加载时进入后台的，加载完成后立即暂停
  （包括后台播完自动打开下一集）。桌面沿用 media_kit 的默认行为（只在 `paused` 时暂停）。设置「后台继续播放」开启时改为继续播放，见 §6.4.8。
- **字幕**（M4，方案与安全边界见 §6.4.7）：字幕菜单（Windows 在控件条，移动端在画面上）列出「关闭」、`content.subtitles` 中的
  外挂字幕（标签为 `lang`，缺省为“字幕 n”）与流自带的字幕轨（带“（内嵌）”）：HLS 主播放列表声明的字幕轨（`EXT-X-MEDIA:TYPE=SUBTITLES`，
  标签依次为 `NAME`、`LANGUAGE`，由代理登记，#84 起不交给 libmpv），以及单文件容器内的字幕流（MKV / MP4 等，标签为 libmpv 报告的轨道标题 / 语言）；
  都没有时为“内嵌字幕 n”，与前面的轨道同名时附上序号，如 `zh 2`。
  全部由页面自己的字幕层（`VideoSubtitleOverlay`）显示，media_kit 的 `SubtitleView` 与 libmpv 自己的字幕渲染都不用；
  字幕层放在 `Video` 的控件构造器里，因此桌面的窗口全屏路由中同样显示，位于控件之下。
  - 外挂字幕只在选中时才取（每条每集最多一次，结果缓存到换集；换集、离开页面时取消仍在进行的请求），取回后在 Dart 中解析为带有限样式与位置的时间轴。
    加载失败时提示原因并退回“关闭”（不记住），本集不再自动选择其他字幕，播放不受影响。
  - HLS 字幕轨同样在选中时才取（经该流的代理会话，§6.4.7），结果缓存到换流；分片从播放位置所在的那个开始取，边取边显示，
    失败时与外挂字幕相同。容器内的字幕流仍由 libmpv 解码，只读其 `sub-text`。
  - **记住选择（按源）**：用户在菜单中选择后，按源记住“关闭”或所选的标签（应用支持目录 `video_subtitles.json`）。
    换集、重新打开时按记录选择：先找标签相同的外挂字幕，再找名称 / 语言相同的内嵌轨；没有记录或找不到时，选第一条外挂字幕，
    没有外挂字幕则关闭（内嵌轨只在记录指明时才选）。记录的标签没有对应的外挂字幕时，先保持关闭，等当前流开始播放、
    轨道列表确定后再决定（它可能是内嵌轨，不先去取外挂字幕）。记录文件串行写入、经临时文件改名替换。按源而不是全局：各源的语言标签写法不同（`zh` / `中文` / `简体`），
    全局记录难以跨源匹配；是否需要字幕也因源而异（有的源是硬字幕）。
  - **与清晰度 / 换集联动**：换清晰度时外挂字幕保持（同一份时间轴，不重新请求）；内嵌轨属于具体的流，换清晰度后按记住的标签重新自动选择：
    新流有该轨道时选上，没有（如 MP4）时按默认规则，换回原来的流时再选回内嵌轨。换集时按上一条重新选择。
    HLS 字幕轨的列表在新流开始播放后从代理会话读取（播放器此时已取过主播放列表）。没有选中容器内的字幕流时让 libmpv 不选字幕轨（`sid=no`）；
    新流开始播放时总是再设置一次：打开期间轨道列表经历“有 → 空 → 有”，media_kit 记录的当前轨道与 libmpv 实际的 `sid`
    可能不一致（Android 真机上，换集后自动选择的内嵌轨曾经没有字幕）。

**视频详情与播放（布局 2026-12-28 用户确认；没收藏也没看过的先到详情页，2026-12-29 用户确认）**：没收藏也没看过的作品先打开详情页（`VideoDetailPage`，与漫画、小说同用 `MediaDetailPage`），
收藏过或看过的直接打开播放页。播放页上有播放器、作品信息和选集，不必再回详情页。代码：`VideoPage` 决定播哪一集，`VideoPlayerPage` 播放，两者共用外框 `VideoPageFrame`。
外观见 `design/windows.md` §5.9、`design/android.md` §5.9、`design/ios.md` §5.20 的「合并后的视频页」。

- **打开到哪一页**（用户确认，取代原来的「从哪里打开都直接播放」）：从收藏、历史、「继续」、下载打开都直接播放。
  从搜索、源打开时查一次收藏与观看记录（`openVideoItem`）：收藏过或有记录的直接播放，两样都没有的进详情页。
  - 详情页点「开始观看」或某一集进入播放页，返回回到详情页；直接进播放页的，返回回到打开它的地方。从播放页回到详情页后主按钮为「继续观看」。
  - 没收藏的作品，删除历史后又先进详情页。没有播起来的不写历史，也算没看过。读不到收藏或记录时进详情页。
  - 详情页取不到详情时与漫画、小说一样显示出错；离线时已下载的剧集从下载里打开。
- **打开播放页就播**（用户确认）：
  - 播哪一集：地址指定的剧集 → 上次看的剧集 → 当前线路的第一集。从哪里开始：地址的 `pos` → 该集记录的进度 → 0。
  - 看过的视频没有「查看详情」（用户确认）：历史与「继续」的菜单里，视频条目去掉这一项；历史里点封面与点整行相同，都是接着播。收藏封面长按菜单里的「详情」对视频同样去掉（本文决定）。漫画、小说都保留。
  - 播放器在确定要播的剧集之后才创建；在此之前不调用 `content()`、不建代理会话、不注册后台播放与媒体会话。
  - 历史沿用现有规则，由 `VideoProgressRecorder` 在播放中写入；没有播起来的不算看过。
- **地址**：详情页 `/video/:sourceId/:itemId`，播放页 `/video/:sourceId/:itemId/play?ep=<unitId>&pos=<毫秒>`，两个参数都可省略。
  旧地址 `/video/:sourceId/:itemId/play/:unitId?pos=` 重定向到新地址，保留剧集与位置。页内换集不改地址，与现在相同。
- **加载**：详情取到之前，播放器位置显示加载指示器，信息与选集显示骨架；入口带来的标题先显示。知道剧集后即可开始取流，不等封面。
- **出错**：
  - 详情取不到：有下载快照时用快照打开，已下载的剧集可播；没有快照时整页显示出错与「重试」。
  - 播放取不到流：只在播放器位置显示原因和操作，信息与选集照常可用。需要验证或登录时给「打开验证页」，由用户手动完成。
  - 地址指定的剧集已不存在：不播放，播放器位置显示「找不到这一集」，由用户在选集里另选。
- **离开与返回**：全屏在本页内切换，返回先退出全屏。离开本页即停止播放并保存进度。点源名、标签打开别的页面时先暂停，返回后停在原处，不自动继续。
- **换集**：点选集在本页换集；自动下一集、换线路、换清晰度、字幕、后台播放（§6.4.8）的规则都不变。
- **选集**：保留详情页的「倒序」与「已下载」标记；倒序只影响显示，上一集 / 下一集仍按线路原来的顺序。
- **布局**：平板竖屏与 Windows 上，画面与信息（带封面）一起滚动，画面不固定、不为信息缩矮（2026-12-29 用户确认）。
  宽 ≥ 900 时选集在右栏，单独滚动；更窄时选集接在信息下面，也一起滚动。点剧集后滚回顶部，看得到画面（本文决定）。
  画面为 16:9，最高到窗口底部以上 56，露出作品名，看得出下面还有内容（本文决定）。
  手机上播放器固定在顶部，选集在下方滚动。手机横着一律全屏，没有左右排列。分屏时窗口较矮、画面下方不足 144 的，画面、作品名与选集一起滚动，详情面板盖住整页（本文决定）。
- **手机的详情从底部弹出**（2026-12-29 用户确认）：Android 与 iOS 上，窗口宽 < 600 时（断点为本文决定，取自 Material 的紧凑窗口），
  播放器下方依次为作品名与收藏、下载，再是选集；点「详情」从底部弹出面板。
  平板横屏（宽 ≥ 900）把这些放在右栏，画面在左，点「详情」后面板从右边滑入、盖住右栏（2026-12-29 用户确认）。
  平板竖屏与 Windows 没有面板。
  - 打开时选集滚到正在播放的那一集。面板只盖播放器下方，不影响播放；返回先关面板。
  - 面板里为封面、作品名、作者、源名、状态、简介全文、标签与链接。
  - 整部作品只有一集且只有一条线路时不显示选集和「详情」，页面上直接显示封面、简介、标签与链接（本文决定）。
- **Windows**：占满窗口、不带导航窗格；标题栏不再有「详情」按钮（漫画、小说保留）。
- **Windows 画中画**（2026-12-30 用户确认；外观与行为见 `design/windows.md` §5.9「画中画小窗」）：整个应用窗口缩成置顶小窗，不另开窗口、不换播放器，所以播放与代理会话不中断。
  - 不加依赖：在 `windows/runner/window_pip.*`（由 `window_chrome.*` 持有）里直接调用 Win32，经现有的 `tsumugi/window` 通道进入、退出、开始拖动、更新比例。
  - 进入时用 `GetWindowPlacement` 记下位置、大小与最大化状态，退出时用 `SetWindowPlacement` 恢复。全屏由 media_kit 管理，进入前先退出全屏。
  - Dart 侧只在播放页打开它；离开播放页时一定恢复窗口。小窗期间路由不变，标题栏、信息与选集不显示，也不接受拖入的源文件。

**图片加载（M2，`shared/image/`）**：所有源图片（封面、漫画页）经 `SourceImageLoader` 加载：
内存 LRU（编码后字节，默认 64 MB）→ 磁盘 LRU（应用缓存目录 `images/`，默认 512 MB，
键 = sha256(sourceId + url)）→ 该源的 `SourceHttpClient`（因此遵守白名单、限速、默认 headers；
`ImageRef.headers` 随请求发送）。同一图片的并发请求合并，全局并发上限 6；超时 / 连接错误额外重试 1 次，
字节无法解码时清除缓存条目。界面使用 `SourceImageProvider`（`ImageProvider`）或 `SourceImage` / `CoverImage` 组件，
不直接使用 `Image.network`。图片客户端与源实例共用该源的 `SourceSession`（Cookie 与 UA，§5.3）。
**下载进度**（#26）：网络层边读边检查 `maxResponseBytes`（声明的 `Content-Length` 超限时不读响应体，未声明时读到超出的那一块即中止），
并经 `NetRequest.onReceiveProgress` 上报已收字节与 `Content-Length`（只对 2xx 的最终响应；重定向中间响应、错误页不上报）。
加载器把它转为 `ImageChunkEvent`，阅读器页面与 `SourceImage` / 封面的占位用 `ImageLoadingIndicator` 显示确定进度。
已知限制：没有 `Content-Length`、或响应经过内容编码（gzip 等，收到的是解压后的字节）时总长度未知，退回不确定进度；
网络层或加载器重试时进度从 0 重新开始；排队（并发名额 / 限速）期间封面不显示进度，阅读器显示不确定进度。

**漫画阅读器（M2，`features/comic/reader/`）**：路由 `/comic/:sourceId/:itemId/read/:unitId?page=N`
（详情路由的子路由；各段 URL 编码，用 `ComicRoutes.reader` / `comicReaderLocation` 生成，`page` 从 0 开始）；纵向滚动 / 左→右 / 右→左三种模式（偏好存于应用支持目录
`comic_reader.json`）；章节列表取自 `detail(itemId)`。阅读进度不直接写库，经
`comicReaderProgressSinkProvider` 回调交给书架 / 历史层。

**小说阅读器（M3，`features/novel/`）**：路由 `/novel/:sourceId/:itemId/read/:unitId?pos=N`（`NovelRoutes.reader`，
`pos` 为章节内字符偏移，定义见 source-spec §2.2.1）。

- 正文：`novelReaderChapterProvider` 经 `loadNovelChapter`（`shared/novel/novel_chapter_loader.dart`，导出共用）调用
  `content(unitId)` 并按 `nextPageId` 拼接章节内分页；纯文本与受限 HTML 都先转换为 `NovelChapter`（段落 / 图片 / 分隔线块，
  `shared/novel/novel_document.dart`），HTML 按白名单清洗，不经任何 HTML 渲染器。同一 `ruby` 元素内的片段（基字与 `rt`）带相同的分组编号，
  阅读器不区分，导出 EPUB 时据此按原分组还原 `<ruby>`。
- 排版：`novel_layout.dart` 中的 `NovelTextStyles` 统一构造文字（段首缩进两个全角空格），上下滚动模式逐块渲染，
  左右翻页模式用 `TextPainter` 按屏幕逐行分页（`paginateNovel`），改字号 / 窗口大小时重新分页并保持字符偏移。
- 偏好（模式、字号、行距、段距、页边距、字体、主题）存于应用支持目录 `novel_reader.json`。
- 进度经 `novelReaderProgressSinkProvider` 节流写入 `HistoryRepository.recordProgress(position:)`，读到章节末尾时标记已读。

**小说导出（M3，`shared/export/`）**：详情页「导出」（`features/novel/export/novel_export_dialog.dart`）选择格式
（TXT / EPUB）、线路与范围（全部 / 起止章节，`ExportRange`），由 `NovelExportJob` 执行：

- 取正文：逐章调用 `loadNovelChapter`（与阅读器同一套分页拼接与白名单清洗），**严格顺序**、一次只有一个 `content`
  调用；源实例来自 `SourceRuntime`（与 `sourceInstanceProvider` 同一缓存实例），因此限速、白名单、Cookie 与默认 headers
  都由该源的网络层执行。每章重新取实例，源被升级 / 禁用时拿到新状态。
- 单章失败进入 `paused`：用户选择重试 / 跳过 / 跳过所有失败章节 / 取消；`E_CHALLENGE` / `E_LOGIN_REQUIRED` 总是暂停
  （跳过只会让后续章节同样失败），对话框中的 `SourceErrorView` 提供「打开验证页」，完成后自动重试。
  跳过的章节列在结果中，并写进 TXT 头部 / EPUB 书名页。取消立即生效，进行中请求的结果被丢弃。
- 封面（仅 EPUB）经统一图片加载器（`SourceImageLoader`，走该源的网络客户端：白名单、限速、Cookie 与默认 headers）
  取得（按文件头识别 PNG / JPEG / GIF / WebP），失败或不认识则不放封面。
- **正文图片**（仅 EPUB，#25）：正文取完后，按首次出现顺序逐张（一次一张）经同一图片加载器下载，同一地址只下载一次，
  headers 与阅读器相同（`NovelChapter.imageHeaders`）。单张失败、格式不认识、超过单张上限（默认 10 MiB）
  或会使合计超过总上限（默认 100 MiB）的图片保留「［图片：alt］」占位，不影响整本导出；合计达到上限后不再下载其余图片。
  单个响应另受网络层 `maxResponseBytes` 限制。下载期间可取消。
- 文件在后台 isolate 中生成（`Isolate.run`），避免大部头卡住界面。
- **TXT**：UTF-8（可选 BOM，兼容旧版 Windows 记事本），头部为书名 / 作者 / 来源源名 / 导出时间 / 简介，之后逐章
  “标题 + 正文”；段落一行、段首两个全角空格，`rt` 注音丢弃（ruby 只取正文），图片为「［图片：alt］」占位。
- **EPUB 3**：`mimetype` 为首个条目且不压缩（无扩展字段）→ `META-INF/container.xml` → `OEBPS/content.opf`
  （`dc:identifier` 为由 sourceId + itemId 派生的稳定 UUID）、`nav.xhtml`、兼容 EPUB 2 的 `toc.ncx`、`style.css`、
  可选封面页、书名页、每章一个 XHTML。正文由 `NovelChapter` 重新生成，`body` 内只使用 source-spec §2.2.1 白名单中的标签、
  不带属性（`img` 的 `src` / `alt` 除外）。已下载的正文图片写为 `OEBPS/images/img-NNNN.<ext>`、在 OPF manifest 中登记
  （id `img-NNNN`，`media-type` 按文件头），正文中为 `<div><img src="images/…" alt="…"/></div>`；其余图片为占位文字。
- **保存**：`ExportSaver`（默认 `file_picker` 的 `saveFile`）：桌面端为保存对话框；Android 为系统“创建文档”
  （SAF）；iOS 为文件 App 导出界面。文件名由书名生成，替换 `\ / : * ? " < > |` 与控制字符、避开 Windows 保留名、限长 80。

### 5.3 人机验证 / 登录（M3）

网络层检测到挑战（如 403/503 + 特征）或源脚本主动请求时，弹出 WebView 让**用户手动**完成，
完成后将 Cookie 回写到该源的 Cookie 域并重试请求。客户端不自动破解验证码，也不在 WebView 中
自动填写、点击或注入任何脚本（只执行两段只读脚本：读取 `navigator.userAgent`，以及源声明的网页存储键）。

**WebView 选型（2026-11）：[`flutter_inappwebview`](https://pub.dev/packages/flutter_inappwebview) 6.2.0-beta.3（Apache-2.0）。**

使用 beta 的原因：最新稳定版 6.1.5（2024-10）在当前工具链上无法构建——Android 插件使用了新版 AGP 已拒绝的
`proguard-android.txt`，6.2.0-beta.3（2026-02）已改为 `proguard-android-optimize.txt`。Windows 上插件经 C++/WinRT
引入 `<experimental/coroutine>`，VS 2026 默认报错 STL1011，`windows/CMakeLists.txt` 按 MSVC 提示定义了
`_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`。上游发布含这些修复的稳定版后应切换回去（[#27](https://github.com/Shiroha23/Tsumugi/issues/27)）。

| 包 | Win / Android / iOS | 读取 HttpOnly Cookie | 拦截主框架导航 | 自定义 UA | 许可证 | 结论 |
|---|---|---|---|---|---|---|
| **flutter_inappwebview** ✅ | ✓（WebView2）/ ✓ / ✓ | ✓ Windows 经 CDP `Network.getCookies`，Android `CookieManager`，iOS `WKHTTPCookieStore` | ✓ `shouldOverrideUrlLoading` | ✓ | Apache-2.0 | 选用；稳定版停在 2024-10（6.2 仍为 beta），风险见下 |
| webview_flutter | ✗ / ✓ / ✓ | 只能写不能读 | ✓ | ✓ | BSD-3 | 无 Windows |
| webview_windows | ✓ / ✗ / ✗ | ✗（无 Cookie 读取 API） | 部分 | ✓ | BSD-3 | 只有 Windows，且需与 webview_flutter 拼两套实现 |
| desktop_webview_window | ✓（独立窗口）/ ✗ / ✗ | ✗ | ✗ | — | Apache-2.0 | 只有桌面 |

Apache-2.0 与 GPL-3.0 兼容；Windows 构建时由插件的 CMake 经 NuGet 拉取 WebView2 SDK（BSD-3）、WIL（MIT）
与 nlohmann/json（MIT），因此**构建机需要 `nuget.exe` 在 PATH 中**（GitHub 的 `windows-latest` 镜像自带；
本机可 `winget install Microsoft.NuGet`）。运行时需要系统已安装 WebView2 Runtime（Windows 11 自带），缺失时页面给出提示。
风险：上游稳定版发版放缓。缓解：插件只出现在 `shared/webview/` 的两个文件中
（`inappwebview_page.dart`、`inappwebview_cookie_store.dart`），其余代码依赖可注入的
`WebViewLauncher` / `WebCookieStore` 接口，必要时可换实现。

**组成（`shared/webview/`）**

```
SourceErrorView「打开验证页」 ─┐                 ┌─ WebViewLauncher（真实：推入 SourceWebViewPage）
                               ├▶ SourceVerifier ┤
tsumugi.ui.openWebView ────────┘   （单飞 / 节流） └─ WebCookieStore（真实：flutter_inappwebview CookieManager）
   (WebViewScriptUi)                     │
                                         ▼
                                SourceSession（按源：Cookie Jar + UA）◀── 源实例与图片的 DioSourceHttpClient 共用
```

- **按源会话** `SourceSession`（`core/network/source_session.dart`）：一个源的 Cookie Jar、
  WebView 同步来的 User-Agent、最近一次检测到挑战的地址。`SourceSessions`（`sources/session/`）
  按 sourceId 提供同一个会话，**源实例（声明式 / 脚本）与图片加载器的客户端共用它**，因此登录 / 验证
  Cookie 对图片同样有效。源被删除时丢弃其会话。会话按源持久化，重启后登录 / 验证状态仍有效，见下方「会话持久化」。
- **会话持久化**（[#21](https://github.com/Shiroha23/Tsumugi/issues/21)）：`SessionPersistence`（`core/network/session_persistence.dart`）
  把每个源的 Cookie、登录令牌与 WebView 同步来的 User-Agent 存为**一个源一个文件**：
  `<应用支持目录>/source_sessions/<sourceId 的 UTF-8 字节的 sha256>.json`（应用支持目录不会被系统当作缓存清理；
  文件名定长，不受 sourceId 长度影响——清单不限制 id 长度，直接编码可能超过 255 字符的文件名上限；
  也避开 `..`、Windows 保留名与大小写不敏感的文件系统带来的冲突）。
  - 选型：不用 `cookie_jar` 自带的 `PersistCookieJar`——它按主机分多个文件、非原子写入、并发写可能交错，
    读到损坏文件时抛异常；也不放进 drift，Cookie 读写频繁且与业务数据无关，单独的小文件更易隔离与删除。
    内存中仍是 `cookie_jar` 的 `DefaultCookieJar`，外面依次包 `PersistingCookieJar`（读写前等待加载、写后落盘、
    读取时剔除并清理已过期的 Cookie）与 `SecureCookieJar`（Secure Cookie 不经 http 发送）。
  - 隔离：每个 `SourceSession` 只读写自己 sourceId 对应的文件，Jar 实例不共享；WebView 同步
    （`importCookies`）与响应 `Set-Cookie`、`tsumugi.cookies.set` 都经同一个 Jar，因此都会持久化。
  - 写入：每次变更后把**整个会话的当前快照**写到临时文件再重命名替换（原子写）。同一源的读、写、删除
    在一个队列里串行执行；排队中的写入合并为一次，执行时取最新快照，所以并发写入不会丢数据。
    写入失败只记日志，不让请求失败。
  - 内容：会话 Cookie（无过期时间）也持久化（登录 Cookie 常是会话 Cookie）；写入 Jar 时把 `Max-Age` 换算为绝对过期时间
    （RFC 6265 §5.3：`Max-Age` 优先于 `Expires`），并把过期时间限制在 400 天内（RFC 6265bis 的上限，也避免超出 `DateTime` 范围）；
    已过期的 Cookie 在加载、读取与写入时都会被丢弃，加载时丢弃了条目会立即改写文件。
  - 损坏：文件无法解析时删除该文件、记录日志并从空会话开始；单个无效 Cookie 只跳过该条。
  - 生命周期：源被删除时关闭其会话（之后的写入被忽略）并删除文件——源页面删除时直接调用，
    不依赖会话管理器此前是否已创建；registry 推送的删除同样处理。应用启动后第一次读到已安装源列表时，
    清理不属于任何已安装源的文件（及残留的临时文件）；是否保留在每个文件真正删除前（该源的队列中）重新判断，
    列目录期间新安装的源不会被误删。源升级 / 覆盖安装不改变 sourceId，会话保留。
    源页面每个源的菜单提供「清除 Cookie 与登录状态」：清空该源的 Cookie、UA、网页存储值与最近挑战地址并删除文件。
- **打开**：地址必须在该源的 `HostPolicy` 白名单内。`SourceErrorView` 打开的是最近一次触发挑战的地址
  （网络层检测到挑战时记录在会话中），没有时为 `baseUrl`；脚本打开的是它给出的地址。
  源页面菜单「登录 / 打开网页」（[#59](https://github.com/Shiroha23/Tsumugi/issues/59)）经
  `SourceVerification.openLoginPage` 打开清单的 `loginUrl`（缺省 `baseUrl`；清单校验已保证在白名单内，打开前再按
  `HostPolicy` 检查一次，不通过则报 `E_HOST_NOT_ALLOWED`），与「打开验证页」走同一个 `SourceVerifier`（用户主动发起，
  不受脚本节流限制，与进行中的验证页单飞），完成后只提示已保存 Cookie，不重试任何请求。
- **导航限制**：主框架导航到白名单外（或非 http(s)）的地址时取消导航，页面顶部提示被阻止的主机；
  若某个平台未经 `shouldOverrideUrlLoading` 就开始加载（如部分重定向），`onLoadStart` 立即停止加载并显示同样的提示。
  子资源与 iframe 不受限制（验证组件常来自第三方主机），但它们的 Cookie 不会被同步。
- **完成**：用户点「完成」，或主框架**加载完成**的地址匹配 `doneWhenUrlMatches`（只对白名单内的地址判断，
  求值期间若已导航到别处则忽略；正则在后台 isolate 中串行求值、限时 1 s，超时则不再自动判断，
  避免恶意正则卡住界面）。点关闭为取消（读取 UA 期间仍可取消，读取限时 2 s）。
  **Cookie 在页面关闭前同步**（WebView 仍存活）：同步失败时页面不关闭，提示用户重试「完成」或取消，
  不会把读取失败当作 0 个；写入登录令牌时提示数量。同步期间暂时禁用取消。同步后清空该页面的 Cookie，页面 pop 后
  再等其销毁、清空全局存储一次，退出动画中的旧页面之后的写入不会留给下一个源。
- **Cookie 同步**：页面关闭前对「`baseUrl`、`allowedHosts` 中的非通配主机、本次访问过的白名单内地址」逐个读取 WebView
  中会发往该地址的 Cookie（含 HttpOnly），以**主机限定**（不带 Domain）、保留 Path / 过期时间 / Secure /
  HttpOnly 的形式写入该源的 Cookie Jar（`SourceSession.importCookies`，非白名单地址一律拒绝）。
  平台没给出的属性按收紧方向补全：Path 取读取时的地址路径，经 https 读到的视为 Secure
  （Android 缺少 `GET_COOKIE_INFO` 时只返回 name / value）。`SourceSession` 的 Jar 包装为 `SecureCookieJar`，
  修正 `cookie_jar` 会把 Secure Cookie 发往 http 的问题（每一跳重定向同样生效）。
  Windows 上经该页面自己的 WebView2 调用 CDP `Network.getCookies` 读取（失败时报错）；不用插件的 `CookieManager`，
  因为它经临时 WebView2 读取，页面销毁后常以 `ERROR_NOT_READY` 失败且只返回空列表（M3 手动测试中发现）。
  同一主机上的同名、同 Path Cookie 只写入一次。
  因为 WebView 的 Cookie 存储是全局的，**打开前与结束后都清空 WebView 的 Cookie**（Windows 上插件报告清空失败时不打开验证页；Android 的返回值只表示是否删掉了 Cookie，不作判断），
  所以一个源的验证页看不到、也同步不到其他源留下的 Cookie。代价：每次打开验证页都从空白状态开始
  （源 Cookie Jar 中已有的 Cookie 不会预先放进 WebView）。网页存储（localStorage 等）的清空见下一条。
- **网页存储令牌**（source-spec §5.1）：清单声明了 `loginStorageKeys` 的源，在登录页中按以下方式读取令牌。
  - 读取：主框架每次加载完成（`onLoadStop`）时，以及「完成」同步 Cookie 之前，若主框架地址的主机在白名单内，
    在主框架中执行一段只读脚本，对每个声明的键调用 `localStorage.getItem`。脚本将类型不符或超过 8192 码元的值标为无效。
    Android / iOS / Windows 都只对主框架求值。Dart 在解码前限制 JSON 长度，解码后检查结构和声明的键，再按 source-spec §5.1
    校验值的长度与可见 ASCII 范围，无效项丢弃并提示键名。单次读取限时 2 s，前后均检查主框架地址在白名单内且 origin 一致。
    同时最多有一次读取进行中、一次待执行；连续加载只保留最近的待执行请求，「完成」替换待执行项并等待最后一次读取。
    页面可以改写 `Storage.prototype`，所以读到的值只当作“该站点愿意给出的数据”，不据此做任何其他判断。
  - 页面内暂存“本次读到的最新值”，只在「完成」时随 Cookie 一起写入 `SourceSession`（取消不写）；
    「完成」时的最后一次读取失败不阻止关闭，只用之前读到的值，并提示。
  - 保存：`SourceSession` 增加 `loginValues`（键 → 值），写入时覆盖同名键、保留其他键；与 Cookie、UA 在同一个会话文件中
    原子写入。会话文件沿用原有版本，新增可选的 `loginValues` 字段，加载时跳过无效项。源升级 / 覆盖安装后，按新清单删除不再声明的键；
    清单暂时无法解析时保留原值。会话值不进 WebDAV 同步。
  - 使用：声明式引擎渲染请求 `headers` 时提供 `login.<key>` 变量（只在请求头中提供，URL / 请求体中不提供）；
    带有这类值的请求头在网络层标记为敏感，跨主机重定向时与 `Authorization` / `Cookie` 一样剥离，调试日志和请求错误信息中打码。
    脚本引擎增加宿主函数 `tsumugi.login.get`（非交互路径，不暂停计时），在主 isolate 中读 `SourceSession`，
    只返回声明过的键。脚本自行把值放入请求，客户端沿用现有的跨主机重定向规则，剥离 `Authorization` 与 `Cookie`。
    脚本作者需避免将值放入自定义请求头后跨主机重定向。
  - **清空网页存储**：打开登录页前与结束时，按平台清理 WebView 的网页数据
    （localStorage、sessionStorage、IndexedDB、Cache Storage 等），**对所有源都做**，不只针对声明了 `loginStorageKeys` 的源——
    否则未声明的源留下的数据也可能被下一个声明了同一主机的源读到。Android（`flutter_inappwebview_android` 1.2.0-beta.3）调用
    `WebStorageManager.deleteAllData`。Android 上无法确认清理完成；隔离依赖系统 WebStorage 在下一次页面加载前完成删除。
    真实 WebView 集成测试 `integration_test/login_storage_test.dart` 覆盖同主机、不同源的隔离。
    iOS（`flutter_inappwebview_ios` 1.2.0-beta.3）调用 `WebStorageManager.removeDataModifiedSince`，以 Unix epoch 和 `WebsiteDataType.values` 清理。
    Windows（`flutter_inappwebview_windows` 0.7.0-beta.3）先以 `about:blank` 创建 WebView2，以 CDP `Storage.clearDataForOrigin`
    （`storageTypes` 为 `all`）清空起始地址、baseUrl、非通配主机的 HTTP / HTTPS origin，以及应用支持目录中记录的全部待清理 origin。
    主框架导航放行前记录新 origin；若插件先发出加载开始事件，则在该事件中补记。记录是原子写入的 JSON 字符串数组，只包含 origin。
    完成或取消时先离开当前网页再清理，成功后移除已清理的记录。路由直接移除时尽力清理，由下次打开补清。
    清理最多同时发出 8 个 CDP 调用，单次打开前或关闭时的清理共限时 10 s，取消也适用。
    崩溃恢复最多保留 512 条 origin（单条最多 2048 个字符），超出条数时丢弃最旧项并记日志，损坏记录按空重建。插件若跳过导航拦截，
    加载开始事件只能补记，应用在补记前退出仍可能留下数据。第三方 iframe 的隔离依赖 Chromium 的存储分区（未在本项目中验证）。
    打开前清理失败时阻止加载起始页。脚本打开过页面即记录冷却；关闭前清理失败时提示并记日志，Cookie 与令牌已同步时返回 true，
    尚未同步时抛出 `E_UNSUPPORTED`。
- **User-Agent**：清单 `headers` 设置了 `User-Agent` 时，WebView 使用同一个 UA；否则完成时读取 WebView 的
  `navigator.userAgent` 记入会话，此后该源（含图片）未显式指定 UA 的请求都带上它
  （优先级：请求 headers > 清单 headers > 会话 UA）。限制：只同步 UA 字符串，TLS / HTTP2 指纹、
  `Sec-CH-UA` 等客户端提示仍与浏览器不同，部分站点的验证 Cookie 可能依然失效，此时只能放弃该站点，
  客户端不做进一步的伪装。
- **并发与节流**（`SourceVerifier` + `WebViewThrottle`）：同一时刻只显示一个验证页；用户发起的同源请求共用
  进行中的那一次（脚本发起的不共用）。脚本发起的打开另有限制：应用不在前台、已有验证页打开（含用户打开的）、该源上次**由脚本打开的**验证页关闭后 30 s 内
  （用户取消后为 2 min）都直接以 `E_CHALLENGE` 拒绝而不弹窗（用户主动打开的、未能显示的不计入冷却）；单次入口调用最多一次 `openWebView`（第二次 → `E_LIMIT`）。
  用户点击「打开验证页」不受节流限制。`ui.toast` 每源每 2 s 最多一条，应用不在前台时丢弃。
- **错误码**：用户取消 → `E_CHALLENGE`；平台不支持 WebView / 缺少 WebView2 Runtime → `E_UNSUPPORTED`。
  `SourceErrorView` 对 `E_CHALLENGE` 与 `E_LOGIN_REQUIRED` 显示「打开验证页」，完成后自动调用重试回调；
  搜索、详情、阅读器复用同一入口（`openSourceVerification`）。
- **等待时长**（#23）：`openWebView` 进行中时引擎暂停单次调用的 30 s 总时长，改按单独的 10 min 上限
  （`ScriptLimits.interactiveTime`）计时，见 source-spec §4.4；只在没有其他宿主请求未完成时暂停，与之重叠的请求照常计时。worker 内的 `QuickJsScriptRuntime` 与主 isolate 的看门狗
  各自计时（交互式路径为 `interactiveHostPaths`），看门狗是否暂停只由主 isolate 自己执行该宿主函数决定。
  超过上限时验证页仍保持打开，用户完成后 Cookie 照常写回，但这次调用以 `E_LIMIT` 失败。
- **界面层超时**（[#65](https://github.com/Shiroha23/Tsumugi/issues/65)）：搜索 / 发现页的超时（`searchTimeoutProvider` /
  `exploreTimeoutProvider`，30 s）经 `runSourceCall`（`sources/source_call.dart`）执行：
  - `ScriptSource` 实现 `UserWaitReporting`，`ui.openWebView` 进行中时 `waitingForUser` 为 true；此期间界面超时暂停
    （排在这次等待之后的同源调用同样暂停），等待用户本身仍受 `interactiveTime` 限制。
  - 等待状态按调用归属：只统计当前进行中的入口调用发起的 `openWebView`；调用结束（含取消、超限）后即使验证页仍开着也不再算等待。
    等待结束后界面超时重新给出完整的 30 s（用户刚完成验证，后续带新 Cookie 的请求不应因此前用掉的时间而被取消）。
  - 超时后取消这次调用：`SourceCallTicket` 经 zone 传给源，`ScriptSource` 在入口调用开始时读取；排队中被取消的调用不再执行，
    执行中的调用经 `IsolateScriptRuntime.cancelCurrent` 中止（worker 内 JS 运行时重建，进行中的请求随调用作用域取消），
    该源的串行队列随即释放。worker 正在同步执行 JS 时取消在这段 JS 结束（最长 `cpuTime`）后生效；worker 无响应时
    取消不会生效，队列要等看门狗放弃 worker（`wallTime + hangGrace`）才释放。
    声明式源将票据接到每个 HTTP 请求上，排队、连接或读取中的请求随票据取消而中止，调用以取消失败。声明式源的调用没有串行队列。
  - 新一轮搜索、换源 / 换分类或页面销毁时，上一轮仍在进行的调用同样被取消。
  - 错误：`SourceCallTimeoutException`；本次调用自己打开过验证页时（`awaitedUser`，排在别的调用之后等待不算）
    显示「验证后仍然超时」并提供「打开验证页」。
- 测试中用假的 `WebViewLauncher` / `WebCookieStore`，不启动真实 WebView；手动验证用
  `tool/mock_server` 的 `/challenge/page`、`/login` 与 `test/fixtures/sources/mock_comic_gated*.json`。

### 5.4 网络层（M1）

`lib/core/network/` 提供按源隔离的 HTTP 客户端，声明式引擎与脚本宿主 API（`tsumugi.http` /
`tsumugi.cookies`）共用同一抽象：

- `SourceHttpClient`（接口）/ `DioSourceHttpClient`（dio + cookie_jar 实现）：按源构造，持有该源的默认 headers、
  超时与 `HostPolicy`；Cookie Jar、UA 与**限速令牌桶**在按源的 `SourceSession` 中（`SourceSessions.of(sourceId)`）。
  同一源的源实例、图片加载与每次播放的媒体代理客户端都用同一个会话，因此共用同一个令牌桶（source-spec §5）；
  不同源的会话（Cookie、UA、令牌桶）互不相通。重定向由客户端逐跳处理以便对每一跳做白名单检查；行为细则见 source-spec §5。
- **限速**（`TokenBucket`，FIFO，排队期间可取消且不消耗令牌）：会话按 `RateLimitConfig` 的取值各保留一个桶——源升级改了
  `rateLimit` 时，按旧清单构造、尚未关闭的客户端（图片客户端失效后延迟 30 s 关闭）继续用旧桶，新客户端用新桶，二者不会互相重置。
  请求分两条**通道**（`RateLimitLane`）：`source`（默认，`request` 只用它）计入清单的 `rateLimit`；`media` 只经
  `openStream(lane: media)` 使用，计入每个源单独的固定媒体配额（`SourceSession.mediaRateLimit`，突发 10、每秒 10）。
  媒体代理与视频下载器的 HLS 分片和密钥请求均使用 `media`。媒体代理确认是媒体后的单文件区间请求、视频下载器的单文件区间续传也使用该通道。
  脚本与声明式规则无法选择通道。
  图片加载器全局最多 6 个下载并发，因此源实例的请求在共用队列中最多排在几个图片请求之后。
- `SourceNetworkConfig`：纯 core 类型；由清单生成的函数 `networkConfigFromManifest` 位于
  `lib/sources/network_error_mapping.dart`（core 不依赖 sources）。
- 错误统一为 `NetworkException(kind)`，`NetworkErrorKind` 与 source-spec §6 错误码一一映射
  （`NetworkException.toSourceException()`，同样在 sources 一侧）。
- **响应文本解码**（`NetResponse.text` / `decodeText`，实现在 `lib/core/encoding/`）：按显式 `charset` → BOM →
  `Content-Type` 的 charset → HTML `<meta>` / XML 声明（只看响应体前 4 KB）→ utf-8 识别编码，规则见 source-spec §5。
  声明式引擎、脚本 `tsumugi.http`（`text` / `json`）与小说阅读 / 导出（正文来自同一请求）都经此路径；
  `responseType: "bytes"` 与图片直接取原始字节，不受影响。不认识的 charset 跳过并记录调试日志（`tsumugi.network`）。
- **HTTP/2**（§6.5）：`DioSourceHttpClient` 默认的传输层是 `NegotiatingHttpAdapter`：`https` 经 ALPN 协商，
  选中 `h2` 时走 `package:http2`，否则交给 dio 的 `IOHttpClientAdapter`（dart:io，HTTP/1.1）；`http` 一律走后者。
  两条路径共用同一个 `SourceConnector` 建立 TCP / TLS 连接，测试用它把虚构主机名接到本地 mock 服务器并信任测试证书。
  构造时显式传入 `adapter` 的客户端（现有测试）不受影响，仍只用 HTTP/1.1。
- `ChallengeDetector` 只做检测（状态码 + 响应头 / 页面特征），命中时上报 `E_CHALLENGE`。
- 测试与规则调试使用 `tool/mock_server/`（纯 Dart，页面在 `test/fixtures/mock_site/`）。
  测试中通过自定义 `HttpClientAdapter` 把 `comic.example.com` 等虚构主机名的连接接到本地随机端口，
  白名单仍按真实主机名检查；手动调试：`dart run tool/mock_server/main.dart --port 8080`。
- **明文 http**：Android（`android:usesCleartextTraffic="true"`）与 iOS（`NSAllowsArbitraryLoads`）
  均允许 http，因为不少源站点只提供 http；访问范围仍由每个源的 `HostPolicy` 白名单限制，
  安全边界不依赖传输层。Secure Cookie 不会经 http 发送（`SecureCookieJar`，§5.3）。
- **真机调试**：`dart run tool/mock_server/main.dart --host 0.0.0.0` 监听局域网，并只打印实际访问得通的本机地址（排除已断开网卡的残留地址与代理虚拟网卡 198.18.0.0/15）；
  手机浏览器打开 `http://<电脑局域网 IP>:8080/sources/`，复制虚构源 JSON 导入应用——
  `/sources/<文件名>` 会把虚构源里的 `http://127.0.0.1:8080` 换成请求所用的地址；命令行启动的服务器
  还会把页面 / JSON 中虚构的图片主机 `http://img.example.com` 换成请求地址，封面与漫画页才能显示
  （`MockServer.rewriteFictionalHosts`，单元测试不开启）。
  Windows 防火墙首次会询问是否允许 dart 接受入站连接。

#### CI 检查范围

`.github/workflows/ci.yml` 先看改了哪些文件，再决定跑哪些检查（规则在 `tool/ci/changed_targets.sh`，测试为 `test/tool/changed_targets_test.dart`）：

| 改动 | 格式 / 分析 / 测试 | 构建安装包 |
|---|---|---|
| 文档（`docs/`、`*.md`、`LICENSE`） | — | — |
| 测试（`test/`、`integration_test/`、`test_driver/`） | ✓ | — |
| `android/`、`lib/` 下的 `material_*.dart` | ✓ | Android |
| `windows/`、`lib/` 下的 `fluent_*.dart` | ✓ | Windows |
| `ios/`、`lib/` 下的 `cupertino_*.dart` | ✓ | iOS |
| 其他任何文件（共用代码、依赖、`assets/`、流程文件等） | ✓ | 三个平台 |

- 推送 main 时与 main **上次通过 CI 的提交**比较，中间被取消或失败的提交的改动会一起算进来，不会漏检。
- 发版前改版本号会动 `pubspec.yaml`，三个平台都会重新构建；打标签前要求该提交的 4 项检查都实际运行并通过（跳过的不算）。

#### 设备与模拟器上的集成测试

`integration_test/` 在真实平台上运行完整应用或原生部分，**移动端以模拟器为先**，真机只留给视频播放与 release 实测：

| 文件 | 覆盖 | Windows | Android 模拟器（x86_64） | iOS 模拟器 | 真机 |
|---|---|---|---|---|---|
| `app_flow_test.dart` | 真实路由与引擎：加载 JS 脚本源 → 搜索 → 详情 → 漫画阅读器翻页（漫画页经源的图片客户端加载）；小说阅读器翻页模式翻到下一章；导出 TXT / EPUB | ✓ | ✓（本机 + CI） | CI | — |
| `script_stack_depth_test.dart` | QuickJS 原生库加载与栈上限；release 下测深度（文件头注释） | ✓ | ✓（本机 + CI） | CI | Android release 实测 |
| `video_playback_test.dart` | 真实 libmpv 经媒体代理播放（§6.4.2） | ✓ | ✓（本机 + CI，2026-12 起；见下） | CI（2026-12 起，软件渲染） | Android（硬解） |
| `video_page_screens_test.dart` | 视频页（§5.2「视频详情与播放」）：真实播放、详情面板、换集、返回，逐个截图 | ✓（三个平台的样式） | ✓（本机，安卓样式；用 `adb exec-out screencap` 截整屏） | — | — |
| `libmpv_version_test.dart` | 随包 libmpv 的版本与 mpv 选项（§6.4.6 第 2 项） | ✓ | ✓（本机 + CI） | CI | — |
| `libmpv_env_proxy_test.dart` | 环境变量 `http_proxy` 不影响播放器（#95） | ✓ | ✓（本机 + CI） | CI | — |
| `hls_direct_open_test.dart` | 不经 `openVideo` 的重新打开、直接打开 HLS，只记录用时（#49 的观察，现象变化不算失败） | ✓ | — | CI | — |
| `download_offline_test.dart` | 下载漫画章节与带插图的小说章节 → mock 服务器断网 → 从「我的 › 下载」离线阅读（§4.5） | ✓ | ✓（本机 + CI） | CI | — |
| `video_download_offline_test.dart` | 视频详情「下载」一集（AES-128 HLS + 字幕轨 + 外挂字幕）→ 断网 → 本地来源会话返回明文分片与字幕；Windows 上另在播放页离线播放并选字幕（§4.5.1） | ✓ | ✓（本机 + CI，不播放） | CI（不播放） | — |

- **mock 服务器**（`integration_test/test_mock.dart`）：桌面上在测试进程内启动；设备 / 模拟器读不到电脑上的 `test/fixtures/`，
  改为连接电脑上以 `--test-control` 启动的服务器（经 `/__test/*` 取测试数据、读请求记录、`/__test/offline` 模拟断网）。所有 HTTP 连接都经自定义连接接到它，
  虚构主机名照常可用，白名单仍按虚构主机名检查。
- **本机运行**：

  ```bash
  flutter test integration_test/app_flow_test.dart -d windows

  # Android 模拟器 / 真机（adb reverse 比局域网稳定）；iOS 模拟器与电脑共用网络，不需要 reverse
  dart run tool/mock_server/main.dart --port 8081 --test-control
  adb reverse tcp:8081 tcp:8081
  flutter test integration_test/app_flow_test.dart -d <设备> --dart-define=TSUMUGI_MOCK_SERVER=127.0.0.1:8081
  ```

  `flutter test -d <设备>` 只支持 debug；profile 用 `flutter drive --profile --driver=test_driver/integration_test.dart --target=...`。
- **发布包不含测试代码**：Flutter 的 iOS release 构建不会排除 `dev_dependencies` 里的插件（Flutter 3.47.7 的工具源码注明尚不支持），
  `integration_test` 的原生代码会进入安装包。CI 与 `release.yml` 在构建前运行 `tool/release/drop_ios_test_plugins.sh` 去掉它，构建后用
  `tool/release/check_ios_no_test_code.sh` 检查整个 `Runner.app`。
- **导出**：系统保存界面（SAF / 文件 App）无法自动操作，测试把 `exportSaverProvider` 换成写入临时目录的实现，只校验生成的文件；
  真正的保存 / 分享界面仍需真机确认（#31）。
- **x86_64 模拟器**（2026-11 实测，Android 37 x86_64）：QuickJS 原生库与 libmpv 都能构建并加载。media_kit 检测到模拟器后强制软件渲染；
  2023 版的 libmpv 的视频输出无法创建 GLES 2 EGL 上下文（`Could not create EGL context for GLES 2.x`），视频播放只能在真机上测。
  **2026-12 换成自建 libmpv（§6.4.6 第 2 项）后模拟器上可以播放**（`vo=gpu`），`video_playback_test.dart` 在 `Medium_Phone_API_37.0` 上通过；
  硬解（MediaCodec）仍只能在真机上测。
- **CI**（`.github/workflows/device-tests.yml`）：Android 模拟器（ubuntu runner + KVM，API 35 x86_64）与 iOS 模拟器（macos runner）
  各一个任务，运行上表标为 CI 的测试；mock 服务器由 `tool/ci/start_mock_server.sh` 在 runner 上启动。只在推送 main 与手动触发
  （`workflow_dispatch`）时运行，**不是必须通过的检查**，不拖慢 PR；失败时上传 mock 服务器日志。
  iOS 上每换一个测试文件都要重新跑 Xcode 构建，所以 `tool/ci/run_device_tests.sh` 在那里把全部文件合成一个再运行（`COMBINE_TESTS=1`），
  只构建一次；所有测试因此共用一个应用进程，每个测试结束时要还原自己改过的全局状态。Android 仍逐个文件运行。

已知限制：不支持 EUC-JP / ISO-2022-JP（缺 JIS X 0212 索引与有状态解码器，遇到时按 utf-8 解码并记录日志）；
请求方向仍只用 UTF-8 编码（模板 `{{keyword}}` 的 URL 编码、表单与请求体），只接受 GBK 编码参数的站点暂无法搜索。
Cookie Jar 在按源的 `SourceSession` 中，按源持久化在应用支持目录（§5.3「会话持久化」）。

### 5.5 脚本源（M1）

`lib/sources/script/` 的 `ScriptSource`（`engine: "script"`）执行模型：

```
主 isolate                                          worker isolate（每个源一个）
ScriptSource ─ 串行入口调用 ─▶ IsolateScriptRuntime ═ load/call ═▶ QuickJsScriptRuntime
  │ ScriptCallScope（请求计数 / 取消）   │ 看门狗                     │ prelude 组装 tsumugi
  ▼                                    │                          │ crypto.* / html.*（同步）
ScriptHost：http / storage / cookies ◀═ host 请求（脚本侧 Promise）═┤
            ui.openWebView                                          │
            log.* / ui.toast ◀════════ notify（发出即忘）═════════════┘
```

- `IsolateScriptRuntime`（`core/engine/script/`）实现不变的 `ScriptRuntime` 接口。宿主函数分三类：
  主 isolate 异步执行的（脚本侧为 Promise）、发出即忘的通知（同步返回），以及由 `WorkerHostFactory`
  在 worker 内构造、可同步返回的（`crypto`、HTML 句柄）。主 isolate 只接受当前进行中的调用发来的宿主请求。
- **prelude**：`QuickJsScriptRuntime` 可接受一段受信任 JS（`(raw) => api`），把冻结的原始宿主对象包装成公开的
  `tsumugi`；`HtmlNode` 由此用句柄实现（source-spec §4.2.1），原始句柄函数对脚本不可见。`tsumugi.source` 作为常量嵌入 prelude。
- **看门狗与重建**：每次加载 / 调用在 `wallTime + hangGrace`（默认 5 s）内无回应即判定 worker 卡死，调用以 `E_LIMIT`
  失败，worker 被丢弃，下一次调用新建 worker 并重新加载脚本；worker 意外退出（未捕获异常等）同样以 `E_LIMIT` 失败并在下次重建。
- **暂时停用**（[#29](https://github.com/Shiroha23/Tsumugi/issues/29)）：被放弃的 worker 可能仍占着线程（见 §6.1），因此看门狗放弃 worker 后，
  该源在 `hangCooldown`（默认 2 min）内不新建 worker；被放弃、尚未退出的 worker 在一个源达到 `maxStuckWorkers`（2）个
  或全进程达到 `maxStuckWorkersGlobal`（4）个时也不再新建，直到其中有 worker 退出（经独立的 onExit 端口得知）。
  - 记录按 `hangKey`（脚本源为 `script:<sourceId>`，声明式 `js:` 为片段模块源码）保存在**进程级**的表里，不随实例释放清零；
    首次加载与重建都检查，所以加载阶段卡住后反复新建实例（失败的创建不缓存）、换设置重建实例同样受限。
  - 停用期间 `ScriptSource` / 声明式源的调用以 `SourceSuspendedException`（`SourceException` 的子类，`E_LIMIT`）立即失败：
    本源原因显示「某源暂时不可用」并建议禁用或删除；全进程原因（可能来自其他源）显示「暂时无法启动脚本源」，不归咎于本源。
    后者意味着多个卡死的源可以暂时阻止其他脚本源**新建** worker（已在运行的 worker 不受影响），这是为限制线程占用做的取舍。
  - 条件解除后下一次调用自动重建；重建时重新加载超限 / 再次卡住不会作废实例，冷却后可再试。
  JS 层面的超限（CPU、总时长、内存）仍由 worker 内的 `QuickJsScriptRuntime` 自行中断与重建，worker 本身保留。
- **每次调用的作用域**：`ScriptHost.begin()` 为每次入口调用建立 `ScriptCallScope`，`tsumugi.http.*` 据此计数（上限 50）
  并共享一个 `NetCancellation`；调用结束即取消未完成的请求。
- `tsumugi.ui` 通过可注入的 `ScriptUi`（`scriptUiProvider`）实现，默认 `UnavailableScriptUi`（WebView → `E_UNSUPPORTED`），
  应用启动时覆盖为 `shared/webview/` 的 `WebViewScriptUi`。WebView 完成后经 `WebViewRequest.session`
  （本源客户端的 `SourceSession`）回写 Cookie，见 §5.3。
- `ScriptSourceFactory` 为每个源创建使用该源 `SourceSession`（§5.3，与图片加载共用 Cookie Jar）的 `DioSourceHttpClient`，存储用 `DriftSourceStorage`。
  创建出的 `ScriptSource` 由调用方 `dispose`（同时关闭其 HTTP 客户端与 worker）。

## 6. 风险与待验证项

1. **QuickJS 绑定的跨平台可用性** —— M0 已完成验证，结论见 §6.1。
2. **iOS 分发**：无法上架 App Store，CI 产出未签名 IPA，用户自签。
3. **后台播放与媒体会话**：视频的设计见 §6.4.8（Android 前台服务 + MediaSession、iOS 音频会话 + Now Playing），M5 音乐复用；Windows SMTC 留给 M5。
4. **XPath / JSONPath 库质量** —— M1 已选型，结论见 §6.2。
5. **视频播放器的许可证、平台可用性与请求边界** —— M4 已验证，结论见 §6.4。
6. **源网络层的 HTTP/2** —— 2026-12 选型，结论见 §6.5。
7. **Android 签名**：发布包固定用同一把正式密钥签名，新版可以直接覆盖安装；密钥丢失后无法再给已安装的用户更新，由维护者离线备份。
   - 密钥库（PKCS12）与密码只存在仓库的 Actions Secrets：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`。
   - 构建一律用调试签名；`release.yml` 的 `sign-android` 任务用 `tool/release/sign_android.sh` 换成正式签名。
     这个任务不装依赖、不跑构建、不用第三方 Action，构建链里的代码接触不到密钥。
   - 证书指纹（公开信息）记在 `tool/release/android_cert.sha256`，签名后与创建 Release 前各核对一次；
     缺少密钥或指纹不一致时发版失败，不会退回调试签名。
   - CI 产物与本机构建的包仍是调试签名，不能与发布包互相覆盖安装；要试用能覆盖安装的包，手动运行 `release.yml`（dry-run）取产物。

### 6.1 JS 运行时选型结论（M0，2026-11）

**结论：三平台统一使用 [`qjs`](https://pub.dev/packages/qjs) 0.2.x（QuickJS-ng 0.17），暂不需要 iOS 的
JavaScriptCore 备选。** 规则引擎只依赖 `lib/core/engine/script/script_runtime.dart` 中的 `ScriptRuntime`
接口，实现为 `QuickJsScriptRuntime`；将来若需更换引擎只替换实现。

候选对比（2026-11 调研 pub.dev / GitHub）：

| 包 | 引擎 | Win / Android / iOS | 许可证 | Promise ⇄ Future | 内存上限 | 执行中断 | `flutter test` 可直接跑 | 活跃度 |
|---|---|---|---|---|---|---|---|---|
| **qjs** ✅ | QuickJS-ng 0.17（C，FFI） | ✓ / ✓ / ✓ | MIT | ✓ 双向 | ✓ | ✓ deadline + 跨 isolate 中断句柄 | ✓（Dart build hooks） | 2026-11 仍在发版；单人维护 |
| fjs | rquickjs（Rust，FRB） | ✓ / ✓ / ✓ | MIT | ✓ | ✓ | 有，较间接 | ✗ 需 Rust 工具链 / 预编译产物 | 活跃，114★；README 声明不面向不可信脚本 |
| flutter_js | Android/Win QuickJS，iOS **JSC** | ✓ / ✓ / ✓ | MIT | ✓ | iOS 不支持 | ✗ | ✗ 需手动构建 dll 并设 PATH | 2026-01 后未发版，80 个未结 issue |
| flutter_qjs_next | QuickJS（FFI 插件） | ✓ / ✓ / ✓ | MIT | ✓ | ✓ | ✓ 墙钟超时 | ✗ 需先构建插件 | 活跃，单人维护 |
| jsf | QuickJS（FFI 插件） | ✓ / ✓ / ✓ | MIT | ✓ | ✓ | 仅同步执行超时 | ✗ 需先构建插件 | 活跃 |
| flutter_qjs | QuickJS（旧版） | ✓ / ✓ / ✓ | MIT | ✓ | ✗ | ✗ | ✗ | pub 上自 2022 未发版 |
| quickjs_runtime | QuickJS 2024-01 | ✓ / ✓ / ✓ | MIT | ✗ 仅同步宿主回调 | — | ✗ 无超时 | ✓ | 活跃 |

选 `qjs` 的理由：

- 唯一同时满足“宿主异步函数返回 Promise”“内存上限”“不可被脚本 catch 的执行中断”的候选，
  且三平台是**同一个引擎**，脚本行为一致，避免 JSC/QuickJS 双实现的差异与双倍测试。
- 原生库经 Dart build hooks（native assets）构建，`flutter test` / `dart test` 在任何开发机与
  CI 上直接可用，无需额外的插件构建步骤；Windows release 包会自动带上 `qjs_dart.dll`。
- 支持 ES 模块求值且默认禁用 `import`、可关闭 `eval` / `Function`，适合沙箱。
- MIT，与 GPL-3.0 兼容；QuickJS-ng 本身为 MIT。

验证范围（`test/core/engine/script/quickjs_script_runtime_test.dart`）：调用 ES 模块导出的 async 函数、
宿主异步函数往返（含错误码透传）、同步宿主函数、死循环超时中断（含脚本内 try/catch、await 之后）、
CPU 预算跨 await 累计、总时长上限、内存上限、栈上限、超限后运行时可继续使用、沙箱全局对象检查；
内建函数加固见 `test/core/engine/script/sandbox_hardening_test.dart`（大输入下的时间限制、与原生实现的行为对照）。
本机（Windows）`flutter test` 与 `flutter build windows --release` 通过；Android / iOS 由 CI 构建验证。

实现要点：

- **CPU 时间**：每次进入 JS（调用导出、resolve 宿主 Promise）前按本次调用的剩余 CPU 预算设置
  QuickJS 中断 deadline，退出时累计耗时；等待宿主 Future 的时间不计入。超限 → `E_LIMIT`。
- **总时长**：Dart 侧计时器，超时即让本次调用失败（`E_LIMIT`），之后到达的宿主结果被丢弃。
  交互式宿主调用（`ui.openWebView`）进行中时暂停，改按 `interactiveTime` 计时（§5.3）。
- **内存 / 栈**：`JSRuntimeConfig.memoryLimit` / `maxStackSize`，超限 → `E_LIMIT`。
- **内建函数加固**（#29，`core/engine/script/sandbox_hardening.dart`）：QuickJS 只在执行字节码、调用函数等检查点上
  检查中断 deadline，少数原生内建函数的内部循环不经过检查点（2026-11 实测，回归测试见上）。每个引擎在 prelude 与脚本之前
  执行一段受信任 JS，替换这些函数：按 `length` 逐项处理的数组方法对“不是代理的真数组、长度不超过 32768”直接调用原生实现
  （真数组的 `length` 是数据属性，读取不执行脚本代码，原生循环次数有上界），其余情况走按规范逐步执行的 JS 实现
  （`length` 只读一次，不会出现“检查时一个长度、执行时另一个长度”）。只有“先读 `length`、之后才可能执行脚本代码”的方法走原生实现；
  `concat`（原生实现先解析 species 与可展开标志）、`flat` / `flatMap` 一律走 JS 实现。
  为了不触发陷阱就能识别代理，`Proxy` 与 `Proxy.revocable` 换成登记所创建代理的包装（行为不变）。
  字符串子串查找在工作量超过阈值时改用按块比较的 JS 实现（小输入仍走原生）。
  行为与标准一致（与原生实现的逐项对照见测试）。替换后的函数只引用自己保存的原生函数，脚本事后篡改原型不影响它们；
  不新增全局对象或宿主 API（source-spec §4.4）。
- 已知限制：**递归深度偏低**（2026-11 release 实测，`integration_test/script_stack_depth_test.dart`）：默认 512 KB 栈上限下
  简单递归在 Windows 约 107 层、Android 约 487 层（Windows 的 QuickJS 原生库每层栈帧明显更大），已写入 source-spec §4.4。
  栈上限必须小于执行线程的栈，而脚本所在的 Dart isolate 线程栈大小不可配置，因此不能直接调大；
  改到栈更大的专用线程上执行需要宿主同步回调跨线程，当前 Dart FFI 不支持，暂不实施（[#41](https://github.com/Shiroha23/Tsumugi/issues/41)）。
- **值传递**：跨边界只传 JSON 兼容值（JS 侧用初始化时缓存的 `JSON.stringify`）。
- 宿主对象 `tsumugi` 在注入后冻结。
- **微任务与结果提交**（2026-11 加固）：每次进入 JS 后在同一 deadline 内清空微任务队列；入口结果先暂存，
  这一段 JS 及其微任务正常结束后才提交，结果之后的超限不会被吞掉。
- **调用隔离**：被中断 / 超限后不再执行任何排队的微任务；调用以 `E_LIMIT` 结束或微任务队列未能清空时，
  丢弃整个 `JSRuntime` 并重新求值模块（模块级状态重置，见 source-spec §4.4）。宿主函数只接受
  进行中调用的请求，迟到的宿主结果被丢弃。
- **加载失败**：实例作废，不允许换脚本重试（失败的模块可能已改动全局对象）。
- **错误映射**：引擎中断最先识别；随后脚本显式 `code` 优先；内存 / 栈超限只认引擎的确切错误类型与消息；
  `status`（100–599）在宿主与脚本之间双向保留。

2026-11 用 Codex（只读）对本节代码做了交叉审查，发现的问题均已修复并有回归测试
（`test/core/engine/script/quickjs_hardening_test.dart`、`test/core/network/host_*_test.dart`），
以下两项除外，列入已知限制。

已知限制与后续工作：

- **`QuickJsScriptRuntime` 在调用方 isolate 上同步执行 JS**。脚本源（`ScriptSource`）与声明式引擎的 `js:` 片段
  （`DeclarativeSourceFactory` 默认的 `IsolateScriptRuntime.create`）都经 `IsolateScriptRuntime` 放在独立 worker isolate 中（§5.5），
  不会阻塞界面所在的 isolate。
- **QuickJS 栈顶与线程迁移**（2026-11 实测）：QuickJS 只在创建 `JSRuntime` 时记录一次原生栈顶，
  而 Dart isolate 在两个事件之间可能被调度到另一个 OS 线程。worker 中因此偶发误报
  `Maximum call stack size exceeded`；反方向时栈检查会失效。`qjs` 未暴露 `JS_UpdateStackTop`，
  `core/engine/script/native_stack.dart` 经 native asset 直接调用它（读取 `JSRuntime.ptr` 的第一个字段，
  该成员在 qjs 中标为 `@internal`），在每次从 Dart 同步进入 JS（调用、resolve 宿主 Promise、建引擎、释放）前更新。
  因此 `pubspec.yaml` 把 qjs 固定为 `0.2.3`，升级时须复查结构布局；`test/core/engine/script/native_stack_test.dart`
  经同一指针调用 `JS_SetMaxStackSize`，确认栈上限真的作用于 JS 递归，布局失效时会失败
  （线程迁移导致的误报本身无法在测试中稳定复现）。
  不向上游提需求，等待上游自行公开该 API 后删除此文件（[#28](https://github.com/Shiroha23/Tsumugi/issues/28)）。
- **worker 无法被强制终止**：不能用 `Isolate.kill(priority: immediate)`——worker 往往正处于 QuickJS → Dart 的
  FFI 回调中，在那里被强制终止会让整个进程崩溃（已实测）。因此看门狗只做 `kill(beforeNextEvent)`：worker 回到事件循环时退出，
  一直卡住的 worker 只能放弃（占用一个线程直到进程退出）。
- **中断可能明显晚于上限**（#29）：
  - 不经过检查点的内建函数循环：已知的几类由上面的内建函数加固处理（2026-11 按引擎源码逐项实测，见回归测试）。
    其余未发现的同类情况仍可能让 worker 长时间无法返回。
  - 引擎按检查点的计数（固定值，不可配置）而不是按时间核对 deadline，少数情况下中断会晚于上限数秒到数分钟。
    这些情况都有上界（输入受内存上限约束），引擎最终会中断，worker 随后退出、线程收回（[#89](https://github.com/Shiroha23/Tsumugi/issues/89)）。
  - **兜底与上界**（§5.5 的看门狗，`test/core/engine/script/isolate_script_runtime_test.dart`）：worker 无论因何不回应，
    调用方最多等待 **`wallTime + hangGrace`**（默认 30 s + 5 s = 35 s）就得到 `E_LIMIT` 失败；交互等待（验证页打开）期间改按
    `interactiveTime + hangGrace` 计（默认 10 min + 5 s），出现过交互等待的调用另宽限一个 `cpuTime`（5 s）。等待在主 isolate 上是异步的，
    界面不受影响；其他源各有自己的 worker，照常工作。之后该源暂时停用 `hangCooldown`（默认 2 min），期间调用立即以 `E_SUSPENDED`
    失败并提示用户；冷却结束、且该源被放弃的 worker 少于 `maxStuckWorkers`（默认 2）时，下一次调用新建 worker 并重新加载脚本。
    全进程被放弃、尚未退出的 worker 达到 `maxStuckWorkersGlobal`（默认 4）时，所有源暂时不能新建 worker，直到其中有 worker 退出
    （恶意源不能借此反复占用线程）；其他源的数据隔离不受影响。
  - 根治需要修改引擎（补检查点、按工作量或时间核对 deadline），即改为自行维护的 qjs 分支并从源码编译；
    或把脚本放进可被强制结束的独立进程（iOS 不允许）。属于依赖选型变更，见 #89。
- **与原生内建函数的差异**（加固的副作用）：被替换函数的 `name`、`length`、属性描述符、原型、不可 `new`、
  `Function.prototype.toString` 的结果都与原生相同（对照测试覆盖）。不同之处：错误消息的文本；错误的 `stack` 中
  会出现 `tsumugi-hardening.js` 的帧；`concat` 比原生慢约 2–3 倍、`flat` / `flatMap` 约 5–7 倍（千项规模单次 0.1–1 ms），其余被替换的函数在常见规模上
  与原生相近（`sandbox_hardening_test.dart` 的性能对比，超长或非真数组输入走逐步实现时更慢）。`flat` / `flatMap` 的回调与元素读取
  交错进行，交给原生实现无法保证与逐步实现完全一致，因此不走原生。
- **三个时间的区别**：CPU / 总时长上限是脚本的预算；调用方收到失败的时间最多为上面的看门狗上界；worker 实际退出、线程收回
  要等引擎真正中断（通常在上限附近，少数情况下更晚，#89）。取消（§5.5）同样在引擎中断后才生效，worker 无响应时由看门狗兜底。
- 同一运行时上的调用**串行执行**（宿主 Promise 需要归属到具体调用）。如需单源并发，可按调用开多个运行时。
- HTML 句柄的 DOM 不在 JS 堆内，只能靠句柄数与解析文本量的上限间接约束（source-spec §4.2.1）。
- 源脚本**不支持顶层 await**（模块同步求值）；已写入 source-spec §4.1。
- 移动端：Android 已在真机上手动验证（2026-11，漫画 / 小说 / 脚本源 / WebView）；iOS 仍只验证到能编译（[#31](https://github.com/Shiroha23/Tsumugi/issues/31)）；
  移动端自动化集成测试尚未建立（[#32](https://github.com/Shiroha23/Tsumugi/issues/32)）。
- `qjs` 的 build hook 默认从其 GitHub Release 下载预编译库（sha256 写死在包内并校验），失败时回落到
  本地用 `native_toolchain_c` 编译源码。需要可复现构建时可在 M1 评估改为强制源码编译。
- `qjs` 为单人维护的新库（风险：维护中断）。缓解：引擎细节全部隔离在 `QuickJsScriptRuntime` 一个文件内，
  其 C 桥接层很薄，必要时可 fork；fjs 作为第二候选。

### 6.2 XPath / JSONPath 选型结论（M1，2026-11）

两者都只在 `lib/core/engine/expression/` 内使用，规则引擎的其他部分不直接依赖。

**XPath：[`xml`](https://pub.dev/packages/xml) 7.1（MIT，纯 Dart）。** `package:html` 的 DOM 本身不支持 XPath，
`HtmlXPath`（`expression/html_xpath.dart`）为每棵 HTML 树建一个不带命名空间的 XML 镜像（按树根缓存），
求值后把结果元素映射回原 HTML 节点，因此 `@html` / `@outerHtml` 与后续 css 步骤仍作用于原节点。

| 包 | XPath 版本 | 许可证 | 维护 | 结论 |
|---|---|---|---|---|
| **xml** ✅ | XPath 3.1（XPath 1.0 的超集），W3C 函数库 | MIT | 2026-09 仍在发版，pub.dev 449 likes，Dart 生态最常用的 XML 库 | 选用 |
| xpath_selector + xpath_selector_html_parser | 自研子集（轴、谓词、函数不全） | BSD-3 | 最后发版 2023-01 | 能直接作用于 `html` DOM，但功能与维护都不足 |
| html_xpath | 子集 | Apache-2.0 | 已 discontinued | 否 |

取舍：镜像需要一次 O(n) 的树复制，只在规则真正用到 xpath 时发生，每份文档一次；
换来完整的 XPath 语义与活跃的上游。规范仍只承诺 XPath 1.0（§3.3），3.1 的额外函数不保证跨版本可用。

**JSONPath：[`json_path`](https://pub.dev/packages/json_path) 0.9（MIT，纯 Dart）。** 实现 RFC 9535，
声明通过官方 Compliance Test Suite；依赖只有 petitparser 等纯 Dart 包。
RFC 9535 是目前唯一的 JSONPath 标准，选它可避免各实现间过滤器语法的差异。

两者都支持 Windows / Android / iOS（纯 Dart，无原生库）。兼容性测试见
`test/core/engine/expression/expression_engine_test.dart`。

### 6.3 文本编码选型结论（#22，2026-11）

**自实现 [WHATWG Encoding Standard](https://encoding.spec.whatwg.org/) 的解码器（纯 Dart），不引入编码库。**
浏览器按这份标准解码网页，与之一致就能得到和浏览器相同的结果（如 `gb2312` / `gbk` 标签按 GB18030 解码、
`latin1` / `ascii` 按 windows-1252、Big5 即 Big5-HKSCS）。

| 方案 | 覆盖 | 许可证 | 结论 |
|---|---|---|---|
| **自实现 + WHATWG 索引** ✅ | GB18030（含四字节区间）、Big5、Shift_JIS、EUC-KR、UTF-16、全部单字节编码 | 索引数据：WHATWG 标准中并入源码的部分按 BSD-3 授权（与 GPL-3.0 兼容） | 选用 |
| [`enough_convert`](https://pub.dev/packages/enough_convert) | GBK、Big5、单字节；无 Shift_JIS / EUC-KR，无 GB18030 四字节 | MPL-2.0 | 覆盖不足；非法字节默认抛异常 |
| [`charset`](https://pub.dev/packages/charset) | GBK、Shift_JIS、EUC-KR、单字节；无 Big5 | BSD-3 | 覆盖不足，最后发版 2023 |
| 平台 API（ICU / iconv） | 全 | — | 三平台不一致，需原生桥接 |

- `lib/core/encoding/whatwg_indexes.dart` 由 `tool/encoding/gen_whatwg_indexes.dart` 从 WHATWG 索引文件生成
  （文件头记录各索引的 Identifier）；多字节索引按「码点差值 → zigzag varint → zlib（`archive` 包）→ base64」
  压缩，源码约 130 KB，首次用到某个编码时解压（几毫秒）。
- 解码算法逐条照搬标准（含错误时「把 ASCII 字节放回输入流」等细节），非法字节输出 U+FFFD，从不抛异常。
- 与 Python `gb18030` / `big5hkscs` / `cp932` / `cp949` 编解码器对全部可编码字符做过交叉比对，
  差异只在标准有意不同之处（GB18030-2022 的 PUA 调整、cp932 / HKSCS 的单向兼容映射）。
- 只实现解码；请求方向（编码 GBK 表单 / 查询参数）为后续工作。
- 测试：`test/core/encoding/`、`test/core/network/net_response_test.dart`，以及 mock 服务器的 GBK / Big5 虚构页面
  （`test/fixtures/mock_site/encoding/`）。

### 6.4 视频播放选型结论（M4，2026-11）

**结论：采用 [`media_kit`](https://pub.dev/packages/media_kit) 1.2.6（libmpv），三平台只引入视频所需的
`media_kit_libs_{windows,android,ios}_video`；播放器的所有网络请求经本地媒体代理走该源的 `SourceHttpClient`。**
四个关键问题（许可证、平台、请求边界、体积）都有可行答案，没有走不通的项；遗留风险与后续工作见 §6.4.6。

#### 6.4.1 许可证

media_kit 的 Dart / 插件代码都是 MIT；许可证问题在它下载的**预编译 libmpv / FFmpeg**。逐个平台核对了插件实际固定的
下载地址与构建配置：

| 平台 | 随包的二进制 | mpv | FFmpeg | nonfree | 依据 |
|---|---|---|---|---|---|
| Windows | **本项目自建**（2026-11 起，§6.4.6 第 2 项）：`libmpv-win-0.42.0-ff8.1.3-r1.zip`（Tsumugi-libmpv 的 Release，地址与 sha256 固定在 `windows/libmpv.lock`）；此前为 `media-kit/libmpv-win32-video-build` 发布 `2023-09-24` 的 `mpv-dev-x86_64-20230924-git-652a1dd.7z` | `0.42.0`，`-Dgpl=false`（LGPL-2.1+） | `8.1.3`，`--enable-version3`，无 `--enable-gpl` / `--enable-nonfree` → **LGPL-3.0+** | 无 | Tsumugi-libmpv 的构建脚本 `windows/build.sh`；构建时的门禁检查 `libmpv-2.dll` 中的 `LGPL version 3 or later` 与 mpv 的 `gpl=false`（旧版本同样实测为 LGPL-3.0+） |
| Android | **本项目自建**（2026-12 起，§6.4.6 第 2 项）：`libmpv-android-0.42.0-ff8.1.3-r1.zip`（Tsumugi-libmpv 的 Release，地址与 sha256 固定在 `android/libmpv.lock`）；此前为 `media-kit/libmpv-android-video-build` `v1.1.7` 的 `default-<abi>.jar` | `0.42.0`，`-Dgpl=false`（LGPL-2.1+） | `8.1.3`，`--enable-version3`，无 `--enable-gpl` / `--enable-nonfree` → **LGPL-3.0+** | 无 | Tsumugi-libmpv 的构建脚本 `android/build.sh`；每个架构构建时检查 FFmpeg 的 `config.h`（`LGPL version 3 or later`、无 GPL / nonfree）与 mpv 的 `gpl=false`（旧版本同样实测为 LGPL-3.0+） |
| iOS | **本项目自建**（2026-12 起，§6.4.6 第 2 项）：`libmpv-ios-0.42.0-ff8.1.3-r1.zip`（`Mpv.xcframework`；Tsumugi-libmpv 的 Release，地址与 sha256 固定在 `ios/libmpv.lock`）；此前为 `media-kit/libmpv-darwin-build` `v0.6.0` 的 `ios-universal-video-default`（mpv 0.36.0 + FFmpeg 6.0，M4-B 二进制实测同为 LGPL-3.0+） | `0.42.0`，`-Dgpl=false`（LGPL-2.1+） | `8.1.3`，`--enable-version3`，无 `--enable-gpl` / `--enable-nonfree` → **LGPL-3.0+** | 无 | Tsumugi-libmpv 的构建脚本 `ios/build.sh`；每个切片构建时检查 FFmpeg 的 `config.h`（`LGPL version 3 or later`、无 GPL / nonfree）与 mpv 的 `gpl=false` |

三个平台带 GPL 的版本（`encoders-gpl` / `encodersgpl`，含 x264）都**没有**被插件使用。**libplacebo**（LGPL-2.1+，mpv 0.37 起必需）
在三个平台的自建构建中都启用。

**逐项核对（M4-B，2026-11）**：从插件固定的二进制与构建仓库的确切标签核对每个随包组件的版本、许可证与源码地址，
结果在仓库根目录的 `THIRD_PARTY_NOTICES.md`（逐平台的表），源码下载清单在 `tool/release/native_sources.tsv`（带 sha256）。
要点：

- **2026-12 之前的 iOS / Android**：构建仓库按标签固定了每个依赖的版本（iOS `downloads.lock`，二进制中的版本串与之一致；
  Android `libmpv-android-video-build` v1.1.7 的 `buildscripts/include/depinfo.sh`），对应源码可以确切取得。
- **三个平台**（Windows 2026-11、Android / iOS 2026-12 起自建，§6.4.6 第 2 项）：每个组件都是固定版本的发布包（Tsumugi-libmpv 的
  `windows/sources.tsv` / `android/sources.tsv` / `ios/sources.tsv`，带 sha256），
  对应源码是同一 Release 中的 `<TAG>-sources.tar`（全部发布包 + 构建脚本 + `BUILD_INFO.txt`），可以确切取得。
  **此前**的 2023-09 预编译库（shinchiro/mpv-winbuild-cmake 的分支构建）对多数依赖不固定版本、不记录确切提交，media-kit 当时的定制脚本
  也不在构建仓库的 git 历史中，只能尽力提供源码；随该版本发布的 v0.1.0 / v0.2.0 的源码包仍是那时的状态。
- **ANGLE**（Windows，来自 `alexmercerind/flutter-windows-ANGLE-OpenGL-ES` `v1.0.1` 的自编译包）：`libEGL` / `libGLESv2` 的版本资源为
  `2.1.18844 git hash: 2693b03eba82`（google/angle `2693b03eba82a424a19febaacaab4115a45b7682`，2022-07）；SwiftShader 5.0.0 与
  Vulkan Loader 是 ANGLE 在该提交的第三方依赖；`zlib.dll` 为 zlib 1.2.12。
- **`d3dcompiler_47.dll`**（微软可再分发组件，非开源）：**不再随包分发**（`windows/CMakeLists.txt` 从插件的打包列表中排除），
  ANGLE 改用 Windows 10 起系统自带的同名 DLL。
- **`WebView2Loader.dll`**（Windows，`flutter_inappwebview_windows` 经 NuGet 取得的 Microsoft.Web.WebView2 SDK，M3 起随包）：
  微软的闭源二进制，SDK 许可证为 BSD-3 风格的宽松条款，允许再分发；没有源码。**保持以动态库随包**（已决定，2026-11）：
  改为静态链接 `WebView2LoaderStatic.lib` 同样把闭源代码放进程序，并不更合规。在「关于」页与 `THIRD_PARTY_NOTICES.md` 中注明是
  微软闭源组件、按其条款再分发。
- 应用自身的原生库：QuickJS-ng 0.17.0（MIT，经 `qjs` 0.2.3 从源码构建）、SQLite（公有领域，`sqlite3` 包）。

新增的传递依赖 `wakelock_plus`、`package_info_plus`、`http`（BSD-3）与 `image`、`synchronized`、`safe_local_storage`、
`uri_parser`、`universal_platform`（MIT）都是宽松许可证。

**与 GPL-3.0 兼容**：LGPL-2.1+ / LGPL-3.0+ 的库可以并入 GPL-3.0 作品（LGPL-2.1 §3 允许改用 GPL；LGPL-3.0 即 GPL-3.0 加附加许可），
Apache-2.0 与 GPL-3.0 兼容。**再分发（CI 产物、Release）需要满足**：

1. 随安装包附带 GPL-3.0、LGPL-2.1 / LGPL-3.0 全文与各第三方组件的版权声明。**落实**：应用内「设置 → 关于」页显示版本、
   GPL-3.0 声明与源码仓库地址，「第三方许可证」用 Flutter 的 `showLicensePage`——Dart 包与 Flutter 引擎的许可证由 Flutter
   自动收集，原生组件的许可证全文放在 `assets/licenses/`，启动时经 `LicenseRegistry.addLicense` 注册
   （`lib/features/settings/about/native_licenses.dart`）。仓库根目录的 `THIRD_PARTY_NOTICES.md` 列出原生组件、版本、许可证与源码地址。
2. 提供**对应源码**：本项目源码 + 所用 libmpv / FFmpeg 及其依赖的源码与构建脚本，写明确切版本。上游链接不一定长期可用
   （Windows 构建仓库已归档），**每次发布时把这些源码包一并上传到本项目的 Release**（GPL-3.0 §6）。**落实**：
   `.github/workflows/release.yml`（推送 `v*` 标签时触发；`workflow_dispatch` 为 dry-run，只上传为构建产物）构建三平台安装包，
   并用 `tool/release/fetch_native_sources.sh` 按 `tool/release/native_sources.tsv` 下载各组件源码与构建脚本、校验 sha256、
   打成 `tsumugi-<版本>-native-sources.tar`，与安装包上传到同一个 Release。
   清单收录三个平台自建 libmpv 的完整源码包（`<TAG>-sources.tar`；2026-12 之前还收 iOS 构建仓库在确切提交处的存档与 iOS 的各组件源码）。**已决定（2026-11）**：
   - 2023 版 Windows 构建仓库没有许可证文件（即保留所有权利），不收其存档；改用自建 libmpv 后已不再需要它
     （此前「Windows 对应源码只能尽力提供」的状态到此结束，2026-11-24）；
   - Windows 的 ANGLE 包（源码体积达 GB 级）只在 `THIRD_PARTY_NOTICES.md` 中给出上游地址。
3. LGPL 要求用户能替换库：Windows / Android 为动态库，天然满足；iOS 的 `Mpv.xcframework` 内是动态 framework（Mach-O `MH_DYLIB`，
   自建构建同样如此），同样可以替换。此外整个应用以 GPL-3.0 提供完整源码与构建方式，用户也可以重新构建。

备选对比（2026-11 调研 pub.dev / GitHub）：

| 方案 | Win / Android / iOS | HLS | 请求头 | 许可证 | 结论 |
|---|---|---|---|---|---|
| **media_kit**（libmpv）✅ | ✓ / ✓ / ✓ | ✓（AES-128 由本项目的代理解密） | 全局 `http-header-fields`；本项目改用代理 | MIT + LGPL 预编译库 | 选用；Windows 预编译库停在 2023-09，见 §6.4.6 |
| [`fvp`](https://pub.dev/packages/fvp)（libmdk） | ✓ / ✓ / ✓ | 未声明 | 未声明 | 插件 BSD-3；**libmdk 闭源**，按 README 的 key 授权（“Free for Flutter users”） | 闭源原生库无法提供 GPL 要求的对应源码，**不兼容**，排除 |
| [`video_player`](https://pub.dev/packages/video_player)（ExoPlayer / AVPlayer） | ✗ / ✓ / ✓ | 平台播放器支持 | `httpHeaders`（各平台对分片请求的支持不一） | BSD-3（ExoPlayer Apache-2.0） | 无 Windows 实现 |
| `video_player` + [`video_player_win`](https://pub.dev/packages/video_player_win)（Media Foundation） | ✓ / ✓ / ✓ | **Windows 不支持 HLS** | 未声明 | BSD-3 | Windows 无 HLS，排除 |

#### 6.4.2 平台可用性

- **Windows**：已实际播放（`integration_test/video_playback_test.dart`，`flutter test integration_test/video_playback_test.dart -d windows`）：
  真实 libmpv 经代理播放 MP4 与 AES-128 加密（由代理解密）、需要 Referer 与 Cookie 的 HLS，覆盖播放、暂停、跳转、2 倍速与播放完成，
  画面 320×180、时长 6 s，并断言上游的每个请求都来自源客户端（虚构主机名、源的 UA，没有 libmpv 自己的 UA）。
  日志中的 `Failed to create EGL surface`（dxva2-egl 硬解互操作失败后回落）与 `Failed to create file cache` 不影响播放。
  完整界面（搜索 → 详情 → 播放页）的手动步骤见 PR 描述。
- **Android**：本机与 CI 都能构建 release APK。**真机自动化测试**（M4 字幕 PR 起）：`integration_test/video_playback_test.dart`
  可在设备上以 profile 模式运行——设备读不到电脑上的 `test/fixtures/`，先在电脑上
  `dart run tool/mock_server/main.dart --host 0.0.0.0 --port 8081 --test-control`，再
  `flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/video_playback_test.dart -d <设备> --dart-define=TSUMUGI_MOCK_SERVER=<电脑局域网 IP>:8081`。
  测试中的 HTTP 连接都经自定义连接接到该服务器（虚构主机名照常可用），请求记录经 `/__test/*` 控制接口读取（`integration_test/test_mock.dart`）；
  `flutter test -d <设备>` 只支持 debug 模式。2026-11 在 Android 16 真机上全部通过（播放器 + 代理 9 项、播放页 2 项，含字幕）。
  只剩手机上的“USB 安装”确认需要人工点击。
- **Android 真机发现**（Android 16，HLS 测试素材；MP4 与单个 MPEG-TS 文件正常）：HLS 常常一开始就跳到结尾（首个进度 6.037 s → 播放完成，
  界面停在黑屏）。软解（`--dart-define=TSUMUGI_HWDEC=no`）同样出现，两个平台的 FFmpeg 都是 n6.0（Lavf 60.3.100），故与解码器、
  时间戳和 FFmpeg 版本无关。差别在 media_kit 的 Android 视频输出：拿到视频参数后才创建 Surface，随后重新初始化输出并 seek 到“当前位置”；
  这次 seek 落在 HLS 解复用器初始化期间，常常直接到达结尾（FFmpeg 随后报 “m3u8 list sequence may have been wrapped”）。
  这次 seek 停在分片边界（2.05 / 4.09 s）或结尾，之后再 seek 到 0 也不生效；Windows 的视频输出没有这一步，同样的 seek 在 Windows 上正常。
  排查过程排除了：代理（所有请求正常）、解码器（`hwdec=no` 同样复现）、MPEG-TS 时间戳（单个 TS 文件正常）、FFmpeg 版本（两平台相同）。
  上游已有同类问题（[media-kit#1417](https://github.com/media-kit/media-kit/issues/1417)，由 [media-kit#1294](https://github.com/media-kit/media-kit/pull/1294) 引入）。
- **处理：暂停打开 → 等待视频输出 → 重新打开**（`openVideo`，`shared/video/player_options.dart`）：打开时视频输出未就绪的
  （Android 上每个播放页的第一次播放），先暂停打开，等它就绪（最多 5 s）并稍候 0.5 s，再**重新打开**同一地址（带起始位置）：
  Surface 尺寸不变，media_kit 不再更换输出、也不再 seek；代理缓存了解密后的分片，几乎不增加网络请求。
  同一播放页内换集 / 换清晰度时输出已就绪，直接打开；Windows 上输出总是就绪。加载遮罩保留到播放器真正从起始位置开始播放
  （收到新媒体的时长或一次缓冲之后，位置到达起始位置附近）才撤下，期间不显示控件。
  真机验证（2026-11，Android 16）：PR #38 时从头播放 HLS 10 次中 10 次从 00:00 开始；M4 播放页 PR 中续播、换清晰度、自动下一集见 PR 描述。
- **media_kit_video fork 不可行**（[#49](https://github.com/Shiroha23/Tsumugi/issues/49)，M4 播放页 PR 中实测后放弃）：曾在
  [`Shiroha23/media-kit`](https://github.com/Shiroha23/media-kit) 的 `tsumugi/android-wid-seek` 分支只改 Android 的 `widListener`
  （位置 ≤ 0 或已播完时不执行那次 seek，思路同上游已关闭的 [media-kit#1453](https://github.com/media-kit/media-kit/pull/1453)），
  并去掉重新打开。真机上新开页面从头播放 HLS 6 次中仍有 5 次一开始就在 2.11 s 或结尾——确认装的是打过补丁的版本后，
  跳位仍发生在 Surface 到达、视频输出从 `null` 换成 `gpu` 之时，与是否执行 media_kit 的那次 seek 无关（推测为 mpv 更换输出时自己的刷新定位）。
  只改 `widListener` 绕不开这一步，因此回到上面的重新打开方案，`pubspec.yaml` 仍用 pub.dev 的 `media_kit_video` 2.0.1，不使用 fork。
- 另关闭了在两个平台上都建不起来的 mpv 磁盘缓存（`cache-on-disk=no`，是否启用的结论见 §6.4.3「播放器缓存」）。
- **诊断开关**（`shared/video/player_options.dart`）：
  - `--dart-define=TSUMUGI_VIDEO_LOG=true`：在 release 构建中开启详细日志——代理的逐个请求（编号 / 文件名、Range、状态、字节数、耗时，不含令牌）、
    播放器状态变化与实际解码路径；debug 构建默认开启。不开启时只输出 libmpv 的警告 / 错误、代理的失败原因与每次播放一行的启动摘要。
  - `--dart-define=TSUMUGI_HWDEC=<mpv hwdec 取值>`（如 `no`、`mediacodec-copy`）：覆盖 media_kit 默认的硬解设置，用于比较解码路径。
  - mock 服务器第 5、6 集为诊断用的单个 MPEG-TS 文件（时间戳从 1.4 s / 0 开始）。
- **iOS**：CI 编译（`flutter build ios --release --no-codesign`）；未在真机上运行（同 [#31](https://github.com/Shiroha23/Tsumugi/issues/31)）。

#### 6.4.3 请求头、Cookie 与主机白名单：本地媒体代理

播放器自带的网络栈（FFmpeg）只能设置一组全局 headers，Cookie 是静态的（不随 `Set-Cookie` 更新、不分主机），也无法限制访问哪些主机。
因此**不让播放器直接访问上游**，而是在应用内起一个只监听 `127.0.0.1` 的代理（`core/network/media/media_proxy.dart`）：

```
media_kit (libmpv / FFmpeg) ── http://127.0.0.1:<port>/<token>/<编号>/<文件名> ──▶ MediaProxy
                                                                   │ 会话：编号 → 上游地址（只登记见过的地址）
                                                                   ▼
                        SourceHttpClient.openStream（该源的白名单 / 每跳重定向检查 / Cookie Jar /
                                                     默认 headers / 会话 UA / StreamRef.headers / 限速）
```

**边界**：播放器能拿到的只有代理地址；代理只会替它请求“根地址或代理改写过的播放列表中出现的地址”，而且只把三类内容交给播放器——
改写过的 HLS 播放列表、文件头可识别的媒体容器、字幕播放列表中的 WebVTT。其他任何内容（包括播放器可能当成播放列表去跟随的格式）都不放行。
#84 起 HLS 字幕轨不再写进交给播放器的主播放列表（见下「HLS 改写」），字幕播放列表与 WebVTT 分片的请求方是应用自己的字幕层
（`core/subtitle/hls_subtitle_loader.dart`，经回环地址请求同一会话的代理地址，§6.4.7），代理对它们的处理与限制不变。

- **会话**：每次播放一个会话，令牌为 192 位随机数。会话内的地址按（地址, 用途, 解密参数）去重编号，播放器无法让代理请求任意地址。
  关闭会话后请求一律 404，进行中的上游请求被取消。
- **HLS 改写**（`hls_playlist.dart`）：只保留 RFC 8216 中播放器需要、且地址只出现在 `URI` 属性或下一行的标签
  （`EXT-X-DATERANGE`、`EXT-X-SESSION-DATA`、`EXT-X-CONTENT-STEERING`、`EXT-X-DEFINE`、`EXT-X-SKIP`、非标准标签与普通注释整行删除——
  它们可能用任意属性名携带地址，如插播广告的 `X-ASSET-LIST`）。每个 URI 行与 `URI="…"` 属性都基于播放列表的**最终地址（重定向之后）**
  解析后换成代理地址；非 http(s) 地址（`skd://`、`file:` 等）得到总是 403 的代理地址。
  主播放列表中的 `EXT-X-MEDIA:TYPE=SUBTITLES` 照常登记其 `URI`，但整行不输出：会话记下该轨道（代理地址、`NAME`、`LANGUAGE`，
  名称 / 语言去掉控制字符、最多 64 个字符）供字幕层使用（`MediaProxySession.subtitleTracks`，本地会话相同）。
  `EXT-X-STREAM-INF` 的 `SUBTITLES="…"` 属性保留（FFmpeg 找不到对应的组时忽略它）。
- **AES-128 由代理解密**：`EXT-X-KEY:METHOD=AES-128` 不交给播放器；代理经源取得密钥（每个会话按地址缓存，失败不缓存）与整段密文，
  按 IV（标签给出的，或媒体序号）做 AES-128-CBC 解密后，再按下一条识别明文。明文按分片缓存最近 4 段（同一分片的重复 / 并发请求只取一次上游），
  播放器的 `Range` 按明文返回 206 / 416——FFmpeg 会在分片内续传或定位，总从开头返回整段会让它卡在分片边界（Android 真机上出现过）。这样加密分片也能做内容检查，播放器侧不需要 FFmpeg 的
  `crypto` 协议。`SAMPLE-AES` 等其他方式的密钥地址照常改写，由播放器经代理取得（尚未用测试素材验证）。
- **内容识别**（`media_signature.dart`）：分片与根地址的响应必须以已知容器的文件头开头（MPEG-TS、ISO-BMFF / fMP4、Matroska / WebM、
  FLV、Ogg、ID3 / ADTS / MPEG 音频、AC-3、FLAC、AVI / WAV），开头一段中要有控制字节，且不能以 UTF-16 / UTF-32 字节序标记开头；
  普通字幕分片确认资源开头为 `WEBVTT`；从非零起点取字幕区间时，沿用对该资源开头的确认，必要时先探测开头。
  字幕分片有当前 `EXT-X-MAP` 时，确认该 MAP（有区间时，从声明的区间起点确认）以 `WEBVTT` 开头。
  这种分片仅向应用字幕层的专用请求返回，仍经同一代理会话和主机白名单。识别不了的一律 415——HLS 以外的 m3u / pls / DASH MPD / ffconcat / EDL、HTML 错误页、
  任何编码的文本都在此列。子播放列表必须以 `#EXTM3U` 开头，否则 502。从中间开始的区间请求先单独取资源开头 1 KB 识别（每个地址一次）。
- **类型与文件名由代理决定**：媒体一律 `application/octet-stream`、字幕 `text/vtt`、播放列表 `application/vnd.apple.mpegurl`，
  不透传上游的类型。代理地址中的文件名不参与查找（只按令牌与编号），只给播放器看；扩展名都是媒体或 HLS 的扩展名，
  播放器不会按扩展名把内容当成其他播放列表格式：
  - 子播放列表 `index.m3u8`，密钥 `key.bin`，字幕分片 `sub.vtt`。
  - **HLS 分片按内容命名**（同一个子播放列表中的分片、初始化分片与部分分片用同一个扩展名）：改写子播放列表时分片还没取，
    代理先探测 **FFmpeg 起播时用来探测格式的那个媒体地址**——有 `EXT-X-MAP` 时为初始化分片；否则点播为第一个分片，直播（没有
    `EXT-X-ENDLIST`）为倒数第 3 个分片（`live_start_index` 默认 -3，n8.0.1 `select_cur_seq_no`）；部分分片不算，只有部分分片时不探测。
    该地址以字节区间引用资源（`EXT-X-BYTERANGE`、`EXT-X-MAP` 的 `BYTERANGE`）时从区间起点读、不超过区间长度（上游必须按区间返回，否则探测失败）。
    探测只用区间请求取开头 1 KB；AES-128 加密的取密钥后只解密开头几块（CBC 可按块解密，不需要整段，不进明文缓存）；以 ID3 标签开头、
    其后的帧头超出 1 KB 时补读到帧头（上限 64 KB）。按识别出的容器决定扩展名：MPEG-TS → `ts`，ISO-BMFF / fMP4 → `mp4`，
    ADTS（含 ID3 前缀的打包音频）→ `aac`，MPEG 音频 → `mp3`，AC-3 → `ac3`，E-AC-3 → `eac3`，Matroska / WebM → `mkv`，Ogg → `ogg`，
    FLAC → `flac`，AVI → `avi`，WAV → `wav`，FLV → `flv`。识别成功后记在该播放列表上，刷新不再探测；失败（上游错误、超时、内容无法识别）
    时用 `ts`，每个播放列表最多探测 2 次（直播刷新时再试一次），之后固定为 `ts`；分片本身照常按上一条检查。探测走 `media` 通道，
    整个过程（含取密钥）受该播放列表请求的 `prepareTimeout` 与断开约束，超时即回落（取密钥若还有分片请求在等则继续，
    结果照常缓存；没有其他等待者时随之取消）。
    多码率时每个子播放列表多一次 1 KB 的请求。
  - 根地址仍按上游扩展名取常见媒体扩展名（`media.mp4` 等，`.m3u8` / `.m3u` 为 `index.m3u8`，其余 `media.bin`）：根地址不经 HLS 的
    分片检查，FFmpeg 按内容识别。
  - **为什么按内容**：FFmpeg 7.1.1 起 HLS 解复用器默认 `extension_picky=1`（`libavformat/hls.c` 的 `test_segment()`，按 n6.0 / n7.1.1 /
    n8.0.1 的源码核对）。每个分片地址（播放列表中的地址，不看重定向后的；`EXT-X-MAP` 初始化分片不检查）的扩展名必须在允许列表中：
    n7.1.1 用 `allowed_extensions`（`3gp,aac,avi,ac3,eac3,flac,mkv,m3u8,m4a,m4s,m4v,mpg,mov,mp2,mp3,mp4,mpeg,mpegts,ogg,ogv,oga,ts,vob,wav`，
    **没有 `vtt`**），n8.0 起改用 `allowed_segment_extensions`（再加 `vtt,webvtt,cmfv,cmfa,ec3,fmp4,html`）。检查时机：首次解析播放列表时
    只查允许列表（任何一个不通过，整份列表解析失败）；探测起播分片之后，按探测出的格式检查**全部**分片；刷新时按已确定的格式检查新分片。
    与格式的对应：mpegts 接受 `ts,m2t,m2ts,mts,mpg,m4s,mpeg,mpegts`（n8.0.1 另有 `html`）；mov/mp4 接受自身扩展名（含 `mp4`）及 TS 系扩展名
    （n8.0.1 另有 `cmfv,cmfa`）；aac 在 n7.1.1 只接受 `aac`，n8.0 起也接受 TS 系；mp3 为 `mp2,mp3,m2a,mpa`；eac3 为 `eac3,ec3`；
    matroska 为 `mkv,…,webm`；webvtt 在 n8.0 起为 `vtt,webvtt`。因此同一列表内用同一个扩展名。`flv` 不在允许列表中，`wav` 解复用器没有
    扩展名（n7.1.1 / n8.0.1 `wavdec.c`），这两种分片在新版上无论叫什么都会被拒（HLS 中本不常见）。n7.1.1 的允许列表没有 `vtt`，
    HLS 字幕分片在 7.1.x 上会被拒（与本项目的命名无关，升级时应直接用 8.0+）。FFmpeg 6.0 只对 `file` 协议检查扩展名（n6.0 `hls.c`
    中没有 `test_segment()`），按内容命名对它没有影响（探测时扩展名只是加分项，与内容一致）。
    **平台现状（2026-12-01）**：三个平台随包的自建 libmpv 都是 FFmpeg 8.1.3（§6.4.6 第 2 项），上述检查已生效（`integration_test/` 的 HLS 用例通过）。
- **Range / HEAD**：媒体的 `Range` 原样转发（根地址的 `bytes=0-` 不转发，以便识别是否为播放列表；播放列表、密钥、加密分片不转发给上游）。
  HEAD 按 GET 取上游后只返回代理自己的响应头（播放列表为改写后的长度）。加密分片的 `Range` 由代理按明文处理（见上）。上游请求固定 `Accept-Encoding: identity`（`StreamRef.headers`
  不能覆盖）；上游仍压缩时只接受整段的 gzip（由 dart:io 解压，不带长度），其他编码 502。只透传 `Content-Length` / `Content-Range` /
  `Accept-Ranges`；`Set-Cookie` 已进 Jar，不透传；播放器自己的请求头（UA 等）一律不转发。
- **错误**：白名单外（含重定向到白名单外）→ 403；`E_CHALLENGE` → 403；超时 → 504；其他网络错误 → 502；上游 4xx / 5xx 原样返回。
  网络层错误记在 `MediaProxySession.lastFailure`，播放页在播放器报错时据此显示 `SourceErrorView`（人机验证 / 登录时提供「打开验证页」，
  完成后重新加载）。
- **取消与资源**：播放器任何时候断开都立即取消该请求的上游（包括限速排队、等响应头、识别格式期间）。dart:io 的 `HttpServer` 处理请求时
  暂停读取该连接，写入之前察觉不到断开（`HttpResponse.done` 不完成），因此代理经 `HttpServer.listenOn` 接上 `WatchedServerSocket`：
  每个连接都由它一直读取（数据仍按 dart:io 的节奏交付；已读取未交付的数据超过 64 KB 时暂停底层读取，形成 TCP 背压，此时暂时
  察觉不到断开），读到 EOF 或出错即通知该连接上正在处理的请求（按对方地址与端口对应）。对方半关闭（只关写方向）也视为断开：
  一般 HTTP 客户端发完请求后不会这样做，若有客户端这样做，它的请求会被取消。
  加密分片的明文与密钥由多个请求共用一次取数：每个等待的请求断开时只是不再等待，所有等待者都离开时取数本身被取消（未结束的
  被取消的取数不再复用，之后的请求重新取）。另有“开始发送响应体之前”的总时限
  `prepareTimeout`（默认 60 s，取响应头、识别、读完播放列表 / 密钥 / 加密分片），超时取消上游，用于上游迟迟不响应的情形；
  **等待限速令牌的时间不计入**（`openStream` 的 `onRateLimitWait` 在排队期间暂停计时，`PausableDeadline`），拿到令牌后才继续计时；
  共用的取数（明文、密钥）排队时，等它的请求的时限也一并暂停，取数实际进行的时间照常计入。
  上游连接：取消订阅响应体、`cancel()`、`NetCancellation` 与 `client.close()` 都会关闭上游 TCP 连接（dio 中止请求时 dart:io 销毁连接，
  有测试从上游 socket 一侧确认）。注意测试上游若用 dart:io 的 `HttpResponse` 写，连接被对方关闭后写入仍“成功”、`done` 也不报错，
  看不出连接已关闭，要接管 socket 判断。播放列表限 4 MB、密钥限
  4 KB（必须为 16 字节）、加密分片限 64 MB（整段在内存中解密），每个会话最多登记 20000 个地址。
  单个播放列表最多处理 20000 个地址，URI 行、参与改写的 `URI` 属性与实际用到的 AES-128 密钥地址均计入。每个 `EXT-X-KEY` 的延迟解析地址最多计一次。
  解析前同时检查地址数与展开后地址总字节数，后者根据基址和引用长度估算，上限为 16 MiB。
- **`openStream`**：`SourceHttpClient` 新增的流式 GET / HEAD。白名单、重定向、Cookie、headers、限速、重试（只在拿到响应头之前）与挑战检测
  都与 `request` 一致，但不受 20 MB 上限；挑战检测只读开头 `scanBytes`（64 KB），之后与剩余部分拼接返回。超时限制等待响应头的时间与
  读取响应体时相邻两块数据的间隔；调用方取消订阅或 `cancel()` 时中止请求、释放连接。
- **限速**：每次播放的客户端用该源的 `SourceSession`，与源实例、图片加载共用令牌桶（§5.4）。代理按地址用途选通道：
  播放列表、根地址从开头开始的请求（每次都重新识别，可能是播放列表）与确认之前识别用的 1 KB 探测走 `source`，计入清单 `rateLimit`；
  分片（含字幕分片、加密分片的密文）、密钥（轮换密钥时每个分片一个，数量同样不由源作者的 `rateLimit` 估计）与已确认是媒体的根地址
  不从开头开始的请求（MP4 跳转时的区间请求）走 `media`，计入本源固定的媒体配额（突发 10、每秒 10）。
  **评估**：分片数由片长决定（2 s 分片 1 倍速约 0.5 个/s，跳转、多路音视频时短时突发几个），源作者无法据此设置 `rateLimit`；
  若计入 `rateLimit`，`1 / 3 s` 这样的源会每个分片排队数秒，播放必然卡顿，而分片多在 CDN 上，按站点礼貌限速的本意也不针对它们。
  另外两种方案：分片完全不限（异常播放列表——极短分片、大量地址——能让客户端无节制地请求）、清单新增可配置的媒体限速字段
  （改源格式，源作者同样不知道该填多少）。因此采用固定的媒体配额：正常播放远达不到，又给出硬上限。
  直播播放列表按目标时长刷新，计入 `rateLimit`；`rateLimit` 小于刷新频率的源上直播会落后，需由源作者调大。
  `prepareTimeout` 不含限速排队时间（见「取消与资源」），`rateLimit` 极小时打开播放只是变慢，不会因排队而 504；排队期间播放器放弃
  （断开）时请求立即取消，不消耗令牌。播放器自己的网络超时仍可能先到，届时它断开（请求随即取消）并自行重试。
- **播放器缓存**（结论：**不启用 mpv 磁盘缓存**，`cache-on-disk=no`）：media_kit 默认 `cache-on-disk=yes` 但不设 `cache-dir`，
  所以两个平台都报 “Failed to create file cache” 并回落到内存。当前为内存缓存：向前 / 向后各 32 MB（media_kit `bufferSize` 默认，
  `demuxer-max-bytes` / `demuxer-max-back-bytes`）。不启用磁盘缓存的理由：
  1. mpv 的磁盘缓存只是同一个解复用缓存的后备存储，**容量仍由上述两项决定**，不跨播放保留，重播不省流量；
     想要更大的回看范围，调大 `bufferSize` 即可，不必落盘。
  2. 落盘的是解密后的第三方内容明文；mpv 默认“创建后立即删除”（`cache-unlink-files=immediate`），但 Windows 上打开中的文件
     通常无法删除（未验证 mpv 在 Windows 上如何处理），崩溃 / 强杀后的残留需要另做启动清理。
  3. 代理已缓存解密后的最近 4 个分片与密钥，HLS 回看超出内存缓存时重新经代理取（受媒体配额约束）即可。

  需要重新考虑的情况：移动端内存吃紧需要降低 `bufferSize`、但又要保留回看时，再启用——目录为
  `getApplicationCacheDirectory()/mpv_cache/`（三平台均为应用私有缓存目录），上限由 `demuxer-max-bytes` / `demuxer-max-back-bytes` 决定，
  每次关闭播放器与应用启动时删除该目录。
- **播放器侧的深度防御**（`shared/video/player_options.dart`）：FFmpeg `protocol_whitelist` 只有 `http,tcp`；关闭 `ytdl` 与外挂字幕 / 音轨 /
  封面的自动加载。`content.subtitles` 的外挂字幕**不经代理、不交给播放器**（不用 `sub-add`），由 Dart 侧取回并显示（§6.4.7）。`access-references=no` 不可用——media_kit 打开媒体时自己写临时播放列表再 `loadlist`，该选项会让它失败（实测）。

限制：

- **DASH 暂不支持**（MPD 中 `BaseURL` / `SegmentTemplate` 等地址需要另外改写）：播放页跳过 `type: dash` 的流，代理拒绝 MPD。
- AES-128 与 `EXT-X-BYTERANGE` 同时使用、加密的低延迟部分分片（`EXT-X-PART`）暂不支持（对应地址总是 403）。
- 伪装成图片等其他格式的分片（文件头不是媒体容器）会被拒绝。
- 新版 FFmpeg（7.1.1+）的 HLS 分片扩展名检查：代理按每个子播放列表中 FFmpeg 起播时探测的那个媒体地址的内容命名（见上）。
  同一列表中容器不一致的分片（例如 `EXT-X-DISCONTINUITY` 前后换了容器）、探测失败而实际不是 TS / fMP4 的列表、FLV / WAV 分片，
  在新版上仍会被拒（FFmpeg 本身也按起播分片的格式检查整个列表）；7.1.x 上 HLS 字幕分片会被拒（允许列表没有 `vtt`）。
  三个平台的 FFmpeg 都是 8.1.3（检查已生效，见上文「平台现状」）。
- 代理只监听本机回环地址，其他本机程序没有令牌就无法使用。

#### 6.4.4 安装包体积

本机 release 构建（同一代码，加 / 不加视频依赖）：

| 产物 | 引入前 | 引入后 | 增量 |
|---|---|---|---|
| Windows `Release/` 目录 | 39.9 MB | 89.4 MB | +49.5 MB |
| Windows `Release/` 压缩（zip -9） | 16.5 MB | 36.8 MB | +20.3 MB |
| Android `app-arm64-v8a-release.apk` | 27.2 MB | 40.6 MB | +13.4 MB |
| Android `app-armeabi-v7a-release.apk` | 25.0 MB | 37.7 MB | +12.7 MB |
| Android `app-x86_64-release.apk` | 28.9 MB | 45.7 MB | +16.8 MB |
| Android 通用 APK（三个 ABI） | 78.5 MB | 121.3 MB | +42.7 MB |

（MB = 10⁶ 字节；Android 为 `flutter build apk --release [--split-per-abi]`。arm64 的增量主要是 `libmpv.so` 12.4 MB，含静态链接的 FFmpeg。）

Windows 增量的构成：`libmpv-2.dll` 29.8 MB；ANGLE / SwiftShader / Vulkan（`libGLESv2`、`libEGL`、`vk_swiftshader`、`vulkan-1`）
13.6 MB；`d3dcompiler_47.dll` 4.9 MB（M4-B 起不再打包，见 §6.4.1）；其余插件不到 0.5 MB。iOS 的对比见 PR 中 CI 产物的大小。
换成自建 libmpv（§6.4.6 第 2 项，2026-11-24）后 `libmpv-2.dll` 为 19.3 MB（-10.5 MB，只保留播放所需的组件），下载的 zip 7.7 MB；
当时的 Windows `Release/` 目录为 75.8 MB。

**只带视频所需组件**：只引入了三个目标平台的 `*_video` 包（不含 macOS / Linux 的库）。音频专用的 `*_audio` 包更小但不能播放视频；
M5 音乐复用同一 libmpv，不再增加体积。预编译库内部的组件无法按需裁剪，进一步瘦身只能自建 libmpv（只留需要的解码器 / 解复用器），
或 Android 只发 `arm64-v8a`（已按 ABI 拆分发布）。

#### 6.4.5 测试素材

`test/fixtures/mock_site/video/`：项目自制（FFmpeg `testsrc` 彩条 + 秒数计数器、`sine` 正弦音），随仓库按 GPL-3.0 发布，
共约 190 KB：`clip.mp4`（6 s，H.264 + AAC）；`hls/`（主 / 子播放列表、3 个 2 s 分片，AES-128 加密，密钥为虚构的
`tsumugi-test-key`）；`hls/mixed.m3u8`（手写，测试代理的拒绝路径）。代理的其他边界情形（UTF-16 播放列表、WebVTT、压缩编码、断开与取消等）
在 `test/core/network/media/media_proxy_test.dart` 中用测试内构造的上游响应覆盖。生成命令见该目录 README。mock 服务器新增
`/video/search`、`/video/show/1`、`/video/show/1/ep/1..4`、`/video/media/*`（支持 Range）与 `/video/protected/*`
（要求路径以 `/video/` 开头的 Referer，密钥另需 `vtoken` Cookie）；虚构源 `test/fixtures/sources/mock_video_declarative.json`。
多线路 / 多清晰度：JSON 接口 `/video/api/search`、`/video/api/show/2`（线路 A 走 `/video/protected/`，线路 B 走 `/video/media/`，各 3 集）、
`/video/api/play/<a|b>/<n>`（`720p` 为 AES-128 HLS，`360p` 为 MP4），配合虚构脚本源 `test/fixtures/sources/mock_video_script.json`
（脚本即 `test/fixtures/script/video/source.js`，测试检查两者一致）。集成测试用它在真实 libmpv 上覆盖播放页的换清晰度、自动下一集与续播。
视频下载（§4.5.1）另有：`hls/plain.m3u8`（明文 HLS，分片 `hls/plain/seg0-2.ts` 由 mock 服务器把加密分片即时解密得到）、
`hls/live.m3u8`（没有 `EXT-X-ENDLIST`）、`hls/sample_aes.m3u8`、`hls/master_plain.m3u8`（两个变体，带宽高的为明文，带字幕轨）；
`/video/media/*` 带强 `ETag` 与 `Last-Modified` 并按 `If-Range` 决定是否按区间返回（`MockServer.videoRevision` 改变内容版本），
`/video/noetag/*` 不带校验值。

#### 6.4.6 风险与后续拆分

风险：

- **解码器的安全更新**：播放的是第三方源提供的内容，属于不可信输入。代理已限制来源主机与内容类型，但无法防御解码器本身的漏洞。
  三个平台已换成自建的 mpv 0.42 + FFmpeg 8.1（第 2 项；2026-12 之前为 2023 年的 FFmpeg 6.0），自建版本需要按第 2 项跟进安全更新。
- **`d3dcompiler_47.dll`**：`media_kit_libs_windows_video` 随 ANGLE 打包的微软可再分发组件（非开源，按 Windows SDK 的再分发条款）。
  Windows 10 起系统目录自带同名 DLL，可视为 GPL-3.0 的“系统库”。**M4-B 起不再打包**（`windows/CMakeLists.txt` 排除），
  ANGLE 使用系统自带的。Windows 11 上验证（2026-11）：`integration_test/video_playback_test.dart` 在不含该 DLL 的构建中通过
  （MP4 与 AES-128 HLS，解码 `d3d11va-copy`）；release 构建启动后进程加载的是 `C:\Windows\System32\d3dcompiler_47.dll`。
  release 构建的界面内手动播放尚未执行，**Windows 10 未测试**。
- **`WebView2Loader.dll`**（M3 起随包）：同为微软的闭源再分发组件，但没有系统自带的副本可用。**保持以动态库随包**（已决定，
  静态链接并不更合规），见 §6.4.1。
- media_kit 主要由一人维护。播放器只出现在 `features/video/player/` 与 `shared/video/player_options.dart`，代理与播放器无关，
  必要时可以换播放器实现。

建议的 M4 后续拆分（各自独立的 PR）：

1. ~~**第三方许可证与源码分发**~~（M4-B 完成）：`THIRD_PARTY_NOTICES.md`、「关于」页的许可证列表、Release 工作流上传原生组件源码包、
   不再打包 `d3dcompiler_47.dll`，见 §6.4.1。升级 `media_kit_libs_*_video` 时须同步更新 `THIRD_PARTY_NOTICES.md`、
   `assets/licenses/` 与 `tool/release/native_sources.tsv`。
2. **原生库更新**（[#56](https://github.com/Shiroha23/Tsumugi/issues/56)）：上游所有发布仍是 FFmpeg 6.0（Windows 构建仓库已归档），
   每周的 `upstream-watch.yml` 也没有发现进展。**决定（2026-11-24，取代 2026-11-18「等待 media_kit 上游」的决定）：不再等上游，
   由本项目自己提供新版 libmpv：先 Windows，再 Android，最后 iOS（2026-12-01 决定三端都用 media_kit + 自建 libmpv）。** 理由：播放的是第三方源提供的不可信内容，解码器缺少
   2023 年以后的安全修复是持续的风险；上游没有升级依赖的迹象；自建还能补上 Windows 对应源码不完整的问题（§6.4.1）。
   - **Windows（已完成，见下）**：在 CI 里用公开的脚本自建，而不是取现成的第三方二进制。比较过的来源：
     shinchiro / zhongfly 的 `mpv-winbuild`（每天跟 mpv / FFmpeg 的 git master，多数依赖取 git 最新提交、不记录确切提交，
     无法提供 GPL / LGPL 要求的对应源码；zhongfly 的发布只保留 30 天；体积 29 MB 级的压缩包含大量不需要的组件；shinchiro 默认是 GPL 构建），
     MSYS2 的 mpv 包（动态链接上百个 DLL，FFmpeg 为 GPL 并带大量编码器）。自建的好处是每个组件都是**发布版 + sha256**，源码包可以确切给出，
     配置只保留播放所需的部分。
     - **构建仓库**：独立的公开仓库 [Shiroha23/Tsumugi-libmpv](https://github.com/Shiroha23/Tsumugi-libmpv)（GPL-3.0，用户 2026-11-24 决定；
       不放进本仓库，因为原生库的发布节奏与应用不同，也不让本仓库的 CI 与 Release 承担数十分钟的原生构建）。其改动同样走 PR、
       CI 通过后由 Claude 合并。
     - **构建**：`windows/build.sh` 在 Ubuntu 24.04 上用 llvm-mingw 20261104（LLVM 23.1.5，UCRT；版本与 sha256 在
       `windows/toolchain.tsv`，不用 Ubuntu 的 mingw-w64 包——其版本随镜像变化，且 CI 上 apt 镜像极慢）交叉编译，组件与校验和在
       `windows/sources.tsv`：mpv 0.42.0（`-Dgpl=false`，`--auto-features=disabled`，只开 `gl` / `plain-gl` /
       `d3d-hwaccel` / `wasapi` / `win32-threads` / `zlib`，不带 Lua、JavaScript、libarchive、光盘等）、FFmpeg 8.1.3（**LGPL-3.0+**：
       `--enable-version3`，不加 `--enable-gpl` / `--enable-nonfree`，与 Android / iOS 一致；`--disable-autodetect --disable-everything` 后只开播放需要的
       解码器 / 解复用器 / 解析器，协议只有 `http` / `tcp`——所有请求经本地媒体代理，不带 TLS、DASH、file、rtmp 等）、libplacebo 7.387.0
       （mpv 0.37 起必需，只开 OpenGL 后端）、libass 0.17.5、FreeType 2.15.0、HarfBuzz 15.2.0、FriBidi 1.0.18、dav1d 1.5.5、zlib 1.4。
       全部静态链接进 `libmpv-2.dll`，只依赖 Windows 系统 DLL。不再带 2023 版里的 GNU libiconv、libsoxr、Mbed TLS、libjxl、libvpl、
       libwebp、libxml2、uchardet、lcms2、shaderc、SPIRV-Cross、mujs 等。构建末尾有许可证门禁（FFmpeg 许可证串必须是
       `LGPL version 3 or later`、配置中不得有 gpl / nonfree、mpv 的 `gpl` 选项必须为 false）和导入表检查（只允许系统 DLL）。
     - **发布规则**：手动运行构建仓库的工作流（只在 `main` 上）发布 Release，标签形如 `libmpv-win-<mpv>-ff<ffmpeg>-r<n>`（取自
       `windows/VERSION`），附 `<TAG>.zip`（DLL、导入库、头文件、`BUILD_INFO.txt`）、`<TAG>-sources.tar`（对应源码：全部源码发布包 +
       构建脚本）与 `SHA256SUMS`，并用 `actions/attest-build-provenance` 生成来源证明。仓库开启了**不可变 Release**，标签只增不改：
       组件或脚本的任何改动都递增 `-r<n>` 发新 Release。发版前由 Claude 确认。
     - **接入与校验**：本仓库的 `windows/libmpv.lock` 固定标签、mpv / FFmpeg 版本与两个产物的 URL + **sha256**；`windows/CMakeLists.txt`
       在插件配置之前按它下载 zip、校验 sha256，解压到插件使用的同一目录，插件因此不再解压它的旧版本（旧压缩包仍会被插件下载，但不再使用）；
       CI 与 `release.yml` 都经同一 CMake 生效。`test/tool/libmpv_lock_test.dart` 检查清单、源码清单与许可证声明三者一致。
     - **对应源码**：`tool/release/native_sources.tsv` 收录构建仓库 Release 中的 `<TAG>-sources.tar`（sha256 与 `libmpv.lock` 一致），
       发版时进入 `*-native-sources.tar`。
       静态链接进去的工具链运行库（mingw-w64 CRT 与 winpthreads、LLVM 的 libc++ / libunwind / compiler-rt）为宽松许可证，
       在 `THIRD_PARTY_NOTICES.md` 与「关于」页列出；工具链版本记在 `BUILD_INFO.txt`。
     - **跟进更新**：`upstream-watch.yml` 每周按 `libmpv.lock` 检查 mpv 新发布与 FFmpeg 同一发布线的补丁版本，在 #56 提醒。
       mpv / FFmpeg（8.1 补丁线）或任一依赖发布安全修复时：在构建仓库改 `sources.tsv` 与 `VERSION`（`-r<n>` 递增）、经 PR 合并后发布，
       再在本仓库更新 `libmpv.lock`、`native_sources.tsv`，并按本节第 1 项同步许可证文件。
     - **补丁**（构建仓库 `windows/patches/`，随源码包分发）：① mpv 只开 `d3d-hwaccel` 时漏编 `d3d11_helpers.c`（一行 meson 改动）；
       ② **FFmpeg 的 http 协议不再读取进程环境变量 `http_proxy`**。FFmpeg 在没有显式 `http_proxy` 选项时会取环境变量，`no_proxy` 未排除
       回环地址时，播放器对本地媒体代理的请求（地址中带会话令牌）会被发给该代理（实测：MP4 与 HLS 的首个请求都发给了假代理）。
       这与 §6.4.3「播放器只连接本地代理」的边界相悖；FFmpeg 6.0 的代码相同（[#95](https://github.com/Shiroha23/Tsumugi/issues/95)；Android / iOS 的自建构建带同一补丁）。
       `integration_test/libmpv_env_proxy_test.dart`（三个平台）在进程内设置 `http_proxy` 指向一个假代理，断言播放完成且假代理收到 0 个连接；
       对未打补丁的构建该测试失败。
     - **验证（Windows 11，2026-11-24）**：`integration_test/libmpv_version_test.dart` 读出 `mpv-version=mpv v0.42.0`、
       `ffmpeg-version=8.1.3`，并逐项读回 media_kit 与本项目设置的 mpv 选项（均生效）；`integration_test/` 全部用例通过；
       硬解为 `d3d11va-copy`。1080p60（H.264 8 Mbps，20 s，profile 模式，与 better_player 评估相同的方法）：raster p95 0.6 ms
       （旧版 0.8 ms，§6.4.6 better_player 对比时记为约 0.7 ms），CPU 占单核 30–32%（旧版 36–52%），丢帧 0（旧版 1）。
     - **HLS 字幕轨的标签**（2026-11-24 的观察，当时 HLS 字幕轨直接交给 libmpv）：FFmpeg 8 把 `EXT-X-MEDIA` 的 `NAME` 作为轨道标题，
       FFmpeg 6 用 LANGUAGE。#92 起代理不再把字幕声明交给播放器，播放页的 HLS 字幕轨由字幕层经代理会话取得（§6.4.7），标签与 FFmpeg 版本无关。
     - **#84 在 FFmpeg 8 上仍然存在**（直接让 libmpv 读 HLS 字幕轨，mock 的 `hls/master_sub.m3u8`）：打开时已选中，第 1、2 条从不出现、
       第 3 条提前约 1.35 s 显示（旧版会显示被下一分片的 `WEBVTT` / `X-TIMESTAMP-MAP` 行污染的第 1、2 条）；播放中途选中，不显示任何字幕，
       且 6 s 的素材在约 2 s 处提前结束（与旧版相同）。换库不能代替 #84 的修复。
     - **行为差异**：media_kit 设置的 `osc`、`ytdl` 选项只在启用 Lua 时存在，新旧两个构建都没有 Lua，设置失败无影响（`ytdl=no` 的
       目的本来就是不调用 yt-dlp）；其余 media_kit 与本项目设置的选项在 mpv 0.42 中都存在。不带 `egl-angle`：硬解为 `d3d11va-copy`
       （旧构建实测也是 copy 模式）。
   - **Android（第 2 步，已完成，2026-12）**：与 Windows 相同的做法，构建脚本在 Tsumugi-libmpv 的 `android/`。
     - **构建**：`android/build.sh` 在 Ubuntu 24.04 上用 Android NDK r28c（与 Flutter 3.47 默认的 `ndkVersion` 相同；版本与 sha256 在
       `android/toolchain.tsv`）交叉编译 arm64-v8a / armeabi-v7a / x86_64 / x86，最低 API 24。组件与版本同 Windows（`android/sources.tsv`），
       zlib 用系统 `libz.so`；FFmpeg 的组件列表同 Windows，另加 MediaCodec 解码器（`--enable-jni --enable-mediacodec`，mpv 的
       `mediacodec-copy`）；mpv 只开 `egl-android`（media_kit 的 `vo=gpu`、`gpu-context=android`）、`android-media-ndk`、`audiotrack` /
       `aaudio`（运行时 dlopen）/ `opensles`、`zlib`。32 位 x86 关闭 FFmpeg 与 libass 的汇编（会产生文本重定位），32 位 ARM 关闭 libass 的汇编（没有该架构的实现）。
       第三方组件与 NDK 的 libc++ 全部静态链接进 `libmpv.so`，只依赖 Android 系统库（`libc` / `libm` / `libdl` / `libandroid` / `libEGL` /
       `libOpenSLES` / `libmediandk` / `libz`）。
     - **media_kit 的要求**：产物与 `media_kit_libs_android_video` 的原生库同名同布局（`lib/<ABI>/libmpv.so`、`lib/<ABI>/libmediakitandroidhelper.so`）。
       media_kit 启动时经 FFI 从 `libmpv.so` 查找 `mpv_lavc_set_java_vm`，把 JavaVM 交给静态链接的 libavcodec（MediaCodec、AudioTrack、
       Android 画面输出都要用 JNI），构建仓库的 `mpv-0.42.0-lavc-set-java-vm.patch` 导出它（接口与 media_kit 官方构建的同名补丁相同）；
       `libmediakitandroidhelper.so` 由 media-kit-android-helper（MIT，与官方构建同一提交）的单个源文件编译。
       media_kit 官方构建的 FFmpeg 补丁 `hls_mp4_seek.patch`（seek 时把 `pls->cur_init_section` 置空，让初始化段重新取用）的等效改动已在
       FFmpeg 8.1.3 的 `libavformat/hls.c` `hls_read_seek()` 中（“Reset the init segment so it's re-fetched and served appropriately”），不再需要；
       现有测试素材没有带 `EXT-X-MAP` 的 fMP4 播放列表，fMP4 HLS 的跳转没有自动化测试覆盖。
     - **构建时检查**（每个架构）：FFmpeg 许可证（`config.h`：LGPL v3+、无 GPL / nonfree）、mpv `gpl=false`、SONAME 不带版本、
       依赖只允许上述系统库且必须动态链接 `libz.so`、以 `--no-undefined` 链接、无文本重定位、LOAD 段 16 KB 对齐（Android 15 起的 16 KB 页设备）、
       media_kit 需要的导出符号（`libmpv.so` 只导出 `mpv_*`）。
     - **发布**：标签形如 `libmpv-android-<mpv>-ff<ffmpeg>-r<n>`（取自 `android/VERSION`），规则同 Windows（不可变 Release、来源证明、发版前由 Claude 确认），
       附 `<TAG>.zip`、`<TAG>-sources.tar` 与 `SHA256SUMS`。
     - **接入与校验**：本仓库的 `android/libmpv.lock` 固定标签、版本与两个产物的 URL + sha256。`android/settings.gradle.kts` 在 Flutter 的插件加载器
       `include` 了 `:media_kit_libs_android_video` 之后，把该工程的目录改为 `android/media_kit_libs_android_video/`：其 `build.gradle.kts`
       的 Java 源码与清单仍取自 pub 包（不改 pub 缓存），原生库由 `fetchLibmpv` 任务按清单下载（只用 https，限 200 MB）、校验 sha256、
       只取 `<TAG>/lib/<ABI>/` 下两个固定文件名作为 `jniLibs`。原包的 build.gradle（构建配置阶段就下载 2023 年的 jar）因此不再执行，
       也不再连接 media-kit 的 Release。本地构建、CI、`device-tests.yml` 与 `release.yml` 都走同一 Gradle 工程。升级 `media_kit_libs_android_video`
       时须确认其 Java 代码与原生库的接口没有变化。`test/tool/libmpv_lock_test.dart` 检查两个清单、源码清单与许可证声明一致。
     - **对应源码**：`tool/release/native_sources.tsv` 收录 Android 的 `<TAG>-sources.tar`，不再收 `libmpv-android-video-build` 存档与 2023 版的各组件源码。
     - **验证（Android 模拟器 `Medium_Phone_API_37.0`，x86_64，2026-12-01）**：`integration_test/libmpv_version_test.dart` 读出
       `mpv-version=mpv v0.42.0`、`ffmpeg-version=8.1.3`，media_kit 与本项目设置的 mpv 选项逐项读回生效；`integration_test/` 全部 8 个文件通过。
       **模拟器上的视频播放现在可以测了**：2023 版在模拟器上无法创建 GLES 2 上下文（见「设备与模拟器上的集成测试」的 x86_64 模拟器说明），新版本 `vo=gpu` 正常，
       `video_playback_test.dart` 13 项都通过。
     - **#95 在 Android 上已修复**：`libmpv_env_proxy_test.dart` 在 Android 上用 bionic 的 `setenv` 设置 `http_proxy`，新版本通过（假代理 0 个连接）；
       用 2023 版的库运行同一测试，MP4 与 HLS 都超时（请求被发给了假代理）。
     - **#49 在新版本上仍然存在**：在模拟器上不经 `openVideo` 的“重新打开”直接打开 HLS（`hls/master.m3u8`、`hls/index.m3u8` 各 5 次），
       6 s 的素材全部在约 0.4 s 内“播放完成”（跳到结尾）；同样直接打开 MP4 为正常的约 6 s。`openVideo` 的处理保留。
     - **体积**（`flutter build apk --release --split-per-abi`，与换库前的 main 比较）：arm64-v8a 41.64 → 43.47 MB（+1.82），
       armeabi-v7a 38.76 → 39.72 MB（+0.96），x86_64 46.76 → 49.14 MB（+2.38）。arm64 的 `libmpv.so` 12.37 → 14.05 MB（libplacebo 为 mpv 0.37 起必需，
       2023 版的 mpv 没有它），`libmediakitandroidhelper.so` 0.39 → 0.24 MB。
     - **未验证**：真机（硬解 `mediacodec-copy`、AudioTrack 输出与 16 KB 页设备）；armeabi-v7a 只经构建检查，没有在设备上运行。
   - **iOS（第 3 步，已完成，2026-12）**：与 Windows / Android 相同的做法，构建脚本在 Tsumugi-libmpv 的 `ios/`。
     - **构建**：`ios/build.sh` 在 GitHub Actions 的 macOS runner（`macos-26`，Xcode 26.6 固定在构建仓库的 `ios.yml`，版本写进 `BUILD_INFO.txt`）
       上用 Xcode 的 clang 构建三个切片：设备 arm64、模拟器 arm64 与 x86_64，最低 iOS 15.0（与本项目的 `IPHONEOS_DEPLOYMENT_TARGET` 相同）。
       组件与版本同 Windows / Android（`ios/sources.tsv`），zlib 与 libc++ 用 iOS 系统库；FFmpeg 的组件列表同 Windows，另加 VideoToolbox 硬解
       （`--enable-videotoolbox` 与 H.264 / HEVC / VP9 / AV1 / MPEG-1/2/4 / H.263 的 hwaccel）；mpv 只开 `gl` / `plain-gl` / `ios-gl`
       （media_kit_video 在设备上用 OpenGL ES 渲染 API 与 VideoToolbox 互操作，模拟器上用软件渲染 API）、`audiounit`、`zlib`；
       libass 用 CoreText 字体提供者（系统字体，含中日韩字体，与 media-kit 的旧构建相同；Android 没有系统字体提供者）。
       第三方组件全部静态链接进一个动态库 `Mpv.framework/Mpv`（安装名 `@rpath/Mpv.framework/Mpv`），模拟器两个架构合成通用二进制后与设备切片组成
       `Mpv.xcframework`（`ios-arm64`、`ios-arm64_x86_64-simulator`）。旧构建按库拆分的 Avcodec、Avformat 等多个 framework 不再存在。
     - **补丁**：FFmpeg 不读取环境变量 `http_proxy`（#95，与其他平台相同）；`ffmpeg-8.1.3-ios-videotoolbox-high-bit-depth-bgra.patch`：
       VideoToolbox 硬解高于 8 位的视频（10 位 HEVC 等）时输出 BGRA。OpenGL ES 没有 mpv 的 `ios-gl` 互操作需要的 16 位纹理，映射失败时 mpv
       不会退回软解（`video/out/gpu/video.c` 报 `Mapping hardware decoded surface failed` 后黑屏）；media-kit 的旧构建带同样效果的补丁。代价是失去 HDR。
     - **构建时检查**（每个切片）：FFmpeg 许可证（LGPL v3+、无 GPL / nonfree）与 VideoToolbox、mpv `gpl=false` 与实际启用的 `gl` / `ios-gl` / `audiounit`、
       平台（设备 `IOS`、模拟器 `IOSSIMULATOR`）与最低版本、安装名、依赖只允许 `/usr/lib` 与系统框架且必须用系统 libz、
       以 `-undefined error` 链接且没有运行时按名查找的符号（mpv 的 meson 没有为 `EAGLContext` / `AVAudioSession` 声明 OpenGLES / AVFoundation，
       链接器会默认留给运行时查找，构建脚本显式链接这两个框架）、只导出 `mpv_*`；xcframework 的两个切片目录名与架构。
       FreeType 2.15 弱链接系统的 `/usr/lib/libhvf.dylib`（Apple 的可变字体渲染库，系统没有时不加载）。
     - **media_kit 的要求**：media_kit 经 FFI 打开 `Mpv.framework/Mpv`，media_kit_video 的 podspec 以 `-framework Mpv` 链接，并按
       `.symlinks/plugins/media_kit_libs_ios_video/ios/Frameworks/.symlinks/mpv/{ios,ios-simulator}` 查找框架（由切片目录名生成），
       头文件用它自带的 mpv 0.36 版本（客户端 API 2.x 向后兼容）。产物因此与 `media_kit_libs_ios_video` 原来的 `Mpv.xcframework` 同名同布局。
     - **发布**：标签形如 `libmpv-ios-<mpv>-ff<ffmpeg>-r<n>`（取自 `ios/VERSION`），规则同 Windows（不可变 Release、来源证明、发版前由 Claude 确认），
       附 `<TAG>.zip`（`Mpv.xcframework/`、头文件、`licenses/`、`BUILD_INFO.txt`）、`<TAG>-sources.tar` 与 `SHA256SUMS`。
     - **接入与校验**：本仓库的 `ios/libmpv.lock` 固定标签、版本与两个产物的 URL + sha256。`pubspec.yaml` 把 `media_kit_libs_ios_video`
       换成本仓库的替代包 `ios/media_kit_libs_ios_video/`（path 依赖；插件类与原包 1.1.4 相同，MIT）：其 podspec 在 `pod install` 时运行
       `fetch_libmpv.sh`，按清单下载 zip（只用 https，按实际写入字节限 200 MB，限时长）、校验 sha256；用 Python 的 `zipfile` 逐条检查
       `<TAG>/Mpv.xcframework/` 下的条目（不允许符号链接、`..`、重名，条目数与解压大小有上限，解压时按实际字节累计），先解到临时目录、检查齐全后才换入
       `Frameworks/`，并建立上述 `.symlinks`。已安装时按安装时记录的清单（每个文件的 sha256 与链接目标）核对，不一致就重装；
       并发的 `pod install` 用 flock 串行化（随持锁进程退出自动释放，等锁超时则失败）。`test/tool/ios_fetch_libmpv_test.dart` 用本地 zip 夹具覆盖这些错误路径。原包下载 2023 年构建的 Makefile 不再执行，也不再连接 media-kit 的 Release。
       CI 与 `release.yml` 的 iOS 构建之后运行 `tool/release/check_ios_libmpv.sh`：`Runner.app/Frameworks/Mpv.framework/Mpv` 必须与按清单校验过的
       zip 中的设备切片逐字节相同，且应用中没有旧构建的其他框架。升级 `media_kit_libs_ios_video` 时须对照新版同步替代包。
       `test/tool/libmpv_lock_test.dart` 检查三个清单、源码清单、许可证声明与替代包的接法一致。
     - **对应源码**：`tool/release/native_sources.tsv` 收录 iOS 的 `<TAG>-sources.tar`，不再收 `libmpv-darwin-build` 存档与 2023 版的各组件源码
       （Mbed TLS、libxml2、uchardet、libpng 不再随包）。
     - **验证（iOS 模拟器，GitHub Actions `device-tests.yml` 在本 PR 分支手动触发，2026-12-01，iOS 26.5 的 iPhone 模拟器，arm64）**：
       `libmpv_version_test.dart` 读出 `mpv-version=mpv v0.42.0`、`ffmpeg-version=8.1.3`，media_kit 与本项目设置的 mpv 选项逐项读回生效；
       `video_playback_test.dart` 13 项通过（模拟器上 media_kit_video 用软件渲染，`vo=libmpv`、`hwdec-current=no`）；`integration_test/` 其余文件全部通过，没有重试。
       同一次运行中 Android 模拟器的全部文件也通过。`release.yml` 试跑：未签名 IPA 中的 `Mpv.framework/Mpv` 与 Release zip 的设备切片逐字节相同，
       `native-sources` 收录 iOS 源码包（与 Release 相同），应用中不再有 Avcodec 等旧框架。
     - **#95 在 iOS 上已修复**：`libmpv_env_proxy_test.dart` 在 iOS 上用进程中 libSystem 的 `setenv` 设置 `http_proxy`，MP4 与 HLS 都通过（假代理 0 个连接）。
     - **#49 在 iOS 模拟器上没有出现**：`hls_direct_open_test.dart` 不经 `openVideo` 的重新打开直接打开 HLS（`hls/master.m3u8`、`hls/index.m3u8` 各 3 次），
       6 s 的素材每次都正常播放约 6.2–7.5 s 后结束，没有跳到结尾（Android 模拟器上同样的打开方式约 0.4 s 就“播放完成”）。模拟器走软件渲染，真机的
       OpenGL ES 输出初始化路径不同，真机上是否出现未验证；播放页仍走 `openVideo`。
     - **体积**：Release 的 zip 17.9 MB；设备切片 `Mpv` 12.3 MB；
       未签名 IPA 19.2 MB。
     - **未验证**：真机（VideoToolbox 硬解与 OpenGL ES 互操作、10 位 HEVC 的 BGRA 路径、AudioUnit 输出）。
   - better_player 的观察保持不变：其 Windows 实现是 libmpv 软件渲染，1080p60 时 raster p95 约 16.5 ms（media_kit 约 0.7 ms），
     等它改用 mpv 0.42 起提供的 D3D11 渲染接口后再评估。
3. ~~**播放页完善**~~（已完成，见 §5.2「视频播放」）：选集与线路、上一集 / 下一集（含播完自动下一集）、播放进度记忆与书架 / 历史接入、
   清晰度切换。
4. ~~**字幕**~~（已完成，见 §5.2「视频播放」与 §6.4.7）：外挂字幕（srt / vtt / ass）由 Dart 侧经源的网络层取回、解析并显示，
   HLS 字幕轨可选。外挂与 HLS 字幕支持有限的字形样式与竖直位置（[#54](https://github.com/Shiroha23/Tsumugi/issues/54)）。声明式引擎的 `subtitles` 键见 [#53](https://github.com/Shiroha23/Tsumugi/issues/53)。
   另：`openStream` 取消后上游连接“似乎没有断开”（[#52](https://github.com/Shiroha23/Tsumugi/issues/52)）经核实是测试上游的假象，
   连接实际已关闭，见 §6.4.3「取消与资源」。
5. **DASH**：**已决定（2026-11）：apiVersion 1 不支持**，已写入 source-spec §5。MPD 改写（`BaseURL`、`SegmentTemplate`、`SegmentList` 等）
   涉及代理的地址边界，推迟到有实际需求时单独评估（[#42](https://github.com/Shiroha23/Tsumugi/issues/42)）。
6. ~~**移动端交互**~~（已完成，见 §5.2「视频播放」）：横竖屏全屏、触控手势、屏幕常亮、切到后台时暂停。
   亮度与音量手势见 §5.2。未做：iOS 真机（#31）。后台播放见 §6.4.8。
7. ~~**限速与缓存**~~（已完成）：令牌桶移到按源的 `SourceSession`，源实例、图片加载与媒体代理共用；分片走每源固定的媒体配额；
   mpv 磁盘缓存评估后保持关闭（§6.4.3「限速」「播放器缓存」）。
8. ~~**media_kit_video fork**~~（[#49](https://github.com/Shiroha23/Tsumugi/issues/49)）：实测不可行，保留“重新打开”方案（§6.4.2）。
   上游修复 Android 输出初始化与 HLS 的冲突后，可去掉重新打开（升级 media_kit 时在真机上复测）。

#### 6.4.7 字幕（M4，2026-11）

**结论：外挂字幕（`VideoContent.subtitles`）由 Dart 侧经源的网络层取回、校验、解码、解析为带有限样式与位置的时间轴，由 Flutter 显示；
不交给 libmpv。** HLS 流自带的字幕轨（WebVTT）#84 起同样不交给 libmpv：由 Dart 经该流的代理会话取回、逐个分片解析（见下「HLS 字幕轨」）。

比较的两条路：

| | (a) Dart 取回、解析、自己渲染 ✅ | (b) 经代理交给 libmpv 作为外挂字幕（`sub-add`） |
|---|---|---|
| 网络边界 | 一次性请求，经该源的 `SourceHttpClient`（白名单含每跳重定向、Cookie、默认 headers、限速），与图片同一路径 | 同样经源的网络层，但代理要新增“字幕文件”这一类内容并为它定义识别规则 |
| 解析不可信内容的代码 | Dart（内存安全），本项目自己的小解析器，有大小 / 条数上限 | FFmpeg 的 srt / webvtt / ass 解复用器与解码器 + **libass**（ASS 事件解析）；`[Fonts]` 中的内嵌字体交给 **FreeType** 解析，绘图指令（`\p`）交给 libass 光栅化。三个平台都是自建的 libass 0.17.5 / FreeType 2.15.0（§6.4.6 第 2 项） |
| 编码 | 复用 `core/encoding`，GBK 等有确定的回退规则 | 依赖 mpv 的 `sub-codepage`（uchardet 猜测），无法套用 source-spec §5 的规则 |
| 显示 | 粗体、斜体、下划线与三档竖直位置 | media_kit 默认 `libass: false`，只取 `sub-text` 的纯文本由 Flutter 显示 |

选 (a)，把不可信字幕的解析限制在 Dart 中的小型解析器，避免将 ASS 的字体与绘图交给 libass / FreeType，扩大播放器的攻击面。
播放器侧保持 `sub-auto=no`、不调用 `sub-add`。

**取回**（`core/subtitle/subtitle_loader.dart`，`shared/video/subtitle_providers.dart`）：用与代理相同的方式为该源新建客户端
（该源的 `SourceSession`：Cookie、UA、令牌桶），`openStream` 走 `source` 通道（计入 `rateLimit`，每条字幕每集一个请求），
不经本地代理（代理只服务播放器）。整个请求（含限速排队、响应头与响应体）不超过 30 s（`openStream` 的超时只限制相邻两块数据的间隔，
慢速上游可以一直拖着），换集 / 离开页面时取消。非 2xx、白名单外、人机验证等与其他请求一样失败。`SubtitleRef` 没有 `headers`，只带清单的默认 headers。

**校验**（`core/subtitle/subtitle_parser.dart`，任何一项不满足即拒绝，提示“字幕加载失败”）：

- **大小**：响应体不超过 4 MB（`Content-Length` 超过时不读，读取中超过时中止）。带大量内嵌字体的 ASS 可能因此被拒，内嵌字体本来也不用。
- **编码**（source-spec §2.2）：`SubtitleRef.charset` → BOM（UTF-8 / UTF-16）→ `Content-Type` 的 charset → 整段是合法 UTF-8 时按 UTF-8 →
  否则按 GB18030（GBK / GB2312 的超集，中文字幕最常见的非 UTF-8 编码）。Big5、Shift_JIS 等需要源声明 `charset`。
  解码后含 U+0000 的（二进制、声明错误的 UTF-16 等）拒绝。
- **格式按内容识别**（不信任 `Content-Type` 与扩展名）：去掉 BOM 与开头空白后，以 `WEBVTT` 开头（其后为空白或结尾）→ vtt；
  以 `[Script Info]` 开头 → ass（含 SSA）；第一个非空行是序号、下一行是时间轴，或第一行即时间轴 → srt。识别不了的（HTML 错误页、
  JSON、播放列表等）拒绝；`SubtitleRef.format` 给出时必须与识别结果一致。
- **内容**：最多 20000 条，单条文字最多 2000 个字符（超出截断）；结束不晚于开始、时间无法解析的条目丢弃；一条都没有时拒绝。

**解析**：每条保留去标签后的纯文本、最多 64 段字形样式以及一个竖直位置。超出的文字并入最后一段并沿用该段样式。

- **字形**：srt / vtt 识别不区分大小写的 `<b>`、`<i>`、`<u>`，vtt 支持带 class 的写法。未结束的样式延续到该条结尾，多余的结束标签忽略。其它标签去掉，字符实体照常解码。
  ass 读取 `[V4+ Styles]` / `[V4 Styles]` 的 `Bold`、`Italic`、`Underline`，按 `Format:` 定位列，由 `Dialogue:` 的 `Style` 选用。支持 `\b`、`\i`、`\u` 的数值覆盖与 `\r` 恢复行样式。
- **位置**：字幕默认位于底部。ass 采用第一个有效的 `\an` 或旧式 `\a`，没有覆盖时取所属样式的 `Alignment`（V4+ 用小键盘值，V4 用旧式值）。srt 也识别 `{\an8}` 等 `\an` 覆盖。
  vtt 只读取 `line:`：非负整数在顶部，负整数在底部。百分比低于 34% 在顶部，高于 66% 在底部，其余在中间。
- **忽略项**：ass 的绝对位置、移动、颜色、字体、字号、描边、阴影、旋转、卡拉 OK、绘图和内嵌资源。绘图模式中的指令文字继续丢弃，`\N` 转为换行，`\n` 与 `\h` 转为空格。
  vtt 跳过 `NOTE` / `STYLE` / `REGION` 块，忽略 `::cue` 样式与其它 cue 设置。

去标签用线性的手写扫描（正则在大量未闭合的 `<` / `{` 上耗时超平方）。按播放时间查询 cue 复用结束时间的最大值线段树。
Flutter 在画面的顶部、居中和底部各显示一组，同组按开始时间以换行连接。容器内嵌轨继续显示 libmpv 报告的纯文本，统一放在底部。

**HLS 字幕轨**（#84 起，`core/subtitle/hls_subtitle_loader.dart`）：

- **为什么不交给 libmpv**（实测 libmpv v0.36.0 / FFmpeg n6.0，并对照 n6.0 `libavformat/hls.c`、`webvttdec.c`、`subtitles.c` 与 mpv v0.36.0 `sub/sd_ass.c`）：
  FFmpeg 的 HLS 解复用器把整条字幕播放列表当成**一个** WebVTT 文件交给 webvtt 解复用器（`hls.c` 自己的注释：
  `TODO: handle subtitles (each segment has to parsed separately)`；只在 `strict=experimental` 时启用，media_kit 设了）。后者在打开时
  一次读完全部分片（与是否选中无关）、按队列吐包，队列下标只进不退（`hls_read_seek` 不调用子解复用器的 seek）。由此：
  1. 分片被拼接：除最后一个分片外，每条 cue 的文字后面都带着下一分片的 `WEBVTT` 与 `X-TIMESTAMP-MAP=…` 行；
  2. `X-TIMESTAMP-MAP` 被忽略（`sub-start` 比应有的早 `demuxer-start-time`，mock 素材为 1.4 s）；
  3. 播放中途才选中时，mpv 的 refresh seek 被拒（`Seek failed (Operation not permitted)`），未选中期间读过的字幕包已丢弃，之后不再有字幕
     （6 s 的素材上还会提前结束播放）；带起始位置打开（续播、换清晰度）时，初始 seek 之前预读的字幕包被 flush 掉、不再出现；
  4. mpv 缓存内往回跳时同一条显示两次（`sd_ass` 按包的 `pos` 去重，这些包没有）；`sub-clear-on-seek=yes` 能去掉重复，
     但解复用器级的往回跳之后字幕全丢（已解码的事件被清掉，队列又不回头）。
  Windows 换用 mpv 0.42 / FFmpeg 8.1.3（#94）后，据合并后的实测，(1)–(3) 的现象仍在。
  这些都在依赖内部，无法从调用方式上修好；改由 Dart 自己取、自己解析，libmpv 也不再解析 HLS 的 WebVTT 字幕轨
  （单文件容器内的字幕流仍由 libmpv 解码，见 §5.2「字幕」）。
- **取得**：代理改写主播放列表时登记字幕轨并从交给播放器的版本中去掉（§6.4.3）；新流开始播放后，播放页从会话读取轨道列表。
  选中时字幕层经**回环地址**请求同一会话的代理地址（`dart:io` `HttpClient`，不使用系统代理），只接受该会话的地址（同一端口、同一令牌），
  因此主机白名单（含每一跳重定向）、Cookie、限速通道、播放列表 4 MB 上限、`prepareTimeout`、WebVTT 文件头识别都与播放器的请求相同；
  本地来源会话（离线回放）同样经回环地址取本地播放列表与文件。字幕层在解析地址前检查分片与 MAP 的地址数（最多 10000 条，含重复地址）和
  展开后地址总字节数（估算上限为 16 MiB）。每个分片不超过 1 MB
  （`Content-Length` 超过时不读，读取中超过时中止）、30 s 内取完（超时、超限、取消时都立即断开连接，代理随之取消上游）；
  一条轨道合计不超过 8 MB（按实际读到的字节计，含失败分片已读的部分与并发中的读取）、20000 条；最多 4 个分片同时请求；
  换流、换集、离开页面或改选其他字幕时取消。播放页最多缓存当前流最近用过的 2 条轨道。错误与日志中的代理地址去掉会话令牌。
  主播放列表有多个字幕组时，只列播放器会选的变体（`BANDWIDTH` 最高，mpv 默认 `hls-bitrate=max`）引用的那一组。
- **解析与对齐**：每个分片单独解析（与外挂字幕相同的 WebVTT 规则；没有 cue 的分片是正常的），读取头部的 `X-TIMESTAMP-MAP`。
  按 RFC 8216 §3.5，cue 的 MPEG-TS 时间 = cue 时间 − `LOCAL` + `MPEGTS` / 90000（没有该头时 `LOCAL` 与 `MPEGTS` 都按 0）；播放页的进度是
  mpv 的 `time-pos`，等于 PTS − `demuxer-start-time`（mpv 默认 `rebase-start-time=yes`），因此显示时间再减去开始播放时读到的
  `demuxer-start-time`。33 位 PTS 回绕：差值按 2³³ / 90000 s 的周期折回到离 0 最近的值。跨分片重复的同一条 cue（开始、结束、文字、样式和位置都相同）只留一条。
- **显示**：从播放位置所在的分片开始向后取，再取前面的；每取完一批就更新时间轴，不必等全部取完。
  失败：字幕播放列表取不到或不是播放列表时与外挂字幕相同（提示、退回关闭）；单个分片失败时跳过它，全部失败才算失败。
- **字节区间与共享头部**（#91）：`EXT-X-BYTERANGE` 逐片请求，省略起点时接在同一资源的紧邻上一分片之后。
  无效区间使播放列表失败，区间响应不匹配或不完整时跳过该分片；响应的总长度只接受不超过 2^53 的十进制数或 `*`。
  当前 `EXT-X-MAP`（可带区间）先取回并确认是 WebVTT。补头前校验无头正文：须为有效 UTF-8，不能含 NUL 或以 `<` 开头。
  忽略 BOM、前导空白和可选的有效 `X-TIMESTAMP-MAP` 后，允许空正文，或以 cue（可带标识行）、`NOTE`、`STYLE`、`REGION` 块开头。
  时间映射优先采用分片自带的有效值，其次用当前 MAP。
  带区间的分片还可沿用同一资源较早分片的有效映射；没有 MAP 时可从资源开头的探测范围读取文件头映射。
  没有可用映射时采用 RFC 的零值。
  在线加载从播放位置所在的区间向后取，之后再补取此前的区间。当前片缺少映射时，每个资源最多向前回查 8 个区间，回查合计最多 10 s；
  取消选轨或关闭时立即中止回查。未找到可继承的映射时沿用文件头或默认值。离线下载仍按列表顺序继承。
  初始化部分、补读文件头和拼接后的额外字节均计入
  字幕轨预算，拼接后的文本仍受单片上限约束。离线下载对这类字幕应用相同的分片和字节上限，请求沿用下载器的元数据时限。
- **限制**：直播字幕只取选中时播放列表中已有的分片；`EXT-X-DISCONTINUITY` 前后的时间轴不连续时，
  缺少有效时间映射的分片可能错位。

**测试**：`test/fixtures/mock_site/video/subs/`（自制的 srt / vtt / ass，含 GBK 编码的 srt、带内嵌字体段与绘图指令的 ass、
伪装成字幕的 HTML）与 `hls/sub.m3u8`、`hls/sub0-2.vtt`；mock 服务器 `/video/{media,protected}/subs/*` 与 HLS 字幕播放列表 `hls/master_sub.m3u8`，虚构脚本源 `mock_video_script.json` 的每集都带字幕。
HLS 字幕轨（#84）：`test/core/subtitle/hls_subtitle_loader_test.dart`（时间换算含回绕、经真实代理会话取回、跳过失败分片、白名单外、
超时、取消、大小上限、只请求同一会话的地址）；`video_playback_test.dart` 中 libmpv 看不到字幕轨、`demuxer-start-time` 与换算一致，
播放页上中途选中字幕轨、下一集三条依次在各自的时间出现；`video_download_offline_test.dart` 中离线回放经本地会话取字幕轨。
#91 用 `hls/master_sub_framed.m3u8` 覆盖同资源不同映射、隐式区间及带区间的共享头部，在线与离线均校验三条 cue 的时间。

#### 6.4.8 后台播放与锁屏控制（2026-12）

> 状态：已实现（第 3 项见实现记录）。播放器维持 media_kit（三个平台，2026-12-01 决定），手机端为自建 libmpv（§6.4.6）。
> 本节为视频而写，接口放在 `shared/` 供 M5 音乐复用。画中画不在范围内（iOS 已放弃；Android 见第 9 条；Windows 见 §5.2）。

**结论**

- 新增设置「后台继续播放」（Android / iOS，**默认关**）。关闭时行为与现在相同（§5.2「切到后台」）。
- 开启时：切到后台继续出声，**视频轨停用**（`vid=no`），回到前台恢复；锁屏、通知栏、耳机 / 蓝牙按键可以播放 / 暂停 / 跳转 / 换集。
- 不引入第三方插件：Android 自写 `mediaPlayback` 前台服务与系统 `MediaSession`；iOS 在 `AppDelegate` 中设置音频会话与
  Now Playing / 远程命令。通道为本项目自己的 `io.github.tsumugi/media_session`（与 §4.5.1 的 `background_download` 同样做法）。
- 不论开关如何，都补上现在缺少的两件事：iOS 的音频会话类别（第 3 条）与 Android 的音频焦点（第 2 条）。
- Windows 本次不做（第 8 条）。

**1. 核实过的现状**（依赖版本按 `pubspec.lock`：media_kit 1.2.6、media_kit_video 2.0.1）

- `Video` 默认 `pauseUponEnteringBackgroundMode: true`，在 `paused` / `detached` 时调用 `player.pause()`
  （`media_kit_video` `lib/src/video/video_texture.dart` 281–299 行）。本项目在触控平台上传 `false`
  （`video_player_page.dart` 1018 行），改由自己的 `VideoBackgroundPause`（`video_fullscreen.dart` 89 行）在 `hidden` / `paused` / `detached` 时暂停。
  后台播放只需让 `VideoBackgroundPause` 按设置决定是否暂停，不碰 `Video` 的参数。
- media_kit 的原生部分**不设置 iOS 音频会话**：`media_kit*` 各包中没有 `AVAudioSession` 的任何调用。会话保持系统默认的
  `soloAmbient`：静音开关打开时视频没有声音、锁屏后声音停止。这一点只从代码推断，**需在 iOS 模拟器 / 真机实测**。
- media_kit_video 的 iOS 纹理用 OpenGL ES（`ios/Classes/plugin/gles/`，`EAGLContext`），插件中没有任何前后台处理。
  iOS 不允许后台进程提交 GL 命令（违反时进程被系统终止），因此后台播放时**必须**停止视频渲染。
- media_kit 的 Android 部分**不请求音频焦点**，也不处理“耳机拔出”（`media_kit_video` / `media_kit_libs_android_video` 中没有
  `AudioManager` / `AudioFocus` / `BECOMING_NOISY`）：现在播放时其他应用的声音不会停，来电时也不会自动暂停。

**2. Android**

- **前台服务** `PlaybackService`：`foregroundServiceType="mediaPlayback"`，权限加 `FOREGROUND_SERVICE_MEDIA_PLAYBACK`；
  与 `DownloadService`（`dataSync`）分开、可同时存在（两条通知）。写法同 `DownloadService`，不依赖 androidx。
  - 启动：设置开启、播放页开始播放且**应用在前台**时（Android 12+ 不允许从后台启动前台服务）。启动失败或 `startForeground`
    被拒时，本次进程内不再尝试，进入后台时退回“暂停”。前者由 `session.activate` 返回 false，后者通过 `session.unavailable` 通知 Dart。
  - 停止：离开播放页；关闭设置；暂停后 5 分钟仍未继续（停止前台状态并移除通知，进程随后可能被系统回收）；Flutter 引擎销毁（`stopWithTask`）。
  - `mediaPlayback` 没有 Android 15 对 `dataSync` 的每日时长限制。
- **唤醒**：播放中持有部分唤醒锁与 `WifiLock`（`WIFI_MODE_FULL_HIGH_PERF`；代理在 Dart 中取分片，熄屏后也要有 CPU 和网络），暂停即释放。
- **媒体会话**：系统 `android.media.session.MediaSession` + `Notification.MediaStyle`；前台服务的通知就是这条媒体通知，只有一条。
  - 动作：播放 / 暂停、快退 / 快进（10 s）、跳转（进度条拖动，`ACTION_SEEK_TO`）、上一集 / 下一集（当前线路中有才显示）。
  - 锁屏控件、蓝牙 / 有线耳机按键都经这个会话；会话只在服务运行期间为 active。
- **音频焦点**（不论设置，凡是播放都需要）：开始播放时请求 `AUDIOFOCUS_GAIN`（API 26+ 用 `AudioFocusRequest`，usage `MEDIA`、
  contentType `MOVIE`）。永久失去 → 暂停；暂时失去（来电等）→ 暂停，焦点回来且是因此暂停的才继续；可降低音量的失去 → 不处理
  （系统自动降低音量）。暂停超过 5 分钟或离开播放页时放弃焦点。
- **耳机拔出**：`ACTION_AUDIO_BECOMING_NOISY` → 暂停。会话激活期间注册（播放中及暂停后 5 分钟内；暂停时收到不做任何事）。
- **通知权限**：沿用 §4.5.1：Android 13+ 在设置由关变开且尚未授权时调用 `session.requestNotificationPermission`；被拒时前台服务照常运行。

**3. iOS**

- `Info.plist` 加 `UIBackgroundModes: [audio]`（与现有的 `NSAllowsArbitraryLoads` 无关，不改 ATS 配置）。
- **音频会话**（不论设置，开始播放时设置）：类别 `.playback`、模式 `.moviePlayback`，然后 `setActive(true)`；离开播放页时
  `setActive(false, options: .notifyOthersOnDeactivation)`。效果：静音开关打开时也有声音（视频应用的常规行为）。
- **中断**：`AVAudioSession.interruptionNotification`：开始 → 暂停；结束且带 `.shouldResume` 且是因此暂停的 → 继续。
- **路由变化**：`routeChangeNotification` 的原因为 `.oldDeviceUnavailable`（耳机拔出）→ 暂停。
- **Now Playing / 远程命令**：`MPNowPlayingInfoCenter.default().nowPlayingInfo`（标题、副标题、封面、时长、已播放时间、倍速）；
  `MPRemoteCommandCenter` 的 play / pause / togglePlayPause / changePlaybackPosition / skipForward / skipBackward（10 s）/
  nextTrack / previousTrack（按是否有上一集 / 下一集启用）。只在设置开启时注册；离开播放页时注销并清空 `nowPlayingInfo`。
- 后台执行只靠 `audio` 后台模式：**暂停后**系统会在短时间内挂起应用（不另申请宽限时间），回前台时按第 5 条自检代理。

**4. 后台时的视频轨**（两平台相同）

- 进入后台（`hidden` / `paused`）且继续播放时：记下当前视频轨，`player.setVideoTrack(VideoTrack.no())`（libmpv `vid=no`）。
  效果：不再解码和渲染画面（iOS 必须如此，见第 1 条；Android 省电）。
- 回到前台（`resumed`）：恢复原视频轨。libmpv 会重新初始化视频解码并从当前位置出画面，可能有不到 1 s 的黑屏或停顿。
- **需实测**：恢复视频轨后音画是否同步；HLS 下停用视频轨后是否仍下载视频分片（音视频复用在同一 TS 分片时仍会下载，只是不解码）；
  iOS 进入后台到 `vid=no` 生效之间是否还有一帧 GL 渲染（如有，需要在原生侧 `applicationDidEnterBackground` 前同步完成）。

**5. 本地媒体代理与令牌**

- 进入后台不关闭代理会话，令牌不轮换；后台播放中代理照常工作（Android 由前台服务和唤醒锁保持，iOS 由 `audio` 后台模式保持）。
- 回到前台时，若播放页仍在，先向代理发一次自检请求（`HEAD http://127.0.0.1:<port>/`，期望 404，2 s 超时）：
  - 可用 → 不做任何事；
  - 不可用（应用曾被挂起、监听套接字被系统回收）→ 释放 `mediaProxyProvider` 并重启代理，**新建会话**，从记下的位置重新打开当前剧集；
    不复用旧令牌，不对旧端口重试。
- 离线回放同样适用；代理重建后，从已下载的文件重新打开剧集。
- 这一检查对“设置关闭”时同样有用（暂停后长时间在后台再回来），因此不依赖开关。

**6. 换集与错误**

- 后台播完：开关开启时按现有的自动下一集逻辑打开并**继续播放**（现在是打开后立即暂停，§5.2）；打开期间通知 / Now Playing 显示“正在加载”。
- 后台换集时 `content()` 失败：停止，通知显示错误摘要。遇到 `E_CHALLENGE` / `E_LOGIN_REQUIRED`：停止，通知显示“需要验证，请回到应用”，
  回到前台后按 §5.3 由用户在 WebView 中手动完成；不在后台打开 WebView，不自动重试。
- 上一集 / 下一集与页面选集面板的按钮走同一个入口（`video_playlist.dart` 的剧集定位与播放页的换集方法），不另写换集逻辑。

**7. Dart 接口与数据边界**

- `lib/shared/media_session/`：`MediaSessionController`（`activate` / `updateMetadata` / `updatePlayback` / `setAvailableActions` /
  `commands`（`Stream<MediaCommand>`）/ `unavailable`（`Stream<void>`）/ `deactivate` / `requestNotificationPermission`），平台实现经 `MethodChannel('io.github.tsumugi/media_session')`，
  Windows 与测试用空实现。视频页通过 Riverpod 取用；M5 音乐以后复用同一接口。
- `activate` 返回 `Future<bool>`，空实现、缺少原生实现或调用失败时返回 false；收到 false 或 `unavailable` 后，播放页按关闭后台播放处理。
- 非加载状态下暂停满 5 分钟后释放媒体会话，重新播放时激活；若在后台重新激活失败，立即暂停。
- **Dart 是唯一的状态来源**：元数据与播放状态由 Dart 推给原生，原生只把按键 / 锁屏命令发回 Dart，由播放页操作播放器或换集。
  播放状态只在播放 / 暂停、倍速变化、跳转、换集时推送（带位置与时间戳，系统自己推算进度），不按秒推送。
- **原生侧不访问网络**：封面由 Dart 经 `SourceImageLoader`（源的网络层、白名单与 Cookie，§4.1 / §5.4）取得，缩放到最长边 512 px、
  编码为 PNG 后以字节传入；取不到就不显示封面。不把任何 URL 交给原生组件。
- 元数据只有标题（剧集名）、副标题（作品名与源名）、时长与封面，不包含源的地址或令牌。

**8. Windows**

- 不做。桌面应用不会被挂起，最小化后本来就继续播放；系统媒体控件（SMTC）需要 WinRT C++ 代码，收益小，留给 M5 音乐一起评估。

**9. 不做 / 以后再说**

- iOS 画中画：已放弃（libmpv 没有 `AVPlayerLayer`，需 `AVSampleBufferDisplayLayer` 送帧，成本高）。
- Android 画中画：与播放器无关（Activity 级，libmpv 纹理可用），约 60–100 行 Kotlin，本次不做，以后单独评估。
- 后台播放时只放音频流以省流量（例如 HLS 只取音频轨）：需要代理与播放器配合选流，收益只在音视频分离的 HLS 上，以后再说。

**10. 测试**（不做人工测试，§5.4）

- Dart 单元 / widget 测试：`MediaSessionController` 的空实现与假通道；播放页按开关决定是否暂停、切换视频轨与恢复、
  命令（播放 / 暂停 / 跳转 / 上一集 / 下一集）映射到 `VideoPlayback` 与播放页的换集；自检失败时重启代理并从原位置重新打开；
  后台换集遇到 `E_CHALLENGE` 时停止并给出提示。
- 设备测试（`integration_test`，Android 模拟器 + iOS 模拟器，加入 `device-tests.yml`）：
  - 开启设置后模拟进入后台（`AppLifecycleState` 由测试驱动）：播放位置继续前进，`vid` 为 `no`；回到前台后视频轨恢复、继续出画面。
  - 经通道读回原生状态：Android 前台服务在运行、`MediaSession` 为 active 且动作集合正确；iOS 音频会话类别为 `.playback`、
    远程命令已注册、`nowPlayingInfo` 的标题与时长正确。
  - 经通道注入远程命令（播放 / 暂停 / 跳转 / 下一集），播放器状态随之变化。
  - 关闭设置时进入后台仍暂停（现有用例保留）。
- 只能在真机验证（并入 #31）：锁屏界面与通知的实际外观、蓝牙 / 有线耳机按键、来电中断与恢复、静音开关、
  熄屏长时间后台播放（Android 厂商省电策略、iOS 挂起与恢复）、iOS 后台无 GL 调用（不被系统终止）。
- 素材：沿用 mock 服务器现有的 MP4 与 HLS（含 6 s 素材用于后台播完换集）。

**11. 实现拆分**（顺序执行）

1. 音频会话与音频焦点（iOS 类别 / 中断 / 路由，Android 焦点 / 耳机拔出）：不依赖开关，修正现有行为。
2. `MediaSessionController` 接口与通道、设置项（应用支持目录 `video_settings.json`）、后台视频轨切换、
   代理自检与重建、`VideoBackgroundPause` 按设置工作、后台自动下一集。
3. Android `PlaybackService` + `MediaSession` 通知；iOS 后台音频、Now Playing 与远程命令；设置页新增「视频」入口；设备测试。

**已拍板**（用户，2026-12-03）

- A.「后台继续播放」默认**关**：与现在的行为一致；后台播放耗电耗流量，由用户主动打开。
- B. Android 画中画本次**不做**，以后单独评估。
- C. 锁屏 / 通知 / 耳机的快退快进步长为 **10 s**。

**实现记录**：第 1 项已实现。测试：`test/shared/media_session/audio_session_test.dart`、`test/features/video/video_audio_session_test.dart`、`integration_test/audio_session_test.dart`。

第 2 项已实现。设置在打开播放页时读取一次，播放中修改下次打开生效。设置页的「视频」入口随第 3 项加入，因为原生前台服务和后台音频就绪前，
开启该设置会导致应用在后台被系统挂起或无法出声。测试见 `test/shared/video/video_settings_test.dart`、
`test/shared/video/media_proxy_health_test.dart`、`test/shared/media_session/media_session_test.dart`、`test/features/video/video_background_playback_test.dart`、
`test/features/video/video_media_session_test.dart`、`integration_test/background_playback_test.dart`。

第 3 项已实现。测试见 `test/shared/media_session/media_session_test.dart`、`test/features/video/video_media_session_test.dart`、
`test/features/settings/video_settings_page_test.dart`、`integration_test/background_playback_test.dart`、
`integration_test/audio_session_test.dart`。只能在真机验证的项目仍并入 #31。

### 6.5 源网络层的 HTTP/2 选型结论（2026-12）

此前源的请求经 dio 默认的 `IOHttpClientAdapter`（dart:io `HttpClient`），三个平台都只有 HTTP/1.1。

**选用：自写 dio 适配器 `NegotiatingHttpAdapter`，HTTP/2 用 [`http2`](https://pub.dev/packages/http2) 3.2.1（BSD-3，纯 Dart，dart-lang 维护），
HTTP/1.1 仍用 `IOHttpClientAdapter`。** TLS 与 ALPN 由 dart:io `SecureSocket`（Dart 自带的 BoringSSL）完成，
三个平台是同一份代码、同一种行为。

| 方案 | Windows / Android / iOS | 许可证（含原生库） | 最新稳定版（2026-12-22） | 对现有行为的影响 | 结论 |
|---|---|---|---|---|---|
| **自写适配器 + `http2`** ✅ | ✓ / ✓ / ✓（纯 Dart） | BSD-3。传递依赖 `http`、`pool`（main 已有，BSD-3） | `http2` 3.2.1 | Cookie（`CookieManager` 拦截器）、自定义 headers / UA、逐跳重定向、超时与取消、20 MB 上限、编码识别都在适配器之上，不变；代理沿用 dart:io 的环境变量规则，经代理的请求只用 HTTP/1.1 | 选用 |
| [`dio_http2_adapter`](https://pub.dev/packages/dio_http2_adapter) | ✓ / ✓ / ✓ | MIT（依赖 `http2`，BSD-3） | 2.9.0 | 依赖锁在 `http2` ^2.1.0，拿不到 3.x 的流控背压与 CVE 修复（Rapid Reset、Ping / Settings Flood 等）；`http` 地址直接按先验知识发 h2c，HTTP/1.1 明文站点全部失败；HTTP/1.1 站点每个请求都先做一次失败的 h2 握手（没有协商结果缓存）；没有建连钩子，测试无法把虚构主机名接到 mock 服务器；无请求体的请求取消时不重置流 | 不选：要改的部分比自写还多 |
| 各平台原生：[`cupertino_http`](https://pub.dev/packages/cupertino_http)（NSURLSession）+ [`cronet_http`](https://pub.dev/packages/cronet_http)（Cronet），经 [`native_dio_adapter`](https://pub.dev/packages/native_dio_adapter) 接入 | ✗（Windows 没有对应实现，WinHTTP 没有 Dart 绑定）/ ✓ / ✓ | BSD-3（Cronet 为 BSD-3 的 Chromium 代码，内嵌版约增加数 MB；Play 服务版依赖 Google Play 服务）；`native_dio_adapter` MIT | `cupertino_http` 3.3.0、`cronet_http` 1.10.3、`native_dio_adapter` 1.8.0 | 三个平台三种栈；`package:http` 的响应头是 `Map<String, String>`，多个 `Set-Cookie` 被合并成一行，Cookie 解析不可靠；系统栈自带 Cookie 存储、缓存与自动解压，要逐一关掉；无法接管建连，测试不能用虚构主机名；单元测试（主机上的 VM）跑不到原生实现 | 不选；能带来 HTTP/3，但行为不一致、Windows 缺位 |
| [`rhttp`](https://pub.dev/packages/rhttp)（Rust reqwest，经 flutter_rust_bridge） | ✓ / ✓ / ✓ | MIT（含 Rust 依赖树，需逐一核对） | 0.18.0（0.x） | 原生库经 cargokit 构建（没有可用的预编译产物时需要 Rust 工具链），引入 FFI 层与 Rust 依赖树；接口同样是 `package:http` | 不选：依赖与构建成本过高 |

**行为**（`lib/core/network/negotiating_http_adapter.dart` 等）：

1. `http`：一律交给 `IOHttpClientAdapter`（HTTP/1.1）。**不使用 h2c**：先验知识的 h2c 会让只支持 HTTP/1.1 的明文站点失败，
   `Upgrade: h2c` 已被 RFC 9113 废弃，浏览器、NSURLSession、Cronet 也都不在明文上用 HTTP/2。
2. `https`：按源（scheme + 主机 + 端口）区分。已有可用的 HTTP/2 连接时直接复用；已知只支持 HTTP/1.1 时交给
   `IOHttpClientAdapter`；否则建立 TLS 连接，ALPN 提供 `h2`、`http/1.1`（同一 origin 的并发请求共用这一次建连）。
   - 选中 `h2`：建立 HTTP/2 连接（不接受服务器推送），之后该 origin 的请求在这条连接上多路复用。
   - 选中 `http/1.1` 或未选：这条已握手的 TLS 连接直接交给 `IOHttpClientAdapter`（经 `HttpClient.connectionFactory`，不重复握手），
     并记住该 origin 只支持 HTTP/1.1（30 min 后重新探测）。
   - TCP / TLS 错误照常作为连接错误返回，不记为“只支持 HTTP/1.1”。
3. 连接管理：每个 `DioSourceHttpClient` 一个连接池（与现在每个客户端一个 `HttpClient` 相同），不同源不共用连接；
   连接上的流达到对方的 `SETTINGS_MAX_CONCURRENT_STREAMS` 时另开连接；空闲 15 s 关闭；`close()` 时全部关闭。
   连接在收到 `GOAWAY` 后不再接新请求。对方以 `REFUSED_STREAM` 或 `GOAWAY` 明确表示未处理该请求时，适配器在新连接上最多透明重发一次（包括 POST），不额外计入 `rateLimit`（RFC 9113 §8.7）。
4. 请求：伪头 `:method` / `:scheme` / `:authority` / `:path`；header 名称转小写；连接专用头不发送（source-spec §5）；
   与 dart:io 一致地补上 `accept-encoding: gzip` 与默认 UA（`Dart/<版本> (dart:io)`，会话 UA 或源 headers 优先），
   响应为 gzip 时解压，`contentLength` 按 dart:io 的约定置为 -1。
5. 响应：多值头（`Set-Cookie` 等）按列表保留；响应体以背压方式交给调用方（暂停读取即停止发送窗口更新），
   流窗口为 1 MiB，连接窗口为 32 MiB（流窗口的 32 倍），避免少数暂停或未读取的流耗尽连接窗口、阻塞其他请求。
   取消订阅或 `CancelToken` 取消时以 `RST_STREAM(CANCEL)` 中止该流，连接继续复用。`ResponseBody.extra['httpVersion']` 为 `2.0` / `1.1`。
6. 代理：与现状相同，沿用 dart:io `HttpClient` 的默认规则（`HttpClient.findProxyFromEnvironment`：`http_proxy` / `https_proxy` /
   `no_proxy` 等环境变量，主要在桌面上存在），不读取系统代理设置。某个地址按该规则要经代理时，这个请求交给
   `IOHttpClientAdapter`（HTTP/1.1，`https` 由 `HttpClient` 自己建 CONNECT 隧道），不探测 HTTP/2；`connectionFactory`
   收到代理地址时连到代理。
7. 错误映射与现在相同：连接、流与协议错误 → `DioExceptionType.connectionError`（→ `E_NETWORK`，幂等请求按 source-spec §5 重试）。

**测试**：`tool/mock_server/` 增加 TLS 端口（ALPN `h2` + `http/1.1`，用 `package:http2` 的 `MultiProtocolHttpServer`）、
只提供 HTTP/1.1 的 TLS 端口，以及接受先验知识 h2c 的明文端点；服务器记录每个请求实际使用的协议。
测试证书（自签 CA + `*.example.com` 叶证书，只用于测试）放在 `test/fixtures/tls/`。单元测试断言：服务器支持时协商为 `h2`、
只支持 HTTP/1.1 时回退且同一 origin 不再探测、明文 `http` 即使服务器接受 h2c 也用 HTTP/1.1，以及 Cookie、重定向、超时、取消、
大小上限、编码识别在 HTTP/2 上与 HTTP/1.1 结果相同。`integration_test/http2_negotiation_test.dart` 在 Windows、Android、iOS 上
经源的网络层请求 mock 服务器的 TLS 端口并断言协商结果。

**不在本次范围**：规则仓库（`RepositoryHttpClient`）与 WebDAV 仍为 HTTP/1.1；不支持 HTTP/3；不读取系统代理设置（与现状相同，只认环境变量）。
在 TLS 握手期间取消时，dart:io 与原 HTTP/1.1 路径一样，要等握手结束或对端断开才会关闭底层连接。

## 7. 里程碑

| 阶段 | 内容 |
|---|---|
| M0 | 项目骨架、CI（三平台构建 + 测试）、JS 运行时技术验证 |
| M1 | 核心：网络层、声明式规则引擎、JS 沙箱、源管理、mock 服务器 |
| M2 | 漫画 MVP：搜索、详情、阅读器、书架、历史 |
| M3 | 小说：阅读器、排版、导出 |
| M4 | 视频：media_kit 播放器、选集、倍速、进度记忆 |
| M5 | 音乐：播放列表、后台播放、歌词（2026-11-18 决定暂缓，先做 M6） |
| M6 | 规则仓库订阅、下载管理（第一期：漫画 / 小说）、WebDAV 同步，见 §4.3–§4.6 |
| M6 第二期 | 视频下载与后台下载（Android 前台服务 / iOS 宽限时间），见 §4.5.1 |
| 视频后台播放 | 后台继续播放、锁屏 / 通知栏 / 耳机控制（Android / iOS），见 §6.4.8（设计中） |
| 源主页 | 每个源一个独立页面：分类封面网格、源内搜索、源菜单（#127 已实现）；发现页改为源列表（设计中），见 §5.1.1 |
| 界面结构 | 导航改为书架 · 源 · 我的，源启动台并入发现页，桌面侧栏列出常用源，搜索改为全局入口，见 §4.7（设计已定） |
| 源应用 | 源声明应用结构（标签页、横幅 / 封面行 / 榜单等分区、多级筛选、页面跳转），客户端用固定原生组件渲染，见 §5.1.2、source-spec §9（设计中） |

## 8. 安全原则

- 源脚本运行在沙箱中，只能使用 `docs/source-spec.md` 定义的宿主 API。
- 禁止脚本访问文件系统、其他源的存储与 Cookie、任意原生能力。
- 登录时读取的网页存储令牌（source-spec §5.1）只能由本源读取，只读、只限清单声明的键，安装 / 更新时向用户展示这些键；
  登录页前后按平台清理 WebView 的网页数据，隔离限制见 §5.3。
- 单次脚本调用有 CPU 时间与内存上限，超时强制终止。
- 安装来自仓库的源时校验 sha256；安装/更新时向用户展示源的请求域名，新增的域名单独确认（§4.4）。
- 从 WebDAV 同步来的源与本地导入一样，必须经用户预览确认后才安装（§4.6）。
- 下载文件的路径只由哈希与序号构成，不使用源返回的字符串（§4.5）；视频下载存解密后的明文，只在应用私有目录，离线回放仍经本地媒体代理（§4.5.1）；WebDAV 密码只存系统安全存储（§4.6）。
