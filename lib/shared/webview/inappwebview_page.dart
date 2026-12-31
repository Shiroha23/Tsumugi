import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:path_provider/path_provider.dart';

import '../../core/network/host_name.dart';
import '../../sources/source.dart';
import '../ui/bold_text.dart';
import 'inappwebview_cookie_store.dart';
import 'login_storage_capture.dart';
import 'native_webview_page.dart';
import 'origin_cleanup.dart';
import 'pending_origins.dart';
import 'url_matcher.dart';
import 'webview_models.dart';
import '../ui/adaptive/adaptive.dart';
import '../theme/app_tokens.dart';
import '../theme/cupertino_tokens.dart';
import '../ui/cupertino_layout.dart';
import '../ui/native/native_ui.dart' show nativeShellOf;
import '../ui/platform_style.dart';
import '../ui/app_page.dart';
import '../widgets/app_route_page.dart';
import '../widgets/empty_state.dart';
import '../../l10n/l10n.dart';
import '../../core/text/app_text.dart';
import '../../l10n/app_text_l10n.dart';

/// 在根 Navigator 上推入 [SourceWebViewPage] 的 [WebViewLauncher]。
class InAppWebViewLauncher implements WebViewLauncher {
  InAppWebViewLauncher({
    required this.navigatorKey,
    required this.environment,
    PendingOriginStore? pendingOrigins,
  }) : _pendingOrigins =
           pendingOrigins ??
           FilePendingOriginStore(
             () async => File(
               '${(await getApplicationSupportDirectory()).path}'
               '${Platform.pathSeparator}webview_pending_origins.json',
             ),
             log: (message) => debugPrint('[webview] $message'),
           );

  final GlobalKey<NavigatorState> navigatorKey;
  final InAppWebViewEnvironment environment;
  final PendingOriginStore _pendingOrigins;

  @override
  Future<WebViewOutcome> open(
    VerificationRequest request, {
    required CompletionHandler onComplete,
  }) async {
    // 先确认平台可用（Windows 上检查 WebView2 Runtime），失败时抛出 E_UNSUPPORTED。
    final env = await environment.environment;
    final navigator = navigatorKey.currentState;
    if (navigator == null) {
      throw const SourceException(
        SourceErrorCode.unsupported,
        AppText(AppTextId.errWebUiNotReady),
      );
    }
    final disposed = Completer<void>();
    final outcome = await navigator.push<WebViewOutcome>(
      AppPageRoute<WebViewOutcome>.imperative(
        fullscreenDialog: true,
        builder: (_) => SourceWebViewPage(
          request: request,
          environment: env,
          pendingOrigins: Platform.isWindows ? _pendingOrigins : null,
          onComplete: onComplete,
          onDisposed: () {
            if (!disposed.isCompleted) disposed.complete();
          },
        ),
      ),
    );
    // Cookie 已在页面关闭前经 onComplete 同步。push 的 Future 在 pop 时就完成，此时页面
    // （与原生 WebView）还在退出动画中，仍可能写入 Cookie；等它销毁后调用方再清空存储，
    // 旧页面之后的写入不会留给下一个源。
    await disposed.future
        .timeout(const Duration(seconds: 5))
        .then<void>((_) {}, onError: (Object _) {});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return outcome ?? WebViewOutcome.cancelled;
  }
}

/// 让用户**手动**完成验证 / 登录的页面（docs/architecture.md §5.3）。
///
/// 只在主框架执行固定的只读脚本，读取声明的网页存储键与完成时的 UA，不读取表单。
/// 主框架导航到白名单外的地址时阻止并提示；子资源与 iframe 不限制。
class SourceWebViewPage extends StatefulWidget {
  const SourceWebViewPage({
    super.key,
    required this.request,
    required this.onComplete,
    this.environment,
    this.pendingOrigins,
    this.onDisposed,
  });

  final VerificationRequest request;
  final iaw.WebViewEnvironment? environment;
  final PendingOriginStore? pendingOrigins;

  /// 用户完成时、页面关闭前调用（WebView 仍存活），见 [CompletionHandler]。
  final CompletionHandler onComplete;

  /// 页面（及其原生 WebView）销毁时调用。
  final VoidCallback? onDisposed;

  @override
  State<SourceWebViewPage> createState() => _SourceWebViewPageState();
}

class _SourceWebViewPageState extends State<SourceWebViewPage> {
  iaw.InAppWebViewController? _controller;
  late final UrlMatcher? _matcher = switch (widget.request.doneWhenUrlMatches) {
    final p? => UrlMatcher(p),
    null => null,
  };
  final _visited = <Uri>{};
  late final _origins = switch (widget.pendingOrigins) {
    final store? => MainFrameOrigins(store),
    null => null,
  };
  Set<String> _clearedAtOpen = {};
  late final _loginStorage = LoginStorageCapture(_req);
  AppText? _storageWarning;
  bool _ready = !Platform.isWindows;
  bool _closing = false;
  bool _closeCleanupStarted = false;
  bool _originRecordFailed = false;
  Completer<void>? _blankLoaded;
  Future<void>? _initialClear;

