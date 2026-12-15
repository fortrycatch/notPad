import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../widgets/widgets.dart';
import 'picker_views.dart';

/// 通用资源选择器：供待办引用、笔记编辑器插入资源卡片使用。
///
/// 选中后通过 `Navigator.of(context).pop(TodoRef(...))` 返回结果。
class ResourcePickerPage extends ConsumerStatefulWidget {
  const ResourcePickerPage({super.key, required this.type});

  /// note | image | file | bookmark
  final String type;

  @override
  ConsumerState<ResourcePickerPage> createState() => _ResourcePickerPageState();
}

class _ResourcePickerPageState extends ConsumerState<ResourcePickerPage> {
  final _searchController = TextEditingController();
  final _debouncer = Debouncer(const Duration(milliseconds: 300));
  String _search = '';

  bool get _isSupported => const {'note', 'image', 'file', 'bookmark'}.contains(widget.type);

  String get _title => switch (widget.type) {
        'note' => '选择笔记',
        'image' => '选择图片',
        'file' => '选择文件',
        'bookmark' => '选择书签',
        _ => '选择资源',
      };

  String get _searchHint => switch (widget.type) {
        'note' => '搜索笔记标题或正文…',
        'image' => '搜索图片名称…',
        'file' => '搜索全部网盘文件…',
        'bookmark' => '搜索书签标题或链接…',
        _ => '搜索…',
      };

  @override
  void dispose() {
    _debouncer.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {});
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _debouncer.dispose();
      if (_search.isNotEmpty) setState(() => _search = '');
      return;
    }
    _debouncer(() {
      if (!mounted) return;
      if (_search != trimmed) setState(() => _search = trimmed);
    });
  }

  void _clearSearch() {
    _debouncer.dispose();
    _searchController.clear();
    setState(() => _search = '');
  }

  void _pick(TodoRef refItem) {
    Haptics.tap();
    Navigator.of(context).pop(refItem);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: !_isSupported
          ? const EmptyView(
              icon: Icons.error_outline_rounded,
              title: '不支持的资源类型',
              message: '请返回重试',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.md),
                  child: SearchBar(
                    controller: _searchController,
                    hintText: _searchHint,
                    onChanged: _onSearchChanged,
                    constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
                    leading: Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                    trailing: [
                      if (_searchController.text.isNotEmpty)
                        IconButton(
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: _clearSearch,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: switch (widget.type) {
                    'note' => NotesPickerView(search: _search, onPick: _pick),
                    'image' => ImagesPickerView(search: _search, onPick: _pick),
                    'file' => FilesPickerView(
                        search: _search,
                        onPick: _pick,
                        onClearSearch: _clearSearch,
                      ),
                    'bookmark' => BookmarksPickerView(search: _search, onPick: _pick),
                    _ => const SizedBox.shrink(),
                  },
                ),
              ],
            ),
    );
  }
}
