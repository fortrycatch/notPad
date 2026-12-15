import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';

/// 为单个书签或图片即时编辑标签的底部面板。
///
/// 支持勾选/取消标签、顶部内联新建标签（自动勾选），以及跳转到标签管理页。
Future<void> showItemTagSheet(
  BuildContext context, {
  required String kind,
  required int itemId,
  String? title,
}) {
  assert(kind == 'bookmarks' || kind == 'images');
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ItemTagSheet(kind: kind, itemId: itemId, title: title),
  );
}

/// 批量添加标签选择器：用户多选标签后点击「应用」，返回选中的标签 ID 集合。
Future<Set<int>?> showBatchTagSheet(
  BuildContext context, {
  required String kind,
  String title = '添加标签',
  String confirmLabel = '应用标签',
}) {
  assert(kind == 'bookmarks' || kind == 'images');
  return showModalBottomSheet<Set<int>>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BatchTagSheet(kind: kind, title: title, confirmLabel: confirmLabel),
  );
}

class _ItemTagSheet extends ConsumerStatefulWidget {
  const _ItemTagSheet({required this.kind, required this.itemId, this.title});

  final String kind;
  final int itemId;
  final String? title;

  @override
  ConsumerState<_ItemTagSheet> createState() => _ItemTagSheetState();
}

class _ItemTagSheetState extends ConsumerState<_ItemTagSheet> {
  final _inputController = TextEditingController();
  final _busyTagIds = <int>{};
  final _optimistic = <int, bool>{};
  bool _creating = false;

  bool get _isBookmark => widget.kind == 'bookmarks';
  ContentKind get _contentKind => _isBookmark ? ContentKind.bookmarks : ContentKind.images;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _toggleTag(TagItem tag, bool nextSelected) async {
    if (_busyTagIds.contains(tag.id)) return;
    setState(() {
      _busyTagIds.add(tag.id);
      _optimistic[tag.id] = nextSelected;
    });
    Haptics.tap();
    try {
      final api = ref.read(apiProvider);
      if (_isBookmark) {
        if (nextSelected) {
          await api.bookmark.addTagToBookmark(widget.itemId, tag.id);
        } else {
          await api.bookmark.removeTagFromBookmark(widget.itemId, tag.id);
        }
      } else {
        if (nextSelected) {
          await api.imageBed.addTagToImage(widget.itemId, tag.id);
        } else {
          await api.imageBed.removeTagFromImage(widget.itemId, tag.id);
        }
      }
      bumpRevision(ref, [_contentKind]);
    } catch (error) {
      if (mounted) {
        setState(() => _optimistic.remove(tag.id));
        showError(context, error);
      }
    } finally {
      if (mounted) {
        setState(() => _busyTagIds.remove(tag.id));
      }
    }
  }

