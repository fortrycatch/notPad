import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../providers/image_grid.dart';
import '../../providers/session.dart';
import '../../providers/shell.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../bookmarks/bookmarks_view.dart';
import '../drive/drive_browser.dart';
import '../drive/drive_cache.dart';
import '../drive/drive_upload.dart';
import '../images/image_upload.dart';
import '../images/images_view.dart';
import 'library_common.dart';

const _libraryTabs = <(String, String, IconData)>[
  ('bookmarks', '书签', Icons.bookmarks_outlined),
  ('images', '图片', Icons.photo_library_outlined),
  ('files', '文件', Icons.folder_outlined),
];

int _tabIndexOf(String? name) {
  switch (name) {
    case 'images':
      return 1;
    case 'files':
      return 2;
    case 'bookmarks':
    default:
      return 0;
  }
}

/// 资料库一级页面：NestedScrollView + SliverAppBar.medium + 固定 TabBar（书签 / 图片 / 文件）。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, this.initialTab});

  /// bookmarks | images | files
  final String? initialTab;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _debouncer = Debouncer(const Duration(milliseconds: 280));
  final _imageSelection = ImageSelectionController();

  late int _tabIndex;
  bool _searching = false;
  bool _fabExtended = true;
  final List<String> _queries = ['', '', ''];
  final List<String> _sorts = ['time_desc', 'time_desc', 'time_desc'];

  @override
  void initState() {
    super.initState();
    _tabIndex = _tabIndexOf(widget.initialTab);
    _tabController = TabController(
      length: _libraryTabs.length,
      vsync: this,
      initialIndex: _tabIndex,
    );
    _tabController.addListener(_onTabChanged);
    _imageSelection.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(covariant LibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab && widget.initialTab != null) {
      final target = _tabIndexOf(widget.initialTab);
      if (target != _tabController.index) {
        _imageSelection.clear();
        _tabController.animateTo(target);
      }
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _imageSelection.removeListener(_onSelectionChanged);
    _imageSelection.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _debouncer.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    final next = _tabController.index;
    if (next == _tabIndex) return;
    _imageSelection.clear();
    setState(() {
      _tabIndex = next;
      _fabExtended = true;
      if (_searching) {
        _searchController.text = _queries[next];
        _searchController.selection = TextSelection.collapsed(offset: _searchController.text.length);
      }
    });
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  void _openSearch() {
    _searchController.text = _queries[_tabIndex];
    _searchController.selection = TextSelection.collapsed(offset: _searchController.text.length);
    setState(() => _searching = true);
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searching = false;
      _queries[_tabIndex] = '';
    });
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    var next = _fabExtended;
    if (notification.direction == ScrollDirection.reverse) {
      next = false;
    } else if (notification.direction == ScrollDirection.forward ||
        notification.metrics.pixels <= 0) {
      next = true;
    }
    if (next != _fabExtended) setState(() => _fabExtended = next);
    return false;
  }

  String get _searchHint => switch (_tabIndex) {
        0 => '搜索书签…',
        1 => '搜索图片…',
        _ => '搜索文件或文件夹…',
      };

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final grid = ref.watch(imageGridProvider);
    final driveViewMode = ref.watch(driveViewModeProvider);
    final selectionActive = _tabIndex == 1 && _imageSelection.isActive;

    // 再次点击底部「资料库」tab 时滚回顶部。
    ref.listen(tabReselectProvider, (_, next) {
      if (next.tab == HomeTab.library) scrollToTop(_scrollController);
    });

    // 切换工作空间时退出图片多选模式。
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) {
      _imageSelection.clear();
    });

    return PopScope(
      canPop: !selectionActive && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selectionActive) {
          _imageSelection.clear();
        } else if (_searching) {
          _closeSearch();
        }
      },
      child: Scaffold(
        floatingActionButton: canEdit && !selectionActive
            ? AnimatedSwitcher(
                duration: Motion.medium1,
                switchInCurve: Motion.emphasizedDecelerate,
                switchOutCurve: Motion.emphasizedAccelerate,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.88, end: 1.0).animate(animation),
                    child: child,
                  ),
                ),
                child: _buildFab(context),
              )
            : null,
        body: NotificationListener<UserScrollNotification>(
          onNotification: _onUserScroll,
          child: NestedScrollView(
            controller: _scrollController,
            headerSliverBuilder: (context, innerBoxIsScrolled) => [
              SliverOverlapAbsorber(
                handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                sliver: _buildSliverAppBar(
                  context,
                  innerBoxIsScrolled: innerBoxIsScrolled,
                  selectionActive: selectionActive,
                  canEdit: canEdit,
                  grid: grid,
                  driveViewMode: driveViewMode,
                ),
              ),
            ],
            body: TabBarView(
              controller: _tabController,
              physics: selectionActive ? const NeverScrollableScrollPhysics() : null,
              children: [
                BookmarksView(
                  search: _queries[0],
                  sort: _sorts[0],
                  nested: true,
                ),
                ImagesView(
                  search: _queries[1],
                  sort: _sorts[1],
                  selection: _imageSelection,
                  nested: true,
                ),
                DriveBrowser(
                  folderId: null,
                  search: _queries[2],
                  searching: _searching && _tabIndex == 2,
                  sort: _sorts[2],
                  nested: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSliverAppBar(
    BuildContext context, {
    required bool innerBoxIsScrolled,
    required bool selectionActive,
    required bool canEdit,
    required ImageGridSettings grid,
    required DriveViewMode driveViewMode,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tabBar = TabBar(
      controller: _tabController,
      tabs: [
        for (final (_, label, icon) in _libraryTabs)
          Tab(
            height: 46,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 6),
                Text(label),
              ],
            ),
          ),
      ],
    );

    if (selectionActive) {
      return SliverAppBar(
        pinned: true,
        toolbarHeight: 64,
        forceElevated: innerBoxIsScrolled,
        backgroundColor: scheme.surfaceContainerHigh,
        leading: IconButton(
          tooltip: '退出多选',
          icon: const Icon(Icons.close_rounded),
          onPressed: _imageSelection.clear,
        ),
        title: Text('已选 ${_imageSelection.count} 项'),
        actions: [
          IconButton(
            tooltip: _imageSelection.isAllSelected ? '取消全选' : '全选',
            icon: Icon(
              _imageSelection.isAllSelected
                  ? Icons.deselect_rounded
                  : Icons.select_all_rounded,
            ),
            onPressed: () {
              Haptics.tap();
              _imageSelection.toggleSelectAll();
            },
          ),
          IconButton(
            tooltip: '加标签',
            icon: const Icon(Icons.label_outline_rounded),
            onPressed: () => batchTagSelectedImages(context, ref, _imageSelection),
          ),
          IconButton(
            tooltip: '删除',
            icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
            onPressed: () => batchDeleteSelectedImages(context, ref, _imageSelection),
          ),
        ],
      );
    }

    if (_searching) {
      return SliverAppBar(
        pinned: true,
        toolbarHeight: 64,
        forceElevated: innerBoxIsScrolled,
        leading: IconButton(
          tooltip: '关闭搜索',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _closeSearch,
        ),
        title: TextField(
          controller: _searchController,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: _searchHint,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (value) {
            final idx = _tabIndex;
            setState(() {});
            _debouncer(() {
              if (mounted) setState(() => _queries[idx] = value.trim());
            });
          },
          onSubmitted: (value) => setState(() => _queries[_tabIndex] = value.trim()),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              tooltip: '清空',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _searchController.clear();
                setState(() => _queries[_tabIndex] = '');
              },
            ),
        ],
        bottom: tabBar,
      );
    }

    return SliverAppBar.medium(
      title: const Text('资料库'),
      pinned: true,
      forceElevated: innerBoxIsScrolled,
      actions: [
        IconButton(
          tooltip: '搜索',
          icon: Badge(
            isLabelVisible: _queries[_tabIndex].isNotEmpty,
            smallSize: 7,
            child: const Icon(Icons.search_rounded),
          ),
          onPressed: _openSearch,
        ),
        if (_tabIndex == 1) _buildImageGridMenu(grid),
        if (_tabIndex == 2 && canEdit)
          IconButton(
            tooltip: '新建文件夹',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: () => promptCreateDriveFolder(context, ref, parentId: null),
          ),
        if (_tabIndex == 2)
          IconButton(
            tooltip: driveViewMode == DriveViewMode.list ? '切换为网格视图' : '切换为列表视图',
            icon: Icon(
              driveViewMode == DriveViewMode.list
                  ? Icons.grid_view_rounded
                  : Icons.view_list_rounded,
            ),
            onPressed: () {
              Haptics.tap();
              ref.read(driveViewModeProvider.notifier).state =
                  driveViewMode == DriveViewMode.list ? DriveViewMode.grid : DriveViewMode.list;
            },
          ),
        PopupMenuButton<String>(
          tooltip: '排序（${sortLabelOf(_sorts[_tabIndex])}）',
          icon: const Icon(Icons.sort_rounded),
          onSelected: (value) {
            if (value.startsWith('sort:')) {
              Haptics.tap();
              setState(() => _sorts[_tabIndex] = value.substring(5));
            }
          },
          itemBuilder: (_) => sortMenuItems(_sorts[_tabIndex]),
        ),
      ],
      bottom: tabBar,
    );
  }

  Widget _buildImageGridMenu(ImageGridSettings grid) {
    return PopupMenuButton<String>(
      tooltip: '视图设置',
      icon: const Icon(Icons.grid_view_rounded),
      onSelected: (value) {
        Haptics.tap();
        if (value == 'toggle_names') {
          ref.read(imageGridProvider.notifier).setShowNames(!grid.showNames);
        } else if (value.startsWith('cols:')) {
          final cols = int.tryParse(value.substring(5));
          if (cols != null) ref.read(imageGridProvider.notifier).setColumns(cols);
        }
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem<String>(
          value: 'toggle_names',
          checked: grid.showNames,
          child: const Text('显示图片名称'),
        ),
        const PopupMenuDivider(),
        for (var cols = imageGridMinColumns; cols <= imageGridMaxColumns; cols++)
          CheckedPopupMenuItem<String>(
            value: 'cols:$cols',
            checked: grid.columns == cols,
            child: Text('$cols 列网格'),
          ),
      ],
    );
  }

  Widget _buildFab(BuildContext context) {
    switch (_tabIndex) {
      case 0:
        return ScrollAwareFab(
          key: const ValueKey('fab-bookmarks'),
          icon: const Icon(Icons.bookmark_add_rounded),
          label: '添加书签',
          extended: _fabExtended,
          onPressed: () => context.push(Routes.bookmarkNew),
        );
      case 1:
        return ScrollAwareFab(
          key: const ValueKey('fab-images'),
          icon: const Icon(Icons.add_photo_alternate_rounded),
          label: '上传图片',
          extended: _fabExtended,
          onPressed: () => pickAndUploadImages(context, ref),
        );
      default:
        return ScrollAwareFab(
          key: const ValueKey('fab-files'),
          icon: const Icon(Icons.upload_file_rounded),
          label: '上传文件',
          extended: _fabExtended,
          onPressed: () => pickAndUploadFiles(context, ref, folderId: null),
        );
    }
  }
}
