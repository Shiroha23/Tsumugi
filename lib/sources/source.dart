import 'model/app/app_data.dart';
import 'model/common.dart';
import 'model/content.dart';
import 'model/manifest.dart';
import '../core/text/app_text.dart';

export 'model/app/app_data.dart' hide normalizeAppDataResult;

/// 所有引擎（declarative / script）实现的统一源接口（docs/source-spec.md §4.1）。
abstract interface class Source {
  SourceManifest get manifest;

  Future<PageResult<SearchItem>> search(String keyword, int page);

  /// 发现页分类；不支持时抛出 [SourceErrorCode.unsupported]。
  Future<List<ExploreCategory>> explore();

  Future<PageResult<SearchItem>> exploreList(String categoryId, int page);

  /// 加载应用分区、feed 的一页或动态筛选选项。
  Future<AppDataResult> appData(AppDataRequest request);

  Future<Detail> detail(String id);

  Future<MediaContent> content(String unitId);
}

/// docs/source-spec.md §6
enum SourceErrorCode {
  network('E_NETWORK'),
  http('E_HTTP'),
  parse('E_PARSE'),
  challenge('E_CHALLENGE'),
  loginRequired('E_LOGIN_REQUIRED'),
  hostNotAllowed('E_HOST_NOT_ALLOWED'),
  limit('E_LIMIT'),
  unsupported('E_UNSUPPORTED');

  const SourceErrorCode(this.wire);

  /// 规则 / 脚本中使用的字符串形式。
  final String wire;

  static SourceErrorCode? fromWire(String wire) =>
      values.where((c) => c.wire == wire).firstOrNull;
}

class SourceException implements Exception {
  const SourceException(this.code, [this.message, this.status]);

  final SourceErrorCode code;

  /// 说明：源、服务器给出的文字（`String`，原样显示），或待翻译的 [AppText]。
  final Object? message;

  /// 仅 [SourceErrorCode.http] 时有值。
  final int? status;

  @override
  String toString() =>
      'SourceException(${code.wire}${status != null ? ' $status' : ''}${message != null ? ': $message' : ''})';
}

/// 源暂时停用：脚本的 worker 曾长时间无响应（docs/architecture.md §5.5，#29）。
/// 冷却期过后、且卡住的 worker 已退出时自动恢复；用户也可以禁用该源。
///
/// 属于 [SourceErrorCode.limit]，不认识它的错误展示处按 `E_LIMIT` 显示 [message]。
class SourceSuspendedException extends SourceException {
  const SourceSuspendedException(this.sourceName, {this.processWide = false})
    : super(
        SourceErrorCode.limit,
        processWide
            ? const AppText(AppTextId.errScriptsBusy)
            : const AppText(AppTextId.errSourceSuspended),
      );

  final String sourceName;

  /// 原因不在本源：全进程卡住的脚本 worker 过多（可能来自其他源）。
  final bool processWide;

  @override
  String toString() =>
      'SourceSuspendedException($sourceName${processWide ? ', process' : ''})';
}
