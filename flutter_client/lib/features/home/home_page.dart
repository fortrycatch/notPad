import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/session.dart';
import '../../providers/shell.dart';
import '../../providers/theme.dart';
import '../../router/navigation.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'create_sheet.dart';
import 'quick_capture.dart';
import 'timeline_cards.dart';
import 'todo_widget.dart';

const _timelineFilters = <({String type, String label})>[
  (type: 'all', label: '全部'),
  (type: 'note', label: '笔记'),
  (type: 'murmur', label: '闪念'),
  (type: 'image', label: '图片'),
  (type: 'file', label: '文件'),
  (type: 'bookmark', label: '书签'),
];

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scrollController = ScrollController();
  String _filter = 'all';

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await Future.wait<void>([
        ref.read(timelineProvider(_filter).notifier).refresh(),
        ref.refresh(activeTodosProvider.future).then((_) {}, onError: (_) {}),
      ]);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _onCaptured(String kind) {
    if (_filter != 'all' && _filter != kind) {
      setState(() => _filter = 'all');
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.extentAfter < 320) {
      ref.read(timelineProvider(_filter).notifier).loadMore();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectProvider, (_, next) {
      if (next.tab == HomeTab.home) scrollToTop(_scrollController);
    });

    final session = ref.watch(sessionProvider);
    final canEdit = session.canEdit;
    final space = currentSpaceOf(ref);
    final timelineAsync = ref.watch(timelineProvider(_filter));

    return ScrollDirectionListener(
      builder: (context, fabExtended, wrapScroll) {
        return Scaffold(
          floatingActionButton: canEdit
              ? ScrollAwareFab(
                  heroTag: 'home_fab',
                  icon: const Icon(Icons.add_rounded),
                  label: '新建',
                  extended: fabExtended,
                  onPressed: () {
                    Haptics.light();
                    showCreateSheet(context, ref);
                  },
                )
              : null,
          body: wrapScroll(
            NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: RefreshIndicator(
                edgeOffset: MediaQuery.paddingOf(context).top,
                onRefresh: _refresh,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    _HomeHeaderSliver(
                      user: session.user,
                      spaceName: space.name,
                      personal: space.personal,
                      group: space.group,
                    ),
                    if (canEdit)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.md),
                        sliver: SliverToBoxAdapter(
                          child: QuickCaptureCard(onCaptured: _onCaptured),
                        ),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        Gaps.page,
                        canEdit ? 0 : Gaps.xs,
                        Gaps.page,
                        Gaps.md,
                      ),
                      sliver: const SliverToBoxAdapter(child: HomeTodoWidget()),
                    ),
                    SliverToBoxAdapter(
                      child: _FilterChipBar(
                        selected: _filter,
                        onSelected: (next) {
                          if (next == _filter) return;
                          Haptics.tap();
                          setState(() => _filter = next);
                        },
                      ),
                    ),
                    ..._buildTimelineSlivers(context, timelineAsync, canEdit),
                    SliverToBoxAdapter(
                      child: SizedBox(height: canEdit ? 96 : Gaps.xl),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildTimelineSlivers(
    BuildContext context,
    AsyncValue<PagedItems<TimelineItem>> async,
    bool canEdit,
  ) {
    final data = async.valueOrNull;

    if (data == null && async.isLoading) {
      return const [TimelineSkeletonSliver()];
    }

    if (data == null && async.hasError) {
      return [
        SliverToBoxAdapter(
          child: ErrorView(
            error: async.error!,
            compact: true,
            onRetry: () => ref.invalidate(timelineProvider(_filter)),
          ),
        ),
      ];
    }

    final items = data?.items ?? const <TimelineItem>[];
    if (items.isEmpty) {
      final filterLabel = _timelineFilters.firstWhere((f) => f.type == _filter).label;
      return [
        SliverToBoxAdapter(
          child: EmptyView(
            icon: _filter == 'all' ? Icons.dynamic_feed_outlined : typeIcon(_filter),
            title: _filter == 'all'
                ? (canEdit ? '还没有内容，试试在上面记一笔' : '还没有内容')
                : '还没有$filterLabel',
            message: _filter == 'all'
                ? (canEdit ? '支持闪念、笔记、书签、图片与文件' : '当前空间还没有任何记录')
                : '切换其他分类看看，或新建一条记录',
            compact: true,
          ),
        ),
      ];
    }

    final rows = _groupByDay(items);
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
        sliver: SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return switch (row) {
              _DayHeaderRow(:final label, :final isFirst) => _DayHeader(
                  label: label,
                  isFirst: isFirst,
                ),
              _ItemRow(:final item, :final itemIndex) => Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: FadeSlideIn(
                    key: ValueKey('$_filter-${item.type}-${item.id}'),
                    index: itemIndex,
                    child: TimelineCard(
                      item: item,
                      onTap: () => openTimelineItem(context, item, siblings: items),
                      onLongPress: () => showTimelineItemActions(
                        context,
                        ref,
                        item: item,
                        siblings: items,
                        filter: _filter,
                      ),
                    ),
                  ),
                ),
            };
          },
        ),
      ),
      SliverToBoxAdapter(
        child: LoadMoreFooter(
          loading: data!.loadingMore,
          hasMore: data.hasMore,
          error: data.loadMoreError,
          onRetry: () => ref.read(timelineProvider(_filter).notifier).loadMore(),
        ),
      ),
    ];
  }
}

