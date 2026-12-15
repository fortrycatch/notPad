import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../widgets/widgets.dart';

/// 垂直滚动接近底部时触发分页加载。
class _PickerLoadMoreListener extends StatelessWidget {
  const _PickerLoadMoreListener({
    required this.onLoadMore,
    required this.child,
  });

  final VoidCallback onLoadMore;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.metrics.maxScrollExtent > 0 &&
            notification.metrics.extentAfter < 420) {
          onLoadMore();
        }
        return false;
      },
      child: child,
    );
  }
}

Future<void> _guardedRefresh(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

// ─── 笔记选择 ──────────────────────────────────────────────────

class NotesPickerView extends ConsumerWidget {
  const NotesPickerView({
    super.key,
    required this.search,
    required this.onPick,
  });

  final String search;
  final ValueChanged<TodoRef> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = NotesQuery(search: search);
    final async = ref.watch(notesProvider(query));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AsyncBody(
      value: async,
      loading: const SkeletonList(leading: true),
      onRetry: () => ref.invalidate(notesProvider(query)),
      builder: (data) {
        if (data.items.isEmpty) {
          return RefreshIndicator(
            onRefresh: () =>
                _guardedRefresh(context, () => ref.read(notesProvider(query).notifier).refresh()),
            child: ScrollableEmpty(
              child: EmptyView(
                icon: Icons.sticky_note_2_outlined,
                title: search.isEmpty ? '还没有笔记' : '没有找到匹配的笔记',
                message: search.isEmpty ? '创建笔记后可在这里引用' : '试试更换关键词重新搜索',
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () =>
              _guardedRefresh(context, () => ref.read(notesProvider(query).notifier).refresh()),
          child: _PickerLoadMoreListener(
            onLoadMore: () => ref.read(notesProvider(query).notifier).loadMore(),
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xl),
              itemCount: data.items.length + 1,
              separatorBuilder: (_, index) =>
                  index < data.items.length - 1 ? Gaps.v8 : const SizedBox.shrink(),
              itemBuilder: (context, index) {
                if (index == data.items.length) {
                  return LoadMoreFooter(
                    loading: data.loadingMore,
                    hasMore: data.hasMore,
                    error: data.loadMoreError,
                    onRetry: () => ref.read(notesProvider(query).notifier).loadMore(),
                  );
                }

                final note = data.items[index];
                final title = note.title.trim().isEmpty ? '未命名笔记' : note.title.trim();
                final preview = plainTextOf(note.content);
                final isMurmur = preview.isEmpty;
                final kind = isMurmur ? 'murmur' : 'note';
                final color = typeColor(scheme, kind);

                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
                    leading: _LeadingIconBox(
                      icon: typeIcon(kind, filled: true),
                      color: color,
                    ),
                    title: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      preview.isEmpty
                          ? formatRelativeTime(note.updatedAt)
                          : '$preview · ${formatRelativeTime(note.updatedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => onPick(
                      TodoRef(type: 'note', refId: note.id, title: title),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

// ─── 图片选择（3 列网格缩略图） ────────────────────────────────

class ImagesPickerView extends ConsumerWidget {
  const ImagesPickerView({
    super.key,
    required this.search,
    required this.onPick,
  });

  final String search;
  final ValueChanged<TodoRef> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ImagesQuery(search: search);
    final async = ref.watch(imagesProvider(query));
    final scheme = Theme.of(context).colorScheme;

    return AsyncBody(
      value: async,
      loading: const SkeletonGrid(columns: 3, count: 15, spacing: 6),
      onRetry: () => ref.invalidate(imagesProvider(query)),
      builder: (data) {
        if (data.items.isEmpty) {
          return RefreshIndicator(
            onRefresh: () =>
                _guardedRefresh(context, () => ref.read(imagesProvider(query).notifier).refresh()),
            child: ScrollableEmpty(
              child: EmptyView(
                icon: Icons.image_outlined,
                title: search.isEmpty ? '还没有图片' : '没有找到匹配的图片',
                message: search.isEmpty ? '上传图片到图床后可在这里选择' : '试试更换关键词重新搜索',
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () =>
              _guardedRefresh(context, () => ref.read(imagesProvider(query).notifier).refresh()),
          child: _PickerLoadMoreListener(
            onLoadMore: () => ref.read(imagesProvider(query).notifier).loadMore(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, Gaps.xs),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 1,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final image = data.items[index];
                        final title = image.name.trim().isEmpty ? '未命名图片' : image.name.trim();
                        final thumb = thumbnailUrl(image.displayUrl, width: 360);

                        return ClipRRect(
                          borderRadius: Radii.mdAll,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Container(
                                color: scheme.surfaceContainerHigh,
                                child: CachedNetworkImage(
                                  imageUrl: thumb,
                                  fit: BoxFit.cover,
                                  placeholder: (_, _) => ColoredBox(
                                    color: scheme.surfaceContainerHigh,
                                  ),
                                  errorWidget: (_, _, _) => Center(
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      color: scheme.outline,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Colors.transparent, Colors.black54],
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(6, 12, 6, 5),
                                    child: Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () => onPick(
                                      TodoRef(
                                        type: 'image',
                                        refId: '${image.id}',
                                        title: title,
                                        url: image.url.isNotEmpty
                                            ? image.url
                                            : (image.publicUrl ?? ''),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                      childCount: data.items.length,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: LoadMoreFooter(
                    loading: data.loadingMore,
                    hasMore: data.hasMore,
                    error: data.loadMoreError,
                    onRetry: () => ref.read(imagesProvider(query).notifier).loadMore(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ─── 文件选择（支持文件夹浏览与面包屑） ────────────────────────

class FilesPickerView extends ConsumerStatefulWidget {
  const FilesPickerView({
    super.key,
    required this.search,
    required this.onPick,
    required this.onClearSearch,
  });

  final String search;
  final ValueChanged<TodoRef> onPick;
  final VoidCallback onClearSearch;

  @override
  ConsumerState<FilesPickerView> createState() => _FilesPickerViewState();
}

class _FilesPickerViewState extends ConsumerState<FilesPickerView> {
  String? _folderId;
  bool _loadingMore = false;
  Object? _loadMoreError;

  DriveQuery get _query => DriveQuery(
        folderId: _folderId,
        search: widget.search,
        searchScope: 'all',
      );

  @override
  void didUpdateWidget(covariant FilesPickerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search != widget.search) {
      _loadingMore = false;
      _loadMoreError = null;
    }
  }

  void _enterFolder(String? folderId) {
    Haptics.tap();
    setState(() {
      _folderId = folderId;
      _loadingMore = false;
      _loadMoreError = null;
    });
  }

  Future<void> _loadMore(DriveQuery query) async {
    final current = ref.read(driveProvider(query)).valueOrNull;
    if (current == null || !current.hasMore || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      await ref.read(driveProvider(query).notifier).loadMore();
    } catch (error) {
      if (mounted) setState(() => _loadMoreError = error);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final async = ref.watch(driveProvider(query));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final searching = widget.search.isNotEmpty;
    final breadcrumbs = async.valueOrNull?.breadcrumbs ?? const <DriveFolder>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!searching && _folderId != null)
          _DriveBreadcrumbBar(
            breadcrumbs: breadcrumbs,
            onGoRoot: () => _enterFolder(null),
            onGoParent: () {
              final parentId =
                  breadcrumbs.length >= 2 ? breadcrumbs[breadcrumbs.length - 2].id : null;
              _enterFolder(parentId);
            },
            onSelectFolder: _enterFolder,
          ),
        Expanded(
          child: AsyncBody(
            value: async,
            loading: const SkeletonList(leading: true),
            onRetry: () => ref.invalidate(driveProvider(query)),
            builder: (listing) {
              final folders = listing.folders;
              final files = listing.files;
              final totalEntries = folders.length + files.length;

              if (totalEntries == 0) {
                return RefreshIndicator(
                  onRefresh: () => _guardedRefresh(
                    context,
                    () => ref.read(driveProvider(query).notifier).refresh(),
                  ),
                  child: ScrollableEmpty(
                    child: EmptyView(
                      icon: Icons.folder_open_rounded,
                      title: searching ? '没有找到匹配的文件' : '当前文件夹为空',
                      message: searching
                          ? '试试更换关键词重新搜索'
                          : (_folderId != null ? '可以返回上一级继续浏览其他目录' : '上传文件到网盘后可在这里选择'),
                      action: !searching && _folderId != null
                          ? FilledButton.tonalIcon(
                              onPressed: () {
                                final parentId = breadcrumbs.length >= 2
                                    ? breadcrumbs[breadcrumbs.length - 2].id
                                    : null;
                                _enterFolder(parentId);
                              },
                              icon: const Icon(Icons.arrow_upward_rounded),
                              label: const Text('返回上级'),
                            )
                          : null,
                    ),
                  ),
                );
              }

              return RefreshIndicator(
                onRefresh: () => _guardedRefresh(
                  context,
                  () => ref.read(driveProvider(query).notifier).refresh(),
                ),
                child: _PickerLoadMoreListener(
                  onLoadMore: () => _loadMore(query),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xl),
                    itemCount: totalEntries + 1,
                    separatorBuilder: (_, index) =>
                        index < totalEntries - 1 ? Gaps.v8 : const SizedBox.shrink(),
                    itemBuilder: (context, index) {
                      if (index == totalEntries) {
                        return LoadMoreFooter(
                          loading: _loadingMore,
                          hasMore: listing.hasMore,
                          error: _loadMoreError,
                          onRetry: () => _loadMore(query),
                        );
                      }

                      if (index < folders.length) {
                        final folder = folders[index];
                        return Card(
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
                            leading: const FolderIcon(size: 42),
                            title: Text(
                              folder.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              searching ? '文件夹 · 点击进入浏览' : formatRelativeTime(folder.createdAt),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: scheme.onSurfaceVariant,
                            ),
                            onTap: () {
                              if (searching) widget.onClearSearch();
                              _enterFolder(folder.id);
                            },
                          ),
                        );
                      }

                      final file = files[index - folders.length];
                      final title = file.name.trim().isEmpty ? '未命名文件' : file.name.trim();
                      final subtitleParts = <String>[
                        formatBytes(file.size),
                        if (file.folderName != null && file.folderName!.isNotEmpty)
                          file.folderName!,
                        formatRelativeTime(file.createdAt),
                      ];

                      return Card(
                        child: ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
                          leading: FileTypeIcon(
                            name: title,
                            mime: file.mimeType,
                            size: 42,
                          ),
                          title: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            subtitleParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => onPickFile(file, title),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void onPickFile(DriveFile file, String title) {
    widget.onPick(
      TodoRef(
        type: 'file',
        refId: '${file.id}',
        title: title,
        mimeType: file.mimeType.isEmpty ? 'application/octet-stream' : file.mimeType,
      ),
    );
  }
}

class _DriveBreadcrumbBar extends StatelessWidget {
  const _DriveBreadcrumbBar({
    required this.breadcrumbs,
    required this.onGoRoot,
    required this.onGoParent,
    required this.onSelectFolder,
  });

  final List<DriveFolder> breadcrumbs;
  final VoidCallback onGoRoot;
  final VoidCallback onGoParent;
  final ValueChanged<String> onSelectFolder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      height: 44,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回上级',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
            onPressed: onGoParent,
          ),
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: Gaps.page),
              children: [
                _BreadcrumbNode(
                  label: '全部文件',
                  active: breadcrumbs.isEmpty,
                  onTap: onGoRoot,
                ),
                for (var i = 0; i < breadcrumbs.length; i++) ...[
                  Center(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  _BreadcrumbNode(
                    label: breadcrumbs[i].name,
                    active: i == breadcrumbs.length - 1,
                    onTap: i == breadcrumbs.length - 1
                        ? null
                        : () => onSelectFolder(breadcrumbs[i].id),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BreadcrumbNode extends StatelessWidget {
  const _BreadcrumbNode({
    required this.label,
    required this.active,
    this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.smAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: 6),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: active ? scheme.primary : scheme.onSurfaceVariant,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

// ─── 书签选择 ──────────────────────────────────────────────────

class BookmarksPickerView extends ConsumerWidget {
  const BookmarksPickerView({
    super.key,
    required this.search,
    required this.onPick,
  });

  final String search;
  final ValueChanged<TodoRef> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = BookmarksQuery(search: search);
    final async = ref.watch(bookmarksProvider(query));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AsyncBody(
      value: async,
      loading: const SkeletonList(leading: true),
      onRetry: () => ref.invalidate(bookmarksProvider(query)),
      builder: (data) {
        if (data.items.isEmpty) {
          return RefreshIndicator(
            onRefresh: () => _guardedRefresh(
              context,
              () => ref.read(bookmarksProvider(query).notifier).refresh(),
            ),
            child: ScrollableEmpty(
              child: EmptyView(
                icon: Icons.bookmark_outline_rounded,
                title: search.isEmpty ? '还没有书签' : '没有找到匹配的书签',
                message: search.isEmpty ? '收藏网页或站内内容后可在这里引用' : '试试更换关键词重新搜索',
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => _guardedRefresh(
            context,
            () => ref.read(bookmarksProvider(query).notifier).refresh(),
          ),
          child: _PickerLoadMoreListener(
            onLoadMore: () => ref.read(bookmarksProvider(query).notifier).loadMore(),
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xl),
              itemCount: data.items.length + 1,
              separatorBuilder: (_, index) =>
                  index < data.items.length - 1 ? Gaps.v8 : const SizedBox.shrink(),
              itemBuilder: (context, index) {
                if (index == data.items.length) {
                  return LoadMoreFooter(
                    loading: data.loadingMore,
                    hasMore: data.hasMore,
                    error: data.loadMoreError,
                    onRetry: () => ref.read(bookmarksProvider(query).notifier).loadMore(),
                  );
                }

                final bookmark = data.items[index];
                final title =
                    bookmark.title.trim().isEmpty ? '未命名书签' : bookmark.title.trim();
                final bookmarkType =
                    const {'url', 'image', 'note', 'file'}.contains(bookmark.type)
                        ? bookmark.type
                        : 'url';
                final host = hostOf(bookmark.url);
                final subtitleParts = <String>[
                  if (host != null) host else typeLabel(bookmarkType),
                  if (bookmark.description.trim().isNotEmpty) bookmark.description.trim(),
                  formatRelativeTime(bookmark.createdAt),
                ];

                Widget leading;
                if (bookmarkType == 'image' && bookmark.url.isNotEmpty) {
                  leading = ClipRRect(
                    borderRadius: Radii.mdAll,
                    child: CachedNetworkImage(
                      imageUrl: thumbnailUrl(bookmark.url, width: 120),
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => _LeadingIconBox(
                        icon: typeIcon('image', filled: true),
                        color: typeColor(scheme, 'image'),
                      ),
                    ),
                  );
                } else if (bookmarkType == 'url') {
                  leading = SiteBadge(host: host ?? title, size: 42);
                } else {
                  leading = _LeadingIconBox(
                    icon: typeIcon(bookmarkType, filled: true),
                    color: typeColor(scheme, bookmarkType),
                  );
                }

                return Card(
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
                    leading: leading,
                    title: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => onPick(
                      TodoRef(
                        type: 'bookmark',
                        refId: '${bookmark.id}',
                        title: title,
                        bookmarkType: bookmarkType,
                        url: bookmark.url.isEmpty ? null : bookmark.url,
                        targetRefId:
                            (bookmark.refId?.isEmpty ?? true) ? null : bookmark.refId,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _LeadingIconBox extends StatelessWidget {
  const _LeadingIconBox({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: Radii.mdAll,
      ),
      child: Icon(icon, size: 22, color: color),
    );
  }
}
