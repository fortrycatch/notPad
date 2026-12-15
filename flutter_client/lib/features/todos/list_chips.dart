import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../widgets/widgets.dart';
import 'todo_colors.dart';

/// 横向滚动的待办清单选择条。
///
/// 每个清单显示「清单色点 + 名称」的 ChoiceChip，长按弹出重命名/改色/删除菜单，
/// 末尾附带「新建清单」按钮（只读成员隐藏）。
class TodoListChips extends StatefulWidget {
  const TodoListChips({
    super.key,
    required this.lists,
    required this.selectedId,
    required this.canEdit,
    required this.onSelect,
    required this.onLongPress,
    required this.onCreate,
  });

  final List<TodoList> lists;
  final String? selectedId;
  final bool canEdit;
  final ValueChanged<String> onSelect;
  final ValueChanged<TodoList> onLongPress;
  final VoidCallback onCreate;

  @override
  State<TodoListChips> createState() => _TodoListChipsState();
}

class _TodoListChipsState extends State<TodoListChips> {
  final _keys = <String, GlobalKey>{};

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _ensureSelectedVisible();
  }

  @override
  void didUpdateWidget(covariant TodoListChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 清理已删除清单的 key。
    final validIds = widget.lists.map((l) => l.id).toSet();
    _keys.removeWhere((id, _) => !validIds.contains(id));

    if (oldWidget.selectedId != widget.selectedId) {
      _ensureSelectedVisible();
    }
  }

  void _ensureSelectedVisible() {
    final id = widget.selectedId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _keys[id]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: Motion.medium2,
        curve: Motion.emphasized,
        alignment: 0.35,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totalCount = widget.lists.length + (widget.canEdit ? 1 : 0);

    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: Gaps.xs),
        itemCount: totalCount,
        separatorBuilder: (_, _) => Gaps.h8,
        itemBuilder: (context, index) {
          if (index == widget.lists.length) {
            return Center(
              child: ActionChip(
                avatar: Icon(Icons.add_rounded, size: 18, color: scheme.primary),
                label: Text(
                  '新建清单',
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
                backgroundColor: scheme.primaryContainer.withValues(alpha: 0.25),
                onPressed: () {
                  Haptics.tap();
                  widget.onCreate();
                },
              ),
            );
          }

          final list = widget.lists[index];
          final selected = list.id == widget.selectedId;
          final dotColor = todoDotColor(list.color, scheme);

          return Center(
            key: _keyFor(list.id),
            child: GestureDetector(
              onLongPress: widget.canEdit
                  ? () {
                      Haptics.medium();
                      widget.onLongPress(list);
                    }
                  : null,
              child: ChoiceChip(
                selected: selected,
                showCheckmark: false,
                selectedColor: scheme.secondaryContainer,
                backgroundColor: scheme.surfaceContainerLow,
                side: selected
                    ? BorderSide(color: dotColor.withValues(alpha: 0.45))
                    : BorderSide(color: scheme.outlineVariant),
                avatar: AnimatedContainer(
                  duration: Motion.short4,
                  width: 14,
                  height: 14,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? dotColor.withValues(alpha: 0.22) : Colors.transparent,
                  ),
                  child: ColorDot(color: dotColor, size: selected ? 9 : 8),
                ),
                label: Text(
                  list.name,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected ? scheme.onSecondaryContainer : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                onSelected: (_) {
                  if (selected) return;
                  Haptics.tap();
                  widget.onSelect(list.id);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
