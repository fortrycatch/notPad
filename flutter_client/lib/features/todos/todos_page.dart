import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/shell.dart';
import '../../providers/todo_selection.dart';
import '../../widgets/widgets.dart';
import 'list_chips.dart';
import 'list_editor_sheet.dart';
import 'quick_add_bar.dart';
import 'todo_colors.dart';
import 'todo_editor_sheet.dart';
import 'todo_tile.dart';

class TodosPage extends ConsumerStatefulWidget {
  const TodosPage({super.key, this.initialListId});

  final String? initialListId;

  @override
  ConsumerState<TodosPage> createState() => _TodosPageState();
}

class _TodosPageState extends ConsumerState<TodosPage> {
  final _scrollController = ScrollController();
  final _pendingEndKey = GlobalKey();
  final _holding = <String>{};
  final _exiting = <String>{};
  final _timers = <String, List<Timer>>{};

  String? _pendingInitialListId;
  String? _activeListId;
  bool _doneExpanded = true;
  bool _clearingDone = false;
  int _tempSeq = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialListId?.trim();
    if (initial != null && initial.isNotEmpty) {
      _pendingInitialListId = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedTodoListProvider.notifier).select(initial);
      });
    }
  }

  @override
  void didUpdateWidget(covariant TodosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialListId?.trim();
    if (next != null && next.isNotEmpty && next != oldWidget.initialListId?.trim()) {
      _pendingInitialListId = next;
      _clearTransitions();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedTodoListProvider.notifier).select(next);
      });
    }
  }

  @override
  void dispose() {
    _clearTransitions();
    _scrollController.dispose();
    super.dispose();
  }

  void _clearTransitions() {
    for (final list in _timers.values) {
      for (final timer in list) {
        timer.cancel();
      }
    }
    _timers.clear();
    _holding.clear();
    _exiting.clear();
  }

  void _cancelItemTimers(String itemId) {
    final timers = _timers.remove(itemId);
    if (timers == null) return;
    for (final timer in timers) {
      timer.cancel();
    }
  }

  void _scrollToPendingEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _pendingEndKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: Motion.medium2,
          curve: Motion.emphasized,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  // ─── 清单操作 ──────────────────────────────────────────────

  void _selectList(String id) {
    if (_activeListId == id && _pendingInitialListId == null) return;
    setState(() {
      _pendingInitialListId = null;
      _clearTransitions();
    });
    ref.read(selectedTodoListProvider.notifier).select(id);
  }

  Future<void> _createList() async {
    await showTodoListSheet(
      context,
      title: '新建清单',
      onSubmit: (name, color) async {
        final created = await ref.read(apiProvider).todo.createList(name: name, color: color);
        _pendingInitialListId = null;
        bumpRevision(ref, const [ContentKind.todos]);
        await ref.read(selectedTodoListProvider.notifier).select(created.id);
      },
    );
  }

  Future<void> _editList(TodoList list, {String? title, bool focusName = true}) async {
    await showTodoListSheet(
      context,
      initial: list,
      title: title ?? '编辑清单',
      focusName: focusName,
      onSubmit: (name, color) async {
        await ref.read(apiProvider).todo.updateList(id: list.id, name: name, color: color);
        bumpRevision(ref, const [ContentKind.todos]);
      },
    );
  }

  Future<void> _deleteList(TodoList list, List<TodoList> allLists) async {
    final ok = await confirm(
      context,
      title: '删除清单「${list.name}」？',
      message: '将同时删除该清单中的所有待办事项，此操作不可恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).todo.deleteList(list.id);
        final remaining = allLists.where((l) => l.id != list.id).toList();
        final nextId = remaining.isEmpty ? null : remaining.first.id;
        if (_activeListId == list.id) {
          _pendingInitialListId = null;
          _clearTransitions();
          await ref.read(selectedTodoListProvider.notifier).select(nextId);
        }
        bumpRevision(ref, const [ContentKind.todos]);
      },
      success: '已删除清单',
    );
  }

  void _showListChipActions(TodoList list, List<TodoList> allLists) {
    showActions(
      context,
      title: list.name,
      [
        SheetAction(
          icon: Icons.drive_file_rename_outline_rounded,
          label: '重命名',
          onTap: () => _editList(list, title: '重命名清单', focusName: true),
        ),
        SheetAction(
          icon: Icons.palette_outlined,
          label: '修改颜色',
          onTap: () => _editList(list, title: '修改清单颜色', focusName: false),
        ),
        SheetAction(
          icon: Icons.delete_outline_rounded,
          label: '删除清单',
          subtitle: '同时删除其中的所有待办',
          destructive: true,
          onTap: () => _deleteList(list, allLists),
        ),
      ],
    );
  }

  void _showCurrentListMenu(
    TodoList list,
    List<TodoList> allLists,
    List<TodoItem> doneItems,
  ) {
    showActions(
      context,
      title: list.name,
      [
        SheetAction(
          icon: Icons.edit_outlined,
          label: '编辑清单',
          subtitle: '修改名称与颜色',
          onTap: () => _editList(list),
        ),
        SheetAction(
          icon: Icons.playlist_add_rounded,
          label: '新建清单',
          onTap: _createList,
        ),
        if (doneItems.isNotEmpty)
          SheetAction(
            icon: Icons.delete_sweep_outlined,
            label: '清除已完成 (${doneItems.length})',
            destructive: true,
            onTap: () => _clearCompleted(list.id, doneItems),
          ),
        SheetAction(
          icon: Icons.delete_outline_rounded,
          label: '删除清单',
          subtitle: '同时删除其中的所有待办',
          destructive: true,
          onTap: () => _deleteList(list, allLists),
        ),
      ],
    );
  }

  // ─── 待办操作 ──────────────────────────────────────────────

  Future<void> _quickAdd(String listId, String title) async {
    final api = ref.read(apiProvider);
    final tempId = 'temp-${DateTime.now().microsecondsSinceEpoch}-${_tempSeq++}';
    final now = DateTime.now();
    final tempItem = TodoItem(
      id: tempId,
      listId: listId,
      title: title,
      description: '',
      done: false,
      sortOrder: 0,
      createdAt: now,
      updatedAt: now,
    );

    if (_activeListId == listId) {
      ref.read(todoListProvider(listId).notifier).addLocal(tempItem);
      _scrollToPendingEnd();
    }

    try {
      final created = await api.todo.createItem(listId: listId, title: title);
      if (!mounted) return;
      if (_activeListId == listId) {
        final current = ref.read(todoListProvider(listId)).valueOrNull;
        if (current != null) {
          final replaced = [
            for (final it in current.items)
              if (it.id == tempId) created else it,
          ];
          ref.read(todoListProvider(listId).notifier).reorderLocal(replaced);
        }
      }
      ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted && _activeListId == listId) {
        ref.read(todoListProvider(listId).notifier).removeLocal(tempId);
        showError(context, error);
      }
    }
  }

  Future<void> _toggleDone(String listId, TodoItem item) async {
    if (item.id.startsWith('temp-')) return;

    // 勾选后尚在短暂保留期时再次点击 → 立即取消完成。
    if (_holding.contains(item.id)) {
      _cancelItemTimers(item.id);
      Haptics.tap();
      setState(() {
        _holding.remove(item.id);
        _exiting.remove(item.id);
      });
      try {
        await ref.read(todoListProvider(listId).notifier).setDone(item.id, false);
        if (mounted) ref.invalidate(activeTodosProvider);
      } catch (error) {
        if (mounted) showError(context, error);
      }
      return;
    }

    if (!item.done) {
      Haptics.success();
      setState(() => _holding.add(item.id));
      final notifier = ref.read(todoListProvider(listId).notifier);
      unawaited(
        notifier.setDone(item.id, true).then((_) {
          if (mounted) ref.invalidate(activeTodosProvider);
        }).catchError((Object error) {
          if (!mounted) return;
          _cancelItemTimers(item.id);
          setState(() {
            _holding.remove(item.id);
            _exiting.remove(item.id);
          });
          showError(context, error);
        }),
      );

      final exitTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted || !_holding.contains(item.id)) return;
        setState(() => _exiting.add(item.id));
      });
      final finishTimer = Timer(const Duration(milliseconds: 620), () {
        if (!mounted) return;
        _timers.remove(item.id);
        setState(() {
          _holding.remove(item.id);
          _exiting.remove(item.id);
        });
      });
      _timers[item.id] = [exitTimer, finishTimer];
      return;
    }

    Haptics.tap();
    try {
      await ref.read(todoListProvider(listId).notifier).setDone(item.id, false);
      if (mounted) ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// 右滑立即切换完成状态（卡片已被滑出，无需停留折叠）。
  Future<void> _swipeToggleDone(String listId, TodoItem item) async {
    _cancelItemTimers(item.id);
    _holding.remove(item.id);
    _exiting.remove(item.id);
    final nextDone = !item.done;
    if (nextDone) {
      Haptics.success();
    } else {
      Haptics.tap();
    }
    try {
      await ref.read(todoListProvider(listId).notifier).setDone(item.id, nextDone);
      if (mounted) ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// 左滑或编辑器内删除：先本地移除 + 撤销提示，未撤销再调用删除接口。
  Future<void> _deleteWithUndo(String listId, TodoItem item) async {
    Haptics.medium();
    _cancelItemTimers(item.id);
    _holding.remove(item.id);
    _exiting.remove(item.id);
    final api = ref.read(apiProvider);
    final removed = ref.read(todoListProvider(listId).notifier).removeLocal(item.id);
    if (removed == null) return;

    final undone = await showUndo(context, '已删除「${item.title}」');
    if (undone) {
      if (mounted && _activeListId == listId) {
        Haptics.tap();
        ref.read(todoListProvider(listId).notifier).restoreLocal(removed);
      }
      return;
    }

    try {
      await api.todo.deleteItem(item.id);
      if (mounted) ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted && _activeListId == listId) {
        ref.read(todoListProvider(listId).notifier).restoreLocal(removed);
        showError(context, error);
      }
    }
  }

  Future<void> _openEditor(
    String listId,
    TodoItem item,
    Color accentColor,
    bool canEdit,
  ) {
    return showTodoEditorSheet(
      context,
      item: item,
      accentColor: accentColor,
      canEdit: canEdit,
      onSave: (updated) async {
        await ref.read(apiProvider).todo.updateItem(
              id: updated.id,
              title: updated.title,
              description: updated.description,
              done: updated.done ? 1 : 0,
              refs: updated.refs,
            );
        if (!mounted) return;
        if (_activeListId == listId) {
          ref.read(todoListProvider(listId).notifier).updateLocal(updated);
        }
        ref.invalidate(activeTodosProvider);
      },
      onDelete: () => _deleteWithUndo(listId, item),
    );
  }

  Future<void> _reorderPending(
    String listId,
    TodoList data,
    List<TodoItem> pending,
    List<TodoItem> done,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex == newIndex || oldIndex < 0 || newIndex < 0) return;

    final previous = List<TodoItem>.of(data.items);
    final nextPending = List<TodoItem>.of(pending);
    final moved = nextPending.removeAt(oldIndex);
    nextPending.insert(newIndex.clamp(0, nextPending.length), moved);

    final changed = <TodoItem>[];
    final updatedPending = <TodoItem>[];
    for (var i = 0; i < nextPending.length; i++) {
      final current = nextPending[i];
      if (current.sortOrder != i) {
        final updated = current.copyWith(sortOrder: i);
        updatedPending.add(updated);
        if (!updated.id.startsWith('temp-')) changed.add(updated);
      } else {
        updatedPending.add(current);
      }
    }

    final notifier = ref.read(todoListProvider(listId).notifier);
    notifier.reorderLocal([...updatedPending, ...done]);
    if (changed.isEmpty) return;

    final api = ref.read(apiProvider);
    try {
      await Future.wait([
        for (final item in changed)
          api.todo.updateItem(id: item.id, sortOrder: item.sortOrder),
      ]);
      if (mounted) ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted && _activeListId == listId) {
        ref.read(todoListProvider(listId).notifier).reorderLocal(previous);
        showError(context, error);
      }
    }
  }

  Future<void> _clearCompleted(String listId, List<TodoItem> doneItems) async {
    if (_clearingDone || doneItems.isEmpty) return;
    final ok = await confirm(
      context,
      title: '清除已完成待办',
      message: '将永久删除当前清单中 ${doneItems.length} 条已完成待办，此操作不可恢复。',
      confirmLabel: '清除',
      destructive: true,
      icon: Icons.delete_sweep_outlined,
    );
    if (!ok || !mounted) return;

    setState(() => _clearingDone = true);
    final api = ref.read(apiProvider);
    final doneIds = doneItems.map((it) => it.id).toSet();
    final current = ref.read(todoListProvider(listId)).valueOrNull;
    if (current != null) {
      ref.read(todoListProvider(listId).notifier).reorderLocal(
            current.items.where((it) => !doneIds.contains(it.id)).toList(),
          );
    }

    try {
      await Future.wait([
        for (final item in doneItems) api.todo.deleteItem(item.id),
      ]);
      if (mounted) {
        Haptics.success();
        ref.invalidate(activeTodosProvider);
        showMessage(context, '已清除 ${doneItems.length} 条已完成待办');
      }
    } catch (error) {
      if (mounted) {
        ref.invalidate(todoListProvider(listId));
        ref.invalidate(activeTodosProvider);
        showError(context, error);
      }
    } finally {
      if (mounted) setState(() => _clearingDone = false);
    }
  }

  Future<void> _refresh(String? selectedId) async {
    try {
      final _ = await ref.refresh(todoListsProvider.future);
      if (selectedId != null && mounted) {
        final _ = await ref.refresh(todoListProvider(selectedId).future);
      }
      if (mounted) ref.invalidate(activeTodosProvider);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  // ─── 构建 ──────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // 再次点击「待办」tab 时平滑滚回顶部。
    ref.listen(tabReselectProvider, (_, next) {
      if (next.tab == HomeTab.todos) scrollToTop(_scrollController);
    });
    // 切换个人 / 群组空间时清理旧动画状态与路由预选。
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) {
      _pendingInitialListId = null;
      _clearTransitions();
    });

    final scheme = Theme.of(context).colorScheme;
    final canEdit = ref.watch(sessionProvider.select((s) => s.canEdit));
    final listsAsync = ref.watch(todoListsProvider);
    final savedId = ref.watch(selectedTodoListProvider);
    final lists = listsAsync.valueOrNull ?? const <TodoList>[];

    // 解析当前选中的清单，同时兼容路由参数 ?list= 与本地持久化的竞态。
    String? selectedId;
    if (listsAsync.hasValue) {
      final pending = _pendingInitialListId;
      if (pending != null) {
        if (lists.any((l) => l.id == pending)) {
          selectedId = pending;
          if (savedId == pending) {
            _pendingInitialListId = null;
          } else {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ref.read(selectedTodoListProvider.notifier).select(pending);
            });
          }
        } else {
          _pendingInitialListId = null;
          selectedId = ref.read(selectedTodoListProvider.notifier).resolve(lists);
        }
      } else {
        selectedId = ref.read(selectedTodoListProvider.notifier).resolve(lists);
        if (lists.isNotEmpty && selectedId != null && selectedId != savedId) {
          final resolved = selectedId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(selectedTodoListProvider.notifier).select(resolved);
          });
        }
      }
    }

    _activeListId = selectedId;
    final selectedList = selectedId == null
        ? null
        : lists.where((l) => l.id == selectedId).firstOrNull;
    final listAsync = selectedId == null ? null : ref.watch(todoListProvider(selectedId));
    final accentColor = todoAccentColor(selectedList?.color, scheme);

    final listData = listAsync?.valueOrNull;
    final doneForMenu = listData?.items
            .where((it) => it.done && !_holding.contains(it.id))
            .toList() ??
        const <TodoItem>[];

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _refresh(selectedId),
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverAppBar.medium(
                    title: Text(
                      selectedList?.name ?? '待办',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      if (canEdit && selectedList != null)
                        IconButton(
                          tooltip: '清单选项',
                          icon: const Icon(Icons.more_vert_rounded),
                          onPressed: () =>
                              _showCurrentListMenu(selectedList, lists, doneForMenu),
                        ),
                    ],
                  ),
                  if (listsAsync.isLoading && !listsAsync.hasValue) ...[
                    const SliverToBoxAdapter(child: _ChipsSkeleton()),
                    const _TodoSkeletonSliver(),
                  ] else if (listsAsync.hasError && !listsAsync.hasValue) ...[
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: ErrorView(
                        error: listsAsync.error!,
                        onRetry: () => ref.invalidate(todoListsProvider),
                      ),
                    ),
                  ] else if (lists.isEmpty) ...[
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyView(
                        icon: Icons.checklist_rounded,
                        title: '还没有待办清单',
                        message: canEdit ? '创建第一个清单，轻松梳理日常任务与计划' : '当前空间还没有待办清单',
                        action: canEdit
                            ? FilledButton.icon(
                                onPressed: _createList,
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('创建第一个清单'),
                              )
                            : null,
                      ),
                    ),
                  ] else ...[
                    SliverToBoxAdapter(
                      child: TodoListChips(
                        lists: lists,
                        selectedId: selectedId,
                        canEdit: canEdit,
                        onSelect: _selectList,
                        onLongPress: (list) => _showListChipActions(list, lists),
                        onCreate: _createList,
                      ),
                    ),
                    ..._buildListContentSlivers(
                      context: context,
                      listId: selectedId!,
                      listAsync: listAsync!,
                      accentColor: accentColor,
                      canEdit: canEdit,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (canEdit && selectedList != null)
            TodoQuickAddBar(
              accentColor: accentColor,
              onAdd: (title) => _quickAdd(selectedList.id, title),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildListContentSlivers({
    required BuildContext context,
    required String listId,
    required AsyncValue<TodoList> listAsync,
    required Color accentColor,
    required bool canEdit,
  }) {
    if (listAsync.isLoading && !listAsync.hasValue) {
      return const [_TodoSkeletonSliver()];
    }
    if (listAsync.hasError && !listAsync.hasValue) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            error: listAsync.error!,
            onRetry: () => ref.invalidate(todoListProvider(listId)),
          ),
        ),
      ];
    }

    final data = listAsync.requireValue;
    if (data.items.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyView(
            icon: Icons.task_alt_rounded,
            title: '清单还是空的',
            message: canEdit ? '在下方添加第一条待办' : '这个清单里还没有待办事项',
          ),
        ),
      ];
    }

    final pending = data.items
        .where((it) => !it.done || _holding.contains(it.id))
        .toList();
    final done = data.items
        .where((it) => it.done && !_holding.contains(it.id))
        .toList();
    final total = data.items.length;
    final doneCount = data.items.where((it) => it.done).length;

    return [
      SliverToBoxAdapter(
        child: _TodoProgressBar(
          doneCount: doneCount,
          total: total,
          accentColor: accentColor,
        ),
      ),
      if (pending.isNotEmpty)
        SliverReorderableList(
          itemCount: pending.length,
          onReorderStart: (_) => Haptics.medium(),
          onReorderItem: (oldIndex, newIndex) =>
              _reorderPending(listId, data, pending, done, oldIndex, newIndex),
          proxyDecorator: (child, index, animation) {
            return AnimatedBuilder(
              animation: animation,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(animation.value);
                final elevation = lerpDouble(0, 8, t)!;
                final scale = lerpDouble(1.0, 1.02, t)!;
                return Transform.scale(
                  scale: scale,
                  child: Material(
                    elevation: elevation,
                    color: Colors.transparent,
                    shadowColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.3),
                    borderRadius: Radii.lgAll,
                    child: child,
                  ),
                );
              },
              child: child,
            );
          },
          itemBuilder: (context, index) {
            final item = pending[index];
            final isTemp = item.id.startsWith('temp-');
            final isHolding = _holding.contains(item.id);
            final isExiting = _exiting.contains(item.id);
            return ReorderableDelayedDragStartListener(
              key: ValueKey(item.id),
              index: index,
              enabled: canEdit && !isTemp && !isHolding,
              child: TodoTile(
                item: item,
                visualDone: item.done || isHolding,
                accentColor: accentColor,
                canEdit: canEdit,
                exiting: isExiting,
                pendingSync: isTemp,
                enableSwipe: !isHolding,
                onToggle: () => _toggleDone(listId, item),
                onTap: () => _openEditor(listId, item, accentColor, canEdit),
                onSwipeComplete: () => _swipeToggleDone(listId, item),
                onSwipeDelete: () => _deleteWithUndo(listId, item),
              ),
            );
          },
        ),
      // 供快速添加后精准滚动可见的锚点（位于未完成分组末尾）。
      SliverToBoxAdapter(child: SizedBox(key: _pendingEndKey, height: 2)),
      if (pending.isEmpty && done.isNotEmpty)
        SliverToBoxAdapter(
          child: _AllDoneBanner(doneCount: done.length, accentColor: accentColor),
        ),
      if (done.isNotEmpty)
        SliverToBoxAdapter(
          child: _CompletedSectionHeader(
            count: done.length,
            expanded: _doneExpanded,
            canEdit: canEdit,
            clearing: _clearingDone,
            onToggleExpand: () {
              Haptics.tap();
              setState(() => _doneExpanded = !_doneExpanded);
            },
            onClearAll: () => _clearCompleted(listId, done),
          ),
        ),
      if (done.isNotEmpty)
        SliverToBoxAdapter(
          child: AnimatedSize(
            duration: Motion.medium2,
            curve: Motion.emphasized,
            alignment: Alignment.topCenter,
            child: _doneExpanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in done)
                        TodoTile(
                          key: ValueKey('done-${item.id}'),
                          item: item,
                          visualDone: true,
                          accentColor: accentColor,
                          canEdit: canEdit,
                          onToggle: () => _toggleDone(listId, item),
                          onTap: () => _openEditor(listId, item, accentColor, canEdit),
                          onSwipeComplete: () => _swipeToggleDone(listId, item),
                          onSwipeDelete: () => _deleteWithUndo(listId, item),
                        ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: Gaps.xl)),
    ];
  }
}

