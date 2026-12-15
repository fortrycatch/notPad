import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import 'drive_browser.dart';
import 'drive_cache.dart';
import 'drive_upload.dart';

/// 网盘子文件夹页面。
class DriveFolderPage extends ConsumerStatefulWidget {
  const DriveFolderPage({super.key, required this.folderId});

  final String folderId;

  @override
  ConsumerState<DriveFolderPage> createState() => _DriveFolderPageState();
}

class _DriveFolderPageState extends ConsumerState<DriveFolderPage> {
  final _searchController = TextEditingController();
  final _debouncer = Debouncer(const Duration(milliseconds: 280));
  bool _searching = false;
  String _search = '';
  String _sort = 'time_desc';
  bool _fabExtended = true;
  String? _folderName;

  @override
  void dispose() {
    _debouncer.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searching = true);
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searching = false;
      _search = '';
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

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final viewMode = ref.watch(driveViewModeProvider);
    final title = _folderName ?? '文件夹';

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        appBar: _searching
            ? AppBar(
                leading: IconButton(
                  tooltip: '关闭搜索',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: _closeSearch,
                ),
                title: TextField(
                  controller: _searchController,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: '搜索文件或文件夹…',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (value) {
                    setState(() {});
                    _debouncer(() {
                      if (mounted) setState(() => _search = value.trim());
                    });
                  },
                  onSubmitted: (value) => setState(() => _search = value.trim()),
                ),
                actions: [
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      tooltip: '清空',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _search = '');
                      },
                    ),
                ],
              )
            : AppBar(
                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: '搜索',
                    icon: const Icon(Icons.search_rounded),
                    onPressed: _openSearch,
                  ),
                  if (canEdit)
                    IconButton(
                      tooltip: '新建文件夹',
                      icon: const Icon(Icons.create_new_folder_outlined),
                      onPressed: () =>
                          promptCreateDriveFolder(context, ref, parentId: widget.folderId),
                    ),
                  IconButton(
                    tooltip: viewMode == DriveViewMode.list ? '切换为网格视图' : '切换为列表视图',
                    icon: Icon(
                      viewMode == DriveViewMode.list
                          ? Icons.grid_view_rounded
                          : Icons.view_list_rounded,
                    ),
                    onPressed: () {
                      Haptics.tap();
                      ref.read(driveViewModeProvider.notifier).state =
                          viewMode == DriveViewMode.list ? DriveViewMode.grid : DriveViewMode.list;
                    },
                  ),
                  PopupMenuButton<String>(
                    tooltip: '排序',
                    icon: const Icon(Icons.sort_rounded),
                    onSelected: (value) {
                      if (value.startsWith('sort:')) {
                        Haptics.tap();
                        setState(() => _sort = value.substring(5));
                      }
                    },
                    itemBuilder: (_) => sortMenuItems(_sort),
                  ),
                ],
              ),
        floatingActionButton: canEdit
            ? ScrollAwareFab(
                heroTag: 'drive-folder-fab-${widget.folderId}',
                icon: const Icon(Icons.upload_file_rounded),
                label: '上传文件',
                extended: _fabExtended,
                onPressed: () => pickAndUploadFiles(context, ref, folderId: widget.folderId),
              )
            : null,
        body: NotificationListener<UserScrollNotification>(
          onNotification: _onUserScroll,
          child: DriveBrowser(
            folderId: widget.folderId,
            search: _search,
            searching: _searching,
            sort: _sort,
            nested: false,
            onFolderLoaded: (folder) {
              if (folder != null && folder.name != _folderName) {
                setState(() => _folderName = folder.name);
              }
            },
          ),
        ),
      ),
    );
  }
}
