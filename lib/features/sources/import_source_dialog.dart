import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/registry/providers.dart';
import 'labels.dart';
import 'manifest_file_picker.dart';
import 'material_source_views.dart';
import 'source_permissions.dart';
import 'source_message_box.dart';

/// 导入源：粘贴 JSON / 剪贴板 / 选择文件 → 预览（名称、类型、版本、访问的主机）→ 安装。
///
/// 安装成功时以 [InstalledSource] 关闭，取消时返回 null。
Future<InstalledSource?> showImportSourceDialog(
  BuildContext context, {
  String? droppedPath,
}) => showAppDialog<InstalledSource>(
  context: context,
  barrierDismissible: false,
  sheet: true,
  form: true,
  builder: (_) => ImportSourceDialog(droppedPath: droppedPath),
);

class ImportSourceDialog extends ConsumerStatefulWidget {
  const ImportSourceDialog({super.key, this.droppedPath});
  final String? droppedPath;

  @override
  ConsumerState<ImportSourceDialog> createState() => _ImportSourceDialogState();
}

class _ImportSourceDialogState extends ConsumerState<ImportSourceDialog> {
  final _text = TextEditingController();
  List<String>? _errors;
  ImportPreview? _preview;
  bool _busy = false;

  /// 清单来自哪里，显示在安卓预览的标题下。
  String _origin = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  SourceRegistry get _registry => ref.read(sourceRegistryProvider);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _errors = null;
    });
    try {
      await action();
    } on SourceImportException catch (e) {
      if (mounted) setState(() => _errors = e.messages);
    } catch (e) {
      if (mounted) setState(() => _errors = ['$e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _parseText() => _run(() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _errors = ['请先粘贴源清单 JSON']);
      return;
    }
    final preview = await _registry.prepareImport(text);
    if (mounted) _showPreview(preview, '来自粘贴的内容');
  });

  void _showPreview(ImportPreview preview, String origin) => setState(() {
    _preview = preview;
    _origin = origin;
  });

  void _pasteClipboard() => _run(() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _errors = ['剪贴板中没有文本']);
      return;
    }
    _text.text = text;
    final preview = await _registry.prepareImport(text);
    if (mounted) _showPreview(preview, '来自剪贴板');
  });

  @override
  void initState() {
    super.initState();
    if (widget.droppedPath case final path?) _pickFile(File(path));
  }

  void _pickFile([File? dropped]) => _run(() async {
    final file = dropped == null
        ? await ref.read(manifestFilePickerProvider).pick()
        : await PlatformManifestFilePicker.readDropped(dropped);
    if (file == null) return;
    final preview = await _registry.prepareImportBytes(
      file.bytes,
      origin: SourceOrigin.local(file.name),
    );
    if (mounted) _showPreview(preview, '来自文件 ${file.name}');
  });

  void _install() => _run(() async {
    final preview = _preview!;
    if (!await confirmNewSourcePermissions(context, preview) || !mounted) {
      return;
    }
    final installed = await _registry.install(preview);
    if (mounted) Navigator.of(context).pop(installed);
  });

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final style = AppPlatformStyle.of(context);
    final material = style == AppPlatformStyle.material;
    final cupertino = style == AppPlatformStyle.cupertino;
    return AppDialog<InstalledSource>(
      sheet: true,
      formChildren: preview == null ? _cupertinoInput() : null,
      subtitle: Text(preview == null ? '从文件、剪贴板或粘贴的内容导入。' : _origin),
      title: Text(preview == null ? '导入源' : _previewTitle(preview)),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview == null)
              ..._inputStep()
            else if (material)
              MaterialSourcePreview(preview)
            else
              ..._previewStep(preview),
            if (_errors case final errors?) ...[
              const SizedBox(height: 12),
              SourceMessageBox(messages: errors, error: true),
            ],
          ],
        ),
      ),
      actions: [
        if (preview == null) ...[
          AppDialogAction<InstalledSource>(
            onPressed: _busy ? null : () => null,
            label: '取消',
          ),
          // iOS 选好文件或读到剪贴板就直接进入核对。
          if (!cupertino)
            AppDialogAction<InstalledSource>.stayOpen(
              isDefault: true,
              onPressed: _busy ? null : _parseText,
              label: '下一步',
            ),
        ] else ...[
          if (material)
            AppDialogAction<InstalledSource>(
              onPressed: _busy ? null : () => null,
              label: '取消',
            )
          else
            AppDialogAction<InstalledSource>.stayOpen(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _preview = null;
                      _errors = null;
                    }),
              label: '返回',
            ),
          AppDialogAction<InstalledSource>.stayOpen(
            isDefault: true,
            onPressed: _busy ? null : _install,
            label: switch (preview.action) {
              ImportAction.install => '安装',
              ImportAction.upgrade => '更新',
              ImportAction.reinstall => '覆盖',
            },
          ),
        ],
      ],
    );
  }

  String _previewTitle(ImportPreview p) => switch (p.action) {
    ImportAction.install => '安装源',
    ImportAction.upgrade => '更新源',
    ImportAction.reinstall => '覆盖源',
  };

  /// iOS（ios.md §5.8）：两种来源各一行。
  List<Widget> _cupertinoInput() => [
    CupertinoGroup(
      footer: '只导入你信任的源。导入前会显示源请求的权限。',
      children: [
        CupertinoGroupRow(
          leading: AppIcon(
            Icons.file_open_outlined,
            size: 22,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: const Text('从文件导入'),
          disclosure: true,
          enabled: !_busy,
          onTap: _pickFile,
        ),
        CupertinoGroupRow(
          leading: AppIcon(
            Icons.content_paste,
            size: 22,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: const Text('从剪贴板导入'),
          disclosure: true,
          enabled: !_busy,
          onTap: _pasteClipboard,
        ),
      ],
    ),
    if (_errors case final errors?) ...[
      const SizedBox(height: 12),
      SourceMessageBox(messages: errors, error: true),
    ],
  ];

  List<Widget> _inputStep() => [
    AppTextField(
      controller: _text,
      enabled: !_busy,
      minLines: 8,
      maxLines: 14,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
      hintText: '在此粘贴源清单 JSON',
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: _busy ? null : _pasteClipboard,
          icon: const Icon(Icons.content_paste),
          child: const Text('从剪贴板粘贴'),
        ),
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: _busy ? null : _pickFile,
          icon: const Icon(Icons.file_open_outlined),
          child: const Text('选择文件'),
        ),
      ],
    ),
    const SizedBox(height: 4),
    Text(
      '只导入你信任的源。源会以你的设备访问它声明的网站。',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  ];

  List<Widget> _previewStep(ImportPreview p) {
    final m = p.manifest;
    final theme = Theme.of(context);
    final version = p.existing == null
        ? m.version
        : '${p.existing!.version} → ${m.version}';
    return [
      Row(
        children: [
          AppIcon(m.type.icon, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(m.name, style: theme.textTheme.titleLarge)),
          if (m.nsfw) const _Badge('NSFW'),
        ],
      ),
      if (m.description case final d? when d.trim().isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(d),
      ],
      const SizedBox(height: 12),
      _InfoRow('类型', m.type.label),
      _InfoRow('版本', version),
      _InfoRow('引擎', m.engine.label),
      _InfoRow('ID', m.id),
      if (m.author case final a?) _InfoRow('作者', a),
      if (m.lang case final l?) _InfoRow('语言', l),
      const SizedBox(height: 12),
      Text('将访问的主机', style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final host in p.hosts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              AppIcon(Icons.public, size: 16, color: theme.colorScheme.outline),
              const SizedBox(width: 8),
              Expanded(
                child: AppSelectableText(
                  p.newHosts.contains(host) ? '$host（新增）' : host,
                ),
              ),
            ],
          ),
        ),
      ...loginStorageKeyPreview(context, p),
      if (p.warnings.isNotEmpty) ...[
        const SizedBox(height: 12),
        SourceMessageBox(messages: p.warnings, error: false),
      ],
    ];
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: AppSelectableText(value)),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: scheme.onErrorContainer),
      ),
    );
  }
}