  InAppLiveWebView get _live =>
      InAppLiveWebView(_controller, widget.environment);

  Set<String> get _knownOrigins => {
    _req.url.origin,
    _req.baseUrl.origin,
    if (_req.baseUrl.hasPort)
      for (final scheme in ['http', 'https'])
        Uri(
          scheme: scheme,
          host: _req.baseUrl.host,
          port: _req.baseUrl.port,
        ).origin,
    for (final rawHost in [_req.baseUrl.host, ..._req.allowedHosts])
      if (!rawHost.startsWith('*.'))
        if (normalizeHost(rawHost) case final host?)
          for (final scheme in ['http', 'https'])
            Uri(scheme: scheme, host: host).origin,
  };

  Future<void> _created(iaw.InAppWebViewController controller) async {
    _controller = controller;
    if (!Platform.isWindows) return;
    try {
      await (_initialClear = _clearBeforeOpen());
      if (!mounted || _finished || _closing) return;
      setState(() => _ready = true);
      await _backToStart();
    } on Object {
      await _close(
        const WebViewOutcome(completed: false, storageClearFailed: true),
      );
    }
  }

  Future<void> _clearBeforeOpen() async {
    final deadline = OriginClearDeadline();
    final pending = await deadline.run(widget.pendingOrigins!.read);
    await deadline.clearOrigins({
      ..._knownOrigins,
      ...pending,
    }, _live.clearOrigin);
    _clearedAtOpen = pending;
  }

  Future<void> _close(WebViewOutcome outcome, {String? message}) async {
    if (!mounted || _finished || _closing) return;
    setState(() => _closing = true);
    var storageClearFailed = outcome.storageClearFailed;
    if (Platform.isWindows) {
      final deadline = OriginClearDeadline();
      _closeCleanupStarted = true;
      try {
        if (_initialClear case final initial?) {
          await deadline.run(() => initial);
        }
        if (mounted && !_finished && _ready) {
          await _clearVisitedOrigins(deadline);
        }
      } on Object {
        storageClearFailed = true;
      }
      storageClearFailed |= _originRecordFailed;
    }
    if (!mounted || _finished) return;
    final notices = [
      ?message,
      if (storageClearFailed) context.l10n.webDataClearFailed,
    ];
    if (notices.isNotEmpty) {
      showAppMessage(
        context,
        content: Text(notices.join(context.l10n.sentenceSeparator)),
      );
    }
    _finished = true;
    Navigator.of(context).pop(
      storageClearFailed
          ? WebViewOutcome(
              completed: outcome.completed,
              storageClearFailed: true,
            )
          : outcome,
    );
  }

  Future<void> _clearVisitedOrigins(OriginClearDeadline deadline) async {
    // 先离开网站，避免页面脚本在清理后、原生 WebView 销毁前再次写入。
    const perStep = Duration(seconds: 5);
    final controller = _controller!;
    late final Set<String> cleared;
    try {
      await deadline.run(controller.stopLoading, operationLimit: perStep);
      if ((await deadline.run(
            _live.mainFrameUrl,
            operationLimit: perStep,
          ))?.toString() !=
          'about:blank') {
        final blank = _blankLoaded = Completer<void>();
        await deadline.run(
          () => controller.loadUrl(
            urlRequest: iaw.URLRequest(url: iaw.WebUri('about:blank')),
          ),
          operationLimit: perStep,
        );
        await deadline.run(() => blank.future, operationLimit: perStep);
      }
    } finally {
      cleared = {..._knownOrigins, ..._origins!.visited};
      await deadline.clearOrigins(cleared, _live.clearOrigin);
    }
    // 路由若已被直接移除，保留记录供下一次打开补清。
    if (!mounted || _finished) return;
    await deadline.run(
      () => widget.pendingOrigins!.remove({
        ..._clearedAtOpen.difference(_origins.visited.toSet()),
        ...cleared,
      }),
    );
  }

  Future<void> _disposeWindows(iaw.InAppWebViewController controller) async {
    final deadline = OriginClearDeadline();
    final live = _live;
    final origins = {..._knownOrigins, ..._origins!.visited};
    try {
      try {
        await deadline.run(controller.stopLoading);
      } finally {
        await deadline.clearOrigins(origins, live.clearOrigin);
      }
    } on Object {
      debugPrint('[webview] 页面销毁时未能清理网页存储，下次打开时补清');
    }
  }

  void _showStorageWarning(AppText? warning) {
    if (mounted && !_closing && warning != null) {
      setState(() => _storageWarning = warning);
    }
  }

  Uri? _current;
  String? _pageTitle;
  int _progress = 0;

