import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/navigation.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import '../library/tag_picker_sheet.dart';
import 'bookmarks_view.dart';

class BookmarkDetailPage extends ConsumerWidget {
  const BookmarkDetailPage({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bookmarkProvider(id));
    final tagsAsync = ref.watch(bookmarkItemTagsProvider(id));
    final canEdit = ref.watch(sessionProvider).canEdit;
    final bookmark = async.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('书签详情'),
        actions: [
          if (bookmark != null)
            IconButton(
              tooltip: '分享',
              onPressed: () => shareLink(
                context,
                bookmark.url.isNotEmpty ? bookmark.url : bookmark.title,
                subject: bookmark.title,
              ),
              icon: const Icon(Icons.share_outlined),
            ),
          if (bookmark != null && canEdit)
            IconButton(
              tooltip: '编辑',
              onPressed: () => context.push(Routes.bookmarkEdit(id)),
              icon: const Icon(Icons.edit_outlined),
            ),
          if (bookmark != null && canEdit)
            IconButton(
              tooltip: '删除',
              onPressed: () => _delete(context, ref, bookmark),
              icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      body: AsyncBody(
        value: async,
        onRetry: () => ref.invalidate(bookmarkProvider(id)),
        loading: const SkeletonList(count: 4, leading: true),
        builder: (item) => _DetailBody(
          item: item,
          tags: tagsAsync.valueOrNull ?? const [],
          tagsLoading: tagsAsync.isLoading && !tagsAsync.hasValue,
          canEdit: canEdit,
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Bookmark item) async {
    final ok = await confirm(
      context,
      title: '删除书签',
      message: '确定删除「${item.title}」吗？删除后无法恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !context.mounted) return;
    final done = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).bookmark.remove(id);
        return true;
      },
      success: '已删除书签',
    );
    if (done == true) {
      bumpRevision(ref, const [ContentKind.bookmarks]);
      if (context.mounted) Navigator.of(context).pop();
    }
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.item,
    required this.tags,
    required this.tagsLoading,
    required this.canEdit,
  });

  final Bookmark item;
  final List<TagItem> tags;
  final bool tagsLoading;
  final bool canEdit;

  bool get _isInAppRef => item.type != 'url' && item.refId != null && item.refId!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = hostOf(item.url);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        Gaps.page,
        Gaps.sm,
        Gaps.page,
        MediaQuery.paddingOf(context).bottom + Gaps.xxl,
      ),
      children: [
        // 头部信息卡片
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BookmarkLeadingIcon(bookmark: item, size: 56),
                    Gaps.h16,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          Gaps.v4,
                          Text(
                            [
                              if (host != null && host.isNotEmpty) host else typeLabel(item.type),
                              formatDateTime(item.createdAt),
                            ].join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (item.url.isNotEmpty) ...[
                  Gaps.v12,
                  Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: Radii.mdAll,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => copyText(context, item.url),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
                        child: Row(
                          children: [
                            Icon(Icons.link_rounded, size: 16, color: scheme.onSurfaceVariant),
                            Gaps.h8,
                            Expanded(
                              child: Text(
                                item.url,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
                              ),
                            ),
                            Gaps.h8,
                            Icon(Icons.copy_rounded, size: 16, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                Gaps.v16,
                Row(
                  children: [
                    Expanded(
                      child: _isInAppRef
                          ? FilledButton.icon(
                              onPressed: () => openBookmarkTarget(context, item),
                              icon: Icon(typeIcon(item.type, filled: true)),
                              label: const Text('打开原内容'),
                            )
                          : FilledButton.icon(
                              onPressed: item.url.isEmpty ? null : () => openExternal(context, item.url),
                              icon: const Icon(Icons.open_in_browser_rounded),
                              label: const Text('打开链接'),
                            ),
                    ),
                    if (item.url.isNotEmpty) ...[
                      Gaps.h8,
                      IconButton.filledTonal(
                        tooltip: '复制链接',
                        onPressed: () => copyText(context, item.url),
                        icon: const Icon(Icons.copy_rounded),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),

        // 图片书签缩略预览
        if (item.type == 'image' && item.url.isNotEmpty) ...[
          Gaps.v12,
          Card(
            child: InkWell(
              onTap: () => openBookmarkTarget(context, item),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: CachedNetworkImage(
                  imageUrl: thumbnailUrl(resolveMediaUrl(item.url), width: 1080),
                  fit: BoxFit.cover,
                  placeholder: (_, _) => ColoredBox(
                    color: scheme.surfaceContainerHigh,
                    child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                  errorWidget: (_, _, _) => ColoredBox(
                    color: scheme.surfaceContainerHigh,
                    child: Icon(Icons.broken_image_outlined, color: scheme.outline, size: 40),
                  ),
                ),
              ),
            ),
          ),
        ],

        // 描述 / 摘要
        if (item.description.trim().isNotEmpty) ...[
          const SectionHeader(
            title: '摘要',
            icon: Icons.notes_rounded,
            padding: EdgeInsets.fromLTRB(Gaps.xs, Gaps.lg, Gaps.xs, Gaps.sm),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Gaps.lg),
              child: SelectableText(
                item.description.trim(),
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
              ),
            ),
          ),
        ],

        // 标签
        SectionHeader(
          title: '标签',
          icon: Icons.label_outline_rounded,
          padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.lg, 0, Gaps.sm),
          action: canEdit
              ? TextButton.icon(
                  onPressed: () => showItemTagSheet(
                    context,
                    kind: 'bookmarks',
                    itemId: item.id,
                    title: '编辑书签标签',
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('编辑'),
                )
              : null,
        ),
        if (tagsLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Gaps.xs),
            child: SizedBox(height: 28, child: SkeletonBox(width: 120, height: 28)),
          )
        else if (tags.isEmpty)
          Text(
            canEdit ? '暂未添加标签，点击右上角「编辑」进行整理' : '暂无标签',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          )
        else
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [
              for (final tag in tags) TagPill(label: tag.name),
            ],
          ),

        // 可折叠「网页正文」
        if (item.content != null && item.content!.trim().isNotEmpty) ...[
          Gaps.v16,
          _CollapsibleContentCard(
            content: item.content!.trim(),
            initiallyExpanded: item.description.trim().isEmpty,
          ),
        ],
      ],
    );
  }
}

class _CollapsibleContentCard extends StatefulWidget {
  const _CollapsibleContentCard({required this.content, required this.initiallyExpanded});

  final String content;
  final bool initiallyExpanded;

  @override
  State<_CollapsibleContentCard> createState() => _CollapsibleContentCardState();
}

class _CollapsibleContentCardState extends State<_CollapsibleContentCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _expanded,
          onExpansionChanged: (value) => setState(() => _expanded = value),
          leading: Icon(Icons.article_outlined, color: scheme.primary),
          title: const Text('网页正文'),
          subtitle: Text(
            _expanded ? '点击收起' : '点击展开阅读（约 ${widget.content.length} 字）',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.lg),
          children: [
            const Divider(height: 1),
            Gaps.v12,
            MarkdownView(data: widget.content),
          ],
        ),
      ),
    );
  }
}
