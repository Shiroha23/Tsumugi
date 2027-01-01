# Tsumugi 源规范（apiVersion 1，草案）

> 状态：草案，待评审。规范一旦发布，破坏性改动必须提升 `apiVersion`，
> 客户端需同时支持当前与上一个 apiVersion。

本文定义第三方“源”的格式。一个源描述了如何从某个站点获取某一类媒体内容。
源分两种引擎：

- **declarative**：纯 JSON，用选择器表达式描述抓取规则，适合简单站点。
- **script**：JSON 清单 + 一段 JS，在沙箱中执行，适合需要加解密、签名、复杂分页的站点。

文中所有示例均使用虚构域名 `example.com`。

---

## 1. 源清单（Manifest）

```jsonc
{
  "apiVersion": 1,
  "id": "com.example.comic",      // 全局唯一，反向域名风格，[a-z0-9._-]
  "name": "示例漫画",
  "type": "comic",                // comic | novel | video | music
  "version": "1.0.0",             // 语义化版本，用于仓库更新判断
  "author": "someone",
  "description": "",
  "lang": "zh",                   // BCP 47
  "nsfw": false,
  "icon": "https://example.com/favicon.ico",
  "coverShape": "portrait",       // 可选：封面比例的初始提示 portrait | landscape | square，缺省 portrait，见下
  "baseUrl": "https://example.com",
  "loginUrl": "/login",           // 可选：源菜单「登录 / 打开网页」打开的地址，缺省为 baseUrl
  "loginStorageKeys": ["access_token"], // 可选：登录页关闭时从网页 localStorage 读取并保存的键，见 §5.1
  "allowedHosts": ["example.com", "img.example.com"], // 网络白名单，见 §5
  "headers": { "User-Agent": "...", "Referer": "https://example.com/" },
  "rateLimit": { "requests": 5, "perSeconds": 1 },
  "timeoutMs": 15000,

  "settings": [                   // 可选：用户可调的源设置，见 §1.1
    { "key": "quality", "label": "画质", "type": "select",
      "options": ["high", "low"], "default": "high" },
    { "key": "hd", "label": "高清封面", "type": "switch", "default": false },
    { "key": "mirror", "label": "镜像路径", "type": "text", "default": "" }
  ],

  "engine": "declarative",        // declarative | script
  "rules": { /* engine=declarative 时，见 §3 */ },
  "script": null,                 // engine=script 时，JS 源码字符串或相对路径，见 §4
  "app": null                     // 可选：应用结构（标签页、分区、筛选、跳转），见 §9
}
```

**校验规则**

- `id`、`name`、`type`、`version`、`baseUrl`、`engine` 必填。
- 所有请求的主机名必须属于 `baseUrl` 的主机或 `allowedHosts`（支持 `*.example.com` 通配）。
- `loginUrl` 可为绝对地址或相对地址（基于 `baseUrl` 解析）；解析后必须是 http(s) 且主机在白名单内，否则清单校验失败。
  它只决定源菜单「登录 / 打开网页」打开哪一页，打开后的流程与「打开验证页」完全相同（白名单、导航拦截、
  Cookie 写回本源、「完成」，见 architecture §5.3）。
- `loginStorageKeys` 可选：字符串数组，最多 16 项，不能重复；每项只能包含 `[A-Za-z0-9_.:@/-]`，长度 1–64。
  `:`、`@`、`/` 用于站点常见的分层键名（如 `auth:token`、`@app/token`）；空白、引号、`{`、`}` 等其他字符不允许。
  不符合时清单校验失败。安装 / 更新预览中与访问主机一起列出（architecture §4.4），用法见 §5.1。
  旧版客户端会把它当作未知字段忽略（§1 末条），此时 `{{login.<key>}}` 为空、`tsumugi.login` 不存在。
  客户端 0.6.0 只接受 `[A-Za-z0-9_.-]`：键中含 `:`、`@`、`/` 的源在 0.6.0 上清单校验失败、无法安装，需要 0.6.1 及以后的版本。
- `coverShape` 可选：提示这个源的封面大多是哪种比例。客户端先按它排封面卡片的格子，图片到达后以实际比例为准（见下），
  所以不写或写错时格子也会换成合适的比例；写对可以省去第一次打开时的那次更换。

  | 值 | 格子宽高比 | 适用 |
  |---|---|---|
  | `portrait`（缺省） | 3:4 | 竖版封面 |
  | `landscape` | 16:9 | 横版封面（如视频截图） |
  | `square` | 1:1 | 方形封面（如专辑、有声书） |

  它影响源应用、源主页、源内搜索和搜索页里该源那一组的封面卡片（横版每行的张数较少），也用作详情页封面加载完成前的占位比例；
  列表行的小封面，以及收藏、历史、下载等混放多个源的页面不受影响。源应用的分区和 `feed` 页可以各自覆盖（§9.1、§9.2）。
  客户端按每个列表最前面几张封面的实际比例决定整个列表的格子，同一列表只用一种格子，最多更换一次；筛选、`switch` 的每个选项各自判断，
  结果记在本机（architecture §4.8.4「封面比例」）。0.12.0 及更早的版本只按声明排格子。
  格子不要求每张图片都符合：图片与格子不是同一类比例（竖、方、横）时，客户端完整显示图片，不裁切；详情页一律按图片的真实比例显示。
  不认识的值不算校验失败：按没有声明处理，并在导入预览与调试面板中给出警告（以后的版本可能增加新的值）。
- `settings` 的校验见 §1.1。
- 未知字段忽略（向前兼容），但会在调试面板中给出警告。

### 1.1 源设置（`settings`）

每一项在源菜单「源设置」中显示为一个控件，按源保存。支持的 `type`：

| `type` | 控件 | 值 | `default` | 缺省 `default` |
|---|---|---|---|---|
| `select` | 单选列表 | `options` 中的一个字符串 | 必须是 `options` 之一 | `options[0]` |
| `switch` | 开关 | 布尔 | 必须是布尔 | `false` |
| `text` | 单行文本 | 字符串，最长 1024 个 UTF-16 码元，不含控制字符（C0 / C1、DEL）与 U+2028 / U+2029 | 必须是满足同样限制的字符串 | `""` |

**校验**（不通过则清单校验失败，导入被拒绝；客户端每次加载已安装的清单时同样执行，
客户端升级后不再通过的已安装源显示为「清单不可用」，需要更新或重新导入该源）：

- `key` 只能包含 `[A-Za-z0-9_]`，长度 1–64，同一清单内不能重复；`label` 不能为空。
- `select` 的 `options` 至少一项、都是非空字符串且不重复；`default` 不在 `options` 中视为错误。
- `default` 的类型与上表不符视为错误（例如 `switch` 的 `default` 为 `"true"`）。`"default": null` 等同于省略 `default`（取上表的缺省值）。
- **未知 `type`**（将来的版本可能增加）：不算错误，导入时给出警告；该项不在界面中显示，
  脚本读到的始终是清单中的 `default`（原样，可为任意 JSON 值），模板中为其 JSON 编码（字符串除外，见下）。
- 非 `select` 的项给出 `options` 时忽略。

**取值与保存**

- 用户修改的值按源保存在客户端数据库中；没有修改过的项取 `default`。
  读取时再次检查：保存的值与当前清单不符（类型不对、不在 `options` 中、超长）时视为未设置，取 `default`。
- 升级 / 覆盖安装源时，保留仍然有效的值（同一 `key`、同一 `type`、值通过上述检查），其余丢弃。删除源时一并删除。
- 脚本中通过 `tsumugi.source.settings[key]` 读取（§4.2），声明式规则中通过 `{{setting.<key>}}` 读取（§3.2：
  字符串原样代入，其他值代入其 JSON 编码，例如布尔值为 `true` / `false`；值为 `null` 时视为未定义）。清单中的每一项都有值。
- 「恢复默认」或选回默认值的项不会保存；源升级后改了 `default` 时，这些项跟随新的默认值。

**生效时机**：在「源设置」中保存后，客户端释放该源当前的运行实例（脚本源的 worker 随之结束，模块级变量重置），
下一次请求时按新设置重建。与升级源相同，保存时**已在进行中的调用会被中断**（其请求被取消、脚本运行时被释放），
界面按普通错误处理，用户重试即可。Cookie 与 `tsumugi.storage` 不受影响。

---

## 2. 统一数据模型

各引擎最终都产出以下结构（字段名即 JSON 键名）。

### 2.1 通用

```ts
type Headers = Record<string, string>;

interface PageResult<T> {
  items: T[];
  hasMore: boolean;
}

interface SearchItem {
  id: string;            // 源内唯一，通常是详情页相对 URL
  title: string;
  cover?: string;
  coverHeaders?: Headers;
  subtitle?: string;     // 作者 / 歌手 / 更新状态 等
  tags?: string[];
  link?: Link;           // 可选：只在应用结构（§9）的分区中生效，点击跳到页面而不是详情；其他地方忽略
}

interface Detail {
  id: string;
  title: string;
  cover?: string;
  author?: string;
  description?: string;
  tags?: string[];
  status?: "ongoing" | "completed" | "unknown";
  updatedAt?: string;    // ISO 8601
  units: Unit[];         // 章节 / 剧集 / 曲目
  // video 可有多个线路：
  groups?: { name: string; units: Unit[] }[];
  links?: LinkItem[];    // 可选：作者页、专题页等跳转，见 §9.5
}

interface Unit {         // 章节 / 剧集 / 曲目的统一抽象
  id: string;
  title: string;
  index?: number;
  updatedAt?: string;
}
```

### 2.2 按类型的内容（content）

```ts
// comic
interface ComicContent {
  images: { url: string; headers?: Headers }[];
}

// novel
interface NovelContent {
  text: string;          // 纯文本，段落以 \n 分隔；或 html=true 时为受限 HTML
  html?: boolean;
  nextPageId?: string;   // 章节内分页
}

// video
interface VideoContent {
  streams: {
    url: string;
    type?: "hls" | "dash" | "mp4" | "auto";
    quality?: string;    // "1080p" 等
    headers?: Headers;
  }[];
  subtitles?: {
    url: string;
    lang?: string;       // 显示在字幕菜单中的标签，如 "简体中文"；缺省为“字幕 n”
    format?: "srt" | "vtt" | "ass";  // 给出时必须与内容一致（见下）；空串视为未给出
    charset?: string;    // 可选：字幕文件的字符集，如 "big5"（§5 的标签）
  }[];
}

// music
interface MusicContent {
  streams: { url: string; quality?: string; headers?: Headers }[];
  lyrics?: { format: "lrc" | "text"; content: string };
}
```

