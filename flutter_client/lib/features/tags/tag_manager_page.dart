import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

/// 标签管理页：按 [kind]（notes | bookmarks | images）管理对应模块的全部标签。
class TagManagerPage extends ConsumerStatefulWidget {
  const TagManagerPage({super.key, required this.kind});

  /// notes | bookmarks | images
  final String kind;

  @override
  ConsumerState<TagManagerPage> createState() => _TagManagerPageState();
}

class _TagManagerPageState extends ConsumerState<TagManagerPage> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _creating = false;
  final Set<int> _deletingIds = {};

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String get _title => switch (widget.kind) {
        'notes' => '笔记标签',
        'bookmarks' => '书签标签',
        'images' => '图片标签',
        _ => '标签管理',
      };

  ContentKind get _contentKind => switch (widget.kind) {
        'notes' => ContentKind.notes,
        'bookmarks' => ContentKind.bookmarks,
        'images' => ContentKind.images,
        _ => ContentKind.notes,
      };

  AutoDisposeFutureProvider<List<TagItem>> get _tagsProvider => switch (widget.kind) {
        'notes' => noteTagsProvider,
        'bookmarks' => bookmarkTagsProvider,
        'images' => imageTagsProvider,
        _ => noteTagsProvider,
      };

  Future<void> _createTag() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final api = ref.read(apiProvider);
      switch (widget.kind) {
        case 'notes':
          await api.notepad.createTag(name);
        case 'bookmarks':
          await api.bookmark.createTag(name);
        case 'images':
          await api.imageBed.createTag(name);
        default:
          await api.notepad.createTag(name);
      }
      _controller.clear();
      bumpRevision(ref, [_contentKind]);
      Haptics.success();
      if (mounted) showMessage(context, '已创建标签「$name」');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _deleteTag(TagItem tag) async {
    if (_deletingIds.contains(tag.id)) return;
    final ok = await confirm(
      context,
      title: '删除标签',
      message: '确定删除标签「${tag.name}」吗？不会删除已关联的内容。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.label_off_outlined,
    );
    if (!ok || !mounted) return;

    setState(() => _deletingIds.add(tag.id));
    try {
      final api = ref.read(apiProvider);
      switch (widget.kind) {
        case 'notes':
          await api.notepad.deleteTag(tag.id);
        case 'bookmarks':
          await api.bookmark.deleteTag(tag.id);
        case 'images':
          await api.imageBed.deleteTag(tag.id);
        default:
          await api.notepad.deleteTag(tag.id);
      }
      bumpRevision(ref, [_contentKind]);
      Haptics.light();
      if (mounted) showMessage(context, '已删除标签「${tag.name}」');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _deletingIds.remove(tag.id));
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(_tagsProvider);
    try {
      await ref.read(_tagsProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final async = ref.watch(_tagsProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: Column(
        children: [
          if (canEdit)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.md),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      maxLength: 64,
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                          null,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        hintText: '输入新标签名称…',
                        prefixIcon: Icon(Icons.tag_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _createTag(),
                    ),
                  ),
                  Gaps.h8,
                  FilledButton(
                    onPressed: _creating || _controller.text.trim().isEmpty ? null : _createTag,
                    child: _creating
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Text('新建'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: AsyncBody(
              value: async,
              onRetry: () => ref.invalidate(_tagsProvider),
              loading: const SkeletonList(count: 6),
              builder: (tags) {
                if (tags.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ScrollableEmpty(
                      child: EmptyView(
                        icon: Icons.label_outline_rounded,
                        title: '还没有标签',
                        message: canEdit ? '在上方输入名称即可创建第一个标签' : '当前空间暂未创建标签',
                        action: canEdit
                            ? FilledButton.tonalIcon(
                                onPressed: () => _focusNode.requestFocus(),
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('创建标签'),
                              )
                            : null,
                      ),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      Gaps.page,
                      Gaps.xs,
                      Gaps.page,
                      MediaQuery.paddingOf(context).bottom + Gaps.xxl,
                    ),
                    itemCount: tags.length,
                    separatorBuilder: (_, _) => Gaps.v8,
                    itemBuilder: (context, index) {
                      final tag = tags[index];
                      final deleting = _deletingIds.contains(tag.id);
                      return FadeSlideIn(
                        key: ValueKey('tag-${widget.kind}-${tag.id}'),
                        index: index,
                        child: Card(
                          child: ListTile(
                            leading: Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: Radii.mdAll,
                              ),
                              child: Icon(
                                Icons.tag_rounded,
                                size: 20,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                            title: Text(
                              tag.name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            trailing: canEdit
                                ? (deleting
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : IconButton(
                                        tooltip: '删除标签',
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          color: scheme.error,
                                        ),
                                        onPressed: () => _deleteTag(tag),
                                      ))
                                : null,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
