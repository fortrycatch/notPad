import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';

/// 全局搜索结果分组列表：笔记、待办、书签、文件、图片。
class SearchResultList extends StatelessWidget {
  const SearchResultList({
    super.key,
    required this.query,
    required this.result,
    required this.onBeforeNavigate,
  });

  final String query;
  final GlobalSearchResult result;
  final VoidCallback onBeforeNavigate;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom + Gaps.xl;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(top: Gaps.xs, bottom: bottomPad),
      children: [
        if (result.notes.isNotEmpty) ...[
          SectionHeader(
            icon: typeIcon('note'),
            title: '笔记 (${result.notes.length})',
          ),
          _ResultGroupCard(
            children: [
              for (final note in result.notes)
                _NoteResultTile(
                  note: note,
                  query: query,
                  onTap: () {
                    onBeforeNavigate();
                    context.push(Routes.note(note.id));
                  },
                ),
            ],
          ),
        ],
        if (result.todos.isNotEmpty) ...[
          SectionHeader(
            icon: typeIcon('todo'),
            title: '待办 (${result.todos.length})',
          ),
          _ResultGroupCard(
            children: [
              for (final todo in result.todos)
                _TodoResultTile(
                  todo: todo,
                  query: query,
                  onTap: () {
                    onBeforeNavigate();
                    context.go(Routes.todoList(todo.listId));
                  },
                ),
            ],
          ),
        ],
        if (result.bookmarks.isNotEmpty) ...[
          SectionHeader(
            icon: typeIcon('bookmark'),
            title: '书签 (${result.bookmarks.length})',
          ),
          _ResultGroupCard(
            children: [
              for (final bm in result.bookmarks)
                _BookmarkResultTile(
                  bookmark: bm,
                  query: query,
                  onTap: () {
                    onBeforeNavigate();
                    context.push(Routes.bookmark(bm.id));
                  },
                ),
            ],
          ),
        ],
        if (result.files.isNotEmpty) ...[
          SectionHeader(
            icon: typeIcon('file'),
            title: '文件 (${result.files.length})',
          ),
          _ResultGroupCard(
            children: [
              for (final file in result.files)
                _FileResultTile(
                  file: file,
                  query: query,
                  onTap: () {
                    onBeforeNavigate();
                    context.push(Routes.driveFile(file.id));
                  },
                ),
            ],
          ),
        ],
        if (result.images.isNotEmpty) ...[
          SectionHeader(
            icon: typeIcon('image'),
            title: '图片 (${result.images.length})',
          ),
          _ImageResultStrip(
            images: result.images,
            onTap: (index) {
              onBeforeNavigate();
              final img = result.images[index];
              context.push(
                Routes.image(img.id),
                extra: ImageViewerArgs(
                  images: result.images,
                  initialIndex: index,
                  heroPrefix: 'search',
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _ResultGroupCard extends StatelessWidget {
  const _ResultGroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: Gaps.lg, endIndent: Gaps.lg),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _NoteResultTile extends StatelessWidget {
  const _NoteResultTile({
    required this.note,
    required this.query,
    required this.onTap,
  });

  final SearchNote note;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = note.title.trim().isEmpty ? '未命名笔记' : note.title.trim();
    final summary = plainTextOf(note.summary);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (note.isMurmur) ...[
                  Icon(Icons.bolt_rounded, size: 16, color: typeColor(scheme, 'murmur')),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: HighlightText(
                    text: title,
                    query: query,
                    maxLines: 1,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Gaps.h8,
                Text(
                  formatRelativeTime(note.updatedAt),
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            if (summary.isNotEmpty) ...[
              Gaps.v4,
              HighlightText(
                text: summary,
                query: query,
                maxLines: 2,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TodoResultTile extends StatelessWidget {
  const _TodoResultTile({
    required this.todo,
    required this.query,
    required this.onTap,
  });

  final SearchTodo todo;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final listColor = parseHexColor(todo.listColor) ?? scheme.primary;
    final desc = todo.description.trim();

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Row(
          children: [
            ColorDot(color: listColor, size: 10),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HighlightText(
                    text: todo.title,
                    query: query,
                    maxLines: 2,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      decoration: todo.done ? TextDecoration.lineThrough : null,
                      color: todo.done ? scheme.onSurfaceVariant : scheme.onSurface,
                    ),
                  ),
                  Gaps.v4,
                  Text(
                    desc.isEmpty ? todo.listName : '${todo.listName} · $desc',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (todo.done) ...[
              Gaps.h8,
              Icon(Icons.check_circle_rounded, size: 18, color: scheme.outline),
            ],
          ],
        ),
      ),
    );
  }
}

class _BookmarkResultTile extends StatelessWidget {
  const _BookmarkResultTile({
    required this.bookmark,
    required this.query,
    required this.onTap,
  });

  final Bookmark bookmark;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = hostOf(bookmark.url);
    final badgeSeed = host ?? typeLabel(bookmark.type);
    final title = bookmark.title.trim().isEmpty ? (host ?? '未命名书签') : bookmark.title.trim();
    final desc = plainTextOf(bookmark.description);
    final subtitle = [
      if (host != null && host.isNotEmpty) host,
      if (desc.isNotEmpty) desc,
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Row(
          children: [
            SiteBadge(host: badgeSeed, size: 40),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HighlightText(
                    text: title,
                    query: query,
                    maxLines: 1,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    Gaps.v4,
                    HighlightText(
                      text: subtitle,
                      query: query,
                      maxLines: 2,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FileResultTile extends StatelessWidget {
  const _FileResultTile({
    required this.file,
    required this.query,
    required this.onTap,
  });

  final DriveFile file;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final folder = (file.folderName?.trim().isNotEmpty ?? false) ? file.folderName!.trim() : '根目录';
    final meta = file.size > 0 ? '$folder · ${formatBytes(file.size)}' : folder;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Row(
          children: [
            FileTypeIcon(name: file.name, mime: file.mimeType, size: 40),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HighlightText(
                    text: file.name,
                    query: query,
                    maxLines: 1,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Gaps.v4,
                  Row(
                    children: [
                      Icon(Icons.folder_outlined, size: 14, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageResultStrip extends StatelessWidget {
  const _ImageResultStrip({required this.images, required this.onTap});

  final List<BedImage> images;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
        itemCount: images.length,
        separatorBuilder: (_, _) => Gaps.h12,
        itemBuilder: (context, index) {
          final img = images[index];
          final displayName = img.name.split('/').last;
          return SizedBox(
            width: 104,
            child: InkWell(
              onTap: () => onTap(index),
              borderRadius: Radii.mdAll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: Radii.mdAll,
                    child: SizedBox(
                      width: 104,
                      height: 104,
                      child: Hero(
                        tag: 'search-${img.id}',
                        child: CachedNetworkImage(
                          imageUrl: thumbnailUrl(img.displayUrl, width: 320),
                          fit: BoxFit.cover,
                          placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                          errorWidget: (_, _, _) => ColoredBox(
                            color: scheme.surfaceContainerHighest,
                            child: Icon(Icons.broken_image_outlined, color: scheme.outline),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Gaps.v4,
                  Text(
                    displayName.isEmpty ? '未命名图片' : displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 关键词高亮文本：使用 primary 色加粗显示匹配片段。
class HighlightText extends StatelessWidget {
  const HighlightText({
    super.key,
    required this.text,
    required this.query,
    this.style,
    this.maxLines,
  });

  final String text;
  final String query;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final trimmed = query.trim();
    if (trimmed.isEmpty || text.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
    }

    final tokens = trimmed
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (tokens.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
    }

    final pattern = RegExp(tokens.map(RegExp.escape).join('|'), caseSensitive: false);
    final matches = pattern.allMatches(text);
    if (matches.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
    }

    final highlightStyle = baseStyle.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w700,
    );
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(TextSpan(text: text.substring(match.start, match.end), style: highlightStyle));
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
    );
  }
}