  Future<void> _createAndAttach() async {
    final name = _inputController.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final api = ref.read(apiProvider);
      final created = _isBookmark
          ? await api.bookmark.createTag(name)
          : await api.imageBed.createTag(name);
      if (_isBookmark) {
        await api.bookmark.addTagToBookmark(widget.itemId, created.id);
      } else {
        await api.imageBed.addTagToImage(widget.itemId, created.id);
      }
      _optimistic[created.id] = true;
      _inputController.clear();
      bumpRevision(ref, [_contentKind]);
      Haptics.success();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final allAsync = ref.watch(_isBookmark ? bookmarkTagsProvider : imageTagsProvider);
    final itemAsync = ref.watch(
      _isBookmark ? bookmarkItemTagsProvider(widget.itemId) : imageItemTagsProvider(widget.itemId),
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.md, Gaps.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title ?? '编辑标签',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      context.push(Routes.tags(widget.kind));
                    },
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('管理'),
                  ),
                ],
              ),
            ),
            if (canEdit)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.md),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputController,
                        textInputAction: TextInputAction.done,
                        maxLength: 64,
                        buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                        decoration: const InputDecoration(
                          hintText: '新建标签并添加…',
                          prefixIcon: Icon(Icons.add_rounded),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _createAndAttach(),
                      ),
                    ),
                    Gaps.h8,
                    FilledButton.tonal(
                      onPressed: _creating ? null : _createAndAttach,
                      child: _creating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('新建'),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: Builder(
                builder: (context) {
                  if (allAsync.isLoading && !allAsync.hasValue ||
                      itemAsync.isLoading && !itemAsync.hasValue) {
                    return const Padding(
                      padding: EdgeInsets.all(Gaps.xl),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (allAsync.hasError && !allAsync.hasValue) {
                    return ErrorView(
                      error: allAsync.error!,
                      compact: true,
                      onRetry: () => ref.invalidate(_isBookmark ? bookmarkTagsProvider : imageTagsProvider),
                    );
                  }
                  if (itemAsync.hasError && !itemAsync.hasValue) {
                    return ErrorView(
                      error: itemAsync.error!,
                      compact: true,
                      onRetry: () => ref.invalidate(
                        _isBookmark
                            ? bookmarkItemTagsProvider(widget.itemId)
                            : imageItemTagsProvider(widget.itemId),
                      ),
                    );
                  }
                  final allTags = allAsync.valueOrNull ?? const <TagItem>[];
                  final assignedIds = {
                    for (final tag in itemAsync.valueOrNull ?? const <TagItem>[]) tag.id,
                  };
                  if (allTags.isEmpty) {
                    return const EmptyView(
                      icon: Icons.label_outline_rounded,
                      title: '还没有标签',
                      message: '在上方输入名称即可创建第一个标签',
                      compact: true,
                    );
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(Gaps.xl, Gaps.xs, Gaps.xl, Gaps.xl),
                    child: Wrap(
                      spacing: Gaps.sm,
                      runSpacing: Gaps.sm,
                      children: [
                        for (final tag in allTags)
                          Builder(
                            builder: (context) {
                              final selected = _optimistic[tag.id] ?? assignedIds.contains(tag.id);
                              final busy = _busyTagIds.contains(tag.id);
                              return FilterChip(
                                label: Text(tag.name),
                                selected: selected,
                                showCheckmark: !busy,
                                avatar: busy
                                    ? SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: selected ? scheme.onSecondaryContainer : scheme.primary,
                                        ),
                                      )
                                    : null,
                                onSelected: canEdit ? (value) => _toggleTag(tag, value) : null,
                              );
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchTagSheet extends ConsumerStatefulWidget {
  const _BatchTagSheet({required this.kind, required this.title, required this.confirmLabel});

  final String kind;
  final String title;
  final String confirmLabel;

  @override
  ConsumerState<_BatchTagSheet> createState() => _BatchTagSheetState();
}

class _BatchTagSheetState extends ConsumerState<_BatchTagSheet> {
  final _inputController = TextEditingController();
  final _selected = <int>{};
  bool _creating = false;

  bool get _isBookmark => widget.kind == 'bookmarks';
  ContentKind get _contentKind => _isBookmark ? ContentKind.bookmarks : ContentKind.images;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _createTag() async {
    final name = _inputController.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final api = ref.read(apiProvider);
      final created = _isBookmark
          ? await api.bookmark.createTag(name)
          : await api.imageBed.createTag(name);
      _selected.add(created.id);
      _inputController.clear();
      bumpRevision(ref, [_contentKind]);
      Haptics.success();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tagsAsync = ref.watch(_isBookmark ? bookmarkTagsProvider : imageTagsProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.md),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      textInputAction: TextInputAction.done,
                      maxLength: 64,
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                      decoration: const InputDecoration(
                        hintText: '新建标签…',
                        prefixIcon: Icon(Icons.add_rounded),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _createTag(),
                    ),
                  ),
                  Gaps.h8,
                  FilledButton.tonal(
                    onPressed: _creating ? null : _createTag,
                    child: _creating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('新建'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: AsyncBody(
                value: tagsAsync,
                onRetry: () => ref.invalidate(_isBookmark ? bookmarkTagsProvider : imageTagsProvider),
                loading: const Padding(
                  padding: EdgeInsets.all(Gaps.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
                builder: (tags) {
                  if (tags.isEmpty) {
                    return const EmptyView(
                      icon: Icons.label_outline_rounded,
                      title: '还没有标签',
                      message: '先在上方创建一个标签',
                      compact: true,
                    );
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(Gaps.xl, Gaps.xs, Gaps.xl, Gaps.md),
                    child: Wrap(
                      spacing: Gaps.sm,
                      runSpacing: Gaps.sm,
                      children: [
                        for (final tag in tags)
                          FilterChip(
                            label: Text(tag.name),
                            selected: _selected.contains(tag.id),
                            onSelected: (selected) {
                              Haptics.tap();
                              setState(() {
                                if (selected) {
                                  _selected.add(tag.id);
                                } else {
                                  _selected.remove(tag.id);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.xl, Gaps.sm, Gaps.xl, Gaps.lg),
                child: FilledButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(Set<int>.from(_selected)),
                  child: Text(
                    _selected.isEmpty ? widget.confirmLabel : '${widget.confirmLabel}（${_selected.length}）',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
