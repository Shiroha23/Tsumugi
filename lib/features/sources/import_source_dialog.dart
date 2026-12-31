import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/native/native_sheet.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/registry/providers.dart';
import 'labels.dart';
import 'manifest_file_picker.dart';
import 'material_source_views.dart';
import 'native_source_preview.dart';
import 'source_permissions.dart';
import 'source_message_box.dart';
import '../../l10n/l10n.dart';
import '../../l10n/app_text_l10n.dart';
import '../../shared/appearance/app_locale.dart';
import '../../shared/source_error_text.dart';

/// iOS「导入源」弹出的菜单（ios.md §5.8）：各项读到内容后打开核对用的底部表单。
List<AppMenuItem<VoidCallback>> importSourceMenu(
  BuildContext context, {
  ValueChanged<InstalledSource>? onInstalled,
}) {
  Future<void> run({required bool file}) async {
    final installed = await _importFrom(context, file: file);
    if (installed != null) onInstalled?.call(installed);
  }

  return [
    AppMenuItem(
      value: () => run(file: true),
      label: context.l10n.importFromFile,
      icon: Icons.file_open_outlined,
    ),
    AppMenuItem(
      value: () => run(file: false),
      label: context.l10n.importFromClipboard,
      icon: Icons.content_paste,
    ),
  ];
}

Future<InstalledSource?> _importFrom(
  BuildContext context, {
  required bool file,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final registry = container.read(sourceRegistryProvider);
  final l10n = context.l10n;
  void failed(String detail) => showAppProblem(
    context,
    title: l10n.importFailedTitle,
    detail: detail,
    message: detail,
  );
  final ImportPreview preview;
  try {
    if (file) {
      final picked = await container.read(manifestFilePickerProvider).pick();
      if (picked == null) return null;
      preview = await registry.prepareImportBytes(
        picked.bytes,
        origin: SourceOrigin.local(picked.name),
      );
    } else {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        if (context.mounted) failed(l10n.clipboardEmpty);
        return null;
      }
      preview = await registry.prepareImport(text);
    }
  } catch (e) {
    if (context.mounted) {
      failed(
        e is SourceImportException
            ? e.messages.map(l10n.text).join('\n')
            : errorText(e, l10n),
      );
    }
    return null;
  }
  if (!context.mounted) return null;
  return showAppForm<InstalledSource>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ImportSourceDialog(preview: preview),
  );
}

/// iOS 空状态里的「导入源」，点按弹出 [importSourceMenu]。
class CupertinoImportButton extends StatelessWidget {
  const CupertinoImportButton({super.key, this.onInstalled});

  final ValueChanged<InstalledSource>? onInstalled;

  @override
  Widget build(BuildContext context) => AppMenuButton<VoidCallback>(
    tooltip: context.l10n.importSource,
    items: importSourceMenu(context, onInstalled: onInstalled),
    onSelected: (choose) => choose(),
    triggerBuilder: (open) => CupertinoActionButton(
      style: CupertinoActionStyle.prominent,
      label: context.l10n.importSource,
      onPressed: open,
    ),
  );
}

/// 导入源：粘贴 JSON / 剪贴板 / 选择文件 → 预览（名称、类型、版本、访问的主机）→ 安装。
/// iOS 用 [importSourceMenu]。
///
/// 安装成功时以 [InstalledSource] 关闭，取消时返回 null。
Future<InstalledSource?> showImportSourceDialog(
  BuildContext context, {
  String? droppedPath,
}) => showAppDialog<InstalledSource>(
  context: context,
  barrierDismissible: false,
  sheet: true,
  builder: (_) => ImportSourceDialog(droppedPath: droppedPath),
);

class ImportSourceDialog extends ConsumerStatefulWidget {
  const ImportSourceDialog({super.key, this.droppedPath, this.preview});
  final String? droppedPath;

  /// 已经读到的内容；给出时直接进入核对，没有上一步。
  final ImportPreview? preview;

  @override
  ConsumerState<ImportSourceDialog> createState() => _ImportSourceDialogState();
}

