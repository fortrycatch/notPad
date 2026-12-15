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
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import '../library/upload_queue.dart';
import 'drive_cache.dart';
import 'drive_upload.dart';
import 'folder_picker_sheet.dart';

/// 通用网盘浏览器组件：供资料库「文件」tab（根目录）与 DriveFolderPage（子目录）复用。
class DriveBrowser extends ConsumerStatefulWidget {
  const DriveBrowser({
    super.key,
    required this.folderId,
    required this.search,
    required this.sort,
    this.searching = false,
    this.nested = false,
    this.onFolderLoaded,
  });

  final String? folderId;
  final String search;
  final String sort;
  final bool searching;
  final bool nested;
  final ValueChanged<DriveFolder?>? onFolderLoaded;

  @override
  ConsumerState<DriveBrowser> createState() => _DriveBrowserState();
}

class _DriveBrowserState extends ConsumerState<DriveBrowser> with AutomaticKeepAliveClientMixin {
  String _searchScope = 'current';
  bool _loadingMore = false;
  Object? _loadMoreError;
  String? _reportedFolderName;

  @override
  bool get wantKeepAlive => widget.nested;

  @override
  void didUpdateWidget(covariant DriveBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.searching && widget.search.isEmpty && _searchScope != 'current') {
      _searchScope = 'current';
    }
  }

  DriveQuery get _query => DriveQuery(
        folderId: widget.folderId,
        sort: widget.sort,
        search: widget.search,
        searchScope: _searchScope,
      );

  Future<void> _loadMore(DriveQuery query) async {
    if (_loadingMore) return;
    final listing = ref.read(driveProvider(query)).valueOrNull;
    if (listing == null || !listing.hasMore) return;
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
    super.build(context);
    final query = _query;
    final async = ref.watch(driveProvider(query));
    final viewMode = ref.watch(driveViewModeProvider);
    final canEdit = ref.watch(sessionProvider).canEdit;
    final allUploads = ref.watch(driveUploadProvider);
    final uploads = [
      for (final task in allUploads)
        if (task.folderId == widget.folderId) task,
    ];
    final listing = async.valueOrNull;
    final folder = listing?.currentFolder;
    if (widget.onFolderLoaded != null && folder != null && folder.name != _reportedFolderName) {
      _reportedFolderName = folder.name;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFolderLoaded?.call(folder);
      });
    }
    final showSearchScope = widget.searching || widget.search.isNotEmpty;
    final showBreadcrumbs = widget.folderId != null || (listing?.breadcrumbs.isNotEmpty ?? false);

    return NestedRefresh(
      nested: widget.nested,
      onRefresh: () => guardedRefresh(context, () => ref.read(driveProvider(query).notifier).refresh()),
      child: LoadMoreListener(
        onLoadMore: () => _loadMore(query),
        child: CustomScrollView(
          key: PageStorageKey<String>('drive-${widget.folderId ?? 'root'}'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.nested)
              SliverOverlapInjector(
                handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              ),
            if (showSearchScope)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xs),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'current',
                        icon: Icon(Icons.folder_open_rounded, size: 16),
                        label: Text('当前目录'),
                      ),
                      ButtonSegment(
                        value: 'all',
                        icon: Icon(Icons.manage_search_rounded, size: 16),
                        label: Text('全部文件'),
                      ),
                    ],
                    selected: {_searchScope},
                    onSelectionChanged: (selected) {
                      Haptics.tap();
                      setState(() => _searchScope = selected.first);
                    },
                  ),
                ),
              ),
            if (showBreadcrumbs)
              SliverToBoxAdapter(
                child: _BreadcrumbsBar(
                  breadcrumbs: listing?.breadcrumbs ?? const [],
                  currentFolderId: widget.folderId,
                ),
              ),
            if (uploads.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xs),
                sliver: SliverList.separated(
                  itemCount: uploads.length,
                  separatorBuilder: (_, _) => Gaps.v8,
                  itemBuilder: (context, index) {
                    final task = uploads[index];
                    return _DriveUploadCard(
                      task: task,
                      onRetry: () => ref.read(driveUploadProvider.notifier).retry(task.id),
                      onDismiss: () => ref.read(driveUploadProvider.notifier).dismiss(task.id),
                    );
                  },
                ),
              ),
            ..._buildContentSlivers(
              context,
              query: query,
              async: async,
              viewMode: viewMode,
              canEdit: canEdit,
              hasUploads: uploads.isNotEmpty,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context, {
    required DriveQuery query,
    required AsyncValue<DriveListing> async,
    required DriveViewMode viewMode,
    required bool canEdit,
    required bool hasUploads,
  }) {
    if (async.isLoading && !async.hasValue && !hasUploads) {
      return [
        SliverFillState(
          scrollBody: true,
          child: viewMode == DriveViewMode.grid
              ? const SkeletonGrid(columns: 2, count: 8, spacing: 12)
              : const SkeletonList(leading: true),
        ),
      ];
    }
    if (async.hasError && !async.hasValue && !hasUploads) {
      return [
        SliverFillState(
          child: ErrorView(
            error: async.error!,
            onRetry: () => ref.read(driveProvider(query).notifier).refresh(),
          ),
        ),
      ];
    }

    final data = async.valueOrNull;
    final folders = data?.folders ?? const <DriveFolder>[];
    final files = data?.files ?? const <DriveFile>[];
    final isEmpty = folders.isEmpty && files.isEmpty;

    if (isEmpty && !hasUploads) {
      final isSearching = widget.search.isNotEmpty;
      return [
        SliverFillState(
          child: EmptyView(
            icon: isSearching ? Icons.search_off_rounded : Icons.folder_open_rounded,
            title: isSearching ? '没有找到匹配内容' : '空文件夹',
            message: isSearching
                ? (_searchScope == 'current' ? '当前目录未找到匹配项，可切换到「全部文件」试试' : '换个关键词试试')
                : (canEdit ? '上传文件或新建文件夹来开始整理资料' : '这里还没有任何文件'),
            action: isSearching
                ? (_searchScope == 'current'
                    ? FilledButton.tonalIcon(
                        onPressed: () => setState(() => _searchScope = 'all'),
                        icon: const Icon(Icons.manage_search_rounded),
                        label: const Text('搜索全部文件'),
                      )
                    : null)
                : (canEdit
                    ? Wrap(
                        spacing: Gaps.sm,
                        runSpacing: Gaps.sm,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                pickAndUploadFiles(context, ref, folderId: widget.folderId),
                            icon: const Icon(Icons.upload_file_rounded),
                            label: const Text('上传文件'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () =>
                                promptCreateDriveFolder(context, ref, parentId: widget.folderId),
                            icon: const Icon(Icons.create_new_folder_outlined),
                            label: const Text('新建文件夹'),
                          ),
                        ],
                      )
                    : null),
          ),
        ),
      ];
    }

    if (viewMode == DriveViewMode.grid) {
      return _buildGridSlivers(context, query, folders, files, data?.hasMore ?? false, canEdit);
    }
    return _buildListSlivers(context, query, folders, files, data?.hasMore ?? false, canEdit);
  }

  List<Widget> _buildListSlivers(
    BuildContext context,
    DriveQuery query,
    List<DriveFolder> folders,
    List<DriveFile> files,
    bool hasMore,
    bool canEdit,
  ) {
    final total = folders.length + files.length;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        sliver: SliverList.separated(
          itemCount: total,
          separatorBuilder: (_, _) => Gaps.v8,
          itemBuilder: (context, index) {
            if (index < folders.length) {
              final folder = folders[index];
              return FadeSlideIn(
                key: ValueKey('folder-${folder.id}'),
                index: index,
                child: _FolderListCard(
                  folder: folder,
                  onTap: () => context.push(Routes.driveFolder(folder.id)),
                  onLongPress: () => _showFolderActions(context, folder, canEdit),
                ),
              );
            }
            final file = files[index - folders.length];
            return FadeSlideIn(
              key: ValueKey('file-${file.id}'),
              index: index,
              child: _FileListCard(
                file: file,
                onTap: () => _openFile(context, file),
                onLongPress: () => _showFileActions(context, file, canEdit),
              ),
            );
          },
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: libraryBottomPadding),
          child: LoadMoreFooter(
            loading: _loadingMore,
            hasMore: hasMore,
            error: _loadMoreError,
            onRetry: () => _loadMore(query),
            endText: total > 0 ? '共 $total 项' : '没有更多了',
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildGridSlivers(
    BuildContext context,
    DriveQuery query,
    List<DriveFolder> folders,
    List<DriveFile> files,
    bool hasMore,
    bool canEdit,
  ) {
    final total = folders.length + files.length;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: Gaps.md,
            crossAxisSpacing: Gaps.md,
            childAspectRatio: 0.94,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index < folders.length) {
                final folder = folders[index];
                return FadeSlideIn(
                  key: ValueKey('folder-grid-${folder.id}'),
                  index: index,
                  child: _FolderGridCard(
                    folder: folder,
                    onTap: () => context.push(Routes.driveFolder(folder.id)),
                    onLongPress: () => _showFolderActions(context, folder, canEdit),
                  ),
                );
              }
              final file = files[index - folders.length];
              return FadeSlideIn(
                key: ValueKey('file-grid-${file.id}'),
                index: index,
                child: _FileGridCard(
                  file: file,
                  onTap: () => _openFile(context, file),
                  onLongPress: () => _showFileActions(context, file, canEdit),
                ),
              );
            },
            childCount: total,
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: libraryBottomPadding),
          child: LoadMoreFooter(
            loading: _loadingMore,
            hasMore: hasMore,
            error: _loadMoreError,
            onRetry: () => _loadMore(query),
            endText: total > 0 ? '共 $total 项' : '没有更多了',
          ),
        ),
      ),
    ];
  }

  void _openFile(BuildContext context, DriveFile file) {
    cacheDriveFile(ref, file);
    context.push(Routes.driveFile(file.id));
  }

  Future<void> _showFolderActions(BuildContext context, DriveFolder folder, bool canEdit) async {
    Haptics.medium();
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.folder_open_rounded,
          label: '打开文件夹',
          onTap: () => context.push(Routes.driveFolder(folder.id)),
        ),
        if (canEdit) ...[
          SheetAction(
            icon: Icons.drive_file_rename_outline_rounded,
            label: '重命名',
            onTap: () => _renameFolder(folder),
          ),
          SheetAction(
            icon: Icons.drive_file_move_outlined,
            label: '移动到…',
            onTap: () => _moveFolder(folder),
          ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            destructive: true,
            onTap: () => _deleteFolder(folder),
          ),
        ],
      ],
      title: folder.name,
    );
  }

  Future<void> _showFileActions(BuildContext context, DriveFile file, bool canEdit) async {
    Haptics.medium();
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.open_in_new_rounded,
          label: '查看详情',
          onTap: () => _openFile(context, file),
        ),
        SheetAction(
          icon: Icons.download_rounded,
          label: '下载',
          onTap: () => _downloadFile(file),
        ),
        SheetAction(
          icon: Icons.link_rounded,
          label: '复制链接',
          onTap: () => _copyFileLink(file),
        ),
        SheetAction(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: () => _shareFile(file),
        ),
        if (canEdit) ...[
          SheetAction(
            icon: Icons.bookmark_border_rounded,
            label: '收藏 / 取消收藏',
            onTap: () => _toggleBookmarkFile(file),
          ),
          SheetAction(
            icon: Icons.drive_file_rename_outline_rounded,
            label: '重命名',
            onTap: () => _renameFile(file),
          ),
          SheetAction(
            icon: Icons.drive_file_move_outlined,
            label: '移动到…',
            onTap: () => _moveFile(file),
          ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            destructive: true,
            onTap: () => _deleteFile(file),
          ),
        ],
      ],
      title: file.name,
    );
  }

  Future<void> _renameFolder(DriveFolder folder) async {
    final next = await promptText(
      context,
      title: '重命名文件夹',
      initial: folder.name,
      confirmLabel: '保存',
      maxLength: 255,
    );
    if (next == null || next.trim().isEmpty || next.trim() == folder.name || !mounted) return;
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.renameFolder(folder.id, next.trim());
        return true;
      },
      success: '已重命名',
    );
    if (ok == true) bumpRevision(ref, const [ContentKind.files]);
  }

  Future<void> _moveFolder(DriveFolder folder) async {
    final picked = await showFolderPickerSheet(
      context,
      currentFolderId: folder.parentId,
      excludeFolderId: folder.id,
      title: '移动「${folder.name}」到…',
    );
    if (picked == null || !mounted) return;
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.moveFolder(folder.id, picked.folderId);
        return true;
      },
      success: '已移动文件夹',
    );
    if (ok == true) bumpRevision(ref, const [ContentKind.files]);
  }

  Future<void> _deleteFolder(DriveFolder folder) async {
    final ok = await confirm(
      context,
      title: '删除文件夹',
      message: '确定删除「${folder.name}」吗？其中的所有子文件夹与文件都会被一并删除且无法恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.folder_delete_outlined,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.deleteFolder(folder.id);
        return true;
      },
      success: '已删除文件夹',
    );
    if (done == true) bumpRevision(ref, const [ContentKind.files]);
  }

  Future<String?> _resolveFileUrl(DriveFile file, {bool preferDownload = false}) async {
    if (!preferDownload && file.publicUrl != null && file.publicUrl!.isNotEmpty) {
      return resolveMediaUrl(file.publicUrl!);
    }
    final dl = await runGuarded(
      context,
      () => ref.read(apiProvider).fileDrive.getDownloadUrl(file.id),
    );
    return dl?.url;
  }

  Future<void> _downloadFile(DriveFile file) async {
    final url = await _resolveFileUrl(file, preferDownload: true);
    if (url != null && mounted) await openExternal(context, url);
  }

  Future<void> _copyFileLink(DriveFile file) async {
    final url = await _resolveFileUrl(file);
    if (url != null && mounted) await copyText(context, url);
  }

  Future<void> _shareFile(DriveFile file) async {
    final url = await _resolveFileUrl(file);
    if (url != null && mounted) await shareLink(context, url, subject: file.name);
  }

  Future<void> _toggleBookmarkFile(DriveFile file) async {
    final api = ref.read(apiProvider);
    await runGuarded(context, () async {
      final state = await api.bookmark.isBookmarked(type: 'file', refId: '${file.id}');
      if (state.bookmarked && state.id != null) {
        await api.bookmark.remove(state.id!);
        bumpRevision(ref, const [ContentKind.bookmarks]);
        if (mounted) showMessage(context, '已取消收藏');
      } else {
        await api.bookmark.add(
          type: 'file',
          title: file.name,
          url: file.publicUrl != null && file.publicUrl!.isNotEmpty
              ? resolveMediaUrl(file.publicUrl!)
              : null,
          refId: '${file.id}',
        );
        bumpRevision(ref, const [ContentKind.bookmarks]);
        if (mounted) showMessage(context, '已加入书签收藏');
      }
    });
  }

  Future<void> _renameFile(DriveFile file) async {
    final next = await promptText(
      context,
      title: '重命名文件',
      initial: file.name,
      confirmLabel: '保存',
      maxLength: 255,
    );
    if (next == null || next.trim().isEmpty || next.trim() == file.name || !mounted) return;
    final trimmed = next.trim();
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.renameFile(file.id, trimmed);
        return true;
      },
      success: '已重命名',
    );
    if (ok == true) {
      cacheDriveFile(
        ref,
        DriveFile(
          id: file.id,
          name: trimmed,
          ossKey: file.ossKey,
          size: file.size,
          mimeType: file.mimeType,
          folderId: file.folderId,
          userId: file.userId,
          createdAt: file.createdAt,
          publicUrl: file.publicUrl,
          folderName: file.folderName,
        ),
      );
      bumpRevision(ref, const [ContentKind.files]);
    }
  }

  Future<void> _moveFile(DriveFile file) async {
    final picked = await showFolderPickerSheet(
      context,
      currentFolderId: file.folderId,
      title: '移动「${file.name}」到…',
    );
    if (picked == null || !mounted) return;
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.moveFile(file.id, picked.folderId);
        return true;
      },
      success: '已移动文件',
    );
    if (ok == true) {
      cacheDriveFile(
        ref,
        DriveFile(
          id: file.id,
          name: file.name,
          ossKey: file.ossKey,
          size: file.size,
          mimeType: file.mimeType,
          folderId: picked.folderId,
          userId: file.userId,
          createdAt: file.createdAt,
          publicUrl: file.publicUrl,
          folderName: file.folderName,
        ),
      );
      bumpRevision(ref, const [ContentKind.files]);
    }
  }

  Future<void> _deleteFile(DriveFile file) async {
    final ok = await confirm(
      context,
      title: '删除文件',
      message: '确定删除「${file.name}」吗？删除后无法恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.deleteFile(file.id);
        return true;
      },
      success: '已删除文件',
    );
    if (done == true) {
      removeCachedDriveFile(ref, file.id);
      bumpRevision(ref, const [ContentKind.files]);
    }
  }
}

