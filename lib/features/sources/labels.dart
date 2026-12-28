import 'package:material_ui/material_ui.dart';

import '../../sources/model/common.dart';
import '../../l10n/l10n.dart';

extension MediaTypeLabel on MediaType {
  String label(AppLocalizations l10n) => switch (this) {
    MediaType.comic => l10n.comic,
    MediaType.novel => l10n.novel,
    MediaType.video => l10n.video,
    MediaType.music => l10n.music,
  };

  IconData get icon => switch (this) {
    MediaType.comic => Icons.photo_library_outlined,
    MediaType.novel => Icons.menu_book_outlined,
    MediaType.video => Icons.movie_outlined,
    MediaType.music => Icons.music_note_outlined,
  };
}

extension SourceEngineLabel on SourceEngine {
  String label(AppLocalizations l10n) => switch (this) {
    SourceEngine.declarative => l10n.engineDeclarative,
    SourceEngine.script => l10n.engineScript,
  };
}

/// 文案里数量单位的种类：视频为集，小说为章，其余为话。
String unitKind(MediaType? type) => switch (type) {
  MediaType.video => 'episode',
  MediaType.novel => 'chapter',
  _ => 'other',
};
