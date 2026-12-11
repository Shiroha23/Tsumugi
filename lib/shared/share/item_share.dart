import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'share_service.dart';

String? itemShareText({
  required String title,
  required String itemId,
  String? baseUrl,
  String? sourceName,
}) {
  final name = title.trim();
  final url = _detailUrl(itemId, baseUrl);
  if (url != null) return name.isEmpty ? url.toString() : '$name\n$url';
  if (name.isEmpty) return null;
  final source = sourceName?.trim();
  return source == null || source.isEmpty ? name : '$name\n$source';
}

Uri? _detailUrl(String itemId, String? baseUrl) {
  final value = itemId.trim();
  // 反斜杠路径是本地路径；无路径分隔符的相对 ID 可能只是源内标识。
  if (value.contains(r'\')) return null;
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  final Uri? url;
  if (uri.hasScheme) {
    url = uri;
  } else if (uri.hasAuthority || uri.path.contains('/')) {
    url = baseUrl == null ? null : Uri.tryParse(baseUrl)?.resolveUri(uri);
  } else {
    return null;
  }
  if (url == null ||
      (url.scheme != 'http' && url.scheme != 'https') ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty) {
    return null;
  }
  return url;
}

Future<void> shareItemFrom(
  BuildContext context,
  ShareService service,
  String text,
) async {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await service.shareText(
      text,
      sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
    );
  } on PlatformException {
    if (context.mounted) {
      messenger?.showSnackBar(const SnackBar(content: Text('无法打开系统分享')));
    }
  }
}

class ItemShareButton extends ConsumerWidget {
  const ItemShareButton({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: '分享',
    icon: Icon(
      Theme.of(context).platform == TargetPlatform.iOS
          ? Icons.ios_share
          : Icons.share_outlined,
    ),
    onPressed: () =>
        shareItemFrom(context, ref.read(shareServiceProvider), text),
  );
}
