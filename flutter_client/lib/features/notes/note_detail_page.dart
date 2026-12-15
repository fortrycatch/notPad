import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'notes_providers.dart';
import 'tag_sheet.dart';
import 'toc_sheet.dart';

class NoteDetailPage extends ConsumerStatefulWidget {
  const NoteDetailPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<NoteDetailPage> createState() => _NoteDetailPageState();
}

class _NoteDetailPageState extends ConsumerState<NoteDetailPage> {
  final _scrollController = ScrollController();

  bool _showAppBarTitle = false;
  bool _togglingBookmark = false;
  bool? _optimisticBookmarked;

  String? _cachedContent;
  List<MarkdownHeading> _headings = const [];
  List<GlobalKey> _headingKeys = const [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scrollController.hasClients && _scrollController.offset > 64;
    if (show != _showAppBarTitle) {
      setState(() => _showAppBarTitle = show);
    }
  }

  void _syncHeadings(String content) {
    if (_cachedContent == content) return;
    _cachedContent = content;
    _headings = extractMarkdownHeadings(content);
    _headingKeys = [for (var i = 0; i < _headings.length; i++) GlobalKey()];
  }

  Future<void> _refresh() async {
    try {
      await Future.wait([
        ref.refresh(noteProvider(widget.id).future),
        ref.refresh(noteItemTagsProvider(widget.id).future),
        ref.refresh(noteBookmarkProvider(widget.id).future),
      ]);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _toggleBookmark(Note note, BookmarkState? remote) async {
    if (_togglingBookmark) return;
    final currentBookmarked = _optimisticBookmarked ?? remote?.bookmarked ?? false;
    setState(() {
      _togglingBookmark = true;
      _optimisticBookmarked = !currentBookmarked;
    });
    Haptics.light();
    try {
      final result = await toggleNoteBookmark(
        ref,
        id: note.id,
        title: note.title,
        content: note.content,
        knownState: remote,
      );
      if (!mounted) return;
      setState(() => _optimisticBookmarked = result);
      showMessage(context, result ? '已收藏' : '已取消收藏');
      try {
        await ref.read(noteBookmarkProvider(widget.id).future);
      } catch (_) {}
      if (mounted) {
        setState(() => _optimisticBookmarked = null);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _optimisticBookmarked = null);
      showError(context, error);
    } finally {
      if (mounted) setState(() => _togglingBookmark = false);
    }
  }

  Future<void> _share(Note note) async {
    try {
      await SharePlus.instance.share(
        ShareParams(text: noteShareText(note.title, note.content)),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _copyFullText(Note note) async {
    await Clipboard.setData(ClipboardData(text: noteShareText(note.title, note.content)));
    Haptics.light();
    if (mounted) showMessage(context, '已复制全文');
  }

  void _openToc() {
    if (_headings.length < 2) return;
    showNoteTocSheet(
      context,
      headings: _headings,
      onSelect: (index) {
        if (index < 0 || index >= _headingKeys.length) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final targetContext = _headingKeys[index].currentContext;
          if (targetContext == null || !mounted) return;
          Scrollable.ensureVisible(
            targetContext,
            duration: Motion.medium3,
            curve: Motion.emphasized,
            alignment: 0.12,
          );
        });
      },
    );
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: '删除笔记',
      message: '删除后无法恢复，确定删除这篇笔记吗？',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;

    try {
      await ref.read(apiProvider).notepad.deleteNote(widget.id);
      bumpRevision(ref, const [ContentKind.notes]);
      Haptics.medium();
      if (!mounted) return;
      showMessage(context, '已删除');
      context.pop();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final noteAsync = ref.watch(noteProvider(widget.id));
    final tagsAsync = ref.watch(noteItemTagsProvider(widget.id));
    final bookmarkAsync = ref.watch(noteBookmarkProvider(widget.id));
    final canEdit = ref.watch(sessionProvider.select((s) => s.canEdit));

    final note = noteAsync.valueOrNull;
    if (note != null) {
      _syncHeadings(note.content);
    }
    final remoteBookmark = bookmarkAsync.valueOrNull;
    final isBookmarked = _optimisticBookmarked ?? remoteBookmark?.bookmarked ?? false;
    final hasToc = _headings.length >= 2;
    final tags = tagsAsync.valueOrNull ?? const <TagItem>[];
    final displayTitle = note == null ? '' : noteDisplayTitle(note.title, note.content);

    return ScrollDirectionListener(
      builder: (context, extended, wrapScroll) => Scaffold(
        floatingActionButton: canEdit && note != null
            ? ScrollAwareFab(
                heroTag: 'note-detail-fab-${widget.id}',
                icon: const Icon(Icons.edit_rounded),
                label: '编辑',
                extended: extended,
                onPressed: () {
                  Haptics.tap();
                  context.push(Routes.noteEdit(widget.id));
                },
              )
            : null,
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: wrapScroll(
            CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  title: AnimatedOpacity(
                    opacity: _showAppBarTitle ? 1 : 0,
                    duration: Motion.short4,
                    curve: Motion.standard,
                    child: Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  actions: [
                    if (note != null && canEdit)
                      _BookmarkStarButton(
                        bookmarked: isBookmarked,
                        busy: _togglingBookmark,
                        onPressed: () => _toggleBookmark(note, remoteBookmark),
                      ),
                    if (note != null)
                      IconButton(
                        tooltip: '分享',
                        onPressed: () => _share(note),
                        icon: const Icon(Icons.share_outlined),
                      ),
                    if (note != null)
                      PopupMenuButton<String>(
                        tooltip: '更多',
                        onSelected: (value) {
                          switch (value) {
                            case 'tags':
                              showNoteTagSheet(context, noteId: widget.id);
                            case 'copy':
                              _copyFullText(note);
                            case 'toc':
                              _openToc();
                            case 'delete':
                              _delete();
                          }
                        },
                        itemBuilder: (context) {
                          final scheme = Theme.of(context).colorScheme;
                          return [
                            if (canEdit)
                              const PopupMenuItem(
                                value: 'tags',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.sell_outlined),
                                  title: Text('标签管理'),
                                ),
                              ),
                            const PopupMenuItem(
                              value: 'copy',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.copy_rounded),
                                title: Text('复制全文'),
                              ),
                            ),
                            if (hasToc)
                              const PopupMenuItem(
                                value: 'toc',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.format_list_bulleted_rounded),
                                  title: Text('目录'),
                                ),
                              ),
                            if (canEdit) const PopupMenuDivider(),
                            if (canEdit)
                              PopupMenuItem(
                                value: 'delete',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
                                  title: Text('删除', style: TextStyle(color: scheme.error)),
                                ),
                              ),
                          ];
                        },
                      ),
                  ],
                ),
                ..._buildBodySlivers(
                  context,
                  noteAsync: noteAsync,
                  tags: tags,
                  hasToc: hasToc,
                  canEdit: canEdit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBodySlivers(
    BuildContext context, {
    required AsyncValue<Note> noteAsync,
    required List<TagItem> tags,
    required bool hasToc,
    required bool canEdit,
  }) {
    if (!noteAsync.hasValue) {
      if (noteAsync.hasError) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorView(
              error: noteAsync.error!,
              onRetry: () => ref.invalidate(noteProvider(widget.id)),
            ),
          ),
        ];
      }
      return const [SliverToBoxAdapter(child: _NoteDetailSkeleton())];
    }

