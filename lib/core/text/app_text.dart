import 'dart:convert';

/// 界面文字的标识。`core` 与 `sources` 只给出标识与参数，由界面层按当前语言翻译
/// （architecture §4.9）；名称与 ARB 的键相同。
enum AppTextId {
  /// 数据库版本 {from} 高于客户端支持的 {to}，请更新客户端
  errDatabaseNewer,

  /// 内容不是视频
  errNotVideo,

  /// 没有可播放的流
  errNoPlayableStream,

  /// 暂不支持 DASH
  errDashUnsupported,

  /// 不存在的发现页分类: {categoryId}
  errUnknownCategory,

  /// 未知的媒体类型: {mediaType}
  errUnknownMediaType,

  /// 地址参数 {urlParam} 为空
  errUrlParamEmpty,

  /// 非法 URL: {rendered}
  errInvalidUrl,

  /// 规则未定义 {what}
  errRuleMissing,

  /// {path}.method 只能是 GET 或 POST: {method}
  errRuleMethod,

  /// {path}.charset 不是支持的字符集: {charset}
  errRuleCharset,

  /// {path}.reverse 必须是布尔值
  errRuleReverse,

  /// {path} 必须是非空字符串
  errNonEmptyString,

  /// {path} 必须是字符串或对象
  errStringOrObject,

  /// {path}.fields.url 必须是非空字符串
  errFieldsUrl,

  /// rules.explore 必须是数组
  errExploreArray,

  /// {path} 必须是对象
  errObject,

  /// {path}.{key} 必须是非空字符串
  errKeyNonEmptyString,

  /// {path}.{key} 必须是字符串
  errKeyString,

  /// 表达式为空
  errExpressionEmpty,

  /// 缺少引擎前缀（css/xpath/json/regex/js）
  errExpressionPrefix,

  /// js 代码为空
  errExpressionJsEmpty,

  /// 选择器为空
  errSelectorEmpty,

  /// 列表表达式语法错误
  errListExpression,

  /// 播放列表展开后的地址总字节数超过 {maxBytes}
  errPlaylistBytes,

  /// 播放列表地址数超过 {maxUris}
  errPlaylistUris,

  /// 字幕播放列表无效
  errSubtitlePlaylistInvalid,

  /// 字幕分片超过 {max} 个
  errSubtitleSegmentCount,

  /// 字幕播放列表或字节区间无效
  errSubtitlePlaylistOrRange,

  /// 字幕分片地址无效
  errSubtitleSegmentUrl,

  /// 字幕初始化分片不是 WebVTT
  errSubtitleInitNotVtt,

  /// 字幕资源不是 WebVTT
  errSubtitleNotVtt,

  /// 字幕分片不是有效的 UTF-8
  errSubtitleSegmentUtf8,

  /// 字幕文件不是文本
  errSubtitleNotText,

  /// 字幕分片不是 WebVTT
  errSubtitleSegmentNotVtt,

  /// 字幕字节区间响应无效
  errSubtitleRangeInvalid,

  /// 字幕字节区间响应不完整
  errSubtitleRangeIncomplete,

  /// 字幕轨超过 {size} MB
  errSubtitleTrackMb,

  /// 字幕分片超过 {size} MB
  errSubtitleSegmentMb,

  /// 字幕分片超过 {size} KB
  errSubtitleSegmentKb,

  /// 不支持的字幕格式：{format}
  errSubtitleFormatUnsupported,

  /// 字幕文件超过 {size} MB
  errSubtitleFileMb,

  /// 字幕文件超过 {size} KB
  errSubtitleFileKb,

  /// 无法识别的字幕格式
  errSubtitleFormatUnknown,

  /// 字幕格式与声明不符（声明 {declared}，实际 {actual}）
  errSubtitleFormatMismatch,

  /// 字幕文件中没有有效的字幕
  errSubtitleEmpty,

  /// 不是漫画内容
  errNotComic,

  /// 源未安装或清单不可用
  errSourceMissingOrBroken,

  /// 无效的视频地址
  errInvalidVideoUrl,

  /// 源未安装：{sourceId}
  errSourceNotInstalled,

  /// 源清单不可用：{sourceId}
  errSourceManifestUnavailable,

  /// 不是小说内容
  errNotNovel,

  /// 远端同步文件不是有效的 JSON
  errSyncNotJson,

  /// 远端同步文件嵌套过深
  errSyncTooDeep,

  /// 远端同步文件格式错误
  errSyncBadFormat,

