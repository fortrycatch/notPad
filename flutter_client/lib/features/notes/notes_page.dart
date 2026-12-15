import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/shell.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'note_card.dart';
import 'notes_providers.dart';
import 'tag_sheet.dart';

class NotesPage extends ConsumerStatefulWidget {
  const NotesPage({super.key});

  @override
  ConsumerState<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends ConsumerState<NotesPage> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _searchDebouncer = Debouncer(const Duration(milliseconds: 400));

  bool _searching = false;
  String _searchQuery = '';
  int? _tagId;

  NotesQuery get _query => NotesQuery(tagId: _tagId, search: _searchQuery);

  bool get _hasActiveFilter => _tagId != null || _searchQuery.isNotEmpty;

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _enterSearch() {
    Haptics.tap();
    setState(() => _searching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _exitSearch() {
    _searchDebouncer.dispose();
    _searchFocus.unfocus();
    _searchController.clear();
    setState(() {
      _searching = false;
      _searchQuery = '';
    });
  }

  void _onSearchChanged(String raw) {
    setState(() {});
    final next = raw.trim();
    _searchDebouncer(() {
      if (!mounted || next == _searchQuery) return;
      setState(() => _searchQuery = next);
    });
  }

  void _onSearchSubmitted(String raw) {
    _searchDebouncer.dispose();
    final next = raw.trim();
    if (next != _searchQuery) {
      setState(() => _searchQuery = next);
    }
  }

  void _clearFilters() {
    Haptics.tap();
    _searchDebouncer.dispose();
    _searchController.clear();
    setState(() {
      _tagId = null;
      _searchQuery = '';
      _searching = false;
    });
  }

  Future<void> _refresh() async {
    try {
      await Future.wait([
        ref.read(notesProvider(_query).notifier).refresh(),
        ref.refresh(noteTagsProvider.future),
      ]);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _showNoteActions(NoteListItem note) async {
    Haptics.medium();
    final canEdit = ref.read(sessionProvider).canEdit;
    BookmarkState? bookmarkState;
    if (canEdit) {
      try {
        bookmarkState = await ref
            .read(noteBookmarkProvider(note.id).future)
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
    if (!mounted) return;

    final isBookmarked = bookmarkState?.bookmarked ?? false;
    final displayTitle = noteDisplayTitle(note.title, note.content);

    await showActions(
      context,
      [
        if (canEdit)
          SheetAction(
            icon: Icons.edit_outlined,
            label: '编辑',
            onTap: () => context.push(Routes.noteEdit(note.id)),
          ),
        if (canEdit)
          SheetAction(
            icon: Icons.sell_outlined,
            label: '标签',
            onTap: () => showNoteTagSheet(context, noteId: note.id),
          ),
        if (canEdit)
          SheetAction(
            icon: isBookmarked ? Icons.star_rounded : Icons.star_outline_rounded,
            label: isBookmarked ? '取消收藏' : '收藏',
            onTap: () => _toggleBookmark(note, bookmarkState),
          ),
        SheetAction(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: () => _shareNote(note),
        ),
        SheetAction(
          icon: Icons.copy_rounded,
          label: '复制内容',
          onTap: () => _copyNote(note),
        ),
        if (canEdit)
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            destructive: true,
            onTap: () => _deleteNote(note),
          ),
      ],
      title: displayTitle,
    );
  }

  Future<void> _toggleBookmark(NoteListItem note, BookmarkState? known) async {
    try {
      final nowBookmarked = await toggleNoteBookmark(
        ref,
        id: note.id,
        title: note.title,
        content: note.content,
        knownState: known,
      );
      Haptics.success();
      if (mounted) showMessage(context, nowBookmarked ? '已收藏' : '已取消收藏');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _shareNote(NoteListItem note) async {
    try {
      await SharePlus.instance.share(
        ShareParams(text: noteShareText(note.title, note.content)),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _copyNote(NoteListItem note) async {
    await Clipboard.setData(ClipboardData(text: noteShareText(note.title, note.content)));
    Haptics.light();
    if (mounted) showMessage(context, '已复制内容');
  }

  Future<void> _deleteNote(NoteListItem note) async {
    final ok = await confirm(
      context,
      title: '删除笔记',
      message: '删除后无法恢复，确定删除吗？',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;

    try {
      await ref.read(apiProvider).notepad.deleteNote(note.id);
      ref
          .read(notesProvider(_query).notifier)
          .mutate((items) => items.where((item) => item.id != note.id).toList());
      bumpRevision(ref, const [ContentKind.notes]);
      Haptics.medium();
      if (mounted) showMessage(context, '已删除');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 再次点击底部「笔记」Tab 时滚动回顶部。
    ref.listen(tabReselectProvider, (_, next) {
      if (next.tab == HomeTab.notes) scrollToTop(_scrollController);
    });
    // 切换工作空间时清空旧空间的标签筛选。
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) {
      if (_tagId != null) setState(() => _tagId = null);
    });

    final notesAsync = ref.watch(notesProvider(_query));
    final tagsAsync = ref.watch(noteTagsProvider);
    final tags = tagsAsync.valueOrNull ?? const <TagItem>[];
    final canEdit = ref.watch(sessionProvider.select((s) => s.canEdit));
    final viewMode = ref.watch(noteViewModeProvider);
    final isGrid = viewMode == NoteViewMode.grid;

    // 若当前选中的标签已被删除，自动回到「全部」。
    if (_tagId != null && tagsAsync.hasValue && !tags.any((t) => t.id == _tagId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tagId != null) setState(() => _tagId = null);
      });
    }

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _exitSearch();
      },
      child: ScrollDirectionListener(
        builder: (context, extended, wrapScroll) => Scaffold(
          floatingActionButton: canEdit
              ? ScrollAwareFab(
                  heroTag: 'notes-fab',
                  icon: const Icon(Icons.edit_outlined),
                  label: '新建笔记',
                  extended: extended,
                  onPressed: () {
                    Haptics.tap();
                    context.push(Routes.noteNew);
                  },
                )
              : null,
          body: RefreshIndicator(
            onRefresh: _refresh,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 && notification.metrics.extentAfter < 280) {
                  ref.read(notesProvider(_query).notifier).loadMore();
                }
                return false;
              },
              child: wrapScroll(
                CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    _buildAppBar(context, isGrid: isGrid, canEdit: canEdit),
                    if (tags.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _TagFilterBar(
                          tags: tags,
                          selectedTagId: _tagId,
                          onSelect: (id) {
                            Haptics.tap();
                            setState(() => _tagId = id);
                          },
                        ),
                      ),
                    ..._buildContentSlivers(
                      context,
                      notesAsync: notesAsync,
                      isGrid: isGrid,
                      canEdit: canEdit,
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

  Widget _buildAppBar(BuildContext context, {required bool isGrid, required bool canEdit}) {
    if (_searching) {
      final theme = Theme.of(context);
      return SliverAppBar(
        pinned: true,
        leading: IconButton(
          tooltip: '关闭搜索',
          onPressed: _exitSearch,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: TextField(
          controller: _searchController,
          focusNode: _searchFocus,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          onSubmitted: _onSearchSubmitted,
          style: theme.textTheme.bodyLarge,
          decoration: const InputDecoration(
            hintText: '搜索笔记标题或内容…',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(vertical: Gaps.sm),
          ),
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              tooltip: '清空',
              onPressed: () {
                _searchDebouncer.dispose();
                _searchController.clear();
                setState(() => _searchQuery = '');
                _searchFocus.requestFocus();
              },
              icon: const Icon(Icons.close_rounded),
            ),
        ],
      );
    }

    return SliverAppBar.medium(
      title: const Text('笔记'),
      actions: [
        IconButton(
          tooltip: '搜索',
          onPressed: _enterSearch,
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: isGrid ? '切换为列表视图' : '切换为卡片视图',
          onPressed: () {
            Haptics.tap();
            ref.read(noteViewModeProvider.notifier).toggle();
          },
          icon: FadeScaleSwitcher(
            child: Icon(
              isGrid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
              key: ValueKey(isGrid),
            ),
          ),
        ),
        if (canEdit)
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              if (value == 'tags') {
                context.push(Routes.tags('notes'));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'tags',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.sell_outlined),
                  title: Text('管理标签'),
                ),
              ),
            ],
          ),
      ],
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context, {
    required AsyncValue<PagedItems<NoteListItem>> notesAsync,
    required bool isGrid,
    required bool canEdit,
  }) {
    if (!notesAsync.hasValue) {
      if (notesAsync.hasError) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorView(
              error: notesAsync.error!,
              onRetry: () => ref.invalidate(notesProvider(_query)),
            ),
          ),
        ];
      }
      return [
        SliverToBoxAdapter(child: NotesSkeleton(grid: isGrid)),
      ];
    }

    final data = notesAsync.requireValue;
    if (data.items.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _hasActiveFilter
              ? EmptyView(
                  icon: Icons.search_off_rounded,
                  title: '没有匹配的笔记',
                  message: '试试更换搜索关键词或清除标签筛选',
                  action: FilledButton.tonalIcon(
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.filter_alt_off_outlined),
                    label: const Text('清除筛选'),
                  ),
                )
              : EmptyView(
                  icon: Icons.sticky_note_2_outlined,
                  title: '还没有笔记',
                  message: '随时记下灵感、想法与 Markdown 长文',
                  action: canEdit
                      ? FilledButton.icon(
                          onPressed: () {
                            Haptics.tap();
                            context.push(Routes.noteNew);
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('写下第一篇笔记'),
                        )
                      : null,
                ),
        ),
      ];
    }

    return [
      if (isGrid)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
          sliver: SliverToBoxAdapter(
            child: NotesMasonryGrid(
              notes: data.items,
              onTap: (note) => context.push(Routes.note(note.id)),
              onLongPress: _showNoteActions,
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
          sliver: SliverList.separated(
            itemCount: data.items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final note = data.items[index];
              return FadeSlideIn(
                key: ValueKey('list-${note.id}'),
                index: index,
                child: NoteCard(
                  note: note,
                  compact: false,
                  onTap: () => context.push(Routes.note(note.id)),
                  onLongPress: () => _showNoteActions(note),
                ),
              );
            },
          ),
        ),
      SliverToBoxAdapter(
        child: LoadMoreFooter(
          loading: data.loadingMore,
          hasMore: data.hasMore,
          error: data.loadMoreError,
          onRetry: () => ref.read(notesProvider(_query).notifier).loadMore(),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 88)),
    ];
  }
}

class _TagFilterBar extends StatelessWidget {
  const _TagFilterBar({
    required this.tags,
    required this.selectedTagId,
    required this.onSelect,
  });

  final List<TagItem> tags;
  final int? selectedTagId;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: Gaps.xs),
        itemCount: tags.length + 1,
        separatorBuilder: (_, _) => Gaps.h8,
        itemBuilder: (context, index) {
          if (index == 0) {
            return FilterChip(
              label: const Text('全部'),
              selected: selectedTagId == null,
              onSelected: (_) => onSelect(null),
            );
          }
          final tag = tags[index - 1];
          return FilterChip(
            label: Text(tag.name),
            selected: selectedTagId == tag.id,
            onSelected: (selected) => onSelect(selected ? tag.id : null),
          );
        },
      ),
    );
  }
}