  /// 最近一次被阻止的主框架地址的主机。
  String? _blockedHost;

  /// iOS：最近一次加载失败的地址与原因，重新加载时清除。
  ({Uri url, String reason})? _loadError;

  /// iOS：上一次点「完成」没有成功的原因。
  String? _problem;

  /// iOS：已经说明过没有读到内容或读取不完整，再点「完成」直接关闭。
  bool _resultExplained = false;

  /// 当前主框架停在白名单外的页面上（未经 shouldOverrideUrlLoading 就开始加载的情况）。
  bool _offList = false;

  /// 已 pop（完成或取消）。
  bool _finished = false;

  /// 正在完成（读取 UA、同步 Cookie 与登录令牌）。
  bool _finishing = false;
  bool _saving = false;

  @override
  void dispose() {
    _finished = true;
    if (_controller case final controller?) {
      if (Platform.isWindows && _ready && !_closeCleanupStarted) {
        unawaited(_disposeWindows(controller));
      } else {
        unawaited(controller.stopLoading().catchError((Object _) {}));
      }
    }
    widget.onDisposed?.call();
    super.dispose();
  }

  VerificationRequest get _req => widget.request;

  bool _allowed(Uri? url) =>
      url != null &&
      (_req.policy.isAllowed(url) || url.toString() == 'about:blank');

  void _block(Uri? url) {
    if (!mounted) return;
    setState(
      () => _blockedHost = switch (url) {
        Uri(:final host) when host.isNotEmpty => _short(host),
        // 地址由网页控制，可能极长，排版会卡住界面；只显示协议。
        Uri(:final scheme) when scheme.isNotEmpty => '${_short(scheme)}:',
        _ => context.l10n.invalidAddress,
      },
    );
  }

  static String _short(String text) =>
      text.length > 100 ? '${text.substring(0, 100)}…' : text;

  bool _canNavigate(Uri? url) =>
      mounted &&
      !_finished &&
      _allowed(url) &&
      ((_ready && !_closing) || url.toString() == 'about:blank');

  Future<bool> _allowMainFrameNavigation(Uri? url) async {
    try {
      return await (_origins?.allowNavigation(url, () => _canNavigate(url)) ??
          Future.value(_canNavigate(url)));
    } on Object {
      _handleOriginRecordFailure();
      return false;
    }
  }

  void _handleOriginRecordFailure() {
    _originRecordFailed = true;
    debugPrint('[webview] 无法记录待清理的网页存储 origin');
    if (!_saving) {
      unawaited(
        _close(
          const WebViewOutcome(completed: false, storageClearFailed: true),
        ),
      );
    }
  }

  /// 主框架地址变化（开始加载 / 历史更新 / 加载完成）。白名单检查对所有事件生效；
  /// `doneWhenUrlMatches` 只在 [loaded]（加载完成，响应与页面脚本的 Cookie 均已写入）时判断。
  Future<void> _onMainFrameUrl(Uri? url, {bool loaded = false}) async {
    if (url == null || !mounted || _finished) return;
    final isWeb = url.isScheme('http') || url.isScheme('https');
    final allowed = _allowed(url);
    if (_ready && !_closing) {
      if (!allowed) {
        setState(() => _offList = true);
        _block(url);
        unawaited(_controller?.stopLoading().catchError((Object _) {}));
      } else {
        if (isWeb) _visited.add(url.removeFragment());
        setState(() {
          _current = url;
          _offList = false;
        });
      }
    }
    // 插件未发出可拦截的导航事件时，在首次发现地址时补记。
    if (_origins case final origins? when isWeb) {
      try {
        await origins.record(url);
      } on Object {
        unawaited(_controller?.stopLoading().catchError((Object _) {}));
        _handleOriginRecordFailure();
        return;
      }
      if (!mounted || _finished) return;
    }
    if (_closing) {
      if (loaded && url.toString() == 'about:blank') {
        final blank = _blankLoaded;
        if (blank != null && !blank.isCompleted) blank.complete();
      }
      return;
    }
    if (!_ready ||
        !allowed ||
        !loaded ||
        !isWeb ||
        _finishing ||
        _current != url ||
        _offList) {
      return;
    }
    _showStorageWarning(await _loginStorage.capture(_live, expectedUrl: url));
    final matcher = _matcher;
    if (matcher == null || !mounted || _finished || _closing) return;
    final matched = await matcher.matches(url.toString());
    // 求值期间页面可能已导航到别处。
    if (matched && mounted && _current == url && !_offList) await _finish();
  }

