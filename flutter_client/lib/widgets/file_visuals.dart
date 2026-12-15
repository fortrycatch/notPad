import 'package:flutter/material.dart';

import '../core/design.dart';

/// 文件类型分类。
enum FileKind { image, video, audio, pdf, doc, sheet, slide, archive, code, text, apk, other }

FileKind fileKindOf(String name, [String mime = '']) {
  final ext = fileExtOf(name)?.toLowerCase() ?? '';
  final m = mime.toLowerCase();
  if (m.startsWith('image/') || const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'svg', 'avif'].contains(ext)) {
    return FileKind.image;
  }
  if (m.startsWith('video/') || const ['mp4', 'mov', 'mkv', 'avi', 'webm', 'm4v'].contains(ext)) return FileKind.video;
  if (m.startsWith('audio/') || const ['mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a'].contains(ext)) return FileKind.audio;
  if (m.contains('pdf') || ext == 'pdf') return FileKind.pdf;
  if (const ['doc', 'docx', 'odt', 'rtf', 'pages'].contains(ext) || m.contains('word')) return FileKind.doc;
  if (const ['xls', 'xlsx', 'csv', 'ods', 'numbers'].contains(ext) || m.contains('sheet') || m.contains('excel')) {
    return FileKind.sheet;
  }
  if (const ['ppt', 'pptx', 'key', 'odp'].contains(ext) || m.contains('presentation')) return FileKind.slide;
  if (const ['zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz'].contains(ext) || m.contains('zip') || m.contains('compressed')) {
    return FileKind.archive;
  }
  if (ext == 'apk') return FileKind.apk;
  if (const ['js', 'ts', 'dart', 'py', 'java', 'kt', 'c', 'cpp', 'h', 'go', 'rs', 'json', 'yaml', 'yml', 'xml', 'html', 'css', 'sh', 'vue', 'sql']
      .contains(ext)) {
    return FileKind.code;
  }
  if (m.startsWith('text/') || const ['txt', 'md', 'log', 'ini', 'conf'].contains(ext)) return FileKind.text;
  return FileKind.other;
}

String? fileExtOf(String name) {
  final index = name.lastIndexOf('.');
  if (index < 0 || index == name.length - 1) return null;
  final ext = name.substring(index + 1);
  if (ext.length > 6) return null;
  return ext;
}

IconData fileKindIcon(FileKind kind) => switch (kind) {
      FileKind.image => Icons.image_rounded,
      FileKind.video => Icons.movie_rounded,
      FileKind.audio => Icons.music_note_rounded,
      FileKind.pdf => Icons.picture_as_pdf_rounded,
      FileKind.doc => Icons.article_rounded,
      FileKind.sheet => Icons.table_chart_rounded,
      FileKind.slide => Icons.slideshow_rounded,
      FileKind.archive => Icons.folder_zip_rounded,
      FileKind.code => Icons.code_rounded,
      FileKind.text => Icons.notes_rounded,
      FileKind.apk => Icons.android_rounded,
      FileKind.other => Icons.insert_drive_file_rounded,
    };

Color fileKindColor(FileKind kind, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final color = switch (kind) {
    FileKind.image => const Color(0xFF00897B),
    FileKind.video => const Color(0xFF8E24AA),
    FileKind.audio => const Color(0xFFD81B60),
    FileKind.pdf => const Color(0xFFE53935),
    FileKind.doc => const Color(0xFF1E88E5),
    FileKind.sheet => const Color(0xFF43A047),
    FileKind.slide => const Color(0xFFF4511E),
    FileKind.archive => const Color(0xFF6D4C41),
    FileKind.code => const Color(0xFF3949AB),
    FileKind.text => const Color(0xFF546E7A),
    FileKind.apk => const Color(0xFF7CB342),
    FileKind.other => const Color(0xFF757575),
  };
  return dark ? Color.lerp(color, Colors.white, 0.25)! : color;
}

/// 文件类型方块图标（网盘、搜索结果、动态流通用）。
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({super.key, required this.name, this.mime = '', this.size = 44});

  final String name;
  final String mime;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kind = fileKindOf(name, mime);
    final color = fileKindColor(kind, Theme.of(context).brightness);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(fileKindIcon(kind), color: color, size: size * 0.52),
    );
  }
}

/// 文件夹图标。
class FolderIcon extends StatelessWidget {
  const FolderIcon({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(Icons.folder_rounded, color: scheme.onPrimaryContainer, size: size * 0.54),
    );
  }
}

/// 链接 / 书签的站点首字母徽标。
class SiteBadge extends StatelessWidget {
  const SiteBadge({super.key, required this.host, this.size = 44});

  final String host;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final letter = host.isEmpty ? '#' : host.characters.first.toUpperCase();
    final hue = (host.codeUnits.fold<int>(0, (a, b) => a + b) * 37) % 360;
    final color = HSLColor.fromAHSL(
      1,
      hue.toDouble(),
      0.55,
      Theme.of(context).brightness == Brightness.dark ? 0.7 : 0.42,
    ).toColor();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.lerp(color, scheme.surface, 0.82),
        borderRadius: Radii.mdAll,
      ),
      child: Text(
        letter,
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.42),
      ),
    );
  }
}