// ─── 顶部进度条 ────────────────────────────────────────────────

class _TodoProgressBar extends StatelessWidget {
  const _TodoProgressBar({
    required this.doneCount,
    required this.total,
    required this.accentColor,
  });

  final int doneCount;
  final int total;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = total == 0 ? 0.0 : (doneCount / total).clamp(0.0, 1.0);
    final percent = (progress * 100).round();

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '已完成 $doneCount / $total',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '$percent%',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: progress >= 1 ? accentColor : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Gaps.v8,
          TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: Motion.medium3,
            curve: Motion.emphasized,
            builder: (context, value, _) {
              return ClipRRect(
                borderRadius: Radii.smAll,
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  color: accentColor,
                  backgroundColor: accentColor.withValues(alpha: 0.14),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─── 全部完成轻量庆祝态 ────────────────────────────────────────

class _AllDoneBanner extends StatelessWidget {
  const _AllDoneBanner({required this.doneCount, required this.accentColor});

  final int doneCount;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xl, Gaps.page, Gaps.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.35, end: 1.0),
            duration: Motion.long2,
            curve: Curves.elasticOut,
            builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_rounded,
                size: 40,
                color: accentColor,
              ),
            ),
          ),
          Gaps.v12,
          Text(
            '全部完成！',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          Gaps.v4,
          Text(
            '本清单中的 $doneCount 项待办均已完成',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ─── 「已完成 (n)」可折叠头部 ──────────────────────────────────

class _CompletedSectionHeader extends StatelessWidget {
  const _CompletedSectionHeader({
    required this.count,
    required this.expanded,
    required this.canEdit,
    required this.clearing,
    required this.onToggleExpand,
    required this.onClearAll,
  });

  final int count;
  final bool expanded;
  final bool canEdit;
  final bool clearing;
  final VoidCallback onToggleExpand;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md, Gaps.xs),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onToggleExpand,
              borderRadius: Radii.smAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.xs, vertical: Gaps.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0.0,
                      duration: Motion.medium1,
                      curve: Motion.standard,
                      child: Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Gaps.h8,
                    Text(
                      '已完成 ($count)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (canEdit)
            TextButton(
              onPressed: clearing ? null : onClearAll,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
              ),
              child: clearing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('清除已完成'),
            ),
        ],
      ),
    );
  }
}