  /// 远端同步文件缺少 syncVersion
  errSyncNoVersion,

  /// 远端同步文件来自更新版本的客户端，请先更新 Tsumugi
  errSyncNewerVersion,

  /// 要同步的数据超过 20 MiB
  errSyncDataTooLarge,

  /// 远端同步文件不是 gzip 格式
  errSyncNotGzip,

  /// 远端同步文件已损坏
  errSyncCorrupt,

  /// 远端同步文件解压后超过 20 MiB
  errSyncUnzippedTooLarge,

  /// 尚未配置 WebDAV 服务器
  errSyncNotConfigured,

  /// 没有保存密码，请重新填写
  errSyncNoPassword,

  /// 请填写用户名
  errSyncNoUser,

  /// 更换了服务器或用户名，请重新填写密码
  errSyncPasswordAgain,

  /// 同步失败：{error}
  errSyncFailed,

  /// 其他设备正在同步，多次重试后仍冲突，请稍后再试
  errSyncConflict,

  /// 服务器地址无效
  errServerUrlInvalid,

  /// 只支持 https 地址（本机回环地址除外）
  errServerHttpsOnly,

  /// 地址中不能包含用户名或密码，请分别填写
  errServerUrlCredentials,

  /// 地址中不能包含 ? 或 #
  errServerUrlQuery,

  /// 远端目录无效
  errRemoteFolderInvalid,

  /// 连接服务器超时
  errServerTimeout,

  /// 读取服务器响应失败：{error}
  errServerRead,

  /// 服务器证书无效
  errServerCertificate,

  /// 无法连接服务器：{reason}
  errServerConnect,

  /// 远端同步文件超过 20 MiB
  errSyncFileTooLarge,

  /// 用户名或密码错误，或没有访问该目录的权限
  errServerAuth,

  /// 服务器返回了重定向，请填写最终的 WebDAV 地址
  errServerRedirect,

  /// 服务器空间不足
  errServerFull,

  /// {action}失败（HTTP {code}）
  errServerAction,

  /// 下载同步文件
  errActionDownload,

  /// 上传同步文件
  errActionUpload,

  /// 读取远端目录
  errActionList,

  /// 创建远端目录
  errActionCreate,

  /// 服务器地址不存在（HTTP 404）
  errServerNotFound,

  /// 无效的字幕地址
  errInvalidSubtitleUrl,

  /// 字幕文件过大
  errSubtitleTooLarge,

  /// 界面尚未就绪
  errWebUiNotReady,

  /// 此平台不支持 WebView
  errWebviewUnsupported,

  /// 未安装 Microsoft Edge WebView2 Runtime，无法打开验证页
  errWebviewRuntime,

  /// WebView 尚未创建
  errWebviewNotCreated,

  /// 网页地址已变化，本次未读取登录令牌
  errStorageUrlChanged,

  /// 网页存储值无效：{names}
  errStorageInvalid,

  /// 读取网页存储失败，保留此前读到的登录令牌
  errStorageReadFailed,

  /// loginUrl 不在该源的白名单内
  errLoginUrlNotAllowed,

  /// 验证页地址不在源的白名单内
  errVerifyUrlNotAllowed,

  /// 已有验证页打开
  errVerifyAlreadyOpen,

  /// 已有其他源的验证页打开
  errVerifyOtherOpen,

  /// 应用不在前台，未打开验证页
  errVerifyNotForeground,

  /// 验证页打开过于频繁，请 {seconds} 秒后再试
  errVerifyThrottled,

  /// 无法清空 WebView 的 Cookie
  errClearCookies,

  /// 无法清空 WebView 的网页数据
  errClearWebData,

  /// 验证页关闭前没有同步 Cookie
  errVerifyNotSynced,

  /// 读取验证页 Cookie 失败（{host}）：{error}
  errReadCookies,

  /// 用户取消了验证
  errVerifyCancelled,

  /// engine 不是 declarative
  errNotDeclarative,

  /// 应用筛选选项应为数组
  errFilterOptionsArray,

  /// 应用数据应为带 items 数组的对象
  errAppDataShape,

  /// app 必须是对象
  errAppObject,

  /// app.version 为 {version}，当前客户端仅支持 {supported}，已忽略应用结构
  errAppVersionNewer,

  /// app.version 必须是受支持的正整数
  errAppVersion,

  /// 另有 {count} 处问题
  errMoreProblems,

  /// app.pages 最多 50 个页面
  errAppPagesMax,

