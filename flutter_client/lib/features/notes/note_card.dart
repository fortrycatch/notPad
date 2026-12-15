import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../widgets/widgets.dart';
import 'notes_providers.dart';

/// 笔记卡片：支持单列列表与双列瀑布流两种布局，闪念采用紧凑强调样式。
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.note,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
  });

  final NoteListItem note;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final isMurmur = isMurmurContent(note.content);
    return PressableScale(
      scale: 0.98,
      child: isMurmur
          ? _MurmurCard(note: note, compact: compact, onTap: onTap, onLongPress: onLongPress)
          : _RegularNoteCard(note: note, compact: compact, onTap: onTap, onLongPress: onLongPress),
    );
  }
}

class _MurmurCard extends StatelessWidget {
  const _MurmurCard({
    required this.note,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
  });

  final NoteListItem note;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = typeColor(scheme, 'murmur');
    final title = note.title.trim().isEmpty ? '未命名闪念' : note.title.trim();
    final time = formatRelativeTime(note.updatedAt);

    return Card(
      color: scheme.tertiaryContainer.withValues(alpha: isDark ? 0.28 : 0.42),
      shape: RoundedRectangleBorder(
        borderRadius: Radii.lgAll,
        side: BorderSide(color: accent.withValues(alpha: 0.22)),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.all(compact ? Gaps.md : 14),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.bolt_rounded, size: 16, color: accent),
                        Gaps.h4,
                        Text(
                          '闪念',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          time,
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    Gaps.v8,
                    Text(
                      title,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 1.45,
                      ),
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: Radii.smAll,
                      ),
                      child: Icon(Icons.bolt_rounded, size: 18, color: accent),
                    ),
                    Gaps.h12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                          Gaps.v4,
                          Text(
                            '闪念 · $time',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _RegularNoteCard extends StatelessWidget {
  const _RegularNoteCard({
    required this.note,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
  });

  final NoteListItem note;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  String? _coverUrl() {
    final first = firstImageOf(note.content);
    if (first == null || first.isEmpty) return null;
    final full = resolveMediaUrl(first);
    if (isVideoUrl(full)) return null;
    return thumbnailUrl(full, width: compact ? 420 : 280);
  }

  String _snippet(String titleText, bool derivedFromBody) {
    final raw = plainTextOf(note.content);
    if (raw.isEmpty) return '';
    if (!derivedFromBody) return raw;
    if (raw == titleText) return '';
    if (raw.startsWith(titleText)) {
      return raw.substring(titleText.length).trimLeft();
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleInfo = noteDisplayTitleInfo(note.title, note.content);
    final derivedFromBody = note.title.trim().isEmpty && !titleInfo.isFallback;
    final snippet = _snippet(titleInfo.text, derivedFromBody);
    final cover = _coverUrl();
    final time = formatRelativeTime(note.updatedAt);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: Radii.lgAll,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: compact
            ? _buildGridBody(theme, scheme, titleInfo, snippet, cover, time)
            : _buildListBody(theme, scheme, titleInfo, snippet, cover, time),
      ),
    );
  }

  Widget _buildListBody(
    ThemeData theme,
    ColorScheme scheme,
    ({String text, bool isFallback}) titleInfo,
    String snippet,
    String? cover,
    String time,
  ) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleInfo.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: titleInfo.isFallback ? scheme.onSurfaceVariant : scheme.onSurface,
                  ),
                ),
                if (snippet.isNotEmpty) ...[
                  Gaps.v4,
                  Text(
                    snippet,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
                Gaps.v8,
                Text(
                  time,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
                ),
              ],
            ),
          ),
          if (cover != null) ...[
            Gaps.h12,
            ClipRRect(
              borderRadius: Radii.mdAll,
              child: _ThumbImage(url: cover, width: 76, height: 76),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGridBody(
    ThemeData theme,
    ColorScheme scheme,
    ({String text, bool isFallback}) titleInfo,
    String snippet,
    String? cover,
    String time,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cover != null)
          _ThumbImage(url: cover, width: double.infinity, height: 112),
        Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titleInfo.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: titleInfo.isFallback ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
              if (snippet.isNotEmpty) ...[
                Gaps.v4,
                Text(
                  snippet,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
              Gaps.v8,
              Text(
                time,
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ThumbImage extends StatelessWidget {
  const _ThumbImage({required this.url, required this.width, required this.height});

  final String url;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      placeholder: (_, _) => Container(
        width: width,
        height: height,
        color: scheme.surfaceContainerHigh,
      ),
      errorWidget: (_, _, _) => Container(
        width: width,
        height: height,
        color: scheme.surfaceContainerHigh,
        alignment: Alignment.center,
        child: Icon(Icons.broken_image_outlined, size: 20, color: scheme.outline),
      ),
    );
  }
}

/// 自实现双列错落瀑布流（按内容估算高度贪心分列，加载更多时已有条目不跳列）。
class NotesMasonryGrid extends StatelessWidget {
  const NotesMasonryGrid({
    super.key,
    required this.notes,
    required this.onTap,
    required this.onLongPress,
  });

  final List<NoteListItem> notes;
  final ValueChanged<NoteListItem> onTap;
  final ValueChanged<NoteListItem> onLongPress;

  static double _estimateHeight(NoteListItem note) {
    if (isMurmurContent(note.content)) {
      final lines = (note.title.trim().characters.length / 13).ceil().clamp(1, 5);
      return 48 + lines * 20.0;
    }
    final hasImage = firstImageOf(note.content) != null;
    final titleLen = noteDisplayTitle(note.title, note.content).characters.length;
    final titleLines = (titleLen / 12).ceil().clamp(1, 2);
    final summaryLen = plainTextOf(note.content).characters.length;
    final summaryLines = summaryLen == 0 ? 0 : (summaryLen / 15).ceil().clamp(1, 4);
    return (hasImage ? 112.0 : 0.0) + 46.0 + titleLines * 20.0 + summaryLines * 18.0;
  }

  @override
  Widget build(BuildContext context) {
    final left = <Widget>[];
    final right = <Widget>[];
    var leftH = 0.0;
    var rightH = 0.0;

    for (var i = 0; i < notes.length; i++) {
      final note = notes[i];
      final card = Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: FadeSlideIn(
          key: ValueKey('grid-${note.id}'),
          index: i,
          child: NoteCard(
            note: note,
            compact: true,
            onTap: () => onTap(note),
            onLongPress: () => onLongPress(note),
          ),
        ),
      );
      final h = _estimateHeight(note);
      if (leftH <= rightH) {
        left.add(card);
        leftH += h;
      } else {
        right.add(card);
        rightH += h;
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(children: left)),
        const SizedBox(width: 10),
        Expanded(child: Column(children: right)),
      ],
    );
  }
}

/// 笔记列表骨架屏（匹配当前单列 / 瀑布流视图）。
class NotesSkeleton extends StatelessWidget {
  const NotesSkeleton({super.key, required this.grid});

  final bool grid;

  @override
  Widget build(BuildContext context) {
    if (!grid) {
      return const SkeletonList(
        count: 6,
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.lg),
      );
    }
    final border = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget box(double height) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(Gaps.md),
        decoration: BoxDecoration(
          borderRadius: Radii.lgAll,
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonBox(width: 96, height: 15),
            Gaps.v12,
            SkeletonBox(height: height),
            Gaps.v8,
            const SkeletonBox(width: 64, height: 10),
          ],
        ),
      );
    }

    return Shimmer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Column(children: [box(84), box(44), box(68)])),
            const SizedBox(width: 10),
            Expanded(child: Column(children: [box(52), box(96), box(48)])),
          ],
        ),
      ),
    );
  }
}
