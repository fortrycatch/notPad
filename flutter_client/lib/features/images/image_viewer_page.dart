import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';

/// 全屏图片查看器（Google Photos 体验：双指缩放、双击放大、下滑关闭、沉浸切换、信息与标签面板）。
class ImageViewerPage extends ConsumerStatefulWidget {
  const ImageViewerPage({super.key, required this.id, this.args});

  final int id;
  final ImageViewerArgs? args;

  @override
  ConsumerState<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends ConsumerState<ImageViewerPage>
    with SingleTickerProviderStateMixin {
  late List<BedImage> _images;
  late int _index;
  late String _heroPrefix;
  PageController? _pageController;

  bool _loading = false;
  bool _chromeVisible = true;
  bool _isZoomed = false;
  int _galleryVersion = 0;

  // 下滑关闭手势状态
  Offset _dragOffset = Offset.zero;
  bool _dragging = false;
  late final AnimationController _resetController = AnimationController(
    vsync: this,
    duration: Motion.medium1,
  );
  Animation<Offset>? _resetAnimation;

  // 每张图片的收藏状态缓存（key = image.id）
  final Map<int, BookmarkState> _bookmarkStates = {};
  final Set<int> _bookmarkBusy = {};

  BedImage? get _current =>
      _images.isNotEmpty && _index >= 0 && _index < _images.length ? _images[_index] : null;

  @override
  void initState() {
    super.initState();
    _heroPrefix = widget.args?.heroPrefix ?? 'image';
    final passed = widget.args?.images ?? const <BedImage>[];
    if (passed.isNotEmpty) {
      _images = List<BedImage>.from(passed);
      _index = (widget.args?.initialIndex ?? 0).clamp(0, _images.length - 1);
      _pageController = PageController(initialPage: _index);
      _checkBookmarkFor(_images[_index]);
    } else {
      _images = [];
      _index = 0;
      _loadById();
    }
    _resetController.addListener(() {
      if (_resetAnimation != null) {
        setState(() => _dragOffset = _resetAnimation!.value);
      }
    });
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _resetController.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  Future<void> _loadById() async {
    if (widget.id <= 0) return;
    setState(() => _loading = true);
    try {
      // 优先从默认图床列表缓存命中，顺便支持左右切换。
      final cached = ref.read(imagesProvider(const ImagesQuery())).valueOrNull?.items;
      if (cached != null) {
        final idx = cached.indexWhere((it) => it.id == widget.id);
        if (idx >= 0) {
          _applyLoaded(cached, idx);
          return;
        }
      }
      final userId = ref.read(sessionProvider).user?.id ?? '';
      final collected = <BedImage>[];
      for (var page = 0; page < 8; page++) {
        final items = await ref.read(apiProvider).imageBed.list(userId: userId, offset: page);
        collected.addAll(items);
        final idx = collected.indexWhere((it) => it.id == widget.id);
        if (idx >= 0) {
          if (mounted) _applyLoaded(collected, idx);
          return;
        }
        if (items.length < pageSize) break;
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyLoaded(List<BedImage> items, int initialIndex) {
    _pageController?.dispose();
    _images = List<BedImage>.from(items);
    _index = initialIndex;
    _pageController = PageController(initialPage: _index);
    setState(() {});
    _checkBookmarkFor(_images[_index]);
  }

  Future<void> _checkBookmarkFor(BedImage image) async {
    if (image.id <= 0 || _bookmarkStates.containsKey(image.id)) return;
    try {
      final state = await ref.read(apiProvider).bookmark.isBookmarked(
            type: 'image',
            refId: '${image.id}',
          );
      if (mounted) {
        setState(() => _bookmarkStates[image.id] = state);
      }
    } catch (_) {}
  }

  void _toggleChrome() {
    final next = !_chromeVisible;
    setState(() => _chromeVisible = next);
    if (next) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  void _onVerticalDragStart(DragStartDetails details) {
    if (_isZoomed) return;
    _resetController.stop();
    setState(() => _dragging = true);
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _isZoomed) return;
    final nextDy = _dragOffset.dy + details.delta.dy;
    final dampedDy = nextDy < 0 ? nextDy * 0.25 : nextDy;
    setState(() {
      _dragOffset = Offset(_dragOffset.dx + details.delta.dx * 0.35, dampedDy);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    final velocity = details.velocity.pixelsPerSecond.dy;
    if (_dragOffset.dy > 110 || velocity > 700) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      Navigator.of(context).pop();
      return;
    }
    _resetAnimation = Tween<Offset>(begin: _dragOffset, end: Offset.zero).animate(
      CurvedAnimation(parent: _resetController, curve: Motion.emphasizedDecelerate),
    );
    setState(() => _dragging = false);
    _resetController.forward(from: 0);
  }

  void _onVerticalDragCancel() {
    if (!_dragging) return;
    _resetAnimation = Tween<Offset>(begin: _dragOffset, end: Offset.zero).animate(
      CurvedAnimation(parent: _resetController, curve: Motion.emphasizedDecelerate),
    );
    setState(() => _dragging = false);
    _resetController.forward(from: 0);
  }

  Future<void> _toggleBookmark(BedImage image) async {
    if (image.id <= 0 || _bookmarkBusy.contains(image.id)) return;
    setState(() => _bookmarkBusy.add(image.id));
    Haptics.light();
    try {
      final api = ref.read(apiProvider);
      final current = _bookmarkStates[image.id] ??
          await api.bookmark.isBookmarked(type: 'image', refId: '${image.id}');
      if (current.bookmarked && current.id != null) {
        await api.bookmark.remove(current.id!);
        if (mounted) {
          setState(() => _bookmarkStates[image.id] = const BookmarkState(bookmarked: false));
          showMessage(context, '已取消收藏');
        }
      } else {
        final created = await api.bookmark.add(
          type: 'image',
          title: image.name.isEmpty ? '图片 #${image.id}' : image.name,
          url: image.displayUrl,
          refId: '${image.id}',
        );
        if (mounted) {
          setState(() => _bookmarkStates[image.id] = BookmarkState(bookmarked: true, id: created.id));
          showMessage(context, '已加入书签收藏');
        }
      }
      bumpRevision(ref, const [ContentKind.bookmarks]);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _bookmarkBusy.remove(image.id));
    }
  }

  Future<void> _showCopyMenu(BedImage image) async {
    final name = image.name.isEmpty ? 'image' : image.name;
    final url = image.displayUrl;
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.link_rounded,
          label: '复制图片链接',
          subtitle: url,
          onTap: () => copyText(context, url, message: '已复制图片链接'),
        ),
        SheetAction(
          icon: Icons.code_rounded,
          label: '复制 Markdown',
          subtitle: '![$name]($url)',
          onTap: () => copyText(context, '![$name]($url)', message: '已复制 Markdown'),
        ),
      ],
      title: '复制链接',
    );
  }

  Future<void> _showInfoSheet(BedImage image) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ImageInfoSheet(
        image: image,
        onUpdated: (updated) {
          if (!mounted) return;
          setState(() {
            final idx = _images.indexWhere((it) => it.id == updated.id);
            if (idx >= 0) _images[idx] = updated;
          });
        },
      ),
    );
  }