  /// {path}.more 必须是有效的条目、页面或搜索跳转，跳转参数最多 1024 字符
  errAppMore,

  /// {path}.limit 必须是 1–{max} 的整数
  errAppLimit,

  /// {path}.aspectRatio 必须是 0.1–10 的数值
  errAppAspectRatio,

  /// {path} 的 options 与 optionsFrom 必须二选一
  errAppOptionsEither,

  /// {path}.value 最多 256 字符
  errAppOptionValueMax,

  /// {path}.value 与同一级选项重复
  errAppOptionValueDuplicate,

  /// {path}.children 超过 {max} 级
  errAppOptionDepth,

  /// {path} 合计最多 300 个选项
  errAppOptionsMax,

  /// {path}.default 最多 256 字符
  errAppDefaultMax,

  /// {path}.default 必须是已声明的选项值
  errAppDefaultUnknown,

  /// {path} 必须使用脚本数据规则
  errAppScriptRule,

  /// {path} 必须使用声明式数据规则
  errAppDeclarativeRule,

  /// {path}.request.method 必须是 GET 或 POST
  errAppRequestMethod,

  /// {path}.request.charset 不是支持的字符集
  errAppRequestCharset,

  /// {path} 缺少必需字段 {key}
  errAppFieldMissing,

  /// {path} 不支持声明式多级动态选项
  errAppNestedDynamic,

  /// {path} 必须是条目、页面或搜索跳转对象
  errAppLinkShape,

  /// {path} 指向未声明的页面 {page}
  errAppUnknownPage,

  /// {path} 的名称 {name} 在本页重复
  errAppNameDuplicate,

  /// {path} 必须符合 {format}
  errAppFormat,

  /// {path} 必须是 {values} 之一
  errAppOneOf,

  /// {path} 至少 {min} 项
  errAppMinItems,

  /// {path} 最多 {max} 项
  errAppMaxItems,

  /// {path} 必须是数组
  errAppArray,

  /// {path} 必须是字符串
  errAppString,

  /// {path} 不是 {values} 之一，已忽略
  errCoverShape,

  /// 不支持的 apiVersion: {apiVersion}
  errManifestApiVersion,

  /// id 只能包含 [a-z0-9._-]: {id}
  errManifestId,

  /// name 不能为空
  errManifestName,

  /// baseUrl 必须是 http(s) 绝对地址: {baseUrl}
  errManifestBaseUrl,

  /// loginUrl 必须是白名单内的 http(s) 地址: {loginUrl}
  errManifestLoginUrl,

  /// loginStorageKeys 最多声明 16 个键
  errManifestKeysMax,

  /// loginStorageKeys 不能包含重复的键
  errManifestKeysDuplicate,

  /// loginStorageKeys 的键必须包含 1–64 个字符，且只能使用 [A-Za-z0-9_.:@/-]
  errManifestKeysFormat,

  /// engine=declarative 时必须提供 rules
  errManifestRules,

  /// engine=script 时必须提供 script
  errManifestScript,

  /// loginStorageKeys 必须是字符串数组
  errManifestKeysArray,

  /// settings 的 key 只能包含 [A-Za-z0-9_]，长度 1–64: {key}
  errSettingKey,

  /// settings 的 key 重复: {key}
  errSettingKeyDuplicate,

  /// {where} 的 label 不能为空
  errSettingLabel,

  /// {where} 为 select 时 options 不能为空
  errSettingOptionsEmpty,

  /// {where} 的 options 不能包含空字符串
  errSettingOptionBlank,

  /// {where} 的 options 不能重复
  errSettingOptionDuplicate,

  /// {where} 的 default 不在 options 中: {value}
  errSettingDefaultOption,

  /// {where} 的 default 必须是布尔值
  errSettingDefaultBool,

  /// {where} 的 default 必须是不含控制字符、最长 {max} 字符的字符串
  errSettingDefaultText,

  /// 清单无法解析：{error}
  errManifestParse,

  /// 文件不是 UTF-8 编码的文本
  errManifestUtf8,

  /// JSON 格式错误：{message}
  errManifestJson,

  /// 清单必须是一个 JSON 对象
  errManifestObject,

  /// 缺少 apiVersion 字段
  errManifestNoApiVersion,

  /// apiVersion 必须是整数
  errManifestApiVersionInt,

  /// 该源需要更新版本的客户端（源的 apiVersion 为 {api}，当前客户端支持 {supported}）
  errManifestNeedsNewerApp,

  /// 该源的 apiVersion {api} 已不再受支持（当前客户端支持 {supported}），请联系源作者更新
  errManifestTooOld,