class _ImportSourceDialogState extends ConsumerState<ImportSourceDialog> {
  final _text = TextEditingController();
  List<String>? _errors;
  late ImportPreview? _preview = widget.preview;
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
      if (mounted) {
        setState(
          () => _errors = [
            for (final message in e.messages) context.l10n.text(message),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errors = [errorText(e, context.l10n)]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _parseText() => _run(() async {
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _errors = [context.l10n.pasteManifestFirst]);
      return;
    }
    final preview = await _registry.prepareImport(text);
    if (mounted) _showPreview(preview, context.l10n.fromPasted);
  });

  void _showPreview(ImportPreview preview, String origin) => setState(() {
    _preview = preview;
    _origin = origin;
  });

  void _pasteClipboard() => _run(() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _errors = [context.l10n.clipboardEmpty]);
      return;
    }
    _text.text = text;
    final preview = await _registry.prepareImport(text);
    if (mounted) _showPreview(preview, context.l10n.fromClipboard);
  });

  @override
  void initState() {
    super.initState();
    if (widget.droppedPath case final path?) _pickFile(File(path));
  }

  void _pickFile([File? dropped]) => _run(() async {
    final file = dropped == null
        ? await ref.read(manifestFilePickerProvider).pick()
        : await PlatformManifestFilePicker.readDropped(
            dropped,
            // 拖入文件时从 initState 调用，这时还不能用 context 取文字。
            ref.read(l10nProvider),
          );
    if (file == null) return;
    final preview = await _registry.prepareImportBytes(
      file.bytes,
      origin: SourceOrigin.local(file.name),
    );
    if (mounted) _showPreview(preview, context.l10n.fromFile(file.name));
  });

  void _install() => _run(() async {
    final preview = _preview!;
    if (!await confirmNewSourcePermissions(context, preview) || !mounted) {
      return;
    }
    final installed = await _registry.install(preview);
    if (mounted) Navigator.of(context).pop(installed);
  });

  String _installLabel(ImportPreview p) => switch (p.action) {
    ImportAction.install => context.l10n.install,
    ImportAction.upgrade => context.l10n.update,
    ImportAction.reinstall => context.l10n.overwrite,
  };

  /// iOS 总是从菜单读到内容后才打开，只有核对这一步。
  Widget _native(BuildContext context, ImportPreview preview) => NativeSheet(
    title: _previewTitle(preview),
    cancelEnabled: !_busy,
    dismissible: false,
    busy: _busy,
    action: (label: _installLabel(preview), onPressed: _install),
    children: [
      if (_errors case final errors?) nativeErrors(context, errors),
      ...nativeSourcePreview(context, preview),
      BloomNativeSection(
        key: 'note',
        children: [
          BloomNativeText(
            context.l10n.importTrustNoteSheet,
            style: BloomNativeTextStyle.footnote,
            secondary: true,
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    if (preview != null && ref.watch(nativeShellProvider)) {
      return _native(context, preview);
    }
    final style = AppPlatformStyle.of(context);
    final material = style == AppPlatformStyle.material;
    final cupertino = style == AppPlatformStyle.cupertino;
    return AppDialog<InstalledSource>(
      sheet: true,
      subtitle: Text(preview == null ? context.l10n.importIntro : _origin),
      title: Text(
        preview == null ? context.l10n.importSource : _previewTitle(preview),
      ),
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
            if (cupertino) ...[
              const SizedBox(height: 12),
              Text(
                context.l10n.importTrustNoteSheet,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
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
            label: context.l10n.cancel,
          ),
          AppDialogAction<InstalledSource>.stayOpen(
            isDefault: true,
            onPressed: _busy ? null : _parseText,
            label: context.l10n.next,
          ),
        ] else ...[
          if (material || cupertino)
            AppDialogAction<InstalledSource>(
              onPressed: _busy ? null : () => null,
              label: context.l10n.cancel,
            )
          else
            AppDialogAction<InstalledSource>.stayOpen(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _preview = null;
                      _errors = null;
                    }),
              label: context.l10n.back,
            ),
          AppDialogAction<InstalledSource>.stayOpen(
            isDefault: true,
            onPressed: _busy ? null : _install,
            label: _installLabel(preview),
          ),
        ],
      ],
    );
  }

  String _previewTitle(ImportPreview p) => switch (p.action) {
    ImportAction.install => context.l10n.installSource,
    ImportAction.upgrade => context.l10n.updateSource,
    ImportAction.reinstall => context.l10n.overwriteSource,
  };

  List<Widget> _inputStep() => [
    AppTextField(
      controller: _text,
      enabled: !_busy,
      minLines: 8,
      maxLines: 14,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
      hintText: context.l10n.pasteManifestHere,
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: _busy ? null : _pasteClipboard,
          icon: const Icon(Icons.content_paste),
          child: Text(context.l10n.pasteFromClipboard),
        ),
        AppButton(
          variant: AppButtonVariant.text,
          onPressed: _busy ? null : _pickFile,
          icon: const Icon(Icons.file_open_outlined),
          child: Text(context.l10n.chooseFile),
        ),
      ],
    ),
    const SizedBox(height: 4),
    Text(
      context.l10n.importTrustNote,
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
      _InfoRow(context.l10n.type, m.type.label(context.l10n)),
      _InfoRow(context.l10n.version, version),
      _InfoRow(context.l10n.engine, m.engine.label(context.l10n)),
      _InfoRow('ID', m.id),
      if (m.author case final a?) _InfoRow(context.l10n.author, a),
      if (m.lang case final l?) _InfoRow(context.l10n.language, l),
      const SizedBox(height: 12),
      Text(context.l10n.hostsToAccess, style: theme.textTheme.titleSmall),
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
                  p.newHosts.contains(host) ? context.l10n.newItem(host) : host,
                ),
              ),
            ],
          ),
        ),
      ...loginStorageKeyPreview(context, p),
      if (p.warnings.isNotEmpty) ...[
        const SizedBox(height: 12),
        SourceMessageBox(
          messages: [for (final w in p.warnings) context.l10n.text(w)],
          error: false,
        ),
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
