import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/sync/providers.dart';
import '../../../sources/registry/providers.dart';
import '../../sources/labels.dart';
import '../../sources/material_source_views.dart';
import '../../sources/source_permissions.dart';

/// 预览并确认安装同步来的源（architecture §4.6）：与本地导入一样展示名称、版本与将访问的主机；
/// 更新时同时列出新增主机与登录存储键，勾选一次即可确认（同 §4.4）。
Future<bool?> showPendingSourceDialog(
  BuildContext context,
  PendingSource pending,
) => showAppDialog<bool>(
  context: context,
  barrierDismissible: false,
  sheet: true,
  form: true,
  builder: (_) => PendingSourceDialog(pending: pending),
);

class PendingSourceDialog extends ConsumerStatefulWidget {
  const PendingSourceDialog({super.key, required this.pending});

  final PendingSource pending;

  @override
  ConsumerState<PendingSourceDialog> createState() =>
      _PendingSourceDialogState();
}

class _PendingSourceDialogState extends ConsumerState<PendingSourceDialog> {
  ImportPreview? _preview;
  List<String>? _errors;
  bool _busy = true;
  bool _permissionsConfirmed = false;

  SyncService get _service => ref.read(syncServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final preview = await _service.preparePending(widget.pending);
      if (mounted) setState(() => _preview = preview);
    } on SourceImportException catch (e) {
      if (mounted) setState(() => _errors = e.messages);
    } catch (e) {
      if (mounted) setState(() => _errors = ['$e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _errors = null;
    });
    try {
      await _service.installPending(widget.pending, _preview!);
      if (mounted) Navigator.of(context).pop(true);
    } on SourceImportException catch (e) {
      if (mounted) setState(() => _errors = e.messages);
    } catch (e) {
      if (mounted) setState(() => _errors = ['$e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final canInstall =
        preview != null &&
        !_busy &&
        (!preview.needsPermissionConfirmation || _permissionsConfirmed);
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    return AppDialog<bool>(
      sheet: true,
      subtitle: const Text('这个源来自同步文件，不是你在本机导入的。只安装你信任的源。'),
      title: Text(widget.pending.isUpdate ? '更新同步来的源' : '安装同步来的源'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview == null && _busy)
              const Center(child: AppProgressRing()),
            if (preview != null && material)
              ..._materialBody(preview)
            else if (preview != null)
              ..._previewBody(preview),
            if (_errors case final errors?) ...[
              const SizedBox(height: 12),
              _ErrorBox(errors),
            ],
          ],
        ),
      ),
      actions: [
        AppDialogAction<bool>(
          onPressed: _busy ? null : () => false,
          label: '取消',
        ),
        AppDialogAction<bool>.stayOpen(
          isDefault: true,
          onPressed: canInstall ? _install : null,
          label: widget.pending.isUpdate ? '更新' : '安装',
        ),
      ],
    );
  }

  List<Widget> _materialBody(ImportPreview p) {
    final origin = widget.pending.originUrl;
    return [
      MaterialSourcePreview(
        p,
        origin: origin == null || origin.isEmpty
            ? null
            : '$origin（同步文件中记录，未验证）',
      ),
      if (p.needsPermissionConfirmation) ...[
        const SizedBox(height: 10),
        AppSettingsGroup(children: [_confirmTile(p)]),
      ],
    ];
  }

  Widget _confirmTile(ImportPreview p) => AppSwitchTile(
    contentPadding: EdgeInsets.zero,
    value: _permissionsConfirmed,
    onChanged: _busy ? null : (v) => setState(() => _permissionsConfirmed = v),
    title: Text(
      p.newLoginStorageKeys.isEmpty
          ? '允许访问新增的 ${p.newHosts.length} 个主机'
          : p.newHosts.isEmpty
          ? '允许读取上方新增的网页存储键'
          : '允许访问新增主机并读取新增的网页存储键',
    ),
  );

  List<Widget> _previewBody(ImportPreview p) {
    final added = p.newHosts.toSet();
    final theme = Theme.of(context);
    final m = p.manifest;
    final version = p.existing == null
        ? m.version
        : '${p.existing!.version} → ${m.version}';
    final origin = widget.pending.originUrl;
    return [
      Text('这个源来自同步文件，不是你在本机导入的。只安装你信任的源。', style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Row(
        children: [
          AppIcon(m.type.icon, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(m.name, style: theme.textTheme.titleLarge)),
        ],
      ),
      const SizedBox(height: 8),
      _Row('类型', m.type.label),
      _Row('版本', version),
      _Row('引擎', m.engine.label),
      _Row('ID', m.id),
      if (origin != null && origin.isNotEmpty)
        _Row('来源', '$origin（同步文件中记录，未验证）'),
      const SizedBox(height: 12),
      Text('将访问的主机', style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final host in p.hosts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              AppIcon(
                added.contains(host) ? Icons.new_releases : Icons.public,
                size: 16,
                color: added.contains(host)
                    ? theme.colorScheme.error
                    : theme.colorScheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppSelectableText(
                  added.contains(host) ? '$host（新增）' : host,
                  style: added.contains(host)
                      ? TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.bold,
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ...loginStorageKeyPreview(context, p),
      if (p.needsPermissionConfirmation) _confirmTile(p),
      for (final w in p.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(w, style: theme.textTheme.bodySmall),
        ),
    ];
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: AppSelectableText(value)),
      ],
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.messages);

  final List<String> messages;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in messages)
            Text(m, style: TextStyle(color: scheme.onErrorContainer)),
        ],
      ),
    );
  }
}