  Future<void> _finish() async {
    if (_finished ||
        _finishing ||
        _closing ||
        !_ready ||
        _controller == null ||
        !mounted) {
      return;
    }
    final l10n = context.l10n;
    if (_offList) {
      _showProblem(l10n.webPageOutsideAllowlist);
      return;
    }
    // 完成期间停止提交加载读取，保证最后一次读取替换待执行项后不会再被替换。
    setState(() {
      _finishing = true;
      _problem = null;
    });
    final finalWarning = await _loginStorage.capture(_live);
    _showStorageWarning(finalWarning);
    if (!mounted || _finished || _closing) return;
    String? ua;
    try {
      final r = await _controller
          ?.evaluateJavascript(source: 'navigator.userAgent')
          .timeout(const Duration(seconds: 2));
      if (r is String) ua = r;
    } on Object {
      // 读取失败或超时时不同步 UA。
    }
    if (!mounted || _finished || _closing) return;
    setState(() => _saving = true);
    final outcome = WebViewOutcome(
      completed: true,
      visited: {..._visited},
      userAgent: ua,
      loginValues: _loginStorage.values,
    );
    // 在页面关闭前同步：WebView 销毁后（尤其 Windows）已无法可靠读取 Cookie。
    final ({int cookies, int loginValues}) count;
    try {
      count = await widget.onComplete(outcome, _live);
    } on Object catch (e) {
      debugPrint('[webview] sync cookies failed: $e');
      if (mounted) {
        setState(() {
          _finishing = false;
          _saving = false;
        });
        _showProblem(
          l10n.cookieSyncFailed(
            l10n.message(e is SourceException ? e.message ?? e : e),
          ),
        );
      }
      return;
    }
    // iOS：成功不提示；有问题时留在页面里说明一次，再点「完成」照常关闭（ios.md §5.23）。
    if (mounted && AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      final nothingRead = count.cookies <= 0 && count.loginValues <= 0;
      if (!_resultExplained && (nothingRead || finalWarning != null)) {
        setState(() {
          _resultExplained = true;
          // 只看最后一次读取：之前失败、现在已读全的不再警告。
          _storageWarning = finalWarning;
          _finishing = false;
          _saving = false;
        });
        _showProblem(nothingRead ? l10n.nothingReadYet : l10n.tokensIncomplete);
        return;
      }
      await _close(outcome);
      return;
    }
    final messages = [
      if (count.loginValues > 0)
        l10n.tokensSaved(count.loginValues)
      else if (count.cookies > 0)
        l10n.cookiesSynced
      else
        l10n.nothingRead,
      if (_storageWarning case final warning?) l10n.text(warning),
    ];
    await _close(outcome, message: messages.join(l10n.sentenceSeparator));
  }

  Future<void> _cancel() async {
    if (_saving) return;
    await _close(WebViewOutcome.cancelled);
  }

  Future<void> _backToStart() => _load(_req.url);

  Future<void> _load(Uri url) async {
    if (!await _allowMainFrameNavigation(url)) return;
    await _controller?.loadUrl(
      urlRequest: iaw.URLRequest(url: iaw.WebUri.uri(url)),
    );
  }