**视频字幕（`VideoContent.subtitles`）**：客户端经本源的网络层取得字幕文件（与其他请求一样受白名单、Cookie 域、默认 headers 与
`rateLimit` 约束，只在用户选中时请求），在客户端内解析为纯文本显示，**不交给播放器**。

- 格式按内容识别：vtt 以 `WEBVTT` 开头，ass（含 SSA）以 `[Script Info]` 开头，srt 以序号 + 时间轴（或直接以时间轴）开头；
  识别不了的、与 `format` 不符的拒绝。只显示文字：ass 的样式、位置与特效，内嵌字体与绘图指令都被忽略。
- 文件不超过 4 MB、须在 30 s 内取完；字符集依次取 `charset`、BOM、`Content-Type` 的 charset；都没有时，内容是合法 UTF-8 则按 UTF-8，否则按 GB18030（GBK）。
- 声明式规则用 `content.subtitles` 声明外挂字幕（§3.1「视频外挂字幕」），脚本源由 `content()` 直接返回。
- HLS 流在主播放列表中声明的字幕轨（`EXT-X-MEDIA:TYPE=SUBTITLES`，WebVTT）也可以选择，不需要写进 `subtitles`；
  菜单中的标签依次取 `NAME`、`LANGUAGE`。客户端在选中时经本地媒体代理（与音视频同一套限制，见下文「音视频」）取字幕播放列表与全部分片，
  在客户端内逐个分片解析（规则同上，只显示文字），按分片的 `X-TIMESTAMP-MAP` 对齐画面（RFC 8216 §3.5：没有该头时，cue 时间 0 对应 MPEG-TS 时间 0）。
  每个分片不超过 1 MB，一条字幕轨合计不超过 10000 个分片、8 MB；直播流的字幕轨只取选中时播放列表中已有的分片。

#### 2.2.1 小说正文（`NovelContent`）

**纯文本**（`html` 省略或为 `false`）：按 `\n`（或 `\r\n`）切分为段落；每段去除首尾空白
（含全角空格 `U+3000` 与不换行空格 `U+00A0`），空段丢弃。段首缩进由阅读器统一添加，源不必、也不应自行缩进。

**受限 HTML**（`html = true`）：客户端解析后按白名单转换为自己的排版结构，**从不交给浏览器 / WebView 渲染**。

| 类别 | 标签 | 处理 |
|---|---|---|
| 块级 | `p` `div` `h1`–`h4` `blockquote` | 各自成段；`h1`–`h4` 为标题样式，`blockquote` 为引用样式 |
| 换段 | `br` | 结束当前段落（等同段落分隔） |
| 分隔线 | `hr` | 独立成块 |
| 行内 | `span` `em` `i` `strong` `b` `u` `s` `del` | `em`/`i` 斜体，`strong`/`b` 粗体，`u` 下划线，`s`/`del` 删除线，`span` 无样式 |
| 注音 | `ruby` `rt` `rp` | `rt` 以小号字紧随其基字显示，`rp` 丢弃 |
| 图片 | `img` | 只读取 `src` 与 `alt`；独立成块（段落内的图片会把段落拆开） |
| 整体丢弃（含内容） | `script` `style` `template` `noscript` `iframe` `frame` `frameset` `object` `embed` `applet` `svg` `math` `canvas` `audio` `video` `source` `track` `head` `title` `meta` `link` `base` `form` `input` `button` `select` `option` `textarea` | |
| 其他 | 任意其他标签（如 `a`、`font`、`table`、`li`） | 去掉标签、保留文字；`table` / `ul` / `ol` / `li` / `section` / `article` 等块级容器按段落边界处理 |

- **属性**：除 `img` 的 `src` / `alt` 外，所有属性（含 `style`、`class`、`id`、全部 `on*` 事件、`href`）一律丢弃。
- **`img src`**：相对地址基于清单 `baseUrl` 解析；解析后只接受 `http` / `https`（`data:`、`javascript:` 等丢弃整张图片）。
  图片经统一图片加载器下载，携带清单 `headers`，同样受主机白名单（§5）约束。
- **空白**：连续空白折叠为一个空格；每段首尾空白（含 `U+3000`、`U+00A0`）去除，空段丢弃。HTML 实体正常解码。

**章节内分页**：`nextPageId` 不为空时，客户端以它作为 `unitId` 再次调用 `content`，把各页正文按顺序拼接为一章。
出现以下情况时停止：`nextPageId` 为空、与已取过的页重复、等于详情中某个章节的 `id`（即“下一页”实为下一章），
或已取满 100 页。

**阅读位置**：小说的进度 `position` 是**章节内字符偏移**，以“各块按顺序以 `\n` 连接”的纯文本计算：
段落为其文字（`rt` 注音计入，缩进不计入），图片与分隔线各计 1 个字符。

---

## 3. 声明式引擎（engine = "declarative"）

### 3.1 结构

```jsonc
"rules": {
  "search": {
    "request": {
      "url": "/search?q={{keyword}}&page={{page}}",
      "method": "GET",                 // GET | POST
      "body": null,                    // POST 时的模板字符串
      "headers": {},
      "charset": null                  // 可选：强制按此字符集解码响应，如 "gbk"（§5）
    },
    "list": "css:.result-item",        // 列表节点
    "fields": {                        // 对每个列表节点求值
      "id": "css:a@href",
      "title": "css:.title@text",
      "cover": "css:img@data-src || css:img@src",
      "subtitle": "css:.author@text"
    },
    "hasMore": "css:.pagination .next" // 存在即为 true
  },

  "explore": [                         // 可选：发现页，多个分类
    { "name": "最新", "request": { "url": "/latest?page={{page}}" },
      "list": "...", "fields": { "...": "..." } }
  ],

  "detail": {
    "request": { "url": "{{id}}" },
    "fields": {
      "title": "css:h1@text",
      "cover": "css:.cover img@src",
      "author": "css:.author@text",
      "description": "css:.intro@text",
      "tags": "css:.tags a@text[]"
    },
    "units": {
      "list": "css:.chapter-list li",
      "fields": { "id": "css:a@href", "title": "css:a@text" },
      "reverse": true                  // 站点倒序列出时反转
    }
  },

  "content": {
    "request": { "url": "{{unitId}}" },
    // comic:
    "images": "css:.page img@data-src[]"
    // novel:  "text": "css:#content@text", "nextPageId": "css:a.next@href"
    // video:  "streams": "regex:\"url\":\"(.+?\\.m3u8)\"@1[]", "subtitles": "css:video track@src[]"
  }
}
```

**补充说明**

- `detail.request` 可省略，默认 `{ "url": "{{id}}" }`；`content.request` 可省略，默认 `{ "url": "{{unitId}}" }`。
- `list` 表达式总是取全部匹配（无需 `[]`），且不做默认提取：每个匹配节点（HTML 元素或 JSON 值）
  作为 `fields` 中各表达式的输入。
- 列表条目缺少 `id` 或 `title` 时跳过该条目；unit 缺少 `id` 时跳过。unit 的 `index` 为（反转后的）序号，从 0 开始。
- `hasMore`：结果非空即为 true（匹配到的节点即使没有文本也算），但单个值 `false` / `0` 视为 false（便于 JSON 接口）。省略时为 false。
- `explore` 分类的 id 为其在数组中的下标（`"0"`、`"1"`…）。
- `request.charset` 可选，用于 `Content-Type` / `<meta>` 缺失或声明错误的站点；必须是 §5 支持的字符集标签，
  否则创建源时报 `E_PARSE`。
- `POST` 且规则未给出 `Content-Type` 时：`body` 以 `{` 或 `[` 开头按 `application/json`，否则按
  `application/x-www-form-urlencoded`。
- 清单 `headers` 会合并到每个请求，并附在封面（`coverHeaders`）、图片与流的 `headers` 上（§5）。

**`content` 的键（按清单 `type`）**

| type | 键 | 说明 |
|---|---|---|
| comic | `images` | 多值，图片 URL |
| novel | `text`、`nextPageId` | `text` 为多值时以 `\n` 连接；`nextPageId` 作为下一次 `content` 的 `unitId` |
| video | `streams`、`subtitles` | `streams` 多值，流 URL；`type` 按扩展名推断（`.m3u8`→hls，`.mpd`→dash，`.mp4`→mp4，其余 auto）。`subtitles` 可选，见下 |
| music | `streams`、`lyrics` | `lyrics` 含 `[mm:ss` 时间标签时 `format` 为 `lrc`，否则为 `text` |

其他键忽略并在调试日志中警告。

**视频外挂字幕（`content.subtitles`）**：产出 §2.2 的 `VideoContent.subtitles`（与脚本源相同的结构）。可选，
省略（或为 `null`，与规则中其他可选键一致）时没有外挂字幕。有两种写法：

```jsonc
// 简写：一个多值表达式，每个值是一条字幕的 URL（没有 lang，菜单中显示为“字幕 n”）
"subtitles": "css:video track@src[]"

// 完整写法：与 detail.units 相同的 list + fields，每个列表节点产出一条字幕
"subtitles": {
  "list": "json:$.subs[*]",          // 列表节点，总是取全部匹配（同 §3.1 的 list）
  "fields": {
    "url": "json:$.file",            // 必需
    "lang": "json:$.label",          // 可选：菜单标签
    "format": "json:$.type"          // 可选：srt | vtt | ass（不区分大小写，另接受 webvtt / ssa）
  },
  "charset": "gbk"                   // 可选：常量字符集标签，作用于本规则产出的全部字幕
}
// HTML 的 <track> 本身就是列表节点，用 xpath 的属性轴取它自己的属性：
// "subtitles": { "list": "css:video track", "fields": { "url": "xpath:@src", "lang": "xpath:@label" } }
```

- `url` 基于 `baseUrl` 解析为绝对地址；解析失败或协议不是 `http` / `https` 的条目丢弃。缺少 `url` 的条目丢弃（调试日志）。
- `lang` 为空时省略（客户端显示“字幕 n”）。
- `format`：表达式结果为空时按 URL 路径的扩展名推断（`.srt`→srt，`.vtt`→vtt，`.ass` / `.ssa`→ass，不区分大小写；
  其余不填，由客户端按内容识别）；结果非空时必须是 `srt` / `vtt` / `webvtt` / `ass` / `ssa`（不区分大小写，
  产出时规范化为 `srt` / `vtt` / `ass`），否则**丢弃该条目**（调试日志），不会当作未给出。