  Future<void> _deleteCurrent(BedImage image) async {
    final ok = await confirm(
      context,
      title: '删除图片',
      message: '确定删除「${image.name.isEmpty ? '这张图片' : image.name}」吗？删除后无法恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    final deleted = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).imageBed.delete(image.id);
        return true;
      },
      success: '已删除图片',
    );
    if (deleted != true || !mounted) return;

    bumpRevision(ref, const [ContentKind.images]);
    _images.removeAt(_index);
    if (_images.isEmpty) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      Navigator.of(context).pop();
      return;
    }
    final nextIndex = _index.clamp(0, _images.length - 1);
    final oldController = _pageController;
    _pageController = PageController(initialPage: nextIndex);
    setState(() {
      _index = nextIndex;
      _isZoomed = false;
      _galleryVersion++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => oldController?.dispose());
    _checkBookmarkFor(_images[nextIndex]);
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final current = _current;

    if (current == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          systemOverlayStyle: SystemUiOverlayStyle.light,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: Colors.white))
            : const Center(
                child: EmptyView(
                  icon: Icons.broken_image_outlined,
                  title: '找不到图片',
                  message: '图片可能已被删除或无权查看',
                ),
              ),
      );
    }

    final dragProgress = (_dragOffset.dy.clamp(0.0, 280.0)) / 280.0;
    final bgOpacity = (1.0 - dragProgress * 0.78).clamp(0.18, 1.0);
    final dragScale = (1.0 - dragProgress * 0.28).clamp(0.72, 1.0);
    final showOverlays = _chromeVisible && !_dragging;
    final isPersistedImage = current.id > 0;
    final bookmarkState = _bookmarkStates[current.id];
    final isBookmarked = bookmarkState?.bookmarked ?? false;
    final bookmarkBusy = _bookmarkBusy.contains(current.id);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 动态透明黑色背景
            ColoredBox(color: Colors.black.withValues(alpha: bgOpacity)),

            // 图片画廊 + 下滑关闭手势
            GestureDetector(
              onVerticalDragStart: _isZoomed ? null : _onVerticalDragStart,
              onVerticalDragUpdate: _isZoomed ? null : _onVerticalDragUpdate,
              onVerticalDragEnd: _isZoomed ? null : _onVerticalDragEnd,
              onVerticalDragCancel: _isZoomed ? null : _onVerticalDragCancel,
              child: Transform.translate(
                offset: _dragOffset,
                child: Transform.scale(
                  scale: dragScale,
                  child: PhotoViewGallery.builder(
                    key: ValueKey('gallery-$_galleryVersion'),
                    itemCount: _images.length,
                    pageController: _pageController,
                    backgroundDecoration: const BoxDecoration(color: Colors.transparent),
                    scrollPhysics: const BouncingScrollPhysics(),
                    scaleStateChangedCallback: (state) {
                      final zoomed = state != PhotoViewScaleState.initial;
                      if (zoomed != _isZoomed) setState(() => _isZoomed = zoomed);
                    },
                    onPageChanged: (index) {
                      setState(() {
                        _index = index;
                        _isZoomed = false;
                      });
                      _checkBookmarkFor(_images[index]);
                    },
                    loadingBuilder: (context, event) {
                      final progress = event == null || event.expectedTotalBytes == null
                          ? null
                          : event.cumulativeBytesLoaded / event.expectedTotalBytes!;
                      return Center(
                        child: CircularProgressIndicator(
                          value: progress,
                          color: Colors.white,
                          backgroundColor: Colors.white24,
                        ),
                      );
                    },
                    builder: (context, index) {
                      final img = _images[index];
                      return PhotoViewGalleryPageOptions(
                        imageProvider: CachedNetworkImageProvider(img.displayUrl),
                        heroAttributes: PhotoViewHeroAttributes(tag: '$_heroPrefix-${img.id}'),
                        initialScale: PhotoViewComputedScale.contained,
                        minScale: PhotoViewComputedScale.contained,
                        maxScale: PhotoViewComputedScale.covered * 4,
                        onTapUp: (_, _, _) => _toggleChrome(),
                        errorBuilder: (_, _, _) => const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                              Gaps.v8,
                              Text('图片加载失败', style: TextStyle(color: Colors.white70)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

            // 顶栏（返回、名称、页码）
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !showOverlays,
                child: AnimatedOpacity(
                  duration: Motion.short4,
                  opacity: showOverlays ? 1 : 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xCC000000), Color(0x00000000)],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xs, Gaps.md, Gaps.md),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: '返回',
                              color: Colors.white,
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                            Gaps.h4,
                            Expanded(
                              child: Text(
                                current.name.isEmpty ? '图片' : current.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ),
                            if (_images.length > 1) ...[
                              Gaps.h8,
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black45,
                                  borderRadius: Radii.xlAll,
                                ),
                                child: Text(
                                  '${_index + 1} / ${_images.length}',
                                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                        color: Colors.white,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 底栏操作
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !showOverlays,
                child: AnimatedOpacity(
                  duration: Motion.short4,
                  opacity: showOverlays ? 1 : 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0xD9000000), Color(0x00000000)],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.lg, Gaps.sm, Gaps.sm),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _ViewerAction(
                              icon: Icons.share_outlined,
                              label: '分享',
                              onTap: () => shareLink(
                                context,
                                current.displayUrl,
                                subject: current.name,
                              ),
                            ),
                            _ViewerAction(
                              icon: Icons.copy_rounded,
                              label: '复制',
                              onTap: () => _showCopyMenu(current),
                            ),
                            _ViewerAction(
                              icon: Icons.open_in_browser_rounded,
                              label: '浏览器',
                              onTap: () => openExternal(context, current.displayUrl),
                            ),
                            if (isPersistedImage)
                              _ViewerAction(
                                icon: Icons.info_outline_rounded,
                                label: '信息',
                                onTap: () => _showInfoSheet(current),
                              ),
                            if (isPersistedImage && canEdit)
                              _ViewerAction(
                                icon: isBookmarked
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                label: isBookmarked ? '已收藏' : '收藏',
                                highlighted: isBookmarked,
                                loading: bookmarkBusy,
                                onTap: () => _toggleBookmark(current),
                              ),
                            if (isPersistedImage && canEdit)
                              _ViewerAction(
                                icon: Icons.delete_outline_rounded,
                                label: '删除',
                                destructive: true,
                                onTap: () => _deleteCurrent(current),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewerAction extends StatelessWidget {
  const _ViewerAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.destructive = false,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;
  final bool destructive;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = destructive
        ? scheme.errorContainer
        : highlighted
            ? scheme.primaryContainer
            : Colors.white;
    return InkWell(
      borderRadius: Radii.mdAll,
      onTap: loading ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.all(3),
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : TweenAnimationBuilder<double>(
                      key: ValueKey('$icon-$highlighted'),
                      tween: Tween(begin: highlighted ? 0.78 : 1.0, end: 1.0),
                      duration: Motion.medium1,
                      curve: Curves.elasticOut,
                      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                      child: Icon(icon, color: color, size: 22),
                    ),
            ),
            Gaps.v4,
            Text(
              label,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

/// 图片详情底部面板：名称、备注（可编辑）、大小、时间、标签勾选与新建。
class _ImageInfoSheet extends ConsumerStatefulWidget {
  const _ImageInfoSheet({required this.image, required this.onUpdated});

  final BedImage image;
  final ValueChanged<BedImage> onUpdated;

  @override
  ConsumerState<_ImageInfoSheet> createState() => _ImageInfoSheetState();
}

class _ImageInfoSheetState extends ConsumerState<_ImageInfoSheet> {
  late BedImage _image = widget.image;
  final Set<int> _busyTagIds = {};
  final Map<int, bool> _optimisticTags = {};
  bool _creatingTag = false;

  Future<void> _rename() async {
    final next = await promptText(
      context,
      title: '重命名图片',
      initial: _image.name,
      confirmLabel: '保存',
      maxLength: 255,
    );
    if (next == null || next.trim().isEmpty || next.trim() == _image.name || !mounted) return;
    final trimmed = next.trim();
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).imageBed.rename(_image.id, trimmed);
        return true;
      },
      success: '已重命名',
    );
    if (ok == true && mounted) {
      final updated = _image.copyWith(name: trimmed);
      setState(() => _image = updated);
      widget.onUpdated(updated);
      bumpRevision(ref, const [ContentKind.images]);
    }
  }

  Future<void> _editRemark() async {
    final next = await promptText(
      context,
      title: '编辑备注',
      hint: '添加图片说明或来源备注',
      initial: _image.remark,
      confirmLabel: '保存',
      maxLength: 2000,
      maxLines: 4,
      allowEmpty: true,
    );
    if (next == null || next == _image.remark || !mounted) return;
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).imageBed.updateRemark(_image.id, next);
        return true;
      },
      success: '已更新备注',
    );
    if (ok == true && mounted) {
      final updated = _image.copyWith(remark: next);
      setState(() => _image = updated);
      widget.onUpdated(updated);
      bumpRevision(ref, const [ContentKind.images]);
    }
  }

  Future<void> _toggleTag(TagItem tag, bool add) async {
    if (_busyTagIds.contains(tag.id)) return;
    setState(() {
      _busyTagIds.add(tag.id);
      _optimisticTags[tag.id] = add;
    });
    Haptics.tap();
    try {
      final api = ref.read(apiProvider);
      if (add) {
        await api.imageBed.addTagToImage(_image.id, tag.id);
      } else {
        await api.imageBed.removeTagFromImage(_image.id, tag.id);
      }
      bumpRevision(ref, const [ContentKind.images]);
    } catch (error) {
      if (mounted) {
        setState(() => _optimisticTags.remove(tag.id));
        showError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busyTagIds.remove(tag.id));
    }
  }

  Future<void> _createTag() async {
    if (_creatingTag) return;
    final name = await promptText(
      context,
      title: '新建图片标签',
      hint: '输入标签名称',
      confirmLabel: '创建',
      maxLength: 64,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _creatingTag = true);
    try {
      final api = ref.read(apiProvider);
      final created = await api.imageBed.createTag(name.trim());
      await api.imageBed.addTagToImage(_image.id, created.id);
      _optimisticTags[created.id] = true;
      bumpRevision(ref, const [ContentKind.images]);
      Haptics.success();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creatingTag = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final allTagsAsync = ref.watch(imageTagsProvider);
    final itemTagsAsync = ref.watch(imageItemTagsProvider(_image.id));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Gaps.xl,
          0,
          Gaps.xl,
          MediaQuery.paddingOf(context).bottom + Gaps.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '图片信息',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            Gaps.v12,
            Card(
              color: scheme.surfaceContainer,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.badge_outlined),
                    title: const Text('名称'),
                    subtitle: Text(_image.name.isEmpty ? '未命名' : _image.name),
                    trailing: canEdit
                        ? IconButton(
                            tooltip: '重命名',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: _rename,
                          )
                        : null,
                    onTap: canEdit ? _rename : null,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.notes_rounded),
                    title: const Text('备注'),
                    subtitle: Text(
                      _image.remark.trim().isEmpty ? '暂无备注' : _image.remark.trim(),
                      style: _image.remark.trim().isEmpty
                          ? TextStyle(color: scheme.outline)
                          : null,
                    ),
                    trailing: canEdit
                        ? IconButton(
                            tooltip: '编辑备注',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: _editRemark,
                          )
                        : null,
                    onTap: canEdit ? _editRemark : null,
                  ),
                  if (_image.size > 0) ...[
                    const Divider(height: 1),
                    InfoRow(
                      icon: Icons.data_usage_rounded,
                      label: '大小',
                      value: formatBytes(_image.size),
                    ),
                  ],
                  const Divider(height: 1),
                  InfoRow(
                    icon: Icons.schedule_rounded,
                    label: '上传时间',
                    value: formatDateTime(_image.createdAt),
                  ),
                ],
              ),
            ),
            Gaps.v16,
            Row(
              children: [
                Icon(Icons.label_outline_rounded, size: 18, color: scheme.primary),
                Gaps.h8,
                Text(
                  '标签',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            Gaps.v12,
            Builder(
              builder: (context) {
                if ((allTagsAsync.isLoading && !allTagsAsync.hasValue) ||
                    (itemTagsAsync.isLoading && !itemTagsAsync.hasValue)) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: Gaps.md),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                final allTags = allTagsAsync.valueOrNull ?? const <TagItem>[];
                final itemIds = {for (final t in itemTagsAsync.valueOrNull ?? const <TagItem>[]) t.id};
                if (allTags.isEmpty && !canEdit) {
                  return Text(
                    '暂无标签',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  );
                }
                return Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.sm,
                  children: [
                    for (final tag in allTags)
                      Builder(
                        builder: (context) {
                          final selected = _optimisticTags[tag.id] ?? itemIds.contains(tag.id);
                          final busy = _busyTagIds.contains(tag.id);
                          return FilterChip(
                            label: Text(tag.name),
                            selected: selected,
                            showCheckmark: !busy,
                            avatar: busy
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : null,
                            onSelected: canEdit ? (value) => _toggleTag(tag, value) : null,
                          );
                        },
                      ),
                    if (canEdit)
                      ActionChip(
                        avatar: _creatingTag
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.add_rounded, size: 18),
                        label: const Text('新建标签'),
                        onPressed: _creatingTag ? null : _createTag,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