  /// 完成时的问题，页面留着：iOS 写在页面里（docs/design/ios.md §5.23），其他平台用提示条。
  /// 不用警告框：网页可能同时跳到完成地址而自动关闭页面，那时会先关掉警告框。
  void _showProblem(String text) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      setState(() => _problem = text);
    } else {
      showAppMessage(context, content: Text(text));
    }
  }

  /// 插件对 `URLError` 以外的错误给出的说明：`domain=<域>, code=<码>, <系统的说明>`。
  static final _nativeError = RegExp(
    r'^domain=([^,]*), code=(-?\d+), ?(.*)$',
    dotAll: true,
  );

  /// iOS 的主框架加载失败。用户取消的加载，以及被客户端阻止的跳转
  /// （`WebKitErrorDomain` 102「加载被中断」）不算失败。
  void _onLoadError(
    iaw.WebResourceRequest request,
    iaw.WebResourceError error,
  ) {
    final native = _nativeError.firstMatch(error.description);
    final interrupted = switch ((native?.group(1), native?.group(2))) {
      ('WebKitErrorDomain', '102') || ('NSURLErrorDomain', '-999') => true,
      _ => false,
    };
    final reason = (native?.group(3) ?? error.description).trim();
    if (!mounted ||
        _finished ||
        _closing ||
        !(request.isForMainFrame ?? true) ||
        error.type == iaw.WebResourceErrorType.CANCELLED ||
        interrupted) {
      return;
    }
    setState(
      () => _loadError = (
        url: request.url,
        reason: reason.isEmpty
            ? context.l10n.webPageOpenFailed
            : _short(reason),
      ),
    );
  }

  /// iOS 的网页对话框由系统警告框显示：写明来自哪个网站，按钮用中文；回答只由用户给出。
  String _dialogMessage(Uri? url, String? message) {
    final text = message ?? '';
    final from = switch (url?.host) {
      final host? when host.isNotEmpty => context.l10n.webPageSaysHost(
        _short(host),
      ),
      _ => context.l10n.webPageSays,
    };
    // 内容由网页控制，可能极长。
    return '$from\n${text.length > 1000 ? '${text.substring(0, 1000)}…' : text}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = (_current ?? _req.url).host;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final Widget webView = Stack(
      children: [
        iaw.InAppWebView(
          webViewEnvironment: widget.environment,
          initialUrlRequest: iaw.URLRequest(
            url: Platform.isWindows
                ? iaw.WebUri('about:blank')
                : iaw.WebUri.uri(_req.url),
          ),
          initialSettings: iaw.InAppWebViewSettings(
            userAgent: _req.userAgent ?? '',
            useShouldOverrideUrlLoading: true,
            javaScriptCanOpenWindowsAutomatically: false,
            supportMultipleWindows: false,
            thirdPartyCookiesEnabled: true,
          ),
          onWebViewCreated: _created,
          shouldOverrideUrlLoading: (c, action) async {
            if (!action.isForMainFrame) {
              return iaw.NavigationActionPolicy.ALLOW;
            }
            final url = action.request.url;
            if (mounted && _ready && !_closing && !_allowed(url)) {
              _block(url);
            }
            return await _allowMainFrameNavigation(url)
                ? iaw.NavigationActionPolicy.ALLOW
                : iaw.NavigationActionPolicy.CANCEL;
          },
          onLoadStart: (c, url) {
            if (_loadError != null && mounted) {
              setState(() => _loadError = null);
            }
            _onMainFrameUrl(url);
          },
          onReceivedError: cupertino
              ? (c, request, error) => _onLoadError(request, error)
              : null,
          onJsAlert: cupertino
              ? (c, request) async => iaw.JsAlertResponse(
                  message: _dialogMessage(request.url, request.message),
                  confirmButtonTitle: context.l10n.ok,
                )
              : null,
          onJsConfirm: cupertino
              ? (c, request) async => iaw.JsConfirmResponse(
                  message: _dialogMessage(request.url, request.message),
                  confirmButtonTitle: context.l10n.ok,
                  cancelButtonTitle: context.l10n.cancel,
                )
              : null,
          onJsPrompt: cupertino
              ? (c, request) async => iaw.JsPromptResponse(
                  message: _dialogMessage(request.url, request.message),
                  confirmButtonTitle: context.l10n.ok,
                  cancelButtonTitle: context.l10n.cancel,
                )
              : null,
          onLoadStop: (c, url) => _onMainFrameUrl(url, loaded: true),
          onUpdateVisitedHistory: (c, url, _) => _onMainFrameUrl(url),
          onTitleChanged: (c, title) {
            if (mounted) {
              // 网页没有标题时用默认标题。
              setState(
                () => _pageTitle = title?.trim().isEmpty ?? true ? null : title,
              );
            }
          },
          onProgressChanged: (c, p) {
            if (mounted) setState(() => _progress = p);
          },
        ),
        if (cupertino) ...[
          if (_offList || _loadError != null)
            Positioned.fill(child: _cupertinoStatus()),
        ] else if (_offList &&
            AppPlatformStyle.of(context) == AppPlatformStyle.material)
          Positioned.fill(
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: MaterialStatusView(
                icon: Icons.block,
                title: context.l10n.loadingStopped,
                description: context.l10n.pageNotAllowed,
                top: 48,
                actions: [
                  AppButton(
                    onPressed: _backToStart,
                    child: Text(context.l10n.backToStart),
                  ),
                ],
              ),
            ),
          )
        else if (_offList)
          Positioned.fill(
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.block, size: 48, color: theme.colorScheme.error),
                    const SizedBox(height: 12),
                    Text(context.l10n.pageNotAllowedStopped),
                    const SizedBox(height: 12),
                    AppButton(
                      variant: AppButtonVariant.secondary,
                      onPressed: _backToStart,
                      child: Text(context.l10n.backToStart),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return _buildFluent(context, host, webView);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _buildMaterial(context, host, webView);
    }
    return _buildCupertino(context, host, webView);
  }

  /// iOS 网页区的出错样式：已离开白名单，或加载失败。
  Widget _cupertinoStatus() {
    final error = _loadError;
    if (nativeShellOf(context)) {
      return ColoredBox(
        color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        child: _offList || error == null
            ? NativeWebViewStatus(
                symbol: 'nosign',
                title: context.l10n.loadingStopped,
                description: context.l10n.pageNotAllowed,
                action: (
                  label: context.l10n.backToStart,
                  onPressed: _backToStart,
                ),
              )
            : NativeWebViewStatus(
                symbol: 'exclamationmark.circle',
                title: context.l10n.loadFailed,
                description: error.reason,
                action: (
                  label: context.l10n.retry,
                  onPressed: () => _load(error.url),
                ),
              ),
      );
    }
    return ColoredBox(
      color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
      child: _offList || error == null
          ? CupertinoStatusView(
              icon: Icons.block,
              title: context.l10n.loadingStopped,
              description: context.l10n.pageNotAllowed,
              areaTop: _statusTop,
              actions: [
                CupertinoActionButton(
                  label: context.l10n.backToStart,
                  onPressed: _backToStart,
                ),
              ],
            )
          : CupertinoStatusView(
              icon: Icons.error_outline_rounded,
              title: context.l10n.loadFailed,
              description: error.reason,
              areaTop: _statusTop,
              actions: [
                CupertinoActionButton(
                  label: context.l10n.retry,
                  onPressed: () => _load(error.url),
                ),
              ],
            ),
    );
  }

  /// 网页区在屏幕上大约从这里开始，空状态按整个屏幕居中（§4.6）。
  static const _statusTop = 174.0;

  /// iOS（docs/design/ios.md §5.23，画板 `iOS-Final-1 / 2` 第 23 页）。
  Widget _buildCupertino(BuildContext context, String host, Widget webView) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final background = CupertinoColors.systemGroupedBackground.resolveFrom(
      context,
    );
    final busy = !_ready || _finishing || _closing;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (nativeShellOf(context)) {
      return _buildNative(context, host, webView, background, busy, keyboard);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Theme(
        data: theme.copyWith(
          scaffoldBackgroundColor: background,
          appBarTheme: theme.appBarTheme.copyWith(
            backgroundColor: background,
            centerTitle: true,
          ),
        ),
        child: AppPage(
          leading: AppIconButton(
            icon: const Icon(Icons.close_rounded),
            label: context.l10n.cancel,
            onPressed: _saving || _closing ? null : _cancel,
          ),
          titleWidget: _CupertinoTitle(
            _req.title ?? _pageTitle ?? context.l10n.verifyOrLogin,
            host,
          ),
          actions: [
            AppPageAction.bar(
              AppBarItem(
                label: context.l10n.done,
                text: _finishing
                    ? context.l10n.syncingShort
                    : context.l10n.done,
                prominent: true,
                onPressed: busy ? null : _finish,
              ),
            ),
          ],
          body: LayoutBuilder(
            builder: (context, constraints) {
              final notices = [
                // 放在最前：空间小时说明卡片会把它挤出可见区。
                if (_problem case final problem?)
                  Semantics(
                    liveRegion: true,
                    child: _CupertinoNotice(
                      icon: Icons.warning_amber_rounded,
                      iconColor: AppleColors.orange.resolveFrom(context),
                      message: problem,
                      action: CupertinoGlyphButton(
                        icon: Icons.close_rounded,
                        label: context.l10n.dismissMessage,
                        onPressed: () => setState(() => _problem = null),
                      ),
                    ),
                  ),
                if (_blockedHost case final blocked?)
                  Semantics(
                    liveRegion: true,
                    child: _CupertinoNotice(
                      icon: Icons.warning_amber_rounded,
                      iconColor: AppleColors.orange.resolveFrom(context),
                      message: context.l10n.blockedNavigation(blocked),
                      action: CupertinoGlyphButton(
                        icon: Icons.close_rounded,
                        label: context.l10n.dismissMessage,
                        onPressed: () => setState(() => _blockedHost = null),
                      ),
                    ),
                  ),
                if (!keyboard || constraints.maxHeight >= 360)
                  _CupertinoNotice(
                    icon: Icons.info_outline_rounded,
                    iconColor: colors.accent,
                    message: _req.doneWhenUrlMatches == null
                        ? context.l10n.verifyInstructionManual
                        : context.l10n.verifyInstructionAuto,
                    action: CupertinoGlyphButton(
                      icon: Icons.refresh_rounded,
                      label: context.l10n.refresh,
                      onPressed: busy ? null : () => _controller?.reload(),
                    ),
                  ),
                if (_storageWarning case final warning?)
                  Semantics(
                    liveRegion: true,
                    child: _CupertinoNotice(
                      icon: Icons.warning_amber_rounded,
                      iconColor: AppleColors.orange.resolveFrom(context),
                      message: context.l10n.text(warning),
                    ),
                  ),
              ];
              final inset = cupertinoGroupInset(constraints.maxWidth);
              return Column(
                children: [
                  // 始终保留这一格与下面的空隙，网页的位置在树中不变、不会重建。
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight / 2,
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: notices,
                      ),
                    ),
                  ),
                  Container(
                    height: 8,
                    alignment: Alignment.bottomCenter,
                    child: _progress > 0 && _progress < 100
                        ? LinearProgressIndicator(
                            value: _progress / 100,
                            minHeight: 4,
                            semanticsLabel: context.l10n.pageLoadProgress,
                          )
                        : null,
                  ),
                  Expanded(child: webView),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// iOS 26 起：网页以外的部分由系统画（docs/design/ios.md §13），布局同 [_buildCupertino]。
  Widget _buildNative(
    BuildContext context,
    String host,
    Widget webView,
    Color background,
    bool busy,
    bool keyboard,
  ) {
    final l10n = context.l10n;
    final orange = AppleColors.orange.resolveFrom(context);
    const warning = 'exclamationmark.triangle.fill';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        backgroundColor: background,
        body: Column(
          children: [
            NativeWebViewBar(
              title: _req.title ?? _pageTitle ?? l10n.verifyOrLogin,
              host: host,
              busy: _finishing,
              onCancel: _saving || _closing ? null : _cancel,
              onDone: busy ? null : _finish,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final inset = cupertinoGroupInset(constraints.maxWidth);
                  return Column(
                    children: [
                      // 始终保留这一格与下面的空隙，网页的位置在树中不变、不会重建。
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight / 2,
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              // 放在最前：空间小时说明卡片会把它挤出可见区。
                              if (_problem case final problem?)
                                NativeWebViewNotice(
                                  key: const ValueKey('problem'),
                                  symbol: warning,
                                  color: orange,
                                  message: problem,
                                  live: true,
                                  action: (
                                    label: l10n.dismissMessage,
                                    symbol: 'xmark',
                                    onPressed: () =>
                                        setState(() => _problem = null),
                                  ),
                                ),
                              if (_blockedHost case final blocked?)
                                NativeWebViewNotice(
                                  key: const ValueKey('blocked'),
                                  symbol: warning,
                                  color: orange,
                                  message: l10n.blockedNavigation(blocked),
                                  live: true,
                                  action: (
                                    label: l10n.dismissMessage,
                                    symbol: 'xmark',
                                    onPressed: () =>
                                        setState(() => _blockedHost = null),
                                  ),
                                ),
                              if (!keyboard || constraints.maxHeight >= 360)
                                NativeWebViewNotice(
                                  key: const ValueKey('instruction'),
                                  symbol: 'info.circle',
                                  color: AppColors.of(context).accent,
                                  message: _req.doneWhenUrlMatches == null
                                      ? l10n.verifyInstructionManual
                                      : l10n.verifyInstructionAuto,
                                  action: (
                                    label: l10n.refresh,
                                    symbol: 'arrow.clockwise',
                                    onPressed: busy
                                        ? null
                                        : () => _controller?.reload(),
                                  ),
                                ),
                              if (_storageWarning case final text?)
                                NativeWebViewNotice(
                                  key: const ValueKey('storage'),
                                  symbol: warning,
                                  color: orange,
                                  message: l10n.text(text),
                                  live: true,
                                ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        height: 8,
                        alignment: Alignment.bottomCenter,
                        child: _progress > 0 && _progress < 100
                            ? NativeWebViewProgress(value: _progress / 100)
                            : null,
                      ),
                      Expanded(child: webView),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 安卓（docs/design/android.md §5.6，画板 A1-8）。
  Widget _buildMaterial(BuildContext context, String host, Widget webView) {
    final scheme = Theme.of(context).colorScheme;
    final busy = !_ready || _finishing || _closing;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          notificationPredicate: (_) => false,
          leading: AppIconButton(
            icon: const Icon(Icons.close),
            label: context.l10n.cancel,
            onPressed: _saving || _closing ? null : _cancel,
          ),
          titleSpacing: 0,
          title: AppPageTitle(
            _req.title ?? _pageTitle ?? context.l10n.verifyOrLogin,
            host,
          ),
          actionsPadding: const EdgeInsets.only(right: 12),
          actions: [
            AppIconButton(
              icon: const Icon(Icons.refresh),
              label: context.l10n.refresh,
              onPressed: busy ? null : () => _controller?.reload(),
            ),
            AppButton(
              onPressed: busy ? null : _finish,
              child: Text(
                _finishing ? context.l10n.syncingShort : context.l10n.done,
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: SizedBox(
              height: 4,
              child: _progress > 0 && _progress < 100
                  ? LinearProgressIndicator(
                      value: _progress / 100,
                      minHeight: 4,
                      color: scheme.primary,
                      backgroundColor: scheme.secondaryContainer,
                      borderRadius: BorderRadius.zero,
                      trackGap: 0,
                      stopIndicatorRadius: 0,
                      semanticsLabel: context.l10n.pageLoadProgress,
                    )
                  : null,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final notices = [
                // 放在最前：空间小时说明卡片会把它挤出可见区。
                if (_blockedHost case final blocked?)
                  Semantics(
                    liveRegion: true,
                    child: AppInfoCard(
                      icon: Icons.block,
                      error: true,
                      message: context.l10n.blockedNavigation(blocked),
                      actions: [
                        AppButton(
                          variant: AppButtonVariant.outlined,
                          onPressed: () => setState(() => _blockedHost = null),
                          child: Text(context.l10n.gotIt),
                        ),
                      ],
                    ),
                  ),
                if (!keyboard || constraints.maxHeight >= 360)
                  AppInfoCard(
                    icon: Icons.info_outline,
                    message: _req.doneWhenUrlMatches == null
                        ? context.l10n.verifyInstructionManual
                        : context.l10n.verifyInstructionAuto,
                  ),
                if (_storageWarning case final warning?)
                  Semantics(
                    liveRegion: true,
                    child: AppInfoCard(
                      icon: Icons.info_outline,
                      message: context.l10n.text(warning),
                    ),
                  ),
              ];
              return Column(
                children: [
                  // 始终保留这一格，卡片增减时网页的位置在树中不变、不会重建。
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight / 2,
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: notices.isEmpty
                          ? EdgeInsets.zero
                          : const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: notices,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: webView,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Windows（docs/design/windows.md「验证 / 登录」，画板 23）：没有窗格的任务页，
  /// 标题栏显示「验证 / 登录 · 域名」并提供返回（等于取消）；命令栏 + 信息 InfoBar + WebView。
  Widget _buildFluent(BuildContext context, String host, Widget webView) {
    final theme = f.FluentTheme.of(context);
    final title = _req.title ?? _pageTitle ?? context.l10n.verifyOrLogin;
    final busy = !_ready || _finishing || _closing;
    final loading = _progress > 0 && _progress < 100;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_saving && !_closing) _cancel();
          },
        },
        child: Focus(
          autofocus: true,
          child: WindowCaptionContent(
            title: context.l10n.verifyOrLoginHost(host),
            // 窗口有 Mica 时透出窗口底色（同其他页面），否则用不透明的底色。
            child: ColoredBox(
              color: WindowCaptionScope.maybeOf(context)?.mica == true
                  ? Colors.transparent
                  : theme.resources.solidBackgroundFillColorBase,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.resources.layerFillColorDefault,
                      border: Border(
                        bottom: BorderSide(
                          color: theme.resources.dividerStrokeColorDefault,
                        ),
                      ),
                    ),
                    child: Stack(
                      children: [
                        SizedBox(
                          height: 56,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.typography.bodyStrong,
                                      ),
                                      Text(
                                        host,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.typography.caption
                                            ?.copyWith(
                                              color: theme
                                                  .resources
                                                  .textFillColorSecondary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                AppButton(
                                  variant: AppButtonVariant.secondary,
                                  icon: const Icon(f.WindowsIcons.refresh),
                                  onPressed: busy
                                      ? null
                                      : () => _controller?.reload(),
                                  child: Text(context.l10n.refresh),
                                ),
                                AppButton(
                                  icon: const Icon(f.WindowsIcons.accept),
                                  onPressed: busy ? null : _finish,
                                  child: Text(
                                    _finishing
                                        ? context.l10n.syncingShort
                                        : context.l10n.done,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (loading)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: AppProgressBar(
                              value: _progress / 100,
                              minHeight: 3,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: f.InfoBar(
                          title: Text(
                            _req.doneWhenUrlMatches == null
                                ? context.l10n.verifyInstructionManual
                                : context.l10n.verifyInstructionAuto,
                            style: const TextStyle(fontWeight: FontWeight.w400),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_storageWarning case final warning?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        context.l10n.text(warning),
                        style: theme.typography.caption,
                      ),
                    ),
                  if (_blockedHost case final blocked?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: f.InfoBar(
                            severity: f.InfoBarSeverity.warning,
                            title: Text(context.l10n.navigationBlocked),
                            content: Text(context.l10n.blockedAddress(blocked)),
                            onClose: () => setState(() => _blockedHost = null),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: theme.resources.cardStrokeColorDefault,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: webView,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS 导航栏里居中的两行：标题 17 Semibold、域名 12。
class _CupertinoTitle extends StatelessWidget {
  const _CupertinoTitle(this.title, this.host);

  final String title;
  final String host;

  @override
  Widget build(BuildContext context) {
    final type = AppTypography.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.body.copyWith(
              fontSize: 15,
              height: 20 / 15,
              fontWeight: systemWeight(context, FontWeight.w600),
            ),
          ),
          Text(
            host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.caption.copyWith(
              fontSize: 12,
              height: 16 / 12,
              fontWeight: systemWeight(context, FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS 网页上方的说明与提示卡片。
class _CupertinoNotice extends StatelessWidget {
  const _CupertinoNotice({
    required this.icon,
    required this.iconColor,
    required this.message,
    this.action,
  });

  final IconData icon;
  final Color iconColor;
  final String message;

  /// 右端的图标按钮，触控区 44。
  final Widget? action;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
        context,
      ),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 10, action == null ? 14 : 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Icon(icon, size: 18, color: iconColor),
                Expanded(
                  child: Text(
                    message,
                    style: AppTypography.of(context).body
                        .copyWith(fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (action case final action?)
          Padding(padding: const EdgeInsets.only(right: 4), child: action),
      ],
    ),
  );
}