- `charset` 不是表达式，而是与 `request.charset` 相同的常量字符集标签（字符集是站点的属性，而不是页面数据）；
  必须是 §5 支持的标签，否则创建源时报 `E_PARSE`。
- 结构错误（`subtitles` 不是 `null`、字符串或对象、缺少 `list` 或 `fields.url`、`fields` 中出现非字符串值）
  在创建源时报 `E_PARSE`（不论 `type`）；`fields` 中的未知键在调试日志中警告并忽略。只有 `type` 为 `video` 时
  才使用 `subtitles`，其他类型同其他未知键一样警告并忽略。
- 字幕不附带清单 `headers`：客户端经本源的网络层取字幕，默认 headers 在那里合并（§2.2「视频字幕」）。

每个规则（`search` / `explore` / `detail` / `content`）**只发一次请求**。同一页面内的间接取值用 `|>` 管道
（如 `css:script@text |> regex:...`）；需要多次请求才能拿到内容的站点（例如先取 iframe 地址再取 m3u8），
请改用 `script` 引擎（§4）。见 §8 第 1 项。

### 3.2 模板变量

| 变量 | 可用位置 | 说明 |
|---|---|---|
| `{{keyword}}` | search | 已 URL 编码 |
| `{{page}}` | search / explore | 从 1 开始 |
| `{{id}}` | detail | SearchItem.id |
| `{{unitId}}` | content | Unit.id |
| `{{baseUrl}}` | 全部 | 清单中的 baseUrl |
| `{{setting.<key>}}` | 全部 | 用户设置值（§1.1；布尔值为 `true` / `false`） |
| `{{login.<key>}}` | 仅请求 `headers` 的值 | 登录时保存的网页存储值（§5.1）；`key` 必须在 `loginStorageKeys` 中声明，原样代入 |
| `{{param.<k>}}` / `{{filter.<k>}}` | 应用结构的数据规则 | 页面参数与筛选值，见 §9.8 |

相对 URL 一律基于 `baseUrl` 解析：请求地址，以及结果中的 `cover` / 图片 / 流地址都会解析为绝对 URL；
`id`、unit `id`、`nextPageId` 保持原样，在下一次请求时再解析。

未定义的变量替换为空字符串并记录调试日志。请求主机必须在白名单内（§5），否则返回 `E_HOST_NOT_ALLOWED`。

`{{login.<key>}}` 的补充规则：

- 只在请求的 `headers` 值中代入，例如 `"Authorization": "Bearer {{login.access_token}}"`。
  出现在 URL、`body`、`form` 等其他位置时按未定义处理（空字符串 + 调试日志）——令牌放在地址里容易进入日志、
  `Referer` 与历史记录；需要把令牌放进地址或请求体的站点请用脚本源（§4.2 `tsumugi.login`）。
- `key` 按 `loginStorageKeys` 的字符集识别，可以包含 `:`、`@`、`/`，例如 `{{login.@app/token}}`；
  其他变量（如 `{{setting.<key>}}`）的写法不变。
- 未声明的键、尚未登录（没有保存值）时都按未定义处理，即代入空字符串；源可以据此由站点返回的错误
  映射为 `E_LOGIN_REQUIRED`，由界面引导用户登录。
- 值不写入调试日志：日志中的请求头若含有 `login.*` 代入的值，一律显示为 `<login>`。
- 含有 `login.*` 代入值的请求头与 `Authorization` / `Cookie` 一样，**跨主机重定向时不转发**（§5）。

### 3.3 选择器表达式

格式：`<引擎>:<选择器>[@<提取>][[]]`

| 引擎 | 示例 | 说明 |
|---|---|---|
| `css` | `css:.item > a@href` | CSS 选择器 |
| `xpath` | `xpath://div[@class='t']/text()` | XPath 1.0 |
| `json` | `json:$.data.list[*].name` | JSONPath（响应为 JSON 时） |
| `regex` | `regex:src="(.+?)"@1` | 对原始文本匹配，`@n` 取第 n 个捕获组 |
| `js` | `js:result.trim()` | 小段 JS 后处理，`result` 为上一步值；在同一沙箱中执行 |

**提取（`@`）**：`@text`（默认，去首尾空白）、`@html`、`@outerHtml`、`@<属性名>`、regex 的 `@<组号>`。

**多值**：末尾 `[]` 表示取全部匹配，返回数组；否则只取第一个。

**组合**：

- `A || B`：A 结果为空时用 B（回退）。
- `A |> B`：A 的结果作为 B 的输入（管道），例如 `css:script@text |> regex:var url='(.+?)'@1`。

表达式求值失败时返回空值，并在调试日志中记录，不抛出到 UI。

**细则**

- 默认提取：css / xpath 取文本（去首尾空白）；regex 取整个匹配（组 0）；json 取匹配值本身
  （字符串原样，数字 / 布尔转字符串，对象 / 数组序列化为 JSON）。`null` 视为空。
- `json` 不支持 `@提取`：JSONPath（RFC 9535）在过滤器中用 `@` 表示当前节点，如 `json:$.list[?@.score > 8].name[]`。
- `xpath` 的 `@提取` 只在 `@` 紧跟名称、`]`、`)`、`*` 或引号之后时识别，因此 `xpath://a/@href`
  是 XPath 属性轴，`xpath://a@href` 是提取，两者结果相同。XPath 结果可以是元素、属性、文本节点或原子值
  （如 `count(//li)`）。
- `||` / `|>` 只在其后紧跟 `<引擎>:` 时才是运算符，因此 JS 代码或正则中的 `||` 不会被切分。`|>` 优先级高于 `||`。
- 管道：中间步骤没有 `@提取` 时把原始节点传给下一步（如 `css:#intro |> css:b`）；上一步为多值时，
  css / xpath / json / regex 步骤对每个值分别求值后拼接。只要任一步骤带 `[]`，结果即为多值。
  css / xpath 的输入为字符串时按 HTML 解析，json 的输入为字符串时按 JSON 解析，regex 作用于元素时匹配其 outerHtml。
- 任一步骤为空（包括提取出的空字符串）或失败，整条管道为空，进而触发 `||` 回退。
- `js:` 之后是一个 **JS 表达式**（不是语句），其值即结果；`result` 为上一步的值（多值时为数组，
  作为首个步骤时：对整份响应为原始文本，对列表条目为其文本或 JSON 值），只能是 JSON 兼容值。返回数组即为多值，返回 `null` / `undefined` 即为空。
  同一个源的所有 `js:` 片段在同一个沙箱中执行（限制同 §4.4），沙箱中不提供 `tsumugi` 宿主 API，
  `eval` / `Function` 不可用。片段在加载源时统一编译，单个片段的语法错误只影响它自己。

---

## 4. 脚本引擎（engine = "script"）

### 4.1 入口

脚本是一个 ES2020 模块，导出以下异步函数（未实现的视为不支持该能力）。
模块不能 `import` 其他模块，也不支持顶层 `await`；`eval` 与 `Function` 构造器不可用。

```js
export async function search(keyword, page) { /* → PageResult<SearchItem> */ }
export async function explore() { /* → [{ name, id }]，可选 */ }
export async function exploreList(categoryId, page) { /* → PageResult<SearchItem> */ }
export async function detail(id) { /* → Detail */ }
export async function content(unitId) { /* → ComicContent | NovelContent | VideoContent | MusicContent */ }
export async function appData(key, ctx) { /* 应用结构的数据，可选，见 §9.4 */ }
```

**能力检测**：客户端只从源码静态判断脚本提供了哪些入口，用于决定是否显示搜索、分类等入口，无需创建源实例。
识别 `export [async] function[*] 名字`、`export const|let|var 名字 = …`（含同一声明中逗号分隔的简单绑定），
以及 `export { 名字, 本地名 as 名字 }`（忽略 `default` 和带引号的导出名）。注释中的导出声明一般不计入，但块注释里位于行首的仍可能被计入。
其他导出写法（如 `export default`、解构导出）仍按运行时规则处理，对应入口可能不显示。

**返回值规范化**（客户端在解析为 §2 模型之前进行）：

- `cover`、图片 / 流 / 字幕的 `url` 为相对地址时基于 `baseUrl` 解析为绝对地址；`id`、unit `id`、`nextPageId` 保持原样。
- 清单 `headers` 合并到 `coverHeaders` 与图片 / 流的 `headers`（结果中的同名项优先）。
- `images` / `streams` 的元素可以直接写成 URL 字符串，等价于 `{ url }`。
- `explore()` 返回的数字 `id` 转为字符串；`detail()` 省略 `units` 时视为空数组。
- 返回值不符合 §2 结构 → `E_PARSE`（`images` / `streams` / `subtitles` 中既不是字符串也不是对象的元素同样报错，不会被静默丢弃）；
  未捕获的普通 JS 异常（没有 `code`）以及未知的 `code` 同样报告为 `E_PARSE`。
- 模块求值（加载）失败时同样保留错误码：顶层超限 → `E_LIMIT`，顶层 `throw { code, status }` 原样上报，其余 → `E_PARSE`。
- `script` 字段目前只支持内联源码（以相对路径引用的脚本返回 `E_UNSUPPORTED`）。

### 4.2 宿主 API（全局对象 `tsumugi`）

所有 I/O 均为异步。**除此之外不存在任何宿主能力**（无 `fetch`、无文件系统、无定时器以外的原生 API）。

