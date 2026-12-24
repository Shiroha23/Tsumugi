import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/sync/providers.dart';
import '../../../shared/sync/webdav_client.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/friendly_time.dart';
import '../fluent_settings_page.dart';
import '../material_settings_page.dart';
import 'pending_source_dialog.dart';

/// 设置 → WebDAV 同步（architecture §4.6）：服务器配置、立即同步、自动同步开关、最近的错误、待安装的源。
class SyncSettingsPage extends ConsumerWidget {
  const SyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentSettingsPage(
        section: 'WebDAV 同步',
        children: [
          if (status.configured) _SyncControls(status: status),
          f.Card(
            borderRadius: BorderRadius.circular(4),
            padding: EdgeInsets.zero,
            child: _ServerForm(status: status),
          ),
          if (status.configured && status.pending.isNotEmpty)
            _PendingSources(status: status),
          const _Notice(),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialSettingsPage(
        title: 'WebDAV 同步',
        children: [
          // 放在同一项里：首次保存后上方多出状态卡片，列表按序号对应子项，
          // 分开放会重建表单，丢掉「已保存」。
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (status.configured) _MaterialSyncStatus(status: status),
              _ServerForm(key: const ValueKey('form'), status: status),
            ],
          ),
          if (status.configured && status.pending.isNotEmpty)
            _PendingSources(status: status),
          const _Notice(),
        ],
      );
    }
    return CupertinoGroupedPage(
      title: 'WebDAV 同步',
      children: [
        if (status.configured) ...[
          _CupertinoSyncStatus(status: status),
          CupertinoGroup(
            children: [
              AppSwitchTile(
                title: const Text('自动同步'),
                value: status.enabled,
                onChanged: (v) =>
                    ref.read(syncServiceProvider).store.setEnabled(v),
              ),
            ],
          ),
        ],
        // 首次保存后上方多出几组，有 key 才能留住表单的状态。
        _ServerForm(key: const ValueKey('form'), status: status),
        if (status.configured && status.pending.isNotEmpty)
          _PendingSources(status: status),
      ],
    );
  }
}

enum _FormAction { test, save, clear }

class _ServerForm extends ConsumerStatefulWidget {
  const _ServerForm({super.key, required this.status});

  final SyncStatus status;