class _BreadcrumbsBar extends StatelessWidget {
  const _BreadcrumbsBar({required this.breadcrumbs, required this.currentFolderId});

  final List<DriveFolder> breadcrumbs;
  final String? currentFolderId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <Widget>[
      ActionChip(
        avatar: Icon(Icons.home_outlined, size: 16, color: scheme.primary),
        label: const Text('根目录'),
        visualDensity: VisualDensity.compact,
        onPressed: currentFolderId == null ? null : () => context.go(Routes.libraryTab('files')),
      ),
    ];

    for (var i = 0; i < breadcrumbs.length; i++) {
      final crumb = breadcrumbs[i];
      final isCurrent = crumb.id == currentFolderId || i == breadcrumbs.length - 1;
      items.add(Icon(Icons.chevron_right_rounded, size: 18, color: scheme.outline));
      items.add(
        ActionChip(
          label: Text(crumb.name),
          visualDensity: VisualDensity.compact,
          backgroundColor: isCurrent ? scheme.secondaryContainer : null,
          onPressed: isCurrent ? null : () => context.push(Routes.driveFolder(crumb.id)),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
        children: [
          for (final child in items) Center(child: child),
        ],
      ),
    );
  }
}

class _FolderListCard extends StatelessWidget {
  const _FolderListCard({
    required this.folder,
    required this.onTap,
    required this.onLongPress,
  });

