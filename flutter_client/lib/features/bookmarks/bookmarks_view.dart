import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/navigation.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import '../library/tag_picker_sheet.dart';

const _bookmarkTypes = <(String?, String)>[
  (null, '全部'),
  ('url', '链接'),
  ('note', '笔记'),
  ('image', '图片'),
  ('file', '文件'),
];

/// 资料库「书签」标签页。
class BookmarksView extends ConsumerStatefulWidget {
  const BookmarksView({
    super.key,
    required this.search,
    required this.sort,
    this.nested = true,
  });

  final String search;
  final String sort;
  final bool nested;

  @override
  ConsumerState<BookmarksView> createState() => _BookmarksViewState();
}

class _BookmarksViewState extends ConsumerState<BookmarksView>
    with AutomaticKeepAliveClientMixin {
  String? _type;
  int? _tagId;

  @override
  bool get wantKeepAlive => true;

  BookmarksQuery get _query => BookmarksQuery(
        sort: widget.sort,
        search: widget.search,
        tagId: _tagId,
        type: _type,
      );

  bool get _hasFilter => _type != null || _tagId != null || widget.search.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final query = _query;
    final async = ref.watch(bookmarksProvider(query));
    final tags = ref.watch(bookmarkTagsProvider).valueOrNull ?? const <TagItem>[];
    final canEdit = ref.watch(sessionProvider).canEdit;

    // 当前筛选的标签若已被删除，自动清空。
    if (_tagId != null && tags.isNotEmpty && !tags.any((t) => t.id == _tagId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _tagId = null);
      });
    }

    return NestedRefresh(
      nested: widget.nested,
      onRefresh: () => guardedRefresh(context, () => ref.read(bookmarksProvider(query).notifier).refresh()),
      child: LoadMoreListener(
        onLoadMore: () => ref.read(bookmarksProvider(query).notifier).loadMore(),
        child: CustomScrollView(
          key: const PageStorageKey<String>('library-bookmarks'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.nested)
              SliverOverlapInjector(
                handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: Gaps.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ChipsRow(
                      children: [
                        for (final (value, label) in _bookmarkTypes)
                          ChoiceChip(
                            label: Text(label),
                            selected: _type == value,
                            showCheckmark: false,
                            onSelected: (_) {
                              if (_type == value) return;
                              Haptics.tap();
                              setState(() => _type = value);
                            },
                          ),
                      ],
                    ),
                    if (tags.isNotEmpty || canEdit)
                      ChipsRow(
                        children: [
                          if (tags.isNotEmpty)
                            FilterChip(
                              label: const Text('全部标签'),
                              selected: _tagId == null,
                              showCheckmark: false,
                              onSelected: (_) {
                                if (_tagId == null) return;
                                Haptics.tap();
                                setState(() => _tagId = null);
                              },
                            ),
                          for (final tag in tags)
                            FilterChip(
                              label: Text('# ${tag.name}'),
                              selected: _tagId == tag.id,
                              showCheckmark: false,
                              onSelected: (_) {
                                Haptics.tap();
                                setState(() => _tagId = _tagId == tag.id ? null : tag.id);
                              },
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.tune_rounded, size: 16),
                            label: const Text('标签管理'),
                            onPressed: () => context.push(Routes.tags('bookmarks')),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            ..._buildContentSlivers(context, query, async, canEdit),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context,
    BookmarksQuery query,
    AsyncValue<PagedItems<Bookmark>> async,
    bool canEdit,
  ) {
    if (async.isLoading && !async.hasValue) {
      return const [
        SliverFillState(
          scrollBody: true,
          child: SkeletonList(leading: true),
        ),
      ];
    }
    if (async.hasError && !async.hasValue) {
      return [
        SliverFillState(
          child: ErrorView(
            error: async.error!,
            onRetry: () => ref.read(bookmarksProvider(query).notifier).refresh(),
          ),
        ),
      ];
    }
    final data = async.requireValue;
    if (data.items.isEmpty) {
      return [
        SliverFillState(
          child: EmptyView(
            icon: _hasFilter ? Icons.search_off_rounded : Icons.bookmarks_outlined,
            title: _hasFilter ? '没有符合条件的书签' : '还没有书签',
            message: _hasFilter
                ? '试试切换筛选条件或搜索其他关键词'
                : '收藏常用链接、笔记或文件，随时快速回顾',
            action: _hasFilter
                ? (_type != null || _tagId != null
                    ? FilledButton.tonalIcon(
                        onPressed: () => setState(() {
                          _type = null;
                          _tagId = null;
                        }),
                        icon: const Icon(Icons.filter_alt_off_outlined),
                        label: const Text('清除筛选'),
                      )
                    : null)
                : (canEdit
                    ? FilledButton.icon(
                        onPressed: () => context.push(Routes.bookmarkNew),
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: const Text('收藏第一个链接'),
                      )
                    : null),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0),
        sliver: SliverList.separated(
          itemCount: data.items.length,
          separatorBuilder: (_, _) => Gaps.v8,
          itemBuilder: (context, index) {
            final item = data.items[index];
            return FadeSlideIn(
              key: ValueKey('bookmark-${item.id}'),
              index: index,
              child: _BookmarkCard(
                bookmark: item,
                onTap: () => context.push(Routes.bookmark(item.id)),
                onLongPress: () => _showItemActions(context, query, item, canEdit),
              ),
            );
          },
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: libraryBottomPadding),
          child: LoadMoreFooter(
            loading: data.loadingMore,
            hasMore: data.hasMore,
            error: data.loadMoreError,
            onRetry: () => ref.read(bookmarksProvider(query).notifier).loadMore(),
          ),
        ),
      ),
    ];
  }

  Future<void> _showItemActions(
    BuildContext context,
    BookmarksQuery query,
    Bookmark item,
    bool canEdit,
  ) async {
    Haptics.medium();
    final isExternalUrl = item.type == 'url' || item.refId == null || item.refId!.isEmpty;
    await showActions(
      context,
      [
        if (isExternalUrl && item.url.isNotEmpty)
          SheetAction(
            icon: Icons.open_in_browser_rounded,
            label: '在浏览器打开',
            onTap: () => openExternal(context, item.url),
          )
        else if (!isExternalUrl)
          SheetAction(
            icon: Icons.open_in_new_rounded,
            label: '打开原内容',
            onTap: () => openBookmarkTarget(context, item),
          ),
        if (item.url.isNotEmpty)
          SheetAction(
            icon: Icons.link_rounded,
            label: '复制链接',
            onTap: () => copyText(context, item.url),
          ),
        SheetAction(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: () => shareLink(
            context,
            item.url.isNotEmpty ? item.url : item.title,
            subject: item.title,
          ),
        ),
        if (canEdit) ...[
          SheetAction(
            icon: Icons.edit_outlined,
            label: '编辑',
            onTap: () => context.push(Routes.bookmarkEdit(item.id)),
          ),
          SheetAction(
            icon: Icons.label_outline_rounded,
            label: '标签',
            onTap: () => showItemTagSheet(
              context,
              kind: 'bookmarks',
              itemId: item.id,
              title: '书签标签',
            ),
          ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            destructive: true,
            onTap: () => _deleteWithUndo(query, item),
          ),
        ],
      ],
      title: item.title,
    );
  }

  Future<void> _deleteWithUndo(BookmarksQuery query, Bookmark item) async {
    final api = ref.read(apiProvider);
    final revNotifier = ref.read(revisionProvider(ContentKind.bookmarks).notifier);
    final notifier = ref.read(bookmarksProvider(query).notifier);
    final current = ref.read(bookmarksProvider(query)).valueOrNull?.items;
    final originalIndex = current?.indexWhere((b) => b.id == item.id) ?? -1;

    // 先乐观移除，配合撤销提示。
    notifier.mutate((items) => items.where((b) => b.id != item.id).toList());
    Haptics.light();

    final undone = await showUndo(context, '已删除「${item.title}」');
    if (undone) {
      if (mounted) {
        notifier.mutate((items) {
          if (items.any((b) => b.id == item.id)) return items;
          final next = List<Bookmark>.from(items);
          final insertAt =
              originalIndex < 0 || originalIndex > next.length ? next.length : originalIndex;
          next.insert(insertAt, item);
          return next;
        });
      }
      return;
    }

    try {
      await api.bookmark.remove(item.id);
      revNotifier.state++;
    } catch (error) {
      if (mounted) {
        notifier.mutate((items) {
          if (items.any((b) => b.id == item.id)) return items;
          final next = List<Bookmark>.from(items);
          final insertAt =
              originalIndex < 0 || originalIndex > next.length ? next.length : originalIndex;
          next.insert(insertAt, item);
          return next;
        });
        showError(context, error);
      }
    }
  }
}

class _BookmarkCard extends StatelessWidget {
  const _BookmarkCard({
    required this.bookmark,
    required this.onTap,
    required this.onLongPress,
  });

  final Bookmark bookmark;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = hostOf(bookmark.url);
    final subtitleParts = <String>[
      if (bookmark.type == 'url' && host != null && host.isNotEmpty)
        host
      else
        typeLabel(bookmark.type),
      formatRelativeTime(bookmark.createdAt),
    ];

    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BookmarkLeadingIcon(bookmark: bookmark, size: 44),
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bookmark.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    Gaps.v4,
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (bookmark.description.trim().isNotEmpty) ...[
                      Gaps.v8,
                      Text(
                        bookmark.description.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ],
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

/// 书签图标：外部链接用 SiteBadge，站内资源用 typeIcon 着色方块。
class BookmarkLeadingIcon extends StatelessWidget {
  const BookmarkLeadingIcon({super.key, required this.bookmark, this.size = 44});

  final Bookmark bookmark;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (bookmark.type == 'url') {
      return SiteBadge(host: hostOf(bookmark.url) ?? '', size: size);
    }
    final scheme = Theme.of(context).colorScheme;
    final color = typeColor(scheme, bookmark.type);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.27),
      ),
      child: Icon(typeIcon(bookmark.type, filled: true), color: color, size: size * 0.52),
    );
  }
}