  @override
  ConsumerState<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends ConsumerState<_ServerForm> {
  late final _url = TextEditingController(text: widget.status.serverUrl);
  late final _user = TextEditingController(text: widget.status.username);
  final _password = TextEditingController();
  late final _dir = TextEditingController(
    text: widget.status.configured ? widget.status.remoteDir : defaultRemoteDir,
  );
  bool _busy = false;
  String? _message;
  final _messageKey = GlobalKey();
  bool _messageIsError = false;
  _FormAction? _action;
  bool get _testingConnection => _action == _FormAction.test;
  bool _seeded = false;

  @override
  void didUpdateWidget(_ServerForm old) {
    super.didUpdateWidget(old);
    // 状态首次从数据库读到时填入表单（页面打开时 stream 可能还没有值）。
    if (!_seeded && widget.status.configured && _url.text.isEmpty) {
      _seeded = true;
      _url.text = widget.status.serverUrl ?? '';
      _user.text = widget.status.username ?? '';
      _dir.text = widget.status.remoteDir ?? '';
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _dir.dispose();
    super.dispose();
  }

  SyncService get _service => ref.read(syncServiceProvider);

  Future<void> _run(_FormAction kind, Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
      _action = kind;
    });
    try {
      final ok = await action();
      if (mounted) {
        setState(() {
          _message = ok;
          _messageIsError = false;
        });
      }
    } on SyncException catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message;
          _messageIsError = true;
        });
      }
    } catch (e) {
      // 例如系统安全存储读写失败（PlatformException）。
      if (mounted) {
        setState(() {
          _message = '操作失败：$e';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
          _revealMessage();
        }
      }
    }
  }

  /// 首次保存后上方多出的状态卡片会把提示推到屏幕外。
  void _revealMessage() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final message = _messageKey.currentContext;
    if (message == null) return;
    Scrollable.ensureVisible(
      message,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  });

  /// 表单中的配置；密码留空且已有配置时沿用已保存的密码。
  Future<WebDavConfig> _formConfig() async {
    var password = _password.text;
    // 已保存的密码只用于同一服务器与用户名，不发给新填的主机。
    if (password.isEmpty &&
        sameCredentialScope(
          widget.status.serverUrl,
          widget.status.username,
          parseServerUrl(_url.text),
          _user.text.trim(),
        )) {
      password = await ref.read(credentialStoreProvider).readPassword() ?? '';
    }
    return WebDavConfig(
      serverUrl: _url.text,
      username: _user.text.trim(),
      password: password,
      remoteDir: _dir.text,
    );
  }

  void _test() => _run(_FormAction.test, () async {
    await _service.testConnection(await _formConfig());
    return '连接成功';
  });

  void _save() => _run(_FormAction.save, () async {
    await _service.configure(
      serverUrl: _url.text,
      username: _user.text.trim(),
      remoteDir: _dir.text,
      password: _password.text.isEmpty ? null : _password.text,
    );
    _password.clear();
    final saved = parseServerUrl(_url.text).toString();
    _url.text = saved;
    _dir.text = formatRemoteDir(parseRemoteDir(_dir.text));
    return '已保存';
  });

  Future<void> _clear() async {
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(cupertino ? '删除 WebDAV 配置？' : '删除同步配置？'),
      content: Text(
        cupertino
            ? '服务器地址、用户名和保存在钥匙串中的密码都会删除。'
            : '将删除服务器地址、用户名与保存的密码，并停止自动同步。本机与服务器上的数据都不会被删除。',
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
              ? '删除配置'
              : '删除',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await _run(_FormAction.clear, () async {
      await _service.clearConfig();
      _url.clear();
      _user.clear();
      _password.clear();
      _dir.text = defaultRemoteDir;
      return '已删除同步配置';
    });
  }

  /// 表单与已保存的配置不同，需要保存。
  bool get _dirty {
    final status = widget.status;
    if (!status.configured) return _url.text.trim().isNotEmpty;
    return _url.text.trim() != (status.serverUrl ?? '') ||
        _user.text.trim() != (status.username ?? '') ||
        _dir.text.trim() != (status.remoteDir ?? '') ||
        _password.text.isNotEmpty;
  }

  /// iOS：「服务器」分组与下面的操作（ios.md §5.14）。结果显示在触发它的那一行。
  Widget _cupertino(BuildContext context) {
    final configured = widget.status.configured;
    final accent = AppColors.of(context).accent;
    final red = AppleColors.red.resolveFrom(context);
    void edited(String _) => setState(() => _message = null);
    CupertinoGroupRow action(
      _FormAction kind,
      String label,
      Color color,
      VoidCallback onTap,
    ) {
      final mine = _action == kind;
      final error = mine && !_busy && _messageIsError ? _message : null;
      return CupertinoGroupRow(
        title: Text(label, style: TextStyle(color: color)),
        subtitle: error == null
            ? null
            : Semantics(
                liveRegion: true,
                child: Text(error, style: TextStyle(color: red)),
              ),
        value: mine && !_busy && error == null ? _message : null,
        trailing: mine && _busy
            ? const SizedBox.square(
                dimension: 20,
                child: AppProgressRing(strokeWidth: 2),
              )
            : null,
        enabled: !_busy,
        onTap: onTap,
      );
    }

    final showSave =
        _dirty || (_action == _FormAction.save && (_busy || _message != null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        CupertinoGroup(
          title: '服务器',
          footer: '只支持 https。密码保存在钥匙串中。',
          children: [
            CupertinoFieldRow(
              key: const ValueKey('sync-url'),
              label: '地址',
              controller: _url,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              placeholder: 'https://dav.example.com/',
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-user'),
              label: '用户名',
              controller: _user,
              enabled: !_busy,
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-password'),
              label: '密码',
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              // 不填就沿用已保存的密码（仅限同一服务器与用户名）。
              placeholder: configured ? '••••••••' : null,
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-dir'),
              label: '远端目录',
              controller: _dir,
              enabled: !_busy,
              onChanged: edited,
            ),
          ],
        ),
        CupertinoGroup(
          footer:
              '同步收藏、阅读进度与历史、已安装的源、规则仓库订阅；不同步 Cookie 与登录状态、已下载的文件、阅读器偏好。\n'
              '同步文件不加密，能读取该目录的人都能看到你的收藏与阅读记录。',
          children: [
            if (showSave) action(_FormAction.save, '保存', accent, _save),
            action(_FormAction.test, '测试连接', accent, _test),
            if (configured) action(_FormAction.clear, '删除配置', red, _clear),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertino(context);
    }
    final theme = Theme.of(context);
    final configured = widget.status.configured;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final connectionMessage = fluent && _testingConnection ? _message : null;
    Widget field(String label, AppTextField input) {
      if (!fluent) return input;
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400) return input;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: SizedBox(width: 100, child: Text(label)),
              ),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Semantics(
                    label: label,
                    child: AppTextField(
                      key: input.key,
                      controller: input.controller,
                      enabled: input.enabled,
                      keyboardType: input.keyboardType,
                      obscureText: input.obscureText,
                      hintText: input.hintText,
                      helperText: input.helperText,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    // 安卓的页面已带左右边距，字段间距 10（画板 A1-17）。
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final gap = SizedBox(height: material ? 10 : 12);
    return Padding(
      padding: material
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (material)
            const AppGroupTitle(
              '服务器',
              padding: EdgeInsets.fromLTRB(4, 14, 4, 10),
            )
          else ...[
            Text('服务器', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
          ],
          field(
            'WebDAV 地址',
            AppTextField(
              key: const ValueKey('sync-url'),
              controller: _url,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              labelText: 'WebDAV 地址',
              hintText: 'https://dav.example.com/remote.php/dav/files/me/',
              helperText: '只支持 https',
            ),
          ),
          gap,
          field(
            '用户名',
            AppTextField(
              key: const ValueKey('sync-user'),
              controller: _user,
              enabled: !_busy,
              labelText: '用户名',
            ),
          ),
          gap,
          field(
            '密码',
            AppTextField(
              key: const ValueKey('sync-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              labelText: '密码',
              helperText: configured
                  ? '留空则保留已保存的密码（仅限同一服务器与用户名）'
                  : '保存在系统的安全存储中',
            ),
          ),
          gap,
          field(
            '远端目录',
            AppTextField(
              key: const ValueKey('sync-dir'),
              controller: _dir,
              enabled: !_busy,
              labelText: '远端目录',
            ),
          ),
          gap,
          if (material)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    AppButton(
                      variant: AppButtonVariant.outlined,
                      onPressed: _busy ? null : _test,
                      child: const Text('测试连接'),
                    ),
                    AppButton(
                      onPressed: _busy ? null : _save,
                      child: const Text('保存'),
                    ),
                  ],
                ),
                if (configured)
                  AppButton(
                    variant: AppButtonVariant.dangerText,
                    onPressed: _busy ? null : _clear,
                    child: const Text('删除配置'),
                  ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: _busy ? null : _test,
                  icon: _busy && _testingConnection
                      ? const SizedBox.square(
                          dimension: 16,
                          child: AppProgressRing(strokeWidth: 2),
                        )
                      : null,
                  child: const Text('测试连接'),
                ),
                AppButton(
                  onPressed: _busy ? null : _save,
                  child: const Text('保存'),
                ),
                if (configured)
                  AppButton(
                    variant: AppButtonVariant.dangerText,
                    onPressed: _busy ? null : _clear,
                    child: const Text('删除配置'),
                  ),
                if (connectionMessage != null)
                  Builder(
                    builder: (context) {
                      final theme = f.FluentTheme.of(context);
                      final color = _messageIsError
                          ? theme.resources.systemFillColorCritical
                          : theme.resources.systemFillColorSuccess;
                      return Semantics(
                        liveRegion: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            Icon(
                              _messageIsError
                                  ? f.WindowsIcons.error
                                  : f.WindowsIcons.check_mark,
                              color: color,
                              size: 16,
                            ),
                            Flexible(
                              child: Text(
                                connectionMessage,
                                style: theme.typography.caption?.copyWith(
                                  color: color,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          if (_message case final m? when connectionMessage == null) ...[
            const SizedBox(height: 8),
            Semantics(
              key: _messageKey,
              liveRegion: material,
              child: Text(
                m,
                style: TextStyle(
                  color: _messageIsError
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatTime(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 安卓的同步状态（画板 A1-17）：状态卡片、出错说明与「自动同步」开关。
class _MaterialSyncStatus extends ConsumerWidget {
  const _MaterialSyncStatus({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在下方的卡片里。
      }
    }

    const when = '启动、回到前台、以及本地有改动后 2 分钟内';
    final last = status.lastSyncAt;
    final attempt = status.lastAttemptAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AppInfoCard(
          icon: Icons.sync,
          title: last == null
              ? '尚未同步'
              : '上次同步：${friendlyTime(DateTime.fromMillisecondsSinceEpoch(last))}',
          message: status.enabled ? '$when自动同步。' : '自动同步已关闭。',
          actions: [
            AppButton(
              onPressed: running ? null : sync,
              child: Text(running ? '正在同步…' : '立即同步'),
            ),
          ],
        ),
        if (status.lastError case final error?)
          AppInfoCard(
            error: true,
            icon: Icons.error_outline,
            title: '同步失败',
            message: [
              error,
              if (attempt != null)
                '最近一次尝试：${friendlyTime(DateTime.fromMillisecondsSinceEpoch(attempt))}',
            ].join('\n'),
          ),
        if (status.conditionalUnsupported)
          const AppInfoCard(
            icon: Icons.warning_amber,
            title: '服务器不支持并发保护',
            message: _conditionalUnsupported,
          ),
        AppSettingsGroup(
          children: [
            AppSwitchTile(
              title: const Text('自动同步'),
              subtitle: const Text(when),
              value: status.enabled,
              onChanged: (v) => service.store.setEnabled(v),
            ),
          ],
        ),
      ],
    );
  }
}

/// iOS 的同步状态：上次同步的时间、「立即同步」与最近的错误。
class _CupertinoSyncStatus extends ConsumerWidget {
  const _CupertinoSyncStatus({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在本组里。
      }
    }

    String time(int ms) =>
        friendlyTime(DateTime.fromMillisecondsSinceEpoch(ms));
    return CupertinoGroup(
      footer: '启动、回到前台、以及本地有改动后 2 分钟内自动同步。',
      children: [
        CupertinoGroupRow(
          title: const Text('上次同步'),
          value: switch (status.lastSyncAt) {
            final at? => time(at),
            null => '尚未同步',
          },
        ),
        if (status.lastError case final error?)
          CupertinoGroupRow(
            title: Text(
              '同步失败：$error',
              style: AppTypography.of(context).body
                  .copyWith(color: AppleColors.red.resolveFrom(context)),
            ),
            subtitle: switch (status.lastAttemptAt) {
              final at? => Text('最近一次尝试：${time(at)}'),
              null => null,
            },
          ),
        if (status.conditionalUnsupported)
          CupertinoGroupRow(
            title: Text('服务器不支持并发保护', style: AppTypography.of(context).body),
            subtitle: const Text(_conditionalUnsupported),
          ),
        CupertinoGroupRow(
          title: Text(
            running ? '正在同步…' : '立即同步',
            style: TextStyle(color: AppColors.of(context).accent),
          ),
          enabled: !running,
          onTap: sync,
        ),
      ],
    );
  }
}

const _conditionalUnsupported =
    '服务器没有返回 ETag。多台设备同时同步时，后写入的一方可能覆盖另一方的改动；'
    '删除记录将一直保留，以免长期未同步的设备恢复已删除的内容。建议换用支持 ETag 的服务器。';

/// Windows 的同步状态与「自动同步」开关。
class _SyncControls extends ConsumerWidget {
  const _SyncControls({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在下方。
      }
    }

    final syncLabel = status.lastSyncAt == null
        ? '尚未同步'
        : _formatTime(status.lastSyncAt!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        FluentCardRow(
          leading: const SizedBox(width: 20, child: Icon(Icons.sync, size: 16)),
          title: Text('上次同步：$syncLabel'),
          subtitle: Text(
            status.enabled ? '启动、回到前台、以及本地有改动后 2 分钟内自动同步' : '自动同步已关闭',
          ),
          trailing: AppButton(
            onPressed: running ? null : sync,
            child: running
                ? const SizedBox.square(
                    dimension: 16,
                    child: AppProgressRing(strokeWidth: 2),
                  )
                : const Text('立即同步'),
          ),
        ),
        AppSwitchTile(
          settingIcon: Icons.sync,
          title: const Text('自动同步'),
          subtitle: const Text('启动、回到前台、以及本地有改动后 2 分钟内'),
          value: status.enabled,
          onChanged: (v) => service.store.setEnabled(v),
        ),
        if (status.lastError case final error?)
          AppListTile(
            setting: true,
            leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
            title: Text(
              error,
              style: TextStyle(color: theme.colorScheme.error),
            ),
            subtitle: status.lastAttemptAt == null
                ? null
                : Text('最近一次尝试：${_formatTime(status.lastAttemptAt!)}'),
          ),
        if (status.conditionalUnsupported)
          const AppListTile(
            setting: true,
            leading: Icon(Icons.warning_amber),
            title: Text('服务器不支持并发保护'),
            subtitle: Text(_conditionalUnsupported),
          ),
      ],
    );
  }
}

class _PendingSources extends ConsumerWidget {
  const _PendingSources({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final service = ref.read(syncServiceProvider);
    final active = status.pending.where((p) => !p.dismissed).toList();
    final dismissed = status.pending.where((p) => p.dismissed).toList();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, service, active, dismissed);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return CupertinoGroup(
        title: '待安装的源',
        footer: '其他设备上安装或更新了这些源。同步来的源和本地导入一样，需要你预览确认后才会安装。',
        children: [
          for (final p in active)
            CupertinoGroupRow(
              minHeight: 60,
              title: Text(p.name),
              subtitle: Text('${p.isUpdate ? '更新' : '新源'} · ${p.version}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  CupertinoActionButton(
                    label: '忽略',
                    onPressed: () => service.dismissPending(p),
                  ),
                  CupertinoActionButton(
                    style: CupertinoActionStyle.tinted,
                    label: '预览',
                    onPressed: () => showPendingSourceDialog(context, p),
                  ),
                ],
              ),
            ),
          for (final p in dismissed)
            CupertinoGroupRow(
              minHeight: 60,
              title: Text(p.name),
              subtitle: Text('已忽略 · ${p.version}'),
              trailing: CupertinoActionButton(
                label: '恢复',
                onPressed: () => service.dismissPending(p, dismissed: false),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('待安装的源', style: theme.textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            '其他设备上安装或更新了这些源。同步来的源和本地导入一样，需要你预览确认后才会安装。',
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final p in active)
          AppListTile(
            setting: true,
            leading: const Icon(Icons.extension_outlined),
            title: Text(p.name),
            subtitle: Text('${p.isUpdate ? '更新' : '新源'} · ${p.version}'),
            trailing: Wrap(
              spacing: 4,
              children: [
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => service.dismissPending(p),
                  child: const Text('忽略'),
                ),
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: () => showPendingSourceDialog(context, p),
                  child: const Text('预览'),
                ),
              ],
            ),
          ),
        for (final p in dismissed)
          AppListTile(
            setting: true,
            leading: const Icon(Icons.extension_outlined),
            enabled: false,
            title: Text(p.name),
            subtitle: Text('已忽略 · ${p.version}'),
            trailing: AppButton(
              variant: AppButtonVariant.text,
              onPressed: () => service.dismissPending(p, dismissed: false),
              child: const Text('恢复'),
            ),
          ),
      ],
    );
  }

  Widget _material(
    BuildContext context,
    SyncService service,
    List<PendingSource> active,
    List<PendingSource> dismissed,
  ) {
    Widget row(PendingSource p, String subtitle, List<Widget> buttons) =>
        AppListTile(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          title: Text(p.name),
          subtitle: Text(subtitle, style: AppTypography.of(context).supporting),
          trailing: Wrap(spacing: 4, children: buttons),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppGroupTitle('待安装的源'),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            '其他设备上安装或更新了这些源。同步来的源和本地导入一样，需要你预览确认后才会安装。',
            style: _noteStyle(context),
          ),
        ),
        AppSettingsGroup(
          children: [
            for (final p in active)
              row(p, '${p.isUpdate ? '更新' : '新源'} · ${p.version}', [
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => service.dismissPending(p),
                  child: const Text('忽略'),
                ),
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: () => showPendingSourceDialog(context, p),
                  child: const Text('预览'),
                ),
              ]),
            for (final p in dismissed)
              row(p, '已忽略 · ${p.version}', [
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => service.dismissPending(p, dismissed: false),
                  child: const Text('恢复'),
                ),
              ]),
          ],
        ),
      ],
    );
  }
}

/// 说明文字（安卓：13、行高 1.5）。
TextStyle _noteStyle(BuildContext context) =>
    AppTypography.of(context).supporting.copyWith(height: 1.5);

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final style = material
        ? _noteStyle(context)
        : Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: material
          ? const EdgeInsets.only(top: 10)
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('同步：收藏、阅读进度与历史、已安装的源（清单、设置、启用与排序）、规则仓库订阅。', style: style),
          const SizedBox(height: 4),
          Text('不同步：Cookie 与登录状态、脚本源的存储、已下载的文件、阅读器与播放器偏好。', style: style),
          const SizedBox(height: 4),
          Text(
            '同步文件 sync-v1.json 是压缩的明文 JSON，存放在你自己的服务器上，不加密；'
            '能读取该目录的人都能看到你的收藏与阅读记录。密码只保存在本机系统的安全存储中。',
            style: style,
          ),
        ],
      ),
    );
  }
}