  /// 缺少必填字段 {key}
  errManifestFieldMissing,

  /// 字段 {key} 必须是字符串
  errManifestFieldString,

  /// 字段 {key} 必须是 {values} 之一
  errManifestFieldOneOf,

  /// 清单字段类型错误：{error}
  errManifestFieldType,

  /// 尚未支持 {name} 引擎
  errEngineUnsupported,

  /// 清单包含未知字段（将被忽略）：{fields}
  warnUnknownFields,

  /// 以下设置的类型不受支持，将不显示并始终使用默认值：{settings}
  warnUnknownSettings,

  /// {key}（{type}）
  warnSettingType,

  /// 版本号未变（{version}），但清单内容不同，将覆盖已安装的源
  warnSameVersion,

  /// 已安装的「{name}」来自本地导入，不能由这个仓库更新。如需改用这个仓库的版本，请先删除已安装的源。
  errOriginLocalUpdate,

  /// 已安装的「{name}」来自其他仓库，不能由这个仓库更新。如需改用这个仓库的版本，请先删除已安装的源。
  errOriginOtherUpdate,

  /// 已安装更高版本的「{name}」（{installed}），不能降级到 {target}。如需降级，请先删除已安装的源。
  errDowngrade,

  /// 「{name}」{version} 已安装
  errAlreadyInstalled,

  /// 请求超时（{seconds} 秒）：{url}
  errRepoTimeout,

  /// 重定向缺少 Location：{uri}
  errRepoNoLocation,

  /// 重定向超过 {max} 次：{url}
  errRepoRedirects,

  /// 重定向地址无效：{location}
  errRepoRedirectInvalid,

  /// 服务器返回 HTTP {status}：{uri}
  errRepoHttp,

  /// 文件超过 {size} MiB 上限：{uri}
  errRepoTooLarge,

  /// 读取响应失败：{error}
  errRepoRead,

  /// 无法连接：{host}（{reason}）
  errRepoConnect,

  /// 只允许 https 地址，且不能指向本机：{uri}
  errRepoHttpsOnly,

  /// 仓库地址无效：{input}
  errRepoUrlInvalid,

  /// 仓库地址必须是完整的 https 地址：{input}
  errRepoUrlHttps,

  /// 索引不是 UTF-8 编码的文本
  errIndexUtf8,

  /// 索引 JSON 格式错误：{message}
  errIndexJson,

  /// 索引必须是一个 JSON 对象
  errIndexObject,

  /// 索引缺少整数字段 repoVersion
  errIndexRepoVersion,

  /// 该仓库需要更新版本的客户端（repoVersion 为 {repoVersion}）
  errIndexNewerApp,

  /// 索引缺少字段 name
  errIndexName,

  /// 索引缺少数组字段 sources
  errIndexSources,

  /// 第 {number} 个条目
  errIndexEntry,

  /// {where} 必须是 JSON 对象
  errIndexEntryObject,

  /// {where} 缺少字符串字段 {key}
  errIndexEntryString,

  /// 索引中 id 重复：{id}
  errIndexDuplicate,

  /// {where} 的 type 无效：{type}
  errIndexEntryType,

  /// {where} 缺少整数字段 apiVersion
  errIndexEntryApiVersion,

  /// {where} 的 sha256 必须是 64 位小写十六进制
  errIndexEntrySha,

  /// {where} 的 url 无效
  errIndexEntryUrl,

  /// {where} 的 url 必须是 https：{url}
  errIndexEntryHttps,

  /// {where} 的 lang 必须是字符串
  errIndexEntryLang,

  /// {where} 的 nsfw 必须是布尔值
  errIndexEntryNsfw,

  /// 已订阅该仓库：{url}
  errRepoSubscribed,

  /// 「{name}」需要更新版本的客户端（apiVersion {apiVersion}）
  errEntryNewerApp,

  /// 已安装的「{name}」来自本地导入，不能由这个仓库安装或更新。如需改用这个仓库的版本，请先删除已安装的源。
  errOriginLocalInstall,

  /// 已安装的「{name}」来自其他仓库，不能由这个仓库安装或更新。如需改用这个仓库的版本，请先删除已安装的源。
  errOriginOtherInstall,

  /// 「{name}」的清单与仓库索引中的 sha256 不符，已拒绝安装
  errShaMismatch,

  /// {field}（索引 {index}，清单 {manifest}）
  errMismatchField,

