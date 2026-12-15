import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/navigation.dart';
import '../../widgets/widgets.dart';

final _timeOfDayFormat = DateFormat('HH:mm');

String _displayName(TimelineItem item) {
  final raw = item.name.trim();
  if (raw.isEmpty) return '';
  if (item.type == 'image' || item.type == 'file') {
    final last = raw.split('/').last.trim();
    if (last.isNotEmpty) return last;
  }
  return raw;
}

String _bookmarkSubtypeLabel(String? subtype) => switch (subtype) {
      'note' => '笔记书签',
      'image' => '图片书签',
      'file' => '文件书签',
      'url' => '网页书签',
      _ => '书签',
    };

/// 时间线卡片：按内容类型渲染不同视觉样式。
class TimelineCard extends StatelessWidget {
  const TimelineCard({
    super.key,
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final Widget card;
    if (item.isMurmur) {
      card = _MurmurCard(item: item, onTap: onTap, onLongPress: onLongPress);
    } else {
      card = switch (item.type) {
        'note' => _NoteCard(item: item, onTap: onTap, onLongPress: onLongPress),
        'image' => _ImageCard(item: item, onTap: onTap, onLongPress: onLongPress),
        'file' => _FileCard(item: item, onTap: onTap, onLongPress: onLongPress),
        'bookmark' => _BookmarkCard(item: item, onTap: onTap, onLongPress: onLongPress),
        _ => _NoteCard(item: item, onTap: onTap, onLongPress: onLongPress),
      };
    }
    return PressableScale(scale: 0.985, child: card);
  }
}

/// 闪念：紧凑的气泡样式（闪电图标 + 文本 + 时间）。
class _MurmurCard extends StatelessWidget {
  const _MurmurCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = typeColor(scheme, 'murmur');
    final isDark = theme.brightness == Brightness.dark;
    final text = _displayName(item);