// ─── 骨架屏 ────────────────────────────────────────────────────

class _ChipsSkeleton extends StatelessWidget {
  const _ChipsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: SizedBox(
        height: 52,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: Gaps.sm),
          itemCount: 4,
          separatorBuilder: (_, _) => Gaps.h8,
          itemBuilder: (_, index) => SkeletonBox(
            width: index.isEven ? 84 : 68,
            height: 34,
            radius: Radii.sm,
          ),
        ),
      ),
    );
  }
}

class _TodoSkeletonSliver extends StatelessWidget {
  const _TodoSkeletonSliver();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, Gaps.xl),
      sliver: SliverToBoxAdapter(
        child: Shimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  SkeletonBox(width: 96, height: 14),
                  Spacer(),
                  SkeletonBox(width: 32, height: 14),
                ],
              ),
              Gaps.v8,
              const SkeletonBox(height: 6, radius: Radii.sm),
              Gaps.v16,
              for (var i = 0; i < 6; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: 14),
                    decoration: BoxDecoration(
                      borderRadius: Radii.lgAll,
                      border: Border.all(color: scheme.surfaceContainerHighest),
                    ),
                    child: Row(
                      children: [
                        const SkeletonBox(width: 24, height: 24, shape: BoxShape.circle),
                        Gaps.h12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SkeletonBox(width: i.isEven ? 180 : 132, height: 15),
                              if (i % 3 == 0) ...[
                                Gaps.v8,
                                const SkeletonBox(width: 220, height: 11),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