  final DriveFolder folder;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: ListTile(
        leading: const FolderIcon(size: 44),
        title: Text(
          folder.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          formatRelativeTime(folder.createdAt),
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: scheme.outline),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

class _FileListCard extends StatelessWidget {
  const _FileListCard({
    required this.file,
    required this.onTap,
    required this.onLongPress,
  });

  final DriveFile file;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = [
      formatBytes(file.size),
      formatRelativeTime(file.createdAt),
      if (file.folderName != null && file.folderName!.isNotEmpty) file.folderName!,
    ].join(' · ');

    return Card(
      child: ListTile(
        leading: _DriveFileVisual(file: file, size: 44),
        title: Text(
          file.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
          meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

class _FolderGridCard extends StatelessWidget {
  const _FolderGridCard({
    required this.folder,
    required this.onTap,
    required this.onLongPress,
  });

  final DriveFolder folder;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: Center(child: FolderIcon(size: 56))),
              Gaps.v8,
              Text(
                folder.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              Gaps.v4,
              Text(
                formatRelativeTime(folder.createdAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileGridCard extends StatelessWidget {
  const _FileGridCard({
    required this.file,
    required this.onTap,
    required this.onLongPress,
  });

  final DriveFile file;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isImage = fileKindOf(file.name, file.mimeType) == FileKind.image &&
        file.publicUrl != null &&
        file.publicUrl!.isNotEmpty;

    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: isImage
                  ? CachedNetworkImage(
                      imageUrl: thumbnailUrl(resolveMediaUrl(file.publicUrl!), width: 480),
                      fit: BoxFit.cover,
                      placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHigh),
                      errorWidget: (_, _, _) => Center(
                        child: FileTypeIcon(name: file.name, mime: file.mimeType, size: 52),
                      ),
                    )
                  : Container(
                      color: scheme.surfaceContainer,
                      alignment: Alignment.center,
                      child: FileTypeIcon(name: file.name, mime: file.mimeType, size: 52),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, Gaps.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                  ),
                  Gaps.v4,
                  Text(
                    '${formatBytes(file.size)} · ${formatRelativeTime(file.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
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

/// 列表项文件图标：图片类文件若带公网 URL 则展示小缩略图，否则用 FileTypeIcon。
class _DriveFileVisual extends StatelessWidget {
  const _DriveFileVisual({required this.file, required this.size});

  final DriveFile file;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isImage = fileKindOf(file.name, file.mimeType) == FileKind.image &&
        file.publicUrl != null &&
        file.publicUrl!.isNotEmpty;
    if (!isImage) {
      return FileTypeIcon(name: file.name, mime: file.mimeType, size: size);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: CachedNetworkImage(
        imageUrl: thumbnailUrl(resolveMediaUrl(file.publicUrl!), width: 160),
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => FileTypeIcon(name: file.name, mime: file.mimeType, size: size),
        errorWidget: (_, _, _) => FileTypeIcon(name: file.name, mime: file.mimeType, size: size),
      ),
    );
  }
}

class _DriveUploadCard extends StatelessWidget {
  const _DriveUploadCard({
    required this.task,
    required this.onRetry,
    required this.onDismiss,
  });

  final UploadTask task;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = task.status == UploadStatus.failed;
    final percent = (task.progress * 100).round();

    return Card(
      color: failed ? scheme.errorContainer.withValues(alpha: 0.45) : scheme.secondaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(Gaps.md),
        child: Row(
          children: [
            FileTypeIcon(name: task.name, mime: task.mime, size: 40),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          task.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      Gaps.h8,
                      Text(
                        failed
                            ? '上传失败'
                            : task.status == UploadStatus.queued
                                ? '等待中'
                                : '$percent%',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: failed ? scheme.error : scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Gaps.v8,
                  if (failed)
                    Text(
                      task.error == null ? '请稍后重试' : friendlyError(task.error!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
                    )
                  else
                    ClipRRect(
                      borderRadius: Radii.smAll,
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        value: task.status == UploadStatus.uploading && task.progress > 0
                            ? task.progress
                            : null,
                      ),
                    ),
                ],
              ),
            ),
            if (failed) ...[
              Gaps.h4,
              IconButton(
                tooltip: '重试',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
