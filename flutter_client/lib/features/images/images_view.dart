import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/image_grid.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import '../library/tag_picker_sheet.dart';
import '../library/upload_queue.dart';
import 'image_upload.dart';

/// 图片网格多选控制器（由 LibraryPage 持有，用于同步顶部上下文操作栏与返回键拦截）。
class ImageSelectionController extends ChangeNotifier {
  final Set<int> _selected = {};
  List<int> _visibleIds = const [];

  bool get isActive => _selected.isNotEmpty;
  int get count => _selected.length;
  Set<int> get selectedIds => Set.unmodifiable(_selected);

  bool isSelected(int id) => _selected.contains(id);

  bool get isAllSelected => _visibleIds.isNotEmpty && _visibleIds.every(_selected.contains);

  void syncVisible(List<int> ids) {
    _visibleIds = ids;
  }

  void enter(int id) {
    if (_selected.add(id)) notifyListeners();
  }

  void toggle(int id) {
    if (!_selected.remove(id)) {
      _selected.add(id);
    }
    notifyListeners();
  }

  void toggleSelectAll() {
    if (_visibleIds.isEmpty) return;
    if (isAllSelected) {
      _selected.clear();
    } else {
      _selected.addAll(_visibleIds);
    }
    notifyListeners();
  }

  void clear() {
    if (_selected.isEmpty) return;
    _selected.clear();
    notifyListeners();
  }
}

/// 批量删除选中的图片。
Future<void> batchDeleteSelectedImages(
  BuildContext context,
  WidgetRef ref,
  ImageSelectionController selection,
) async {
  final ids = selection.selectedIds.toList();
  if (ids.isEmpty) return;
  final ok = await confirm(
    context,
    title: '删除 ${ids.length} 张图片',
    message: '删除后无法恢复，确定继续吗？',
    confirmLabel: '删除',
    destructive: true,
    icon: Icons.delete_outline_rounded,
  );
  if (!ok || !context.mounted) return;

  final api = ref.read(apiProvider);
  var deleted = 0;
  Object? lastError;
  for (final id in ids) {
    try {
      await api.imageBed.delete(id);
      deleted++;
    } catch (error) {
      lastError = error;
    }
  }
  selection.clear();
  if (deleted > 0) {
    bumpRevision(ref, const [ContentKind.images]);
    Haptics.success();
  }
  if (!context.mounted) return;
  if (lastError != null && deleted == 0) {
    showError(context, lastError);
  } else if (lastError != null) {
    showMessage(context, '已删除 $deleted 张，${ids.length - deleted} 张删除失败');
  } else {
    showMessage(context, '已删除 $deleted 张图片');
  }
}

/// 批量为选中的图片添加标签。
Future<void> batchTagSelectedImages(
  BuildContext context,
  WidgetRef ref,
  ImageSelectionController selection,
) async {
  final imageIds = selection.selectedIds.toList();
  if (imageIds.isEmpty) return;
  final tagIds = await showBatchTagSheet(
    context,
    kind: 'images',
    title: '为 ${imageIds.length} 张图片添加标签',
  );
  if (tagIds == null || tagIds.isEmpty || !context.mounted) return;

  final api = ref.read(apiProvider);
  var failed = 0;
  for (final imageId in imageIds) {
    for (final tagId in tagIds) {
      try {
        await api.imageBed.addTagToImage(imageId, tagId);
      } catch (_) {
        failed++;
      }
    }
  }
  bumpRevision(ref, const [ContentKind.images]);
  selection.clear();
  Haptics.success();
  if (!context.mounted) return;
  if (failed > 0) {
    showMessage(context, '标签已应用，部分项目失败');
  } else {
    showMessage(context, '已为 ${imageIds.length} 张图片添加标签');
  }
}

/// 资料库「图片」标签页（Google Photos 风格：捏合缩放列数、多选、队列占位格）。
class ImagesView extends ConsumerStatefulWidget {
  const ImagesView({
    super.key,
    required this.search,
    required this.sort,
    required this.selection,
    this.nested = true,
  });

  final String search;
  final String sort;
  final ImageSelectionController selection;
  final bool nested;

  @override
  ConsumerState<ImagesView> createState() => _ImagesViewState();
}

class _ImagesViewState extends ConsumerState<ImagesView> with AutomaticKeepAliveClientMixin {
  int? _tagId;