```ts
declare const tsumugi: {
  source: { id: string; baseUrl: string; settings: Record<string, unknown> };

  http: {
    request(opts: {
      url: string;                       // 相对 URL 基于 baseUrl
      method?: "GET" | "POST" | "PUT" | "DELETE" | "HEAD";
      headers?: Headers;
      body?: string | Record<string, unknown>; // 对象时按 JSON 发送
      form?: Record<string, string>;     // application/x-www-form-urlencoded
      responseType?: "text" | "json" | "bytes";
      charset?: string;                  // 强制按此字符集解码 text / json（如 "gbk"），默认自动识别（§5）
      followRedirects?: boolean;         // 默认 true
    }): Promise<{ status: number; headers: Headers; url: string; body: any }>;
    get(url: string, headers?: Headers): Promise<string>;   // 便捷方法，返回文本
    getJson(url: string, headers?: Headers): Promise<any>;
  };

  html: {
    parse(text: string, baseUrl?: string): HtmlNode;
  };

  crypto: {
    md5(s: string): string;              // 返回 hex
    sha1(s: string): string;
    sha256(s: string): string;
    hmacSha256(key: string, s: string): string;
    base64Encode(s: string): string;
    base64Decode(s: string): string;
    aesDecrypt(opts: { data: string; key: string; iv?: string;
                       mode: "CBC" | "ECB" | "GCM"; encoding?: "base64" | "hex" }): string;
    aesEncrypt(opts: { /* 同上 */ }): string;
  };

  storage: {                             // 按源隔离的 KV，值需可 JSON 序列化
    get(key: string): Promise<any>;
    set(key: string, value: any): Promise<void>;
    remove(key: string): Promise<void>;
  };

  cookies: {                             // 仅限本源的 Cookie 域
    get(url: string): Promise<Record<string, string>>;
    set(url: string, name: string, value: string): Promise<void>;
  };

  login: {                               // 只读：登录时保存的网页存储值（§5.1）
    get(key: string): Promise<string | null>;
  };

  ui: {
    // 请求用户在 WebView 中手动完成登录/验证，完成后 Cookie 自动写回本源
    openWebView(url: string, opts?: { title?: string; doneWhenUrlMatches?: string }): Promise<void>;
    toast(message: string): void;
  };

  log: { debug(...a: any[]): void; info(...a: any[]): void; error(...a: any[]): void };
};

interface HtmlNode {
  select(css: string): HtmlNode[];
  selectFirst(css: string): HtmlNode | null;
  xpath(expr: string): HtmlNode[];
  text(): string;
  html(): string;
  outerHtml(): string;
  attr(name: string): string | null;
  absUrl(attrName: string): string | null;
}
```

**细则**

- `tsumugi` 及其各命名空间、`tsumugi.source`（含 `settings`）均被冻结。`settings` 为用户设置值，未设置的键取清单默认值；
  取值规则与生效时机见 §1.1（保存设置后实例重建，新值从下一次请求起生效）。
- `http.request`：`method` 不区分大小写，只允许上面列出的五种；`body` 为字符串时按 `text/plain` 发送，
  为对象 / 数组时按 JSON 发送；`body` 与 `form` 不能同时给出。非 2xx 响应**不抛出**，由脚本检查 `status`；
  `headers` 的名称为小写。`responseType: "json"` 时 `body` 为解析后的值（空响应体为 `null`，解析失败 → `E_PARSE`），
  `"bytes"` 时为 **base64 字符串**。`charset` 只影响 `text` / `json`，必须是 §5 支持的标签，否则抛出普通异常；
  `http.get` / `http.getJson` 总是自动识别。
- `http.get` / `http.getJson`：非 2xx 抛出 `E_HTTP`（带 `status`），`getJson` 解析失败 → `E_PARSE`。
- 所有 `http.*` 的错误码见 §6：网络错误 / 超时 → `E_NETWORK`，白名单外（含重定向）→ `E_HOST_NOT_ALLOWED`，
  人机验证页 → `E_CHALLENGE`，响应体过大 → `E_LIMIT`。
- `crypto`：字符串参数按 UTF-8 编码；摘要返回小写十六进制；`base64Decode` 与 `aesDecrypt` 的结果按 UTF-8 **严格**解码，
  不是合法 UTF-8 时 → `E_PARSE`。
  AES 的 `key` / `iv` 默认按 UTF-8，可用可选的 `keyEncoding` / `ivEncoding`（`"utf8"` | `"hex"` | `"base64"`）指定；
  `data` 的明文按 UTF-8、密文按 `encoding`（默认 `base64`）。key 必须为 16 / 24 / 32 字节；CBC 需要 16 字节 iv，
  CBC / ECB 使用 PKCS#7 填充；GCM 需要 iv（通常 12 字节），128 位认证标签附在密文末尾。
  参数非法抛出普通异常；解密失败（填充 / 标签 / 编码错误）→ `E_PARSE`。
- `storage`：值以 JSON 保存，`set(key, null)` 等同于 `remove(key)`；键长 1–256 字符，不能包含 NUL。
  长度单位为 Unicode 码点：单个值 JSON 编码后最多 1 Mi，单个源（键 + 值）总计最多 10 Mi，超出 → `E_LIMIT`。
  配额检查与写入是原子的（并发的 `set`、同一源的多个实例都不能共同超额）。写操作绑定发起它的调用：
  调用结束后才轮到的写入 / 删除被丢弃。卸载源时一并删除。
- `cookies`：只操作本源的 Cookie 域（与 `http` 共用）；`url` 可为相对地址，必须在白名单内（否则 `E_HOST_NOT_ALLOWED`）。
- `login.get`：返回本源登录时保存的值（§5.1），没有保存值时为 `null`。`key` 必须在清单 `loginStorageKeys` 中声明，
  否则抛出普通异常。只读：脚本不能写入或删除这些值；令牌过期后需要用户重新登录，脚本自己刷新得到的新令牌请存进
  `tsumugi.storage`。读到的是调用时的当前值：同一次调用中 `ui.openWebView` 完成后再读，得到的是新保存的值。
  清单没有声明 `loginStorageKeys` 时 `tsumugi.login` 仍然存在，但任何 `key` 都会抛出异常。
- `ui.openWebView`：`url` 必须在白名单内（否则 `E_HOST_NOT_ALLOWED`）；`doneWhenUrlMatches` 为正则字符串（最长 512 字符），
  主框架地址匹配时自动完成，否则由用户点「完成」。Promise 在用户完成且 Cookie 已写回本源后 resolve；
  用户取消 → `E_CHALLENGE`；平台不支持 WebView → `E_UNSUPPORTED`。WebView 中导航到白名单外的主机会被阻止，
  只同步白名单内主机的 Cookie（含 HttpOnly）。清单未设置 `User-Agent` 时，之后本源的请求使用 WebView 的 UA。
  **频率限制**：单次入口调用最多调用一次（第二次 → `E_LIMIT`）；应用不在前台、已有验证页打开、
  本源上次由脚本打开的验证页关闭后 30 s 内（用户取消后 2 min 内）都直接以 `E_CHALLENGE` 拒绝，不弹窗。
  等待用户操作的时间**不计入**单次调用的 30 s 总时长，而是单独计时，上限 10 min（§4.4）；
  超过上限时验证页保持打开、Cookie 照常写回，但本次调用以 `E_LIMIT` 失败。
  注意界面层可能另有超时（如搜索），需要较长时间的登录仍建议直接抛出 `E_LOGIN_REQUIRED`，由界面引导用户打开验证页后重试。
- `ui.toast` 与 `log.*` 为发出即忘，同步返回（返回值无意义）；参数中的非字符串值按 JSON 序列化，单条最长 4000 字符（超出截断）。
  `ui.toast` 每个源每 2 s 最多显示一条，应用不在前台时丢弃。

#### 4.2.1 `HtmlNode` 的跨边界表示

脚本运行在 worker isolate 中的 QuickJS 里，解析得到的 DOM 留在同一 worker 的宿主（Dart）侧，
脚本只持有**句柄**：

- 宿主侧维护“句柄（正整数）→ DOM 节点”表；`html.parse` 返回文档节点的句柄，`select` / `xpath`
  返回句柄数组，`text()` / `attr()` 等返回字符串。同一节点在一次调用内总是同一个句柄。
- 客户端在脚本之前执行的受信任 prelude 把句柄包装成 `HtmlNode` 对象（句柄存放在私有字段中）；
  原始的句柄函数不出现在 `tsumugi` 上，脚本也不能自行构造 `HtmlNode`。
- 这些方法都是**同步**的（与 `crypto` 一样在 worker 内执行，不经过主 isolate）。
- **句柄只在本次入口调用内有效**：调用结束后宿主释放全部 DOM，之后再使用旧的 `HtmlNode` 抛出异常。
  需要跨调用保存的数据请提取成字符串。
- 单次调用内最多 200 000 个句柄、累计解析 64 Mi 字符的文本，超出 → `E_LIMIT`（DOM 不在 JS 堆中，需单独限制）。
- `text()` 返回去除首尾空白的文本内容；`html()` 为内部 HTML，`outerHtml()` 含节点自身；
  文档节点的 `html()` / `outerHtml()` 均为整份文档。`absUrl(name)` 基于 `parse` 的 `baseUrl`（缺省为源的 `baseUrl`）解析属性值。
- `xpath()` 结果中的属性 / 文本 / 原子值被包装成文本节点，可用 `text()` 读取。
- `JSON.stringify(node)` 得到其 `outerHtml()`。

### 4.3 示例

```js
export async function search(keyword, page) {
  const doc = tsumugi.html.parse(
    await tsumugi.http.get(`/search?q=${encodeURIComponent(keyword)}&page=${page}`)
  );
  return {
    items: doc.select(".result-item").map(n => ({
      id: n.selectFirst("a").attr("href"),
      title: n.selectFirst(".title").text(),
      cover: n.selectFirst("img")?.absUrl("data-src"),
    })),
    hasMore: doc.selectFirst(".pagination .next") != null,
  };
}
```

### 4.4 沙箱限制

| 限制 | 默认值 |
|---|---|
| 单次入口函数调用的总时长 | 30 s（含网络等待，不含等待用户操作） |
| 单次调用中等待用户操作（`ui.openWebView`）的时长 | 10 min |
| 纯 CPU 执行时间 | 5 s |
| 内存 | 64 MB |
| JS 调用栈 | 512 KB（递归深度见下） |
| 单次调用的 HTTP 请求数 | 50 |
| 单个响应体大小 | 20 MB |

超限时终止脚本，返回错误 `E_LIMIT`。补充说明：

- CPU 时间与总时长超限不可被脚本 `try/catch` 拦截。
- 只有 `ui.openWebView` 在等待（没有其他未完成的 `http` / `storage` / `cookies` 请求）时，总时长暂停计时，
  改计入“等待用户操作”的时长（单次调用内累计，多个并发的 `openWebView` 共用）。与之重叠的其他请求照常计入总时长；
  CPU 时间与请求数也照常计入。因此一次调用最长约为两项之和（30 s + 10 min），脚本不能借此无限挂起。
- 同一源的入口调用串行执行：等待用户操作的那次调用结束前，该源的其他调用排队等待。
- **递归深度**：栈上限按字节计，可用的层数随平台与函数而异；发布版中简单递归函数在 Windows 上约 100 层，
  Android 上约 490 层（局部变量多、参数多的函数更少）。源作者只能依赖**约 100 层**，
  递归遍历 DOM / 深层 JSON 等可能更深的场景请改用循环加显式栈。超出时抛出栈超限异常（见下一条）。