// ─── 浮动顶部搜索栏 + 空间切换头像 ────────────────────────────

class _HomeHeaderSliver extends StatelessWidget {
  const _HomeHeaderSliver({
    required this.user,
    required this.spaceName,
    required this.personal,
    required this.group,
  });

  final UserProfile? user;
  final String spaceName;
  final bool personal;
  final Group? group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groupColor = parseHexColor(group?.primaryColor);

    return SliverAppBar(
      floating: true,
      snap: true,
      pinned: false,
      automaticallyImplyLeading: false,
      toolbarHeight: 68,
      titleSpacing: Gaps.page,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      title: Row(
        children: [
          Expanded(
            child: _SearchTriggerBar(
              onTap: () => context.push(Routes.search),
            ),
          ),
          Gaps.h12,
          Tooltip(
            message: '切换空间',
            child: InkWell(
              onTap: () {
                Haptics.tap();
                showSpaceSwitcher(context);
              },
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: personal || group == null
                    ? UserAvatar(url: user?.avatar, name: user?.name, radius: 20)
                    : GroupAvatar(name: group!.name, color: groupColor, radius: 20),
              ),
            ),
          ),
        ],
      ),
      bottom: personal
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(38),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
                  child: _GroupSpaceChip(
                    spaceName: spaceName,
                    color: groupColor ?? scheme.primary,
                    onTap: () {
                      Haptics.tap();
                      showSpaceSwitcher(context);
                    },
                  ),
                ),
              ),
            ),
    );
  }
}

/// M3 SearchBar 风格的全局搜索入口。
class _SearchTriggerBar extends StatelessWidget {
  const _SearchTriggerBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: Radii.xlAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 22, color: scheme.onSurfaceVariant),
                Gaps.h12,
                Expanded(
                  child: Text(
                    '搜索笔记、待办、书签、文件…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupSpaceChip extends StatelessWidget {
  const _GroupSpaceChip({
    required this.spaceName,
    required this.color,
    required this.onTap,
  });

  final String spaceName;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: Radii.xlAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ColorDot(color: color, size: 8),
              Gaps.h8,
              Flexible(
                child: Text(
                  '当前空间：$spaceName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: scheme.onSecondaryContainer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── 时间线筛选条与日期分组 ──────────────────────────────────

class _FilterChipBar extends StatelessWidget {
  const _FilterChipBar({required this.selected, required this.onSelected});

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
        itemCount: _timelineFilters.length,
        separatorBuilder: (_, _) => Gaps.h8,
        itemBuilder: (context, index) {
          final opt = _timelineFilters[index];
          return ChoiceChip(
            label: Text(opt.label),
            selected: selected == opt.type,
            showCheckmark: false,
            onSelected: (_) => onSelected(opt.type),
          );
        },
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label, required this.isFirst});

  final String label;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(Gaps.xs, isFirst ? Gaps.md : Gaps.lg, Gaps.xs, Gaps.sm),
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

sealed class _TimelineRow {
  const _TimelineRow();
}

class _DayHeaderRow extends _TimelineRow {
  const _DayHeaderRow(this.label, {required this.isFirst});
  final String label;
  final bool isFirst;
}

class _ItemRow extends _TimelineRow {
  const _ItemRow(this.item, this.itemIndex);
  final TimelineItem item;
  final int itemIndex;
}

List<_TimelineRow> _groupByDay(List<TimelineItem> items) {
  final rows = <_TimelineRow>[];
  String? lastDay;
  var headerCount = 0;
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final day = formatDayLabel(item.createdAt);
    if (day != lastDay) {
      rows.add(_DayHeaderRow(day, isFirst: headerCount == 0));
      lastDay = day;
      headerCount++;
    }
    rows.add(_ItemRow(item, i));
  }
  return rows;
}