  // 双指捏合调整列数（通过 raw Listener 检测，避免与垂直滚动 / TabBarView 横滑冲突）。
  final Map<int, Offset> _pointers = {};
  double? _basePinchDistance;
  int? _pinchBadgeColumns;
  Timer? _pinchBadgeTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _pinchBadgeTimer?.cancel();
    super.dispose();
  }

  ImagesQuery get _query => ImagesQuery(
        sort: widget.sort,
        search: widget.search,
        tagId: _tagId,
      );

  bool get _hasFilter => _tagId != null || widget.search.isNotEmpty;

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.position;
    if (_pointers.length == 2) {
      _basePinchDistance = _currentPinchDistance();
    } else {
      _basePinchDistance = null;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.position;
    if (_pointers.length != 2) return;

    final dist = _currentPinchDistance();
    final base = _basePinchDistance;
    if (base == null || base < 24) {
      _basePinchDistance = dist;
      return;
    }

    final ratio = dist / base;
    final currentCols = ref.read(imageGridProvider).columns;
    int? nextCols;
    if (ratio >= 1.24 && currentCols > imageGridMinColumns) {
      nextCols = currentCols - 1; // 张开双指：放大缩略图（减少列数）
    } else if (ratio <= 0.78 && currentCols < imageGridMaxColumns) {
      nextCols = currentCols + 1; // 捏合双指：缩小缩略图（增加列数）
    }
    if (nextCols != null) {
      _basePinchDistance = dist;
      Haptics.tap();
      ref.read(imageGridProvider.notifier).setColumns(nextCols);
      _showPinchBadge(nextCols);
    }
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.length != 2) {
      _basePinchDistance = null;
    }
  }

  double _currentPinchDistance() {
    final values = _pointers.values.toList();
    return (values[0] - values[1]).distance;
  }

  void _showPinchBadge(int columns) {
    _pinchBadgeTimer?.cancel();
    setState(() => _pinchBadgeColumns = columns);
    _pinchBadgeTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _pinchBadgeColumns = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final query = _query;
    final async = ref.watch(imagesProvider(query));
    final tags = ref.watch(imageTagsProvider).valueOrNull ?? const <TagItem>[];
    final grid = ref.watch(imageGridProvider);
    final uploads = ref.watch(imageUploadProvider);
    final canEdit = ref.watch(sessionProvider).canEdit;

    if (_tagId != null && tags.isNotEmpty && !tags.any((t) => t.id == _tagId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _tagId = null);
      });
    }

    final loadedItems = async.valueOrNull?.items ?? const <BedImage>[];
    widget.selection.syncVisible([for (final img in loadedItems) img.id]);

    return ListenableBuilder(
      listenable: widget.selection,
      builder: (context, _) {
        final selectionMode = widget.selection.isActive;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUpOrCancel,
          onPointerCancel: _onPointerUpOrCancel,
          child: Stack(
            children: [
              NestedRefresh(
                nested: widget.nested,
                onRefresh: () => guardedRefresh(
                  context,
                  () => ref.read(imagesProvider(query).notifier).refresh(),
                ),
                child: LoadMoreListener(
                  onLoadMore: () => ref.read(imagesProvider(query).notifier).loadMore(),
                  child: CustomScrollView(
                    key: const PageStorageKey<String>('library-images'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (widget.nested)
                        SliverOverlapInjector(
                          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                        ),
                      if (tags.isNotEmpty || canEdit)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: Gaps.xs),
                            child: ChipsRow(
                              children: [
                                if (tags.isNotEmpty)
                                  FilterChip(
                                    label: const Text('全部'),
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
                                  onPressed: () => context.push(Routes.tags('images')),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ..._buildGridSlivers(
                        context,
                        query: query,
                        async: async,
                        grid: grid,
                        uploads: uploads,
                        canEdit: canEdit,
                        selectionMode: selectionMode,
                      ),
                    ],
                  ),
                ),
              ),
              // 捏合缩放时的列数提示胶囊
              Positioned(
                top: Gaps.lg,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedOpacity(
                      duration: Motion.short4,
                      opacity: _pinchBadgeColumns != null ? 1 : 0,
                      child: AnimatedScale(
                        duration: Motion.short4,
                        scale: _pinchBadgeColumns != null ? 1 : 0.9,
                        child: _PinchBadge(columns: _pinchBadgeColumns ?? grid.columns),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildGridSlivers(
    BuildContext context, {
    required ImagesQuery query,
    required AsyncValue<PagedItems<BedImage>> async,
    required ImageGridSettings grid,
    required List<UploadTask> uploads,
    required bool canEdit,
    required bool selectionMode,
  }) {
    if (async.isLoading && !async.hasValue && uploads.isEmpty) {
      return [
        SliverFillState(
          scrollBody: true,
          child: SkeletonGrid(columns: grid.columns),
        ),
      ];
    }
    if (async.hasError && !async.hasValue && uploads.isEmpty) {
      return [
        SliverFillState(
          child: ErrorView(
            error: async.error!,
            onRetry: () => ref.read(imagesProvider(query).notifier).refresh(),
          ),
        ),
      ];
    }
    final data = async.valueOrNull;
    final items = data?.items ?? const <BedImage>[];

    if (items.isEmpty && uploads.isEmpty) {
      return [
        SliverFillState(
          child: EmptyView(
            icon: _hasFilter ? Icons.search_off_rounded : Icons.photo_library_outlined,
            title: _hasFilter ? '没有符合条件的图片' : '还没有图片',
            message: _hasFilter
                ? '试试切换标签或搜索其他名称'
                : '上传图片到图床，支持双指捏合调整缩略图大小',
            action: _hasFilter
                ? (_tagId != null
                    ? FilledButton.tonalIcon(
                        onPressed: () => setState(() => _tagId = null),
                        icon: const Icon(Icons.filter_alt_off_outlined),
                        label: const Text('清除标签筛选'),
                      )
                    : null)
                : (canEdit
                    ? FilledButton.icon(
                        onPressed: () => pickAndUploadImages(context, ref),
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('上传第一张图片'),
                      )
                    : null),
          ),
        ),
      ];
    }

    final totalCount = uploads.length + items.length;
    final radius = grid.columns >= 5 ? Radii.xs : Radii.sm;
    final thumbWidth = grid.columns <= 2 ? 720 : 480;

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xs, Gaps.xs, 0),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: grid.columns,
            mainAxisSpacing: Gaps.xs,
            crossAxisSpacing: Gaps.xs,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (index < uploads.length) {
                final task = uploads[index];
                return _UploadImageTile(
                  key: ValueKey('upload-img-${task.id}'),
                  task: task,
                  radius: radius,
                  onRetry: () => ref.read(imageUploadProvider.notifier).retry(task.id),
                  onDismiss: () => ref.read(imageUploadProvider.notifier).dismiss(task.id),
                );
              }
              final itemIndex = index - uploads.length;
              final image = items[itemIndex];
              final selected = widget.selection.isSelected(image.id);
              return _ImageGridTile(
                key: ValueKey('img-${image.id}'),
                image: image,
                radius: radius,
                thumbWidth: thumbWidth,
                showName: grid.showNames && !selectionMode,
                selectionMode: selectionMode,
                selected: selected,
                onTap: () {
                  if (selectionMode) {
                    Haptics.tap();
                    widget.selection.toggle(image.id);
                    return;
                  }
                  context.push(
                    Routes.image(image.id),
                    extra: ImageViewerArgs(
                      images: items,
                      initialIndex: itemIndex,
                      heroPrefix: 'image',
                    ),
                  );
                },
                onLongPress: () {
                  if (canEdit) {
                    Haptics.medium();
                    if (selectionMode) {
                      widget.selection.toggle(image.id);
                    } else {
                      widget.selection.enter(image.id);
                    }
                  } else {
                    _showReadOnlyActions(context, image, items, itemIndex);
                  }
                },
              );
            },
            childCount: totalCount,
          ),
        ),
      ),
      if (data != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: libraryBottomPadding),
            child: LoadMoreFooter(
              loading: data.loadingMore,
              hasMore: data.hasMore,
              error: data.loadMoreError,
              onRetry: () => ref.read(imagesProvider(query).notifier).loadMore(),
            ),
          ),
        )
      else
        const SliverToBoxAdapter(child: SizedBox(height: libraryBottomPadding)),
    ];
  }

  Future<void> _showReadOnlyActions(
    BuildContext context,
    BedImage image,
    List<BedImage> items,
    int index,
  ) async {
    Haptics.medium();
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.fullscreen_rounded,
          label: '查看原图',
          onTap: () => context.push(
            Routes.image(image.id),
            extra: ImageViewerArgs(images: items, initialIndex: index, heroPrefix: 'image'),
          ),
        ),
        SheetAction(
          icon: Icons.link_rounded,
          label: '复制图片链接',
          onTap: () => copyText(context, image.displayUrl),
        ),
        SheetAction(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: () => shareLink(context, image.displayUrl, subject: image.name),
        ),
        SheetAction(
          icon: Icons.open_in_browser_rounded,
          label: '在浏览器打开',
          onTap: () => openExternal(context, image.displayUrl),
        ),
      ],
      title: image.name,
    );
  }
}