    final note = noteAsync.requireValue;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isMurmur = isMurmurContent(note.content);
    final charCount = countNoteChars(isMurmur ? note.title : note.content);
    final titleText = note.title.trim().isEmpty ? '未命名笔记' : note.title.trim();

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, Gaps.sm, 20, 108),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                titleText,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: note.title.trim().isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
              Gaps.v12,
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '更新于 ${formatRelativeTime(note.updatedAt)} · ${isMurmur ? '闪念 · ' : ''}$charCount 字',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (hasToc)
                    Material(
                      color: scheme.secondaryContainer,
                      borderRadius: Radii.smAll,
                      child: InkWell(
                        onTap: _openToc,
                        borderRadius: Radii.smAll,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.format_list_bulleted_rounded,
                                size: 14,
                                color: scheme.onSecondaryContainer,
                              ),
                              Gaps.h4,
                              Text(
                                '目录 (${_headings.length})',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (tags.isNotEmpty) ...[
                Gaps.v12,
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  children: [
                    for (final tag in tags)
                      TagPill(
                        label: tag.name,
                        onTap: canEdit ? () => showNoteTagSheet(context, noteId: widget.id) : null,
                      ),
                  ],
                ),
              ],
              const Divider(height: 28),
              if (isMurmur)
                _MurmurBodyPlaceholder(
                  canEdit: canEdit,
                  onEdit: () => context.push(Routes.noteEdit(widget.id)),
                )
              else
                MarkdownView(
                  data: note.content,
                  selectable: true,
                  headingKeys: _headingKeys,
                ),
            ],
          ),
        ),
      ),
    ];
  }
}

