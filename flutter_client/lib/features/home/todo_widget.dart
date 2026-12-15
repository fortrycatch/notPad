import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';

/// 首页待办小组件：展示跨清单前 5 条未完成待办，支持勾选完成（可撤销）与底部内联添加。
class HomeTodoWidget extends ConsumerStatefulWidget {
  const HomeTodoWidget({super.key});

  @override
  ConsumerState<HomeTodoWidget> createState() => _HomeTodoWidgetState();
}

class _HomeTodoWidgetState extends ConsumerState<HomeTodoWidget> {
  final _inputController = TextEditingController();
  final _checkingIds = <String>{};
  final _collapsingIds = <String>{};
  final _hiddenIds = <String>{};
  final _committedIds = <String>{};
  final _actionTokens = <String, int>{};
  int _tokenSeed = 0;
  bool _adding = false;
  bool _hasInput = false;

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final nonEmpty = _inputController.text.trim().isNotEmpty;
    if (nonEmpty != _hasInput) setState(() => _hasInput = nonEmpty);
  }

  void _resetLocalState() {
    setState(() {
      _checkingIds.clear();
      _collapsingIds.clear();
      _hiddenIds.clear();
      _committedIds.clear();
      _actionTokens.clear();
    });
  }

  Future<void> _completeItem(ActiveTodoItem entry) async {
    final id = entry.item.id;
    if (_checkingIds.contains(id) || _collapsingIds.contains(id) || _hiddenIds.contains(id)) return;

    final token = ++_tokenSeed;
    _actionTokens[id] = token;
    final api = ref.read(apiProvider);
    final container = ProviderScope.containerOf(context);

    Haptics.medium();
    setState(() => _checkingIds.add(id));

    // 先展示圆形勾选与删除线动效，再淡出收起。
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (!mounted || _actionTokens[id] != token) return;

    setState(() => _collapsingIds.add(id));

    // 淡出收起结束后从可见槽位移除，使下一条待办或庆祝态自然承接。
    Timer(Motion.medium1, () {
      if (!mounted || _actionTokens[id] != token) return;
      setState(() {
        _checkingIds.remove(id);
        _collapsingIds.remove(id);
        _hiddenIds.add(id);
      });
    });

    final undone = await showUndo(context, '已完成「${entry.item.title}」');
    if (undone) {
      if (!mounted) return;
      _actionTokens.remove(id);
      setState(() {
        _checkingIds.remove(id);
        _collapsingIds.remove(id);
        _hiddenIds.remove(id);
      });
      Haptics.tap();
      return;
    }

    try {
      await api.todo.updateItem(id: id, done: 1);
      _committedIds.add(id);
      bumpRevision(container, const [ContentKind.todos]);
    } catch (error) {
      _actionTokens.remove(id);
      if (mounted) {
        setState(() {
          _checkingIds.remove(id);
          _collapsingIds.remove(id);
          _hiddenIds.remove(id);
        });
        showError(context, error);
      }
    }
  }

  Future<void> _addQuickTodo() async {
    final title = _inputController.text.trim();
    if (title.isEmpty || _adding) return;

    final api = ref.read(apiProvider);
    final container = ProviderScope.containerOf(context);
    setState(() => _adding = true);

    try {
      String? targetListId = ref.read(activeTodosProvider).valueOrNull?.lists.firstOrNull?.id;
      if (targetListId == null) {
        final lists = await api.todo.listLists();
        if (lists.isNotEmpty) {
          targetListId = lists.first.id;
        } else {
          final created = await api.todo.createList(name: '待办', color: '#2196f3');
          targetListId = created.id;
        }
      }
      await api.todo.createItem(listId: targetListId, title: title);
      if (!mounted) return;
      _inputController.clear();
      Haptics.success();
      bumpRevision(container, const [ContentKind.todos]);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) => _resetLocalState());
    ref.listen(activeTodosProvider, (_, next) {
      final data = next.valueOrNull;
      if (data == null || _committedIds.isEmpty) return;
      final serverIds = {for (final item in data.items) item.item.id};
      final doneSynced = _committedIds.where((id) => !serverIds.contains(id)).toList();
      if (doneSynced.isEmpty) return;
      setState(() {
        for (final id in doneSynced) {
          _committedIds.remove(id);
          _hiddenIds.remove(id);
          _actionTokens.remove(id);
        }
      });
    });

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEdit = ref.watch(sessionProvider.select((s) => s.canEdit));
    final async = ref.watch(activeTodosProvider);
    final data = async.valueOrNull;

    final dismissedCount = data == null
        ? 0
        : data.items
            .where((it) => _collapsingIds.contains(it.item.id) || _hiddenIds.contains(it.item.id))
            .length;
    final displayTotal = data == null ? 0 : (data.totalActive - dismissedCount).clamp(0, 999999);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.sm, Gaps.sm, Gaps.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: typeColor(scheme, 'todo'),
                ),
                Gaps.h8,
                Expanded(
                  child: Text(
                    displayTotal > 0 ? '待办 · $displayTotal' : '待办',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => context.go(Routes.todos),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('全部'),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                ),
              ],
            ),
            AnimatedSwitcher(
              duration: Motion.medium1,
              switchInCurve: Motion.emphasizedDecelerate,
              switchOutCurve: Motion.emphasizedAccelerate,
              child: _buildBody(context, async, canEdit),
            ),
            if (canEdit) ...[
              Gaps.v4,
              Padding(
                padding: const EdgeInsets.only(right: Gaps.sm),
                child: _QuickAddBar(
                  controller: _inputController,
                  adding: _adding,
                  hasInput: _hasInput,
                  onSubmit: _addQuickTodo,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AsyncValue<ActiveTodos> async, bool canEdit) {
    final data = async.valueOrNull;
    if (data == null && async.isLoading) {
      return const _TodoSkeleton(key: ValueKey('loading'));
    }
    if (data == null && async.hasError) {
      return Padding(
        key: const ValueKey('error'),
        padding: const EdgeInsets.fromLTRB(0, Gaps.sm, Gaps.sm, Gaps.sm),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: Theme.of(context).colorScheme.error),
            Gaps.h8,
            Expanded(
              child: Text(
                friendlyError(async.error!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(activeTodosProvider),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    final visible = (data?.items ?? const <ActiveTodoItem>[])
        .where((entry) => !_hiddenIds.contains(entry.item.id))
        .take(5)
        .toList();

    if (visible.isEmpty) {
      return _AllDoneBanner(key: const ValueKey('empty'), canEdit: canEdit);
    }

    return Column(
      key: const ValueKey('list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in visible)
          _AnimatedTodoRow(
            key: ValueKey(entry.item.id),
            entry: entry,
            checked: _checkingIds.contains(entry.item.id) || _collapsingIds.contains(entry.item.id),
            collapsing: _collapsingIds.contains(entry.item.id),
            canEdit: canEdit,
            onCheck: () => _completeItem(entry),
            onTap: () => context.go(Routes.todoList(entry.item.listId)),
          ),
      ],
    );
  }
}

class _AnimatedTodoRow extends StatelessWidget {
  const _AnimatedTodoRow({
    super.key,
    required this.entry,
    required this.checked,
    required this.collapsing,
    required this.canEdit,
    required this.onCheck,
    required this.onTap,
  });

  final ActiveTodoItem entry;
  final bool checked;
  final bool collapsing;
  final bool canEdit;
  final VoidCallback onCheck;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final listColor = parseHexColor(entry.listColor) ?? scheme.primary;
    final checkColor = parseHexColor(entry.item.color) ?? listColor;

    return ClipRect(
      child: AnimatedAlign(
        duration: Motion.medium1,
        curve: Motion.emphasized,
        alignment: Alignment.topCenter,
        heightFactor: collapsing ? 0 : 1,
        child: AnimatedOpacity(
          duration: collapsing ? Motion.medium1 : Motion.short4,
          curve: Motion.standard,
          opacity: collapsing ? 0 : (checked ? 0.52 : 1),
          child: Padding(
            padding: const EdgeInsets.only(right: Gaps.sm),
            child: InkWell(
              onTap: collapsing ? null : onTap,
              borderRadius: Radii.mdAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: Gaps.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _TodoCheckCircle(
                      checked: checked,
                      color: checkColor,
                      enabled: canEdit && !checked && !collapsing,
                      onTap: onCheck,
                    ),
                    Gaps.h8,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            entry.item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                              decoration: checked ? TextDecoration.lineThrough : null,
                              color: checked ? scheme.onSurfaceVariant : scheme.onSurface,
                            ),
                          ),
                          if (entry.listName.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                ColorDot(color: listColor, size: 7),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    entry.listName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形待办勾选框：带缩放弹跳与填充过渡。
class _TodoCheckCircle extends StatelessWidget {
  const _TodoCheckCircle({
    required this.checked,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  final bool checked;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectiveColor = enabled || checked ? color : scheme.outlineVariant;
    final fillIsDark = ThemeData.estimateBrightnessForColor(effectiveColor) == Brightness.dark;
    final themeIsDark = scheme.brightness == Brightness.dark;
    final checkFg = fillIsDark == themeIsDark ? scheme.onSurface : scheme.surface;

    return InkWell(
      onTap: enabled ? onTap : null,
      customBorder: const CircleBorder(),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: AnimatedScale(
          scale: checked ? 1.12 : 1.0,
          duration: Motion.short4,
          curve: Motion.emphasizedDecelerate,
          child: AnimatedContainer(
            duration: Motion.short3,
            curve: Motion.standard,
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: checked ? effectiveColor : Colors.transparent,
              border: Border.all(
                color: effectiveColor,
                width: 2,
              ),
            ),
            child: AnimatedScale(
              scale: checked ? 1 : 0,
              duration: Motion.short3,
              curve: Motion.emphasizedDecelerate,
              child: Icon(Icons.check_rounded, size: 15, color: checkFg),
            ),
          ),
        ),
      ),
    );
  }
}

class _AllDoneBanner extends StatelessWidget {
  const _AllDoneBanner({super.key, required this.canEdit});

  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = typeColor(scheme, 'todo');

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.sm, Gaps.sm, Gaps.sm),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.celebration_rounded, size: 20, color: accent),
          ),
          Gaps.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '待办已全部完成',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  canEdit ? '轻松一下，或在下方随时记一条新待办' : '当前空间暂无待办事项',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAddBar extends StatelessWidget {
  const _QuickAddBar({
    required this.controller,
    required this.adding,
    required this.hasInput,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final bool adding;
  final bool hasInput;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: Radii.mdAll,
      ),
      child: Row(
        children: [
          Gaps.h12,
          Icon(Icons.add_rounded, size: 20, color: scheme.onSurfaceVariant),
          Gaps.h8,
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !adding,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onSubmit(),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: '添加待办…',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          if (adding)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: Gaps.md),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (hasInput)
            IconButton(
              onPressed: onSubmit,
              tooltip: '添加待办',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.arrow_upward_rounded, size: 20, color: scheme.primary),
            ),
        ],
      ),
    );
  }
}

class _TodoSkeleton extends StatelessWidget {
  const _TodoSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.sm, Gaps.sm, Gaps.sm),
        child: Column(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) Gaps.v12,
              Row(
                children: [
                  const SkeletonBox(width: 22, height: 22, shape: BoxShape.circle),
                  Gaps.h12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: i.isEven ? 180 : 140, height: 14),
                        Gaps.v4,
                        const SkeletonBox(width: 72, height: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