- 为保证时间限制在所有内建函数上有效，客户端用等价的实现替换了部分内建函数（architecture §6.1），
  行为与标准一致（包括 `name`、`length`、属性描述符与 `toString()` 的结果）；只有错误消息文本、错误的 `stack` 与少数函数的耗时不同。
- CPU 时间与总时长上限通常在到达时生效；少数情况下中断会晚于上限，此时调用方最晚在总时长上限加上数秒的宽限后得到 `E_LIMIT`。
- 内存与栈超限表现为**分配失败的异常**：未捕获时返回 `E_LIMIT`；脚本可以 catch 它继续执行，
  但超限的那次分配本身不会成功，内存上限始终有效。
- 触发 `E_LIMIT` 后，客户端会丢弃该源的 JS 运行时并重新求值模块，**模块级变量会被重置**。
  需要跨调用保存的数据请使用 `tsumugi.storage`。
- 宿主函数只能在入口调用进行期间使用；调用结束后才执行到的宿主调用会被拒绝。
- 单次调用的 HTTP 请求数由宿主 `tsumugi.http.*` 计数（每次 `request` / `get` / `getJson` 计一次，
  自动重试与重定向不另计）；第 51 次请求以 `E_LIMIT` 拒绝（脚本可以 catch，但本次调用不能再发请求）。
  计数按入口调用重置。响应体大小由网络层强制（§5）。
- 一次入口调用结束（含超限）时，其进行中的网络请求被取消。
- 客户端可以**取消**进行中或排队中的入口调用（例如界面等待超时、被新的搜索取代）：排队中的调用不再执行；
  进行中的调用在当前这段同步 JS 结束（通常最长为 CPU 时间上限）后中止，不再执行它的后续 JS，进行中的请求被取消，
  之后同超限一样重建运行时（模块级变量重置）。worker 无响应时取消不会生效，由下一条的看门狗兜底。
- 脚本所在的 worker 长时间无响应时，客户端放弃该 worker，该次调用以 `E_LIMIT` 失败，
  并把该源**暂时停用**一段时间（默认 2 min；仍有未退出的无响应 worker 时更久），期间该源的调用（含重新加载）
  直接失败并提示用户。声明式源的 `js:` 片段同样适用。

---

## 5. 网络行为（两种引擎共同遵守）

- 每个源有独立的 Cookie 域、限速队列与默认 headers。Cookie 域按源持久化（含会话 Cookie），重启应用后仍在；
  源被删除或用户在源菜单中清除登录状态时一并删除，升级源时保留。登录时保存的网页存储值（§5.1）与 Cookie 域同样处理。
- 请求目标主机不在 `baseUrl` 主机或 `allowedHosts` 中时，拒绝请求并返回 `E_HOST_NOT_ALLOWED`。
  **重定向的每一跳**同样检查；`followRedirects: false` 时直接返回 3xx 响应，由源自行处理。
  跨主机重定向时不转发源显式设置的 `Authorization` / `Cookie` 头，以及值中代入了 `{{login.<key>}}` 的头（§3.2）
  （Cookie 域中的 Cookie 照常按主机附加）。
- `timeoutMs` 是单次尝试（连接 + 等待响应 + 读取响应体）的上限，不含限速排队；超时 → `E_NETWORK`。
- `rateLimit` 按令牌桶执行：允许突发 `requests` 个，之后每 `perSeconds / requests` 秒放行一个；
  重试与重定向的每一跳都计入。**一个源只有一个令牌桶**：规则 / 脚本的请求、图片加载与音视频代理的请求共用，
  按请求顺序排队；不同源的令牌桶互不影响。
  - **音视频例外**：HLS 分片（含字幕分片、加密分片的密文）、密钥（`EXT-X-KEY`，轮换密钥时可能每个分片一个），
    以及单文件媒体在确认是媒体之后、不从开头开始的请求（跳转时的区间请求）**不计入** `rateLimit`，而是计入本源单独的**媒体配额**——固定为突发 10 个、之后每秒 10 个，不可配置，
    未声明 `rateLimit` 的源同样受此限制。播放列表（含直播刷新）与根地址从开头开始的请求仍计入 `rateLimit`。
    这样 `rateLimit` 很小的源也能连续播放（分片数量由片长决定，不由源控制），一个异常的播放列表也无法让客户端无节制地请求。
- 幂等请求（GET / HEAD / PUT / DELETE / OPTIONS）在连接错误或 5xx 时最多自动重试 2 次（指数退避），
  超时与非幂等请求（POST / PATCH）不重试。
- 检测到人机验证页面（403 / 429 / 503 且带有验证页特征）时返回 `E_CHALLENGE`，不重试、不尝试绕过；
  UI 引导用户在 WebView 中手动完成后再重试（见 architecture §5.3）。`E_CHALLENGE` 与 `E_LOGIN_REQUIRED`
  的错误界面都提供「打开验证页」；完成后 Cookie 写回本源的 Cookie 域（图片请求共用），并自动重试。
- 用户也可以随时从源菜单「登录 / 打开网页」主动打开 `loginUrl`（缺省 `baseUrl`，§1），流程与「打开验证页」相同，
  不受脚本 `openWebView` 的频率限制；完成后不自动重试任何请求。
- **HTTP 版本**：`https` 请求在 TLS 握手时经 ALPN 协商，服务器支持时用 HTTP/2，否则用 HTTP/1.1；`http`（明文）请求
  一律用 HTTP/1.1（不使用 h2c）。源不能选择协议版本，上面的规则（白名单、Cookie、headers、超时、重试、限速、解码）适用于两种版本。
  HTTP/2 下 header 名称一律按小写发送，`Host` 头的值作为 `:authority`，连接专用头（`Connection`、`Keep-Alive`、
  `Proxy-Connection`、`Transfer-Encoding`、`Upgrade`，以及值不是 `trailers` 的 `TE`）不发送（RFC 9113 §8.2.2）。
  一个源的多个请求可能复用同一条 HTTP/2 连接；不同源不共用连接。
  HTTP/2 有一项重试与限速例外。当服务器以 `REFUSED_STREAM` 或 `GOAWAY` 明确表示未处理该请求时，客户端在新连接上最多透明重发一次（包括 POST），不额外计入 `rateLimit`（RFC 9113 §8.7）。