    return Material(
      color: accent.withValues(alpha: isDark ? 0.18 : 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: accent.withValues(alpha: isDark ? 0.28 : 0.16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.bolt_rounded, size: 18, color: accent),
              ),
              Gaps.h8,
              Expanded(
                child: Text(
                  text.isEmpty ? '空闪念' : text,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                  ),
                ),
              ),
              Gaps.h12,
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  _timeOfDayFormat.format(item.createdAt.toLocal()),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 笔记：标题 + 2–3 行纯文本摘要 + 右侧可选圆角缩略图。
class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = typeColor(scheme, 'note');
    final title = _displayName(item);
    final summary = plainTextOf(item.summary);
    final thumbUrl = firstImageOf(item.summary);

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(typeIcon('note'), size: 14, color: accent),
                  const SizedBox(width: 5),
                  Text(
                    '笔记',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _timeOfDayFormat.format(item.createdAt.toLocal()),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Gaps.v8,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isEmpty ? '未命名笔记' : title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (summary.isNotEmpty) ...[
                          Gaps.v4,
                          Text(
                            summary,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (thumbUrl != null) ...[
                    Gaps.h12,
                    ClipRRect(
                      borderRadius: Radii.mdAll,
                      child: SizedBox(
                        width: 78,
                        height: 78,
                        child: CachedNetworkImage(
                          imageUrl: thumbnailUrl(thumbUrl, width: 320),
                          fit: BoxFit.cover,
                          placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                          errorWidget: (_, _, _) => ColoredBox(
                            color: scheme.surfaceContainerHighest,
                            child: Icon(Icons.broken_image_outlined, color: scheme.outline),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 图片：16:9 大图圆角卡片 + Hero 转场。
class _ImageCard extends StatelessWidget {
  const _ImageCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = _displayName(item);
    final remark = item.summary.trim();
    final mediaUrl = item.mediaUrl;

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Hero(
                tag: 'timeline-${item.id}',
                child: mediaUrl == null
                    ? ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(Icons.image_outlined, size: 40, color: scheme.outline),
                      )
                    : CachedNetworkImage(
                        imageUrl: thumbnailUrl(mediaUrl, width: 960),
                        fit: BoxFit.cover,
                        placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                        errorWidget: (_, _, _) => ColoredBox(
                          color: scheme.surfaceContainerHighest,
                          child: Icon(Icons.broken_image_outlined, size: 36, color: scheme.outline),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name.isEmpty ? '未命名图片' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (item.size > 0) ...[
                        Gaps.h8,
                        Text(
                          formatBytes(item.size),
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                      Gaps.h8,
                      Text(
                        _timeOfDayFormat.format(item.createdAt.toLocal()),
                        style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  if (remark.isNotEmpty) ...[
                    Gaps.v4,
                    Text(
                      remark,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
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

/// 文件：FileTypeIcon + 名称 + 大小。
class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = _displayName(item);
    final time = _timeOfDayFormat.format(item.createdAt.toLocal());
    final meta = item.size > 0 ? '${formatBytes(item.size)} · $time' : time;

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
          child: Row(
            children: [
              FileTypeIcon(name: name, mime: item.summary, size: 44),
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? '未命名文件' : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Gaps.v4,
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Gaps.h8,
              Icon(Icons.chevron_right_rounded, size: 20, color: scheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}

/// 书签：SiteBadge + 标题 + 域名 + 描述 2 行；图片型书签显示缩略图。
class _BookmarkCard extends StatelessWidget {
  const _BookmarkCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
  });

  final TimelineItem item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = hostOf(item.url) ?? hostOf(item.mediaUrl);
    final title = _displayName(item);
    final description = plainTextOf(item.summary);
    final time = _timeOfDayFormat.format(item.createdAt.toLocal());
    final subtitleLabel = host ?? _bookmarkSubtypeLabel(item.bookmarkSubtype);
    final showThumb = (item.bookmarkSubtype == 'image' || isImageUrl(item.url)) && item.mediaUrl != null;

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SiteBadge(host: host ?? _bookmarkSubtypeLabel(item.bookmarkSubtype), size: 42),
                  Gaps.h12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isEmpty ? (host ?? '未命名书签') : title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Gaps.v4,
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                subtitleLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Gaps.h8,
                            Text(
                              time,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (description.isNotEmpty) ...[
                Gaps.v8,
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
              if (showThumb) ...[
                Gaps.v12,
                ClipRRect(
                  borderRadius: Radii.mdAll,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: CachedNetworkImage(
                      imageUrl: thumbnailUrl(item.mediaUrl!, width: 720),
                      fit: BoxFit.cover,
                      placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                      errorWidget: (_, _, _) => ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(Icons.broken_image_outlined, color: scheme.outline),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 时间线加载骨架（放在 CustomScrollView 的 Sliver 中）。
class TimelineSkeletonSliver extends StatelessWidget {
  const TimelineSkeletonSliver({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    final borderColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.lg),
      sliver: SliverToBoxAdapter(
        child: Shimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: Gaps.sm),
                child: SkeletonBox(width: 56, height: 14),
              ),
              for (var i = 0; i < count; i++) ...[
                if (i > 0) Gaps.v8,
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: Radii.lgAll,
                    border: Border.all(color: borderColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(Gaps.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: i.isEven ? 180 : 140, height: 16),
                        Gaps.v12,
                        const SkeletonBox(height: 12),
                        Gaps.v8,
                        SkeletonBox(width: i.isEven ? 220 : 160, height: 12),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── 长按操作菜单 ────────────────────────────────────────────

/// 时间线条目长按操作：打开、复制、分享、收藏/取消收藏、删除。
Future<void> showTimelineItemActions(
  BuildContext context,
  WidgetRef ref, {
  required TimelineItem item,
  required List<TimelineItem> siblings,
  required String filter,
}) async {
  Haptics.medium();
  final canEdit = ref.read(sessionProvider).canEdit;
  final api = ref.read(apiProvider);
  final container = ProviderScope.containerOf(context);
  final bookmarkable = canEdit && (item.type == 'note' || item.type == 'image' || item.type == 'file');

  BookmarkState? bookmarkState;
  if (bookmarkable) {
    try {
      bookmarkState = await api.bookmark.isBookmarked(type: item.type, refId: item.id);
    } catch (_) {
      bookmarkState = null;
    }
  }
  if (!context.mounted) return;

  final copyPayload = _copyTextFor(item);
  final copyLabel = _copyLabelFor(item);
  final sharePayload = _shareTextFor(item);
  final title = _displayName(item);

  final actions = <SheetAction>[
    SheetAction(
      icon: Icons.open_in_new_rounded,
      label: '打开',
      onTap: () => openTimelineItem(context, item, siblings: siblings),
    ),
    if (copyPayload.isNotEmpty)
      SheetAction(
        icon: Icons.copy_rounded,
        label: copyLabel,
        onTap: () {
          Clipboard.setData(ClipboardData(text: copyPayload));
          Haptics.tap();
          showMessage(context, '已复制');
        },
      ),
    if (sharePayload.isNotEmpty)
      SheetAction(
        icon: Icons.share_outlined,
        label: '分享',
        onTap: () => SharePlus.instance.share(ShareParams(text: sharePayload)),
      ),
    if (bookmarkable)
      SheetAction(
        icon: bookmarkState?.bookmarked == true
            ? Icons.bookmark_remove_outlined
            : Icons.bookmark_add_outlined,
        label: bookmarkState?.bookmarked == true ? '取消收藏' : '收藏到书签',
        onTap: () => _toggleBookmark(
          context,
          container: container,
          api: api,
          item: item,
          currentState: bookmarkState,
        ),
      ),
    if (canEdit)
      SheetAction(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        destructive: true,
        onTap: () => _deleteItem(
          context,
          container: container,
          api: api,
          item: item,
          filter: filter,
        ),
      ),
  ];

  await showActions(
    context,
    actions,
    title: title.isEmpty ? typeLabel(item.isMurmur ? 'murmur' : item.type) : title,
  );
}

String _copyLabelFor(TimelineItem item) => switch (item.type) {
      'note' => '复制文本',
      'image' => '复制图片链接',
      'file' => item.mediaUrl != null ? '复制链接' : '复制文件名',
      'bookmark' => (item.url != null && item.url!.isNotEmpty) ? '复制链接' : '复制标题',
      _ => '复制',
    };

String _copyTextFor(TimelineItem item) {
  switch (item.type) {
    case 'note':
      if (item.isMurmur) return item.name.trim();
      final body = item.summary.trim();
      if (body.isEmpty) return item.name.trim();
      return '${item.name.trim()}\n\n$body';
    case 'image':
      return item.mediaUrl ?? item.url ?? item.name;
    case 'file':
      return item.mediaUrl ?? item.name;
    case 'bookmark':
      if (item.url != null && item.url!.trim().isNotEmpty) {
        return item.bookmarkSubtype == 'image' ? (item.mediaUrl ?? item.url!) : item.url!;
      }
      return item.name;
    default:
      return item.name;
  }
}

String _shareTextFor(TimelineItem item) {
  switch (item.type) {
    case 'note':
      if (item.isMurmur) return item.name.trim();
      final body = plainTextOf(item.summary);
      if (body.isEmpty) return item.name.trim();
      return '${item.name.trim()}\n\n$body';
    case 'image':
      return item.mediaUrl ?? item.name;
    case 'file':
      final url = item.mediaUrl;
      return url == null || url.isEmpty ? _displayName(item) : '${_displayName(item)}\n$url';
    case 'bookmark':
      final url = item.bookmarkSubtype == 'image' ? (item.mediaUrl ?? item.url) : item.url;
      if (url != null && url.trim().isNotEmpty) {
        return item.name.trim().isEmpty ? url : '${item.name.trim()}\n$url';
      }
      return item.name;
    default:
      return item.name;
  }
}

Future<void> _toggleBookmark(
  BuildContext context, {
  required ProviderContainer container,
  required Api api,
  required TimelineItem item,
  required BookmarkState? currentState,
}) async {
  try {
    final state = currentState ?? await api.bookmark.isBookmarked(type: item.type, refId: item.id);
    if (state.bookmarked && state.id != null) {
      await api.bookmark.remove(state.id!);
      Haptics.light();
      bumpRevision(container, const [ContentKind.bookmarks]);
      if (context.mounted) showMessage(context, '已取消收藏');
    } else {
      final rawTitle = _displayName(item);
      final title = (rawTitle.isEmpty ? typeLabel(item.type) : rawTitle).characters.take(255).toString();
      final description = switch (item.type) {
        'note' => plainTextOf(item.summary).characters.take(500).toString(),
        'image' => item.summary.trim(),
        _ => '',
      };
      final url = switch (item.type) {
        'image' => item.url ?? item.mediaUrl,
        'file' => item.url ?? item.mediaUrl,
        _ => null,
      };
      await api.bookmark.add(
        type: item.type,
        title: title,
        description: description,
        url: url,
        refId: item.id,
      );
      Haptics.success();
      bumpRevision(container, const [ContentKind.bookmarks]);
      if (context.mounted) showMessage(context, '已收藏到书签');
    }
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

Future<void> _deleteItem(
  BuildContext context, {
  required ProviderContainer container,
  required Api api,
  required TimelineItem item,
  required String filter,
}) async {
  void safeMutate(List<TimelineItem> Function(List<TimelineItem> items) change) {
    final provider = timelineProvider(filter);
    if (container.exists(provider)) {
      container.read(provider.notifier).mutate(change);
    }
  }

  if (item.type == 'bookmark') {
    final bookmarkId = int.tryParse(item.id);
    if (bookmarkId == null) return;
    final listBefore = container.exists(timelineProvider(filter))
        ? (container.read(timelineProvider(filter)).valueOrNull?.items ?? const <TimelineItem>[])
        : const <TimelineItem>[];
    final originalIndex = listBefore.indexWhere((it) => it.type == item.type && it.id == item.id);

    // 轻量书签：先本地移除，提供撤销机会。
    safeMutate((items) => items.where((it) => !(it.type == item.type && it.id == item.id)).toList());
    Haptics.light();

    final undone = await showUndo(context, '已删除书签');
    if (undone) {
      safeMutate((items) {
        final copy = List<TimelineItem>.of(items);
        final insertAt = originalIndex < 0 ? 0 : originalIndex.clamp(0, copy.length);
        copy.insert(insertAt, item);
        return copy;
      });
      Haptics.tap();
      return;
    }

    try {
      await api.bookmark.remove(bookmarkId);
      bumpRevision(container, const [ContentKind.bookmarks]);
    } catch (error) {
      safeMutate((items) {
        final copy = List<TimelineItem>.of(items);
        final insertAt = originalIndex < 0 ? 0 : originalIndex.clamp(0, copy.length);
        copy.insert(insertAt, item);
        return copy;
      });
      if (context.mounted) showError(context, error);
    }
    return;
  }

  final label = switch (item.type) {
    'note' => item.isMurmur ? '闪念' : '笔记',
    'image' => '图片',
    'file' => '文件',
    _ => '内容',
  };
  final ok = await confirm(
    context,
    title: '删除$label',
    message: '删除后无法恢复，确定要删除吗？',
    confirmLabel: '删除',
    destructive: true,
    icon: Icons.delete_outline_rounded,
  );
  if (!ok) return;

  try {
    switch (item.type) {
      case 'note':
        await api.notepad.deleteNote(item.id);
        safeMutate((items) => items.where((it) => !(it.type == 'note' && it.id == item.id)).toList());
        bumpRevision(container, const [ContentKind.notes]);
      case 'image':
        final id = int.tryParse(item.id);
        if (id == null) return;
        await api.imageBed.delete(id);
        safeMutate((items) => items.where((it) => !(it.type == 'image' && it.id == item.id)).toList());
        bumpRevision(container, const [ContentKind.images]);
      case 'file':
        final id = int.tryParse(item.id);
        if (id == null) return;
        await api.fileDrive.deleteFile(id);
        safeMutate((items) => items.where((it) => !(it.type == 'file' && it.id == item.id)).toList());
        bumpRevision(container, const [ContentKind.files]);
      default:
        return;
    }
    Haptics.light();
    if (context.mounted) showMessage(context, '已删除');
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}
