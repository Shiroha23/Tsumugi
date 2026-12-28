import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/source_http_client.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/shared/webview/login_storage_capture.dart';
import 'package:tsumugi/shared/webview/source_verifier.dart';
import 'package:tsumugi/shared/webview/webview_models.dart';
import 'package:tsumugi/shared/webview/webview_throttle.dart';
import 'package:tsumugi/sources/source.dart';

import 'webview_fakes.dart';
import '../../support/l10n.dart';

SourceNetworkConfig _config(
  String id, {
  String baseUrl = 'https://comic.example.com',
  List<String> allowedHosts = const ['img.example.com', '*.cdn.example.com'],
  Map<String, String> headers = const {},
  List<String> loginStorageKeys = const [],
}) => SourceNetworkConfig(
  sourceId: id,
  baseUrl: Uri.parse(baseUrl),
  allowedHosts: allowedHosts,
  defaultHeaders: headers,
  loginStorageKeys: loginStorageKeys,
);

Matcher _sourceError(SourceErrorCode code) =>
    throwsA(isA<SourceException>().having((e) => e.code, 'code', code));

void main() {
  late FakeWebCookieStore store;
  late FakeWebDataStore webData;
  late FakeWebViewLauncher launcher;
  late FakeClock clock;
  late bool foreground;
  late SourceVerifier verifier;

  setUp(() {
    store = FakeWebCookieStore();
    launcher = FakeWebViewLauncher(null, store);
    webData = FakeWebDataStore();
    clock = FakeClock();
    foreground = true;
    verifier = SourceVerifier(
      launcher: launcher,
      cookies: store,
      webData: webData,
      isForeground: () => foreground,
      throttle: WebViewThrottle(clock: clock.call),
    );
  });

  Future<Map<String, String>> jar(SourceSession s, String url) async => {
    for (final c in await s.cookieJar.loadForRequest(Uri.parse(url)))
      c.name: c.value,
  };

  VerificationRequest request(SourceNetworkConfig config, [String? url]) =>
      VerificationRequest.fromConfig(
        config,
        url: Uri.parse(url ?? '${config.baseUrl}/challenge'),
      );

  test('完成时保存最后的非空合法值，最后一次读取失败仍可完成', () async {
    final session = SourceSession();
    final req = request(_config('a', loginStorageKeys: ['token', 'second']));
    launcher.onOpen = (req) async {
      final capture = LoginStorageCapture(req);
      store.currentUrl = req.url;
      store.onReadStorage = (_) => parseLocalStorage(
        '{"token":"first","second":"kept"}',
        req.loginStorageKeys,
      );
      expect(await capture.capture(store), isNull);
      store.onReadStorage = (_) => parseLocalStorage(
        '{"token":"last","second":""}',
        req.loginStorageKeys,
      );
      expect(await capture.capture(store), isNull);
      store.onReadStorage = (_) =>
          parseLocalStorage('{"token":42}', req.loginStorageKeys);
      expect(await capture.capture(store), saysZh(contains('token')));
      store.onReadStorage = (_) => throw StateError('read failed');
      expect(await capture.capture(store), saysZh(contains('读取网页存储失败')));
      return WebViewOutcome(completed: true, loginValues: capture.values);
    };

    expect(await verifier.verify(req, session, userInitiated: true), isTrue);
    expect(session.loginValues, {'token': 'last', 'second': 'kept'});
  });

  test('清理失败时不开网页，完成和取消都在打开前及关闭后清理网页数据', () async {
    final req = request(_config('a'));
    final session = SourceSession();
    webData.failClear = true;
    await expectLater(
      verifier.verify(req, session, userInitiated: true),
      _sourceError(SourceErrorCode.unsupported),
    );
    expect(launcher.opened, isEmpty);

    final data = FakeWebDataStore(store.events);
    final verified = SourceVerifier(
      launcher: launcher,
      cookies: store,
      webData: data,
    );
    for (final completed in [true, false]) {
      store.events.clear();
      launcher.onOpen = (_) => WebViewOutcome(completed: completed);
      expect(
        await verified.verify(req, session, userInitiated: true),
        completed,
      );
      expect(
        store.events,
        containsAllInOrder([
          'clear web data',
          'open',
          'closed',
          'clear web data',
        ]),
      );
    }
    expect(data.clears, 4);
  });

  test('取消时不保存；没有声明时不读取', () async {
    final session = SourceSession();
    launcher.onOpen = (req) async {
      final capture = LoginStorageCapture(req);
      store.currentUrl = req.url;
      store.onReadStorage = (_) =>
          parseLocalStorage('{"token":"new"}', ['token']);
      await capture.capture(store);
      return WebViewOutcome(completed: false, loginValues: capture.values);
    };
    expect(
      await verifier.verify(
        request(_config('a', loginStorageKeys: ['token'])),
        session,
        userInitiated: true,
      ),
      isFalse,
    );
    expect(session.loginValues, isEmpty);
    expect(store.storageReads, 1);

    expect(
      await verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      ),
      isFalse,
    );
    expect(store.storageReads, 1);
  });

  test('脚本打开后清理失败仍记录冷却，未同步时返回 E_UNSUPPORTED', () async {
    final req = request(_config('a'));
    final session = SourceSession();
    launcher.onOpen = (_) =>
        const WebViewOutcome(completed: false, storageClearFailed: true);
    await expectLater(
      verifier.verify(req, session, userInitiated: false),
      _sourceError(SourceErrorCode.unsupported),
    );
    expect(
      verifier.throttle.blockedFor(req.sourceId),
      const Duration(minutes: 2),
    );
    await expectLater(
      verifier.verify(req, session, userInitiated: false),
      _sourceError(SourceErrorCode.challenge),
    );
    expect(launcher.opened, [req]);
  });

  test('完成后清理失败仍返回 true，Cookie 和令牌已经保存', () async {
    final req = request(_config('a', loginStorageKeys: ['token']));
    final session = SourceSession();
    final messages = <String>[];
    final logged = SourceVerifier(
      launcher: launcher,
      cookies: store,
      webData: webData,
      log: messages.add,
    );
    launcher.onOpen = (_) {
      store.cookies.add(
        const WebCookie(
          name: 'session',
          value: 'ok',
          domain: 'comic.example.com',
          path: '/',
        ),
      );
      return const WebViewOutcome(
        completed: true,
        storageClearFailed: true,
        loginValues: {'token': 'kept'},
      );
    };
    expect(await logged.verify(req, session, userInitiated: true), isTrue);
    expect(await jar(session, req.url.toString()), {'session': 'ok'});
    expect(session.loginValues, {'token': 'kept'});
    expect(messages, contains('clear WebView data failed'));
  });

  test('读取前检查白名单，读取期间 origin 变化时丢弃值', () async {
    final req = request(_config('a', loginStorageKeys: ['token']));
    final capture = LoginStorageCapture(req);
    store.currentUrl = Uri.parse('https://outside.example.com');
    expect(await capture.capture(store), isNotNull);
    expect(store.storageReads, 0);

    store.nextUrls = [req.url, Uri.parse('https://img.example.com')];
    store.onReadStorage = (_) =>
        parseLocalStorage('{"token":"wrong-origin"}', ['token']);
    expect(await capture.capture(store), isNotNull);
    expect(store.storageReads, 1);
    expect(capture.values, isEmpty);
  });

  test('syncs only allowlisted hosts into the source session', () async {
    final config = _config('a');
    final session = SourceSession();
    launcher.onOpen = (_) {
      // 用户在 WebView 中完成验证：站点与第三方都写了 Cookie。
      store.cookies.addAll(const [
        WebCookie(
          name: 'cf',
          value: 'ok',
          domain: 'comic.example.com',
          httpOnly: true,
        ),
        WebCookie(name: 'img', value: '1', domain: 'img.example.com'),
        WebCookie(name: 'cdn', value: '2', domain: 'a.cdn.example.com'),
        WebCookie(name: 'tracker', value: 'x', domain: 'captcha.example.net'),
      ]);
      return WebViewOutcome(
        completed: true,
        visited: {
          Uri.parse('https://comic.example.com/challenge#frag'),
          Uri.parse('https://a.cdn.example.com/check'),
          // 白名单外的地址即使出现在 visited 中也不会被读取。
          Uri.parse('https://captcha.example.net/widget'),
        },
        userAgent: 'WebViewUA/1.0',
      );
    };

    expect(
      await verifier.verify(request(config), session, userInitiated: true),
      isTrue,
    );
    expect(await jar(session, 'https://comic.example.com/x'), {'cf': 'ok'});
    expect(await jar(session, 'https://img.example.com/p.png'), {'img': '1'});
    expect(await jar(session, 'https://a.cdn.example.com/'), {'cdn': '2'});
    expect(await jar(session, 'https://captcha.example.net/'), isEmpty);
    expect(store.queried.map((u) => u.host).toSet(), {
      'comic.example.com',
      'img.example.com',
      'a.cdn.example.com',
    });
    expect(store.queried.every((u) => u.fragment.isEmpty), isTrue);
    // 打开前与结束后各清空一次。
    expect(store.clears, 2);
    expect(store.cookies, isEmpty);
    expect(session.userAgent, 'WebViewUA/1.0');
  });

  test('cookies are read while the page is alive, before it closes', () async {
    final session = SourceSession();
    launcher.onOpen = (_) {
      store.cookies.add(
        const WebCookie(name: 'cf', value: 'ok', domain: 'comic.example.com'),
      );
      return const WebViewOutcome(completed: true);
    };
    expect(
      await verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      ),
      isTrue,
    );
    final events = store.events;
    final closed = events.indexOf('closed');
    final reads = [
      for (final (i, e) in events.indexed)
        if (e.startsWith('read ')) i,
    ];
    expect(reads, isNotEmpty);
    expect(reads.every((i) => i < closed), isTrue, reason: '$events');
    expect(events.indexOf('clear live'), lessThan(closed));
    expect(events.first, 'clear');
    expect(events.last, 'clear');
    expect(launcher.syncedCounts, [1]);
    expect(await jar(session, 'https://comic.example.com/'), {'cf': 'ok'});
  });

  test('a failed cookie read is reported, not counted as zero', () async {
    final session = SourceSession();
    store.failReads = true;
    launcher.onOpen = (_) => const WebViewOutcome(completed: true);
    // 页面在同步失败时不关闭；假页面随后视为用户取消。
    expect(
      await verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      ),
      isFalse,
    );
    expect(
      launcher.syncErrors.single,
      isA<SourceException>().having(
        (e) => e.message,
        'message',
        saysZh(contains('读取验证页 Cookie 失败')),
      ),
    );
    expect(launcher.syncedCounts, isEmpty);
  });

  test('completing without syncing first is an error', () async {
    launcher
      ..skipComplete = true
      ..onOpen = (_) => const WebViewOutcome(completed: true);
    await expectLater(
      verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: true,
      ),
      _sourceError(SourceErrorCode.unsupported),
    );
  });

  test(
    'cookies left in the WebView by another source are not synced',
    () async {
      final a = _config('a');
      final b = _config('b');
      final sa = SourceSession();
      final sb = SourceSession();

      launcher.onOpen = (_) {
        store.cookies.add(
          const WebCookie(
            name: 'a_login',
            value: '1',
            domain: 'comic.example.com',
          ),
        );
        return const WebViewOutcome(completed: true);
      };
      await verifier.verify(request(a), sa, userInitiated: true);

      // 模拟清空失败以外的残留：b 打开前 WebView 里还有 a 的 Cookie。
      store.cookies.add(
        const WebCookie(
          name: 'a_leftover',
          value: '1',
          domain: 'comic.example.com',
        ),
      );
      launcher.onOpen = (_) {
        store.cookies.add(
          const WebCookie(
            name: 'b_login',
            value: '1',
            domain: 'comic.example.com',
          ),
        );
        return const WebViewOutcome(completed: true);
      };
      await verifier.verify(request(b), sb, userInitiated: true);

      expect(await jar(sa, 'https://comic.example.com/'), {'a_login': '1'});
      expect(await jar(sb, 'https://comic.example.com/'), {'b_login': '1'});
    },
  );

  test('cancel writes nothing and returns false', () async {
    final session = SourceSession();
    launcher.onOpen = (_) {
      store.cookies.add(
        const WebCookie(name: 'cf', value: '1', domain: 'comic.example.com'),
      );
      return WebViewOutcome.cancelled;
    };
    expect(
      await verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      ),
      isFalse,
    );
    expect(await jar(session, 'https://comic.example.com/'), isEmpty);
    expect(store.cookies, isEmpty);
    expect(session.userAgent, isNull);
  });

  test('manifest User-Agent is passed to the WebView and kept', () async {
    final config = _config('a', headers: {'user-agent': 'ManifestUA/2.0'});
    final session = SourceSession();
    launcher.onOpen = (r) =>
        WebViewOutcome(completed: true, userAgent: '${r.userAgent}-webview');
    await verifier.verify(request(config), session, userInitiated: true);
    expect(launcher.opened.single.userAgent, 'ManifestUA/2.0');
    expect(session.userAgent, isNull);
  });

  test('successful verification clears the remembered challenge URL', () async {
    final session = SourceSession()
      ..lastChallengeUrl = Uri.parse('https://comic.example.com/challenge');
    launcher.onOpen = (_) => const WebViewOutcome(completed: true);
    await verifier.verify(request(_config('a')), session, userInitiated: true);
    expect(session.lastChallengeUrl, isNull);
  });

  test('start URL must be in the allowlist', () async {
    await expectLater(
      verifier.verify(
        request(_config('a'), 'https://outside.example.net/'),
        SourceSession(),
        userInitiated: true,
      ),
      _sourceError(SourceErrorCode.hostNotAllowed),
    );
    expect(launcher.opened, isEmpty);
    expect(store.clears, 0);
  });

  test('does not open when the WebView store cannot be cleared', () async {
    store.failClear = true;
    await expectLater(
      verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: true,
      ),
      _sourceError(SourceErrorCode.unsupported),
    );
    expect(launcher.opened, isEmpty);
  });

  test('launcher errors propagate and the store is still cleared', () async {
    launcher.onOpen = (_) =>
        throw const SourceException(SourceErrorCode.unsupported, 'no WebView2');
    await expectLater(
      verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: true,
      ),
      _sourceError(SourceErrorCode.unsupported),
    );
    expect(store.clears, 2);
    expect(verifier.busy, isFalse);
  });

  group('single flight', () {
    test('concurrent requests for the same source share one page', () async {
      final gate = Completer<WebViewOutcome>();
      launcher.onOpen = (_) => gate.future;
      final session = SourceSession();
      final first = verifier.verify(
        request(_config('a')),
        session,
        userInitiated: false,
      );
      final second = verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      );
      // 等待 clearAll 之后的 open。
      await pumpEventQueue();
      expect(verifier.busy, isTrue);
      gate.complete(const WebViewOutcome(completed: true));
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(launcher.opened, hasLength(1));
      expect(verifier.busy, isFalse);
    });

    test('script requests never join an open page', () async {
      final gate = Completer<WebViewOutcome>();
      launcher.onOpen = (_) => gate.future;
      final session = SourceSession();
      final first = verifier.verify(
        request(_config('a')),
        session,
        userInitiated: true,
      );
      await expectLater(
        verifier.verify(request(_config('a')), session, userInitiated: false),
        _sourceError(SourceErrorCode.challenge),
      );
      gate.complete(const WebViewOutcome(completed: true));
      expect(await first, isTrue);
      expect(launcher.opened, hasLength(1));
      // 被拒绝的脚本请求不计入冷却。
      expect(verifier.throttle.blockedFor('a'), isNull);
    });

    test('another source is rejected while a page is open', () async {
      final gate = Completer<WebViewOutcome>();
      launcher.onOpen = (_) => gate.future;
      final first = verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: true,
      );
      await expectLater(
        verifier.verify(
          request(_config('b')),
          SourceSession(),
          userInitiated: true,
        ),
        _sourceError(SourceErrorCode.challenge),
      );
      gate.complete(WebViewOutcome.cancelled);
      expect(await first, isFalse);
      expect(launcher.opened.map((r) => r.sourceId), ['a']);
    });
  });

  group('script-initiated throttling', () {
    test('rejected when the app is not in the foreground', () async {
      foreground = false;
      await expectLater(
        verifier.verify(
          request(_config('a')),
          SourceSession(),
          userInitiated: false,
        ),
        _sourceError(SourceErrorCode.challenge),
      );
      expect(launcher.opened, isEmpty);
      // 用户主动点击不受影响。
      await verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: true,
      );
      expect(launcher.opened, hasLength(1));
    });

    test('user-initiated pages do not start the script cooldown', () async {
      final session = SourceSession();
      launcher.onOpen = (_) => WebViewOutcome.cancelled;
      expect(
        await verifier.verify(
          request(_config('a')),
          session,
          userInitiated: true,
        ),
        isFalse,
      );
      launcher.onOpen = (_) => const WebViewOutcome(completed: true);
      expect(
        await verifier.verify(
          request(_config('a')),
          session,
          userInitiated: false,
        ),
        isTrue,
      );
    });

    test('a launcher failure does not start the cooldown', () async {
      launcher.onOpen = (_) =>
          throw const SourceException(SourceErrorCode.unsupported);
      Future<bool> script() => verifier.verify(
        request(_config('a')),
        SourceSession(),
        userInitiated: false,
      );
      await expectLater(script(), _sourceError(SourceErrorCode.unsupported));
      await expectLater(script(), _sourceError(SourceErrorCode.unsupported));
      expect(launcher.opened, hasLength(2));
    });

    test(
      'min interval after completion, longer cooldown after cancel',
      () async {
        final session = SourceSession();
        Future<bool> script(String id) => verifier.verify(
          request(_config(id)),
          session,
          userInitiated: false,
        );

        launcher.onOpen = (_) => const WebViewOutcome(completed: true);
        expect(await script('a'), isTrue);
        await expectLater(script('a'), _sourceError(SourceErrorCode.challenge));
        // 其他源不受影响。
        expect(await script('b'), isTrue);
        clock.advance(const Duration(seconds: 31));
        expect(await script('a'), isTrue);

        launcher.onOpen = (_) => WebViewOutcome.cancelled;
        clock.advance(const Duration(seconds: 31));
        expect(await script('a'), isFalse);
        clock.advance(const Duration(seconds: 31));
        await expectLater(script('a'), _sourceError(SourceErrorCode.challenge));
        // 用户主动打开不受冷却限制。
        expect(
          await verifier.verify(
            request(_config('a')),
            session,
            userInitiated: true,
          ),
          isFalse,
        );
        clock.advance(const Duration(minutes: 3));
        expect(await script('a'), isFalse);
        expect(launcher.opened, hasLength(6));
      },
    );
  });
}