- 单个响应体超过 20 MB → `E_LIMIT`。
- **响应文本解码**（声明式规则、`http.request` 的 `text` / `json`、`http.get` / `getJson`）按以下顺序确定字符集：
  1. 规则 `request.charset` / 脚本 `charset`（显式指定）；
  2. BOM（UTF-8 / UTF-16LE / UTF-16BE）；
  3. `Content-Type` 头的 `charset` 参数；
  4. HTML 文档（`Content-Type` 含 `html` / `xml` 或缺失时）前 4 KB 内第一个可识别的
     `<meta charset>` / `<meta http-equiv="Content-Type" content="…; charset=…">`，或 XML 声明的 `encoding`；
  5. UTF-8。

  字符集名称按 [WHATWG Encoding Standard](https://encoding.spec.whatwg.org/#names-and-labels) 的标签规范化，
  不区分大小写：`gb2312` / `gbk` / `x-gbk` 等按 GB18030 解码，`iso-8859-1` / `latin1` / `ascii` 按 windows-1252，
  `big5-hkscs` 按 Big5，`sjis` / `windows-31j` 按 Shift_JIS，`ks_c_5601-1987` / `windows-949` 按 EUC-KR；
  另支持 UTF-16 与全部 WHATWG 单字节编码（iso-8859-*、windows-125*、koi8-* 等）。
  不支持 EUC-JP / ISO-2022-JP。不认识的名称跳过，继续下一步（最终按 UTF-8），并记录调试日志。
  非法字节一律替换为 U+FFFD，不会导致请求失败。`responseType: "bytes"` 与图片、音视频不经过解码。
  请求方向（URL 模板、表单、请求体）始终按 UTF-8 编码。
- 图片、音视频流的 headers 由内容结构中的 `headers` 字段携带给加载器/播放器。
- **音视频**：播放器不直接访问网络，所有请求（HLS 的主 / 子播放列表、分片、密钥、初始化分片，MP4 的区间请求）都经客户端的
  本地媒体代理由本源的网络层发出（architecture §6.4），因此与其他请求一样受白名单（含每一跳重定向）、Cookie 域、默认 headers
  与限速约束（分片走媒体配额，见上文 `rateLimit`），`StreamRef.headers` 随**每个**请求发送。播放列表中白名单外的地址会播放失败。
  - apiVersion 1 只支持 HLS（`type: "hls"`）与单文件（`mp4` / `auto`）。**`dash` 不支持**：客户端跳过 `type: "dash"` 的流，
    MPD 一律拒绝；只有 DASH 的站点请用脚本源返回 HLS 或单文件地址。将来是否支持见 [#42](https://github.com/Shiroha23/Tsumugi/issues/42)。
  - 分片与单文件的响应必须是可识别的媒体容器（MPEG-TS、MP4 / fMP4、Matroska / WebM、FLV、Ogg、ADTS / MP3、AC-3、FLAC、AVI / WAV），
    字幕播放列表中的分片必须是 WebVTT（字幕轨不交给播放器，由客户端自己解析，见上文「视频字幕」）；HLS 以外的播放列表 / 清单、伪装成其他格式的分片会被拒绝。
  - `EXT-X-KEY:METHOD=AES-128` 由客户端取密钥并解密；与 `EXT-X-BYTERANGE` 同时使用暂不支持。
  - 音视频不受 20 MB 响应体上限限制；`timeoutMs` 限制等待响应头的时间，以及读取响应体时相邻两块数据的间隔（而不是整个响应）。
  - **下载**（离线播放，architecture §4.5.1）：用户下载剧集时，客户端直接经本源的网络层取同样的地址（不经播放器与代理），
    白名单、Cookie、默认 headers、`StreamRef.headers`（`Range` / `If-Range` 除外，区间由客户端决定）与限速规则与播放时相同：
    播放列表与外挂字幕计入 `rateLimit`，分片、密钥与单文件的区间续传计入媒体配额。每个剧集最多 3 个分片请求同时进行，
    因此下载期间的分片请求比播放时密集。HLS 取 `BANDWIDTH` 最高的变体；直播（没有 `EXT-X-ENDLIST`）与 `AES-128` 以外的加密方式不能下载；
    每个剧集最多 20000 个分片、合计 16 GiB。

### 5.1 登录令牌（`loginStorageKeys`）

有些站点登录后不把凭据放在 Cookie 里，而是存进网页的 localStorage，再由页面脚本放进请求头（如 `Authorization`）。
清单用 `loginStorageKeys` 声明需要的键，客户端在登录页（「打开验证页」、源菜单「登录 / 打开网页」与脚本的
`ui.openWebView` 是同一个页面，architecture §5.3）中读取这些键的值，按源保存：

- **读取时机**：主框架加载完成时请求读取，连续加载时合并尚未开始的读取；用户点「完成」（或 `doneWhenUrlMatches` 自动完成）时必定再读一次。
  同一个键以最后一次读到的非空值为准。用户取消（关闭页面）时什么都不保存。
- **读取范围**：只读主框架当前页面所在源（origin）的 localStorage，且该页面的主机必须在白名单内（§1）；
  不读 iframe、不读白名单外的源，也不读 sessionStorage、IndexedDB 等其他存储。只读声明过的键。
- **值的限制**：值必须是字符串，只允许可见 ASCII 与空格（0x20–0x7E），最长 8192 个字符。值用于 HTTP 请求头，
  非 ASCII 字符可能导致请求失败并在异常文本中带出原值。
  不符合的值丢弃，并在页面上提示是哪个键（不显示值）。读取限时 2 s，超时视为这次没有读到。
- **保存**：完成时把这次读到的键写入本源，**覆盖同名的旧值，没有读到的键保留旧值**（与 Cookie 一样只增改、不因一次空白登录而清空）。
  值与 Cookie 保存在一起，重启应用后仍在；不经 WebDAV 同步，不出现在任何导出中。
- **清除**：源菜单「清除 Cookie 与登录状态」、删除源时一并删除。升级 / 覆盖安装时保留新清单中仍然声明的键，其余删除。
- **使用**：声明式规则用 `{{login.<key>}}`（§3.2，仅请求头），脚本用 `tsumugi.login.get(key)`（§4.2）。
  图片、音视频请求不会自动带上这些值；需要时由规则把它放进结果的 `headers`（脚本源）。
- **隔离**：WebView 的网页存储与 Cookie 一样是全局的，客户端在每次打开登录页前及结束时按平台清理网页数据
  （localStorage、sessionStorage、IndexedDB 等，architecture §5.3）。Android 无法确认删除完成。
  Windows 的崩溃恢复只覆盖仍在记录中的主框架 origin，第三方 iframe 的隔离依赖 Chromium 的存储分区（未在本项目中验证）。
  代价是每次打开登录页都从空白状态开始，站点“记住我”之类的本地状态不会保留。
- 客户端只读取已经存在的值，**不在登录页中注入任何脚本修改页面，也不读取用户输入的账号密码**。
  令牌过期后由用户重新打开登录页；客户端不做自动刷新。

**安全评估**（新增宿主 API `tsumugi.login` 与模板变量 `login.*`）：

- 能力等价：脚本本来就能用 `tsumugi.cookies.get` 读到本源 Cookie 域中的登录 Cookie（含 HttpOnly），
  `login.get` 只是让另一种形式的本源凭据可读，不增加跨源能力；读到的值也只能经 `http` 发往白名单内的主机。
- 来源受限：值只来自本源白名单内主机的主框架，且只限清单声明、并在安装 / 更新预览中向用户展示过的键；
  新增的键与新增主机一样需要再确认。
- 按源隔离：已保存的值只有本源的脚本与规则可读；登录页之间的网页数据隔离见上面的平台说明。
- 不扩大攻击面：客户端只对主框架执行固定的只读脚本，返回值重新校验类型、键名、长度与字符，读取限时；
  不向页面暴露任何客户端接口。键名经 JSON 编码后作为数组字面量放进这段固定脚本，键名中的字符不能改变脚本结构。
  声明式规则的值不进日志，跨主机重定向时不转发，模板中不能放进 URL。
  脚本通过 `tsumugi.login.get` 取得的值由脚本自行放入请求，客户端沿用现有规则，跨主机重定向时剥离
  `Authorization` 与 `Cookie`。脚本作者需避免将值放入自定义请求头后跨主机重定向。
- 不碰账号密码：用户的账号密码只在站点自己的页面中输入，客户端不读取表单。
- 静态存储：与 Cookie 相同，明文保存在应用私有目录的会话文件中，不进同步与导出；不使用系统安全存储
  （与 Cookie 一致）。

```jsonc
// 例：站点登录后把令牌存在 localStorage 的 access_token 中
"loginStorageKeys": ["access_token"],
"rules": {
  "search": {
    "request": {
      "url": "/api/search?q={{keyword}}&page={{page}}",
      "headers": { "Authorization": "Bearer {{login.access_token}}" }
    }
    // ...
  }
}
```

## 6. 错误码

| 码 | 含义 |
|---|---|
| `E_NETWORK` | 网络错误 / 超时 |
| `E_HTTP` | 非 2xx 响应（附带 status） |
| `E_PARSE` | 解析失败 |
| `E_CHALLENGE` | 需要用户完成验证（UI 会提示打开 WebView） |
| `E_LOGIN_REQUIRED` | 需要登录 |
| `E_HOST_NOT_ALLOWED` | 请求了白名单外的主机 |
| `E_LIMIT` | 触发沙箱限制 |
| `E_UNSUPPORTED` | 源未实现该能力 |

脚本可 `throw { code: "E_LOGIN_REQUIRED", message: "..." }` 主动上报。脚本显式给出的 `code`
优先于一切按消息文本的推断。`E_HTTP` 可附带 `status`（100–599 的整数）：
`throw { code: "E_HTTP", status: 503, message: "..." }`；宿主 API 抛出的 `E_HTTP` 错误同样带有 `status`，
脚本可通过 `e.status` 读取。

---

## 7. 规则仓库（Repository）

仓库是一个可通过 HTTPS 访问的 `index.json`：

```jsonc
{
  "repoVersion": 1,
  "name": "某某的源仓库",
  "sources": [
    {
      "id": "com.example.comic",
      "name": "示例漫画",
      "type": "comic",
      "version": "1.0.0",
      "apiVersion": 1,
      "lang": "zh",
      "nsfw": false,
      "url": "sources/com.example.comic.json", // 相对 index.json
      "sha256": "…"                            // 清单文件的哈希，安装时校验
    }
  ]
}
```

**字段规则**

- `repoVersion`、`name`、`sources` 必填；`repoVersion` 高于客户端支持的版本时整个仓库不可用（提示更新客户端）。
- 每个条目的 `id`、`name`、`type`、`version`、`apiVersion`、`url`、`sha256` 必填，`lang` / `nsfw` 可选（仅用于浏览与过滤）。
  同一索引中 `id` 重复时整个索引无效；任一条目缺字段、类型不对（如 `type` 不是已知媒体类型、`nsfw` 不是布尔值）
  或 `url` / `sha256` 不合规则时同样整个索引无效。未知字段忽略。
- `url` 可为相对地址（基于订阅时的 `index.json` 地址解析，不受重定向影响）或绝对地址，解析后必须是 `https`。
- 仓库地址可以写到目录（以 `/` 结尾），客户端补上 `index.json`；地址中不能带用户信息（`user:pass@`）。
- `sha256` 是清单文件**原始字节**的 SHA-256，小写十六进制；下载后不符则拒绝安装。
- 清单中的 `script` 只支持内联源码（§4.1），因此清单的 sha256 已覆盖脚本；清单的 `id` / `version` / `apiVersion`
  必须与索引条目一致，否则拒绝安装。
- 索引不超过 2 MiB，清单不超过 4 MiB；仓库地址、`url` 以及它们的每一跳重定向都必须是 `https`，且不能指向本机（回环地址，`https` 也不行）；客户端自身的测试可对回环地址放开。

**客户端行为**

- 订阅仓库后在启动时与每 24 h 检查一次（也可手动刷新），`version` 更高时在源页面**提示**可更新；不自动安装。
- 只有从该仓库安装的源才会由该仓库更新；本地导入或来自其他仓库的同 `id` 源不受影响。不允许降级。
- `apiVersion` 高于客户端支持的版本时，标记为“需要更新客户端”，不允许安装。
- 安装 / 更新时向用户展示该源会访问的主机列表；更新后的主机集合比原来多时，新增主机单独列出并要求再次确认。
- 不支持仓库或作者签名（见 §8）。仓库只是分发渠道，源的能力仍完全受沙箱、主机白名单与上述确认约束。

---

## 8. 待定问题

- [x] **declarative 的 `content` 是否支持多步请求？——已决定（2026-11）：apiVersion 1 不支持，改用 script。**
  - 同页内的间接取值已由 `|>` 覆盖；需要额外请求的站点几乎都同时需要签名、解密或 Cookie / Referer 链，
    用声明式语法表达会把规则变成一门小语言，而 `script` 引擎已提供这些能力与 §4.4 的限制。
  - 小说章节内分页由 `nextPageId` 覆盖。
  - 若将来确有需要，可在 apiVersion 2 增加
    `content.steps: [{ request, extract: { name: expr } }, ...]`（后续步骤以 `{{name}}` 引用），不影响现有源。
- [x] **小说的 `html=true` 允许哪些标签？——已决定（2026-11）：见 §2.2.1 的白名单。**
  - 正文由客户端转换为原生排版结构，不经过任何 HTML 渲染器，因此脚本、事件属性与样式无从执行；
    白名单只决定保留哪些排版语义（段落、标题、强调、注音、图片）。
  - 不支持 `style` / `class`：源之间的样式无法统一，且会与用户的字号、主题设置冲突。
  - 表格、列表等复杂结构只保留文字；如有需要，后续 apiVersion 可在不破坏现有源的前提下扩充白名单。
- [x] **是否需要源签名（作者公钥）？——已决定（M6，2026-11-19）：不做。**
  社区源作者多为匿名、更替频繁，签名体系难以建立，可选签名也只证明“与上次是同一把钥匙”，不证明源无害。
  防线是：沙箱与主机白名单（源能做什么）、索引中的 sha256 与仅限 HTTPS（取到的就是仓库发布的那份）、
  安装 / 更新前展示访问主机且新增主机单独确认（用户知道源会连到哪里）、只提示不自动更新（[#33](https://github.com/Shiroha23/Tsumugi/issues/33)）。
- [ ] **站点账号的写操作**（同步收藏、评论、点赞、签到等）是否支持？——应用结构（§9）第一版只读，不做。
  写操作会修改用户在站点上的状态，需要单独的能力声明、每次操作的确认与失败回滚设计，届时另行评估。
- [ ] 是否兼容导入 Legado 书源格式（作为转换器，而非原生支持）？——**推迟到 M3 之后**，作为独立功能评估：
  依赖小说功能成熟，且转换覆盖率有限（[#34](https://github.com/Shiroha23/Tsumugi/issues/34)）。

---

## 9. 应用结构（`app`，可选）

> 状态：已实现。客户端实现见 architecture §5.1.2。

源可以在清单中声明自己的**应用结构**：几个底部标签页，每页由若干分区组成，分区之间、页面之间可以跳转，
让一个源在客户端里像那个站点的原生 App。客户端只提供一套**固定的原生组件**，源只能选组件、填数据：

- 不渲染源提供的 HTML、CSS 或任何界面代码；所有文字按纯文本显示，图片经统一图片加载器（受主机白名单约束）。
- 数据仍由声明式规则（§3）或脚本（§4）获取，沙箱、§4.2 宿主 API、§4.4 限制、§5 网络行为**全部不变**。
- 跳转只能去本源的条目详情、本源声明的页面或本源搜索，不能打开外部链接、其他源或客户端的其他页面。
- 第一版只读：不做站点账号的写操作（同步收藏、评论、点赞、签到等），见 §8。

没有 `app` 的源、或 `app.version` 高于客户端支持版本的源，客户端回退为普通源主页（分类 + 网格，architecture §5.1.1）。
`app` 是清单的可选字段，不提升 `apiVersion`：不认识它的旧客户端按 §1「未知字段忽略」处理，照常使用 `search` / `explore` 等。

### 9.1 结构

```jsonc
"app": {
  "version": 1,                       // 应用结构的版本；客户端只接受自己支持的版本，否则回退
  "tabs": [                           // 1–5 个；只有 1 个时不显示底部标签栏
    { "title": "首页", "icon": "home",     "page": "home" },
    { "title": "分类", "icon": "category", "page": "browse" },
    { "title": "排行", "icon": "ranking",  "page": "rank" },
    { "title": "更新", "icon": "update",   "page": "updates" }
  ],
  "pages": {                          // 页面 id → 页面；id 为 [a-z0-9_-]{1,32}
    "home": {
      "sections": [
        { "type": "banner", "data": { /* 数据规则，见 §9.4 */ } },
        { "type": "links",  "title": "题材", "data": { } },
        { "type": "row",    "title": "热门连载", "data": { },
          "more": { "page": "browse", "params": { "sort": "hot" } } },
        { "type": "grid",   "title": "最新上架", "limit": 9, "data": { },
          "more": { "page": "browse", "params": { "sort": "new" } } }
      ]
    },
    "browse": {
      "type": "feed",                 // 筛选 + 可翻页列表，见 §9.3
      "filters": [ /* 见 §9.3 */ ],
      "data": { }
    },
    "rank": {
      "sections": [
        { "type": "ranking", "title": "人气榜",
          "switch": { "key": "period", "options": [
            { "name": "日榜", "value": "day" }, { "name": "周榜", "value": "week" }, { "name": "月榜", "value": "month" } ] },
          "data": { } }
      ]
    },
    "updates": { "type": "feed", "layout": "list", "data": { } },
    "author": {                       // 只能经跳转进入的页面（不在 tabs 中）
      "title": "{{param.title}}",
      "params": ["id", "title"],      // 本页接受的参数；其他参数丢弃
      "type": "feed", "data": { }
    }
  }
}
```

**页面**有两种：

| `type` | 内容 | 说明 |
|---|---|---|
| `sections`（缺省） | `sections`：分区数组，自上而下排列 | 首页、排行等由多个分区组成的页面 |
| `feed` | `filters`（可选）+ `data` | 一个可无限翻页的列表，顶部是筛选；`layout` 为 `grid`（缺省，封面网格）或 `list`（列表行） |

页面可选字段：`title`（顶栏标题，可含 `{{param.<k>}}`；标签页缺省用标签的 `title`）、`params`（接受的参数名，最多 8 个）。
`feed` 页另可有 `coverShape`（§1，同样只是初始提示），覆盖清单的声明；只在 `layout` 为 `grid` 时有作用。

**名称**：页面参数名、筛选组 `key`、分区 `switch.key` 都是 `[A-Za-z0-9_]{1,32}`（模板变量只认这个字符集）；同一页内参数名与筛选 `key`
合起来不能重复，同一分区的 `switch.key` 不能与本页参数名重复。脚本规则的 `key` 为 `[A-Za-z0-9._-]{1,64}`。

**限制**（超出时 `app` 不合法，见 §9.7）：标签 1–5 个；页面最多 50 个；每页分区最多 20 个；每个页面的参数最多 8 个、
参数值最长 1024 个字符；每个 `feed` 页筛选最多 8 组、每组选项（含各级子选项）合计最多 300 个、最多 3 级。

### 9.2 组件（分区类型）

客户端固定的组件集合。每个分区的公共字段：`type`、`title`（可选，分区标题）、`more`（可选，标题行右侧「更多 ›」的跳转，§9.5）、
`data`（必需，§9.4）、`switch`（可选，分区内的单选切换，见下）、`coverShape`（可选，§1）。

`coverShape` 覆盖清单的声明（同样只是初始提示，§1），只对显示为封面卡片的 `row`、`grid`、`ranking` 有作用，其他类型忽略；缺省时用清单的值。

| `type` | 外观 | 数据（§9.4 产出的结构） | 显示上限 |
|---|---|---|---|
| `banner` | 横幅轮播，宽高比 `aspectRatio`（缺省 16:9；Windows 与安卓的横幅占满内容宽、高度固定，不使用此值），自动轮播，可左右滑动 | `BannerItem[]` | 10 个 |
| `row` | 横向滚动的封面行 | `SearchItem[]` | 30 个 |
| `grid` | 封面网格（与源主页相同的卡片）；页面里有两个或以上 `banner` / `row` / `grid` / `list` / `ranking` 分区时改用与 `row` 相同的横向封面行 | `SearchItem[]` | `limit`（1–30，缺省 12） |
| `list` | 列表行（封面 + 标题 + 副标题 + 标签，与搜索结果相同） | `SearchItem[]` | `limit`（1–30，缺省 10） |
| `ranking` | 排行：名次序号（前三名强调）+ 列表行；页面里另有 `banner` / `row` / `grid` / `list` 分区时改用带名次的横向封面行 | `SearchItem[]`，按数组顺序即名次 | `limit`（1–100，缺省 10） |
| `links` | 文字链接组（标签样式，自动换行） | `LinkItem[]` | 50 个 |

```ts
interface BannerItem {
  image: string;            // 必需，相对地址基于 baseUrl 解析，只接受 http(s)
  imageHeaders?: Headers;   // 同 SearchItem.coverHeaders；清单 headers 照常合并
  title?: string;
  subtitle?: string;
  link?: Link;              // 点击跳转；缺省不可点
}

interface LinkItem {
  title: string;            // 必需，最长 40 个字符（超出截断）
  link: Link;               // 必需
}
```

`SearchItem`（§2.1）在分区里点击时打开本源该条目的详情；`SearchItem` 另可带 `link`（§9.5）改为跳到页面。

**文字长度**：显示用的文字（`title`、`subtitle`、`tags` 各项、`FilterOption.name`、页面标题）超过 200 个字符时截断（`LinkItem.title` 为 40）；
`Link.item`、`Link.search` 超过 1024 个字符时丢弃该跳转。

**分区切换 `switch`**：分区标题下方的一组单选标签（如 日榜 / 周榜 / 月榜），`{ "key": "<名称>", "options": [{ "name", "value" }], "default"?: "<value>" }`，
选项 2–8 个，`value` 的规则同 `FilterOption.value`（最长 256 个字符，同组不重复），缺省选第一个。所选值在数据规则中以 `{{filter.<key>}}` 代入；切换时重新取该分区。任何类型的分区都可以有 `switch`。

**空与出错**：分区数据为空时整个分区隐藏（有 `switch` 的分区保留标题与切换，显示“暂无内容”）。出错见 §9.6。

### 9.3 `feed` 页与筛选（多级菜单 / 组合筛选）

`feed` 页是“筛选条件 + 可翻页列表”，用来表达分类页、作者作品页、更新页等。`filters` 是若干**组**，各组之间是“与”的组合
（如 题材 × 地区 × 状态 × 排序）；每组单选。

```jsonc
"filters": [
  { "key": "genre", "name": "题材", "options": [
      { "name": "全部", "value": "" },
      { "name": "少年", "value": "shonen", "children": [          // 多级：选中“少年”后出现下一级
          { "name": "全部少年", "value": "shonen" },
          { "name": "热血", "value": "shonen-action" },
          { "name": "冒险", "value": "shonen-adventure" } ] },
      { "name": "少女", "value": "shoujo" } ] },
  { "key": "region", "name": "地区", "options": [ { "name": "全部", "value": "" }, { "name": "日本", "value": "jp" } ] },
  { "key": "status", "name": "状态", "options": [ { "name": "全部", "value": "" }, { "name": "连载中", "value": "ongoing" } ] },
  { "key": "sort", "name": "排序", "default": "hot", "options": [ { "name": "最热", "value": "hot" }, { "name": "最新", "value": "new" } ] },
  { "key": "tag", "name": "标签", "optionsFrom": { /* 数据规则，产出 FilterOption[]，见下 */ } }
]
```

```ts
interface FilterOption {
  name: string;               // 显示文字
  value: string;              // 代入 {{filter.<key>}} 的值，最长 256 个字符
  children?: FilterOption[];  // 下一级（最多 3 级）
}
```

- 每组的选中值是所选**最深一级**选项的 `value`。选中有 `children` 的选项时，下一级在下面一行出现，缺省选中其第一个子选项。
- `default` 为初始选中的 `value`（可以是任意一级的选项，必须存在，否则 `app` 不合法）；缺省为该组第一个选项。
  同一级内选项的 `value` 不能重复；不同级之间可以同值（如“少年”与其子选项“全部少年”都是 `shonen`），`default` 按最先出现的匹配。跳转带来的同名参数（§9.5）优先于 `default`。
- `optionsFrom`：选项由数据规则动态取得（产出 `FilterOption[]`），每次打开页面取一次；全部动态选项结束后才加载第 1 页。取失败时该组显示组名和「重试」，
  其值为空字符串，列表照常加载；空数组同样使用空字符串并隐藏该组。刷新时重新取动态选项，再取第 1 页；静态选择继续保留，动态选择仍存在时继续使用。
  静态 `options` 与 `optionsFrom` 二选一。
- 筛选值变化时列表从第 1 页重新加载（进行中的调用取消，过时结果丢弃）。
- 页面的数据规则中，`{{filter.<key>}}` 为当前选中值，`{{page}}` 为页码（从 1 开始），`{{param.<k>}}` 为页面参数。

### 9.4 数据规则

每个分区的 `data`、`feed` 页的 `data` 与 `optionsFrom` 都是一条**数据规则**，按引擎有两种写法；一个源只用自己 `engine` 对应的写法。

**声明式**（`engine = "declarative"`）：与 §3.1 的 `search` / `explore` 规则相同的 `request` + `list` + `fields`（+ `hasMore`），
一条规则只发一次请求。`fields` 按产出结构取键：

| 产出 | `fields` 的键 |
|---|---|
| `SearchItem[]` | `id`、`title`（必需）、`cover`、`subtitle`、`tags`，以及可选的 `link`（见下） |
| `BannerItem[]` | `image`（必需）、`title`、`subtitle`、`link` |
| `LinkItem[]` | `title`（必需）、`link`（必需） |
| `FilterOption[]` | `name`、`value`（必需）；声明式不支持 `children`（需要多级动态选项时用脚本） |

`link` 不是表达式，而是一个对象（§9.5 的 `Link`），其中的**值**可以是表达式：

```jsonc
"fields": {
  "title": "css:a@text",
  "link": { "page": "author", "params": { "id": "css:a@href", "title": "css:a@text" } }
}
// 或打开条目详情：  "link": { "item": "css:a@href" }
// 或本源搜索：      "link": { "search": "css:a@text" }
```

`page` 必须是常量（本源声明的页面 id），`item` / `search` / `title` 与 `params` 的值都是表达式（常量文字可写成 `js:'作者'`）。
`params` 的值与 `FilterOption.value` 可以是空字符串（最后一个 `||` 分支的空串保留；前面分支的空串照常触发回退，§3.3）。

**脚本**（`engine = "script"`）：脚本导出一个入口函数，客户端用规则中声明的 `key` 调用它：

```jsonc
"data": { "key": "home.banner" }      // key：[A-Za-z0-9._-]{1,64}，由源自己约定
```

```js
// ctx: { params: Record<string,string>, filters: Record<string,string>, page: number }
export async function appData(key, ctx) {
  switch (key) {
    case "home.banner": return { items: [ { image: "/img/1.jpg", title: "专题", link: { page: "topic", params: { id: "42" } } } ] };
    case "browse":      return { items: [ /* SearchItem */ ], hasMore: true };
    case "browse.tags": return [ { name: "热血", value: "action" } ];          // FilterOption[]
  }
  throw { code: "E_UNSUPPORTED" };
}
```

- 返回值：`SearchItem[]` / `BannerItem[]` / `LinkItem[]` 的分区返回 `{ items, hasMore? }`（`hasMore` 只对 `feed` 页有意义），`optionsFrom` 返回 `FilterOption[]`。
  §4.1 的返回值规范化（相对地址解析、清单 headers 合并、字符串简写）同样适用于 `cover`、`image`。
- `appData` 与 `search` 等入口函数完全相同：受 §4.4 全部限制（每次调用 30 s、50 个请求……），与本源的其他调用串行，宿主 API 不变。
- 没有导出 `appData` 时，所有数据规则报 `E_UNSUPPORTED`。

**两种写法共同的规则**

- 结构不符（缺必需字段、类型不对）的**单个条目**丢弃并记调试日志；整个结果不是预期结构 → `E_PARSE`。“整个结果”指：
  分区 / `feed` 的结果不是带 `items` 数组的对象（声明式为列表表达式求值失败：所有 `||` 分支都求值出错；有分支正常求值但零匹配时是空列表），`optionsFrom` 的结果不是数组。
  这对脚本是 §4.1“不会被静默丢弃”的**例外**：应用数据常来自形态不一的站点内容，丢掉坏条目比整个分区失败更合理。
- 超出 §9.2 显示上限的条目丢弃；`FilterOption` 超过 300 个或 3 级的部分丢弃。
- 文字字段去首尾空白；去空白后必需的文字为空的条目丢弃：`SearchItem` 与 `LinkItem` 看 `title`，`FilterOption` 看 `name`（`value` 可以是空字符串，表示“全部”）；
  `BannerItem` 的 `title` 是可选的，没有标题的横幅照常保留（只要求 `image`）。

### 9.5 跳转（`Link`）

```ts
type Link =
  | { item: string }                                          // 打开本源条目详情（等同 SearchItem.id）
  | { page: string; params?: Record<string, string>; title?: string }  // 打开本源声明的页面
  | { search: string };                                       // 本源搜索该关键词
```

- `page` 必须是 `app.pages` 中的 id（可以是标签页，此时切换到该标签并带上参数）；不存在的 → 该条目 / 分区的跳转丢弃（调试日志）。
- `params` 只保留目标页 `params` 中声明的名称，以及目标 `feed` 页的筛选 `key`（作为该组的初始选中值）；字符串、数字、布尔值转为字符串，其他类型（`null`、对象、数组）丢弃整个跳转，
  任一值超过 1024 个字符时**丢弃整个跳转**（调试日志），不截断——截断的地址会把请求发到错误的位置。
  `Link.title` 在目标页声明了 `title` 参数且 `params` 中没有 `title` 时作为参数 `title` 传入（`params.title` 优先），方便页面标题显示“作者：xxx”。
- 跳转只在客户端内部发生：没有外部链接、`javascript:`、其他源或客户端路由，源无法借跳转离开自己的范围。
- **详情页的跳转**：`Detail`（§2.1）新增可选字段 `links?: LinkItem[]`（最多 20 个），显示在详情页简介下方（如“作者：xxx”“所属专题”）。
  声明式写在 `detail.links`：`{ "list": "<表达式>", "fields": { "title": "…", "link": { … } } }`；脚本由 `detail()` 直接返回。
  旧客户端忽略该字段。`links` 只在源的 `app` 可用时生效（`app` 缺省、版本过高或不合法时一律为空）；`detail.links` 规则格式错误按 `app` 不合法处理（§9.7）。

### 9.6 加载、并发与错误

- 分区**懒加载**：进入视口（含下方一屏的预取；以实际显示为准）才请求；标签页第一次被选中时才加载。
  一个源应用同时最多 2 个调用（所有页面合计），其余排队；脚本源本身还按 §4.4 串行。
- 每次调用都有界面层时限（与发现页相同，默认 30 s，等待用户验证的时间不计），超时取消。
  切换分区 `switch`、改筛选、下拉刷新时，取消受影响的进行中与排队中的调用；离开页面或源应用时取消其全部调用，
  因此被放弃的调用不会继续占用该源的串行队列。过时的结果一律丢弃。
- 一次分区加载、一次 `optionsFrom`、`feed` 的一页各是一次独立调用：声明式一个请求，脚本一次 `appData`。
- 结果只缓存在内存：同一个源应用打开期间，标签页与已打开的子页面保留已加载的数据，切换标签不重新请求；离开源应用后释放。
  下拉刷新重新取当前页的全部分区。不写磁盘缓存。
- 出错：分区内显示简短错误与「重试」；`E_CHALLENGE` / `E_LOGIN_REQUIRED` 显示「打开验证页」，用户在 WebView 中**手动**完成后，
  自动重试当前页**所有**出错的分区（architecture §5.3）；页面上全部分区都因同一个验证错误失败时，改为整页的错误视图。
  `feed` 页的出错与翻页失败同源主页（保留已加载条目，末尾「重试」）。
- 源升级或设置变化（实例重建）时，已打开的页面重新加载；新清单中不存在的页面显示“页面不存在”。

### 9.7 清单校验与兼容

- `app` 存在时校验：结构与 §9.1 的数量限制、页面 id 与各名称的格式和重复（§9.1）、`tabs[].page` 与静态 `more` / `link` 中的 `page` 都指向已声明的页面、
  数据规则与 `engine` 一致（声明式规则格式正确；脚本规则有 `key`）、`switch` 与筛选的选项数量、`default` 存在、同级选项 `value` 不重复、
  页面与分区的 `type` 都是本版本已知的（`app.version` 1 中出现未知类型即不合法）。
  `coverShape` 例外：不认识的值只给出警告，按没有声明处理，不会使 `app` 不合法。
- **`app` 不合法时只忽略 `app`**：源照常可以安装与使用（回退为源主页），导入预览与调试面板给出警告（最多 20 条，其余汇总为“另有 N 处问题”）。这样客户端以后收紧校验时，
  已安装的源不会整个变成“清单不可用”。
- `app.version` 高于客户端支持的版本：不视为错误，`app` 被忽略，源按普通源主页显示（调试日志），因此源作者可以先写新版本、旧客户端照常可用。
- 声明了 `app` 的源也应尽量保留 `search`，客户端在源应用顶栏提供「在此源中搜索」（调用 `search`）；没有 `search` 的源不显示该入口。
- `tabs[].icon` 取客户端固定的图标名：`home`、`category`、`ranking`、`update`、`star`、`list`、`search`、`tag`、`person`、`book`、`video`、`music`；
  未知名称显示通用图标。

### 9.8 模板变量（补充 §3.2）

| 变量 | 可用位置 | 说明 |
|---|---|---|
| `{{param.<k>}}` | 本页的数据规则（`request.url`、`body`）、页面 `title` | 页面参数；缺省为空字符串 |
| `{{filter.<k>}}` | 本页 / 本分区的数据规则（`request.url`、`body`） | 筛选组或分区 `switch` 的当前值；缺省为空字符串 |
| `{{page}}` | `feed` 页的数据规则 | 页码，从 1 开始；分区与 `optionsFrom` 恒为 1 |

- 代入 `url` 与 `body` 时**按 URL 编码**（与 `{{keyword}}` 相同），值中的 `/`、`?`、`#`、`&` 不能改变请求的路径与参数结构。
  JSON 请求体中同样是编码后的值（如 `a%20b`）；需要在 JSON 里放原值的站点请用脚本源。
- **例外**：`request.url` 整个模板恰好是一个 `{{param.<k>}}` 时，原样代入，用作完整地址（与 `detail` 中的 `{{id}}` 相同，用于“作者页地址就是抓到的链接”）；
  它基于 `baseUrl` 解析，必须是 http(s)，且主机必须在白名单内（§5），否则 `E_HOST_NOT_ALLOWED`；该参数缺省或为空时 `E_PARSE`。
- **不能用于 `headers`**（出现时按未定义处理，代入空字符串并记调试日志）：参数与筛选值可能来自站点内容，不能拼进请求头。
- 页面 `title` 中的代入按纯文本显示。