  /// 清单与仓库索引不一致：{fields}，已拒绝安装
  errManifestMismatch,

  /// 源未安装或已被删除
  errSourceDeleted,

  /// 「{name}」已禁用
  errSourceDisabled,

  /// 「{name}」的清单无法加载：{reason}
  errSourceManifest,

  /// 未知原因
  errUnknownReason,

  /// 登录令牌的键未在清单中声明。
  errUndeclaredLoginKey,

  /// engine 不是 script
  errNotScript,

  /// 尚不支持以相对路径引用脚本，请把脚本内联到清单的 script 字段
  errScriptPath,

  /// 脚本加载失败: {error}
  errScriptLoad,

  /// explore() 应返回数组
  errExploreReturn,

  /// 源已释放
  errSourceReleased,

  /// {export}() 的返回值无效: {error}
  errExportReturn,

  /// 应返回对象，实际为 {type}
  errReturnObject,

  /// 无效的条目: {value}
  errInvalidEntry,

  /// WebView 尚未接入
  errWebviewNotConnected,

  /// 当前有其他源的脚本长时间无响应，暂时无法启动新的脚本，请稍后重试
  errScriptsBusy,

  /// 该源的脚本长时间没有响应，已暂时停用，请稍后重试
  errSourceSuspended,

  /// 模板变量 {name} 未定义
  errTemplateVariable,

  /// 下载条目数超过剩余额度 {max}
  errDownloadItems,

  /// 变体与媒体轨合计超过 {max}，无法下载
  errPlaylistEntries,
}

/// 一条待翻译的文字；[args] 依次对应译文里的占位符，可以是字符串、整数、另一条 [AppText]，
/// 或由它们组成的列表（按当前语言的分隔号连接）。
final class AppText {
  const AppText(AppTextId this.id, [this.args = const []]) : raw = null;

  /// 几条文字各占一行。
  const AppText.lines(List<AppText> this.args) : id = null, raw = null;

  /// 来自外部的文字（源、系统、服务器），原样显示。
  const AppText.raw(String this.raw) : id = null, args = const [];

  final AppTextId? id;
  final List<Object?> args;
  final String? raw;

  /// 存入数据库的形式；外部文字就是它本身。
  String encode() => raw ?? '$_prefix${jsonEncode(_toJson(this))}';

  /// 还原 [encode] 的结果；旧版本存下的文字原样显示。
  static AppText decode(String text) {
    if (!text.startsWith(_prefix)) return AppText.raw(text);
    try {
      return _fromJson(jsonDecode(text.substring(_prefix.length))) as AppText;
    } on Object {
      return AppText.raw(text);
    }
  }

  static const _prefix = 'l10n:';

  static Object? _toJson(Object? value) => switch (value) {
    AppText(raw: final raw?) => {'raw': raw},
    AppText(id: null, :final args) => {
      'lines': [for (final line in args) _toJson(line)],
    },
    AppText(:final id, :final args) => {
      'id': id!.name,
      'args': [for (final arg in args) _toJson(arg)],
    },
    List() => [for (final item in value) _toJson(item)],
    int() || String() || null => value,
    _ => '$value',
  };

  static Object? _fromJson(Object? value) => switch (value) {
    {'raw': final String raw} => AppText.raw(raw),
    {'lines': final List<Object?> lines} => AppText.lines([
      for (final line in lines) _fromJson(line)! as AppText,
    ]),
    {'id': final String id, 'args': final List<Object?> args} => AppText(
      AppTextId.values.byName(id),
      [for (final arg in args) _fromJson(arg)],
    ),
    List() => [for (final item in value) _fromJson(item)],
    _ => value,
  };

  /// 日志用，不翻译。
  @override
  String toString() =>
      raw ??
      switch (id?.name) {
        null => args.join('\n'),
        final name when args.isEmpty => name,
        final name => '$name(${args.join(', ')})',
      };

  @override
  bool operator ==(Object other) =>
      other is AppText && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// 带有可翻译说明的 [StateError]。
final class AppTextStateError extends StateError {
  AppTextStateError(this.text) : super(text.toString());

  final AppText text;
}

/// 带有可翻译说明的 [FormatException]。
final class AppTextFormatException extends FormatException {
  AppTextFormatException(this.text, [Object? source])
    : super(text.toString(), source);

  final AppText text;

  /// [error] 的说明；普通的 [FormatException] 原样取它的文字。
  static AppText of(FormatException error) =>
      error is AppTextFormatException ? error.text : AppText.raw(error.message);
}
