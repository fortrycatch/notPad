import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../widgets/widgets.dart';

/// 打开文件夹选择面板（用于移动文件 / 文件夹）。
///
/// 返回 `null` 表示用户取消；返回 `(folderId: null)` 表示选择「根目录」。
Future<({String? folderId})?> showFolderPickerSheet(
  BuildContext context, {
  String? currentFolderId,
  String? excludeFolderId,
  String title = '移动到…',
}) {
  return showModalBottomSheet<({String? folderId})>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FolderPickerSheet(
      currentFolderId: currentFolderId,
      excludeFolderId: excludeFolderId,
      title: title,
    ),
  );
}

class _TreeEntry {
  const _TreeEntry({
    required this.folder,
    required this.depth,
    required this.blocked,
  });

  final DriveFolder folder;
  final int depth;
  final bool blocked;
}

class _FolderPickerSheet extends ConsumerStatefulWidget {
  const _FolderPickerSheet({
    this.currentFolderId,
    this.excludeFolderId,
    required this.title,
  });

  final String? currentFolderId;
  final String? excludeFolderId;
  final String title;

  @override
  ConsumerState<_FolderPickerSheet> createState() => _FolderPickerSheetState();
}

class _FolderPickerSheetState extends ConsumerState<_FolderPickerSheet> {
  bool _hasSelection = false;
  String? _selectedFolderId;

  List<_TreeEntry> _buildTree(List<DriveFolder> folders) {
    final byParent = <String?, List<DriveFolder>>{};
    final ids = {for (final f in folders) f.id};
    for (final folder in folders) {
      // 若父节点缺失（异常孤儿节点），挂载到根级以便展示。
      final parentKey =
          folder.parentId != null && ids.contains(folder.parentId) ? folder.parentId : null;
      byParent.putIfAbsent(parentKey, () => []).add(folder);
    }
    for (final list in byParent.values) {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    // 计算禁止移动的子树（自身及全部后代）。
    final blockedIds = <String>{};
    if (widget.excludeFolderId != null) {
      final queue = <String>[widget.excludeFolderId!];
      while (queue.isNotEmpty) {
        final id = queue.removeLast();
        if (!blockedIds.add(id)) continue;
        for (final child in byParent[id] ?? const <DriveFolder>[]) {
          queue.add(child.id);
        }
      }
    }

    final result = <_TreeEntry>[];
    void visit(String? parentId, int depth, Set<String> visited) {
      for (final folder in byParent[parentId] ?? const <DriveFolder>[]) {
        if (!visited.add(folder.id)) continue;
        result.add(
          _TreeEntry(
            folder: folder,
            depth: depth,
            blocked: blockedIds.contains(folder.id),
          ),
        );
        visit(folder.id, depth + 1, visited);
      }
    }

    visit(null, 1, <String>{});
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(allFoldersProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canConfirm = _hasSelection && _selectedFolderId != widget.currentFolderId;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.md),
            child: Text(
              widget.title,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Flexible(
            child: AsyncBody(
              value: async,
              onRetry: () => ref.invalidate(allFoldersProvider),
              loading: const Padding(
                padding: EdgeInsets.all(Gaps.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
              builder: (folders) {
                final tree = _buildTree(folders);
                return ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
                  itemCount: tree.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final isCurrent = widget.currentFolderId == null;
                      final selected = _hasSelection && _selectedFolderId == null;
                      return _FolderPickerTile(
                        name: '根目录',
                        depth: 0,
                        isRoot: true,
                        selected: selected,
                        isCurrent: isCurrent,
                        blocked: false,
                        onTap: isCurrent
                            ? null
                            : () {
                                Haptics.tap();
                                setState(() {
                                  _hasSelection = true;
                                  _selectedFolderId = null;
                                });
                              },
                      );
                    }
                    final entry = tree[index - 1];
                    final isCurrent = widget.currentFolderId == entry.folder.id;
                    final selected = _hasSelection && _selectedFolderId == entry.folder.id;
                    final disabled = entry.blocked || isCurrent;
                    return _FolderPickerTile(
                      name: entry.folder.name,
                      depth: entry.depth,
                      isRoot: false,
                      selected: selected,
                      isCurrent: isCurrent,
                      blocked: entry.blocked,
                      onTap: disabled
                          ? null
                          : () {
                              Haptics.tap();
                              setState(() {
                                _hasSelection = true;
                                _selectedFolderId = entry.folder.id;
                              });
                            },
                    );
                  },
                );
              },
            ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xl, Gaps.md, Gaps.xl, Gaps.md),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  Gaps.h12,
                  Expanded(
                    child: FilledButton(
                      onPressed: canConfirm
                          ? () => Navigator.of(context).pop((folderId: _selectedFolderId))
                          : null,
                      style: FilledButton.styleFrom(
                        disabledBackgroundColor: scheme.surfaceContainerHighest,
                      ),
                      child: const Text('移动到此处'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderPickerTile extends StatelessWidget {
  const _FolderPickerTile({
    required this.name,
    required this.depth,
    required this.isRoot,
    required this.selected,
    required this.isCurrent,
    required this.blocked,
    required this.onTap,
  });

  final String name;
  final int depth;
  final bool isRoot;
  final bool selected;
  final bool isCurrent;
  final bool blocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final clampedDepth = depth.clamp(0, 6);
    final leftIndent = Gaps.md + clampedDepth * 20.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: Radii.mdAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Opacity(
            opacity: blocked ? 0.42 : 1.0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(leftIndent, 10, Gaps.md, 10),
              child: Row(
                children: [
                  if (depth > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: Gaps.xs),
                      child: Icon(
                        Icons.subdirectory_arrow_right_rounded,
                        size: 16,
                        color: scheme.outline,
                      ),
                    ),
                  Icon(
                    isRoot ? Icons.home_outlined : Icons.folder_rounded,
                    size: 22,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : isRoot
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                  ),
                  Gaps.h12,
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: selected || isRoot ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? scheme.onSecondaryContainer : scheme.onSurface,
                      ),
                    ),
                  ),
                  if (isCurrent)
                    Text(
                      '当前位置',
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
                    )
                  else if (blocked)
                    Text(
                      '不可选',
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
                    )
                  else if (selected)
                    Icon(Icons.check_circle_rounded, size: 20, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