class _ImageGridTile extends StatelessWidget {
  const _ImageGridTile({
    super.key,
    required this.image,
    required this.radius,
    required this.thumbWidth,
    required this.showName,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final BedImage image;
  final double radius;
  final int thumbWidth;
  final bool showName;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tileRadius = BorderRadius.circular(radius);

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: Motion.short4,
        curve: Motion.standard,
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer.withValues(alpha: 0.7) : Colors.transparent,
          borderRadius: tileRadius,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedScale(
              scale: selected ? 0.84 : 1.0,
              duration: Motion.short4,
              curve: Motion.emphasized,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(selected ? Radii.md : radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(
                      tag: 'image-${image.id}',
                      child: CachedNetworkImage(
                        imageUrl: thumbnailUrl(image.displayUrl, width: thumbWidth),
                        fit: BoxFit.cover,
                        fadeInDuration: Motion.short3,
                        placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
                        errorWidget: (_, _, _) => ColoredBox(
                          color: scheme.surfaceContainerHighest,
                          child: Icon(Icons.broken_image_outlined, color: scheme.outline),
                        ),
                      ),
                    ),
                    if (showName && image.name.isNotEmpty)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [Color(0xB3000000), Color(0x00000000)],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(6, 18, 6, 5),
                            child: Text(
                              image.name,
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
                  ],
                ),
              ),
            ),
            // 多选角标动画
            if (selectionMode)
              Positioned(
                top: 6,
                left: 6,
                child: AnimatedScale(
                  scale: selected ? 1.0 : 0.9,
                  duration: Motion.short3,
                  curve: Motion.emphasized,
                  child: AnimatedContainer(
                    duration: Motion.short3,
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: selected ? scheme.primary : Colors.black38,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? scheme.primary : Colors.white,
                        width: 2,
                      ),
                    ),
                    child: selected
                        ? Icon(Icons.check_rounded, size: 15, color: scheme.onPrimary)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 正在上传的图片占位格：本地缩略图 + 进度环 / 失败重试。
class _UploadImageTile extends StatelessWidget {
  const _UploadImageTile({
    super.key,
    required this.task,
    required this.radius,
    required this.onRetry,
    required this.onDismiss,
  });

  final UploadTask task;
  final double radius;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = task.status == UploadStatus.failed;
    final percent = (task.progress * 100).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            task.bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => ColoredBox(color: scheme.surfaceContainerHighest),
          ),
          ColoredBox(color: failed ? Colors.black54 : Colors.black45),
          if (failed)
            InkWell(
              onTap: onRetry,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.refresh_rounded, color: scheme.errorContainer, size: 28),
                  Gaps.v4,
                  const Text(
                    '点击重试',
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            )
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 30,
                    height: 30,
                    child: CircularProgressIndicator(
                      value: task.status == UploadStatus.uploading && task.progress > 0
                          ? task.progress
                          : null,
                      strokeWidth: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                  if (task.status == UploadStatus.uploading && percent > 0) ...[
                    Gaps.v4,
                    Text(
                      '$percent%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (failed)
            Positioned(
              top: 2,
              right: 2,
              child: GestureDetector(
                onTap: onDismiss,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinchBadge extends StatelessWidget {
  const _PinchBadge({required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      color: scheme.inverseSurface,
      borderRadius: Radii.xlAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.grid_view_rounded, size: 16, color: scheme.onInverseSurface),
            Gaps.h8,
            Text(
              '$columns 列视图',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: scheme.onInverseSurface,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
