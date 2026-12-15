import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../router/navigation.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'check_circle.dart';
import 'todo_colors.dart';

/// 弹出待办编辑 / 详情底部面板（支持键盘跟随）。
Future<void> showTodoEditorSheet(
  BuildContext context, {
  required TodoItem item,
  required Color accentColor,
  required bool canEdit,
  required Future<void> Function(TodoItem updated) onSave,
  required VoidCallback onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => _TodoEditorSheet(
      item: item,
      accentColor: accentColor,
      canEdit: canEdit,
      onSave: onSave,
      onDelete: onDelete,
    ),
  );
}

class _TodoEditorSheet extends StatefulWidget {
  const _TodoEditorSheet({
    required this.item,
    required this.accentColor,
    required this.canEdit,
    required this.onSave,
    required this.onDelete,
  });

  final TodoItem item;
  final Color accentColor;
  final bool canEdit;
  final Future<void> Function(TodoItem updated) onSave;
  final VoidCallback onDelete;

  @override
  State<_TodoEditorSheet> createState() => _TodoEditorSheetState();
}

class _TodoEditorSheetState extends State<_TodoEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  late bool _done;
  late final List<TodoRef> _refs;
  bool _saving = false;

  bool get _canSave => widget.canEdit && !_saving && _titleController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item.title);
    _descController = TextEditingController(text: widget.item.description);
    _done = widget.item.done;
    _refs = List<TodoRef>.of(widget.item.refs);
    _titleController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _pickRef() async {
    FocusScope.of(context).unfocus();
    final type = await _showRefTypePicker(context);
    if (type == null || !mounted) return;
    final picked = await context.push<TodoRef>(Routes.pick(type));
    if (picked == null || !mounted) return;
    final exists = _refs.any((r) => r.type == picked.type && r.refId == picked.refId);
    if (exists) {
      showMessage(context, '该资源已在引用列表中');
      return;
    }
    Haptics.tap();
    setState(() => _refs.add(picked));
  }

  Future<void> _save() async {
    if (!_canSave) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final updated = widget.item.copyWith(
      title: _titleController.text.trim(),
      description: _descController.text.trimRight(),
      done: _done,
      refs: List<TodoRef>.unmodifiable(_refs),
    );
    try {
      await widget.onSave(updated);
      Haptics.success();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        showError(context, error);
        setState(() => _saving = false);
      }
    }
  }

  void _delete() {
    Navigator.of(context).pop();
    widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final effectiveAccent = widget.item.color != null && widget.item.color!.trim().isNotEmpty
        ? todoAccentColor(widget.item.color, scheme)
        : widget.accentColor;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.xl, Gaps.sm),
                child: Row(
                  children: [
                    CheckCircle(
                      checked: _done,
                      accentColor: effectiveAccent,
                      onTap: widget.canEdit && !_saving
                          ? () {
                              Haptics.tap();
                              setState(() => _done = !_done);
                            }
                          : null,
                    ),
                    Gaps.h4,
                    Expanded(
                      child: Text(
                        widget.canEdit ? '编辑待办' : '待办详情',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (_done)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: effectiveAccent.withValues(alpha: 0.14),
                          borderRadius: Radii.smAll,
                        ),
                        child: Text(
                          '已完成',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: effectiveAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(Gaps.xl, Gaps.xs, Gaps.xl, Gaps.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.canEdit) ...[
                        TextField(
                          controller: _titleController,
                          enabled: !_saving,
                          maxLength: 512,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: '标题',
                            hintText: '需要做什么？',
                            counterText: '',
                          ),
                        ),
                        Gaps.v12,
                        TextField(
                          controller: _descController,
                          enabled: !_saving,
                          maxLength: 4000,
                          minLines: 3,
                          maxLines: 7,
                          keyboardType: TextInputType.multiline,
                          decoration: const InputDecoration(
                            labelText: '描述',
                            hintText: '补充详情、备注或步骤…',
                            alignLabelWithHint: true,
                            counterText: '',
                          ),
                        ),
                      ] else ...[
                        Text(
                          widget.item.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            decoration: _done ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        if (widget.item.description.trim().isNotEmpty) ...[
                          Gaps.v12,
                          Container(
                            padding: const EdgeInsets.all(Gaps.md),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: Radii.mdAll,
                            ),
                            child: SelectableText(
                              widget.item.description.trim(),
                              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                            ),
                          ),
                        ],
                      ],
                      Gaps.v16,
                      Row(
                        children: [
                          Icon(Icons.link_rounded, size: 18, color: scheme.primary),
                          Gaps.h8,
                          Text(
                            _refs.isEmpty ? '关联资源' : '关联资源 (${_refs.length})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          if (widget.canEdit)
                            TextButton.icon(
                              onPressed: _saving ? null : _pickRef,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('添加'),
                            ),
                        ],
                      ),
                      if (_refs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                          child: Text(
                            widget.canEdit ? '可关联笔记、图片、文件或书签，点击直达' : '暂无关联资源',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else ...[
                        Gaps.v4,
                        for (final refItem in _refs)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Gaps.sm),
                            child: _RefEditorRow(
                              refItem: refItem,
                              canEdit: widget.canEdit && !_saving,
                              onOpen: () {
                                Haptics.tap();
                                openTodoRef(context, refItem);
                              },
                              onRemove: () {
                                Haptics.tap();
                                setState(() => _refs.remove(refItem));
                              },
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (widget.canEdit) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.sm, Gaps.xl, Gaps.md),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: _saving ? null : _delete,
                        style: TextButton.styleFrom(foregroundColor: scheme.error),
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        label: const Text('删除'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        child: const Text('取消'),
                      ),
                      Gaps.h8,
                      FilledButton(
                        onPressed: _canSave ? _save : null,
                        child: _saving
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : const Text('保存'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RefEditorRow extends StatelessWidget {
  const _RefEditorRow({
    required this.refItem,
    required this.canEdit,
    required this.onOpen,
    required this.onRemove,
  });

  final TodoRef refItem;
  final bool canEdit;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = typeColor(scheme, refItem.type);
    final isImage = (refItem.type == 'image' ||
            (refItem.type == 'bookmark' && refItem.bookmarkType == 'image')) &&
        (refItem.url?.isNotEmpty ?? false);

    Widget leading;
    if (isImage) {
      leading = ClipRRect(
        borderRadius: Radii.smAll,
        child: CachedNetworkImage(
          imageUrl: thumbnailUrl(refItem.url!, width: 120),
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => _IconBadge(icon: todoRefIcon(refItem), color: color),
        ),
      );
    } else if (refItem.type == 'file') {
      leading = FileTypeIcon(name: refItem.title, mime: refItem.mimeType ?? '', size: 40);
    } else {
      leading = _IconBadge(icon: todoRefIcon(refItem), color: color);
    }

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: Radii.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.sm, Gaps.xs, Gaps.sm),
          child: Row(
            children: [
              leading,
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      refItem.title.trim().isEmpty ? typeLabel(refItem.type) : refItem.title.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    Text(
                      todoRefKindLabel(refItem),
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                IconButton(
                  tooltip: '移除引用',
                  icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
                  onPressed: onRemove,
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: Gaps.sm),
                  child: Icon(Icons.chevron_right_rounded, size: 20, color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: Radii.smAll,
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

Future<String?> _showRefTypePicker(BuildContext context) {
  const options = <(String type, String label, String subtitle)>[
    ('note', '引用笔记', '从笔记库中选择一篇笔记'),
    ('image', '引用图片', '从图床中选择一张图片'),
    ('file', '引用文件', '从网盘中选择一个文件'),
    ('bookmark', '引用书签', '从书签收藏中选择一条书签'),
  ];

  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: Gaps.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.sm),
                child: Text('选择关联资源类型', style: theme.textTheme.titleMedium),
              ),
              for (final (type, label, subtitle) in options)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.xl),
                  leading: _IconBadge(
                    icon: typeIcon(type, filled: true),
                    color: typeColor(scheme, type),
                  ),
                  title: Text(label),
                  subtitle: Text(subtitle),
                  onTap: () {
                    Haptics.tap();
                    Navigator.of(sheetContext).pop(type);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}
