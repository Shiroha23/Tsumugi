import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../l10n/l10n.dart';
import '../../shared/appearance/app_locale.dart';

part 'manifest_file_picker.g.dart';

typedef PickedManifestFile = ({String name, Uint8List bytes});

/// 选择一个清单文件；用户取消时返回 null。测试中可替换。
abstract interface class ManifestFilePicker {
  Future<PickedManifestFile?> pick();
}

class PlatformManifestFilePicker implements ManifestFilePicker {
  const PlatformManifestFilePicker(this.l10n);

  final AppLocalizations Function() l10n;

  /// 清单文件上限，防止误选大文件。
  static const maxBytes = 4 * 1024 * 1024;

  static Future<PickedManifestFile> readDropped(
    File file,
    AppLocalizations l10n,
  ) async {
    if (await file.length() > maxBytes) {
      throw FileSystemException(l10n.manifestTooLarge);
    }
    return (name: file.uri.pathSegments.last, bytes: await file.readAsBytes());
  }

  @override
  Future<PickedManifestFile?> pick() async {
    // Android 上 .json 的 MIME 识别不可靠，不按扩展名过滤。
    final file = Platform.isAndroid
        ? await FilePicker.pickFile(dialogTitle: l10n().chooseManifest)
        : await FilePicker.pickFile(
            dialogTitle: l10n().chooseManifest,
            type: FileType.custom,
            allowedExtensions: const ['json'],
          );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > maxBytes) {
      throw FileSystemException(l10n().manifestTooLarge);
    }
    return (name: file.name, bytes: await file.readAsBytes());
  }
}

@riverpod
ManifestFilePicker manifestFilePicker(Ref ref) {
  // 选完文件时这个 provider 已自动释放，不能到时再用 ref 读。
  final l10n = ref.watch(l10nProvider);
  return PlatformManifestFilePicker(() => l10n);
}