/// 带缩放弹跳动效的收藏星标按钮。
class _BookmarkStarButton extends StatefulWidget {
  const _BookmarkStarButton({
    required this.bookmarked,
    required this.busy,
    required this.onPressed,
  });

  final bool bookmarked;
  final bool busy;
  final VoidCallback onPressed;

  @override
  State<_BookmarkStarButton> createState() => _BookmarkStarButtonState();
}

class _BookmarkStarButtonState extends State<_BookmarkStarButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.medium2,
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.32).chain(CurveTween(curve: Motion.emphasizedDecelerate)),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.32, end: 0.92).chain(CurveTween(curve: Motion.standard)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 0.92, end: 1.0).chain(CurveTween(curve: Motion.standardDecelerate)),
      weight: 25,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(covariant _BookmarkStarButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookmarked != widget.bookmarked) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: widget.bookmarked ? '取消收藏' : '收藏',
      onPressed: widget.busy ? null : widget.onPressed,
      icon: ScaleTransition(
        scale: _scale,
        child: Icon(
          widget.bookmarked ? Icons.star_rounded : Icons.star_outline_rounded,
          color: widget.bookmarked ? scheme.primary : null,
        ),
      ),
    );
  }
}

class _MurmurBodyPlaceholder extends StatelessWidget {
  const _MurmurBodyPlaceholder({required this.canEdit, required this.onEdit});

  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = typeColor(scheme, 'murmur');
    return Container(
      padding: const EdgeInsets.all(Gaps.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Radii.lgAll,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: Radii.mdAll,
            ),
            child: Icon(Icons.bolt_rounded, color: accent, size: 20),
          ),
          Gaps.h12,
          Expanded(
            child: Text(
              '这是一条闪念，还没有正文内容',
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (canEdit)
            TextButton(
              onPressed: onEdit,
              child: const Text('补充正文'),
            ),
        ],
      ),
    );
  }
}

class _NoteDetailSkeleton extends StatelessWidget {
  const _NoteDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, Gaps.md, 20, Gaps.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            SkeletonBox(width: 240, height: 26, radius: Radii.sm),
            Gaps.v12,
            SkeletonBox(width: 150, height: 14),
            Gaps.v24,
            SkeletonBox(height: 15),
            Gaps.v12,
            SkeletonBox(height: 15),
            Gaps.v12,
            SkeletonBox(width: 260, height: 15),
            Gaps.v24,
            SkeletonBox(height: 15),
            Gaps.v12,
            SkeletonBox(width: 200, height: 15),
          ],
        ),
      ),
    );
  }
}
