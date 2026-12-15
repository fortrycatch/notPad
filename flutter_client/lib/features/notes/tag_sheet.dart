import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

/// 打开笔记标签管理底部面板：勾选即保存（乐观更新），顶部支持内联新建并自动勾选。
Future<void> showNoteTagSheet(BuildContext context, {required String noteId}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _NoteTagSheet(noteId: noteId),
  );
}

class _NoteTagSheet extends ConsumerStatefulWidget {
  const _NoteTagSheet({required this.noteId});

  final String noteId;

  @override
  ConsumerState<_NoteTagSheet> createState() => _NoteTagSheetState();
}

class _NoteTagSheetState extends ConsumerState<_NoteTagSheet> {
  final _inputController = TextEditingController();
  final Set<int> _optimisticSelected = {};
  final Set<int> _pendingTagIds = {};
  final List<TagItem> _createdTags = [];
  bool _syncedSelection = false;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _inputController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  void _syncInitialSelection(List<TagItem> assigned) {
    if (_syncedSelection) return;
    _syncedSelection = true;
    _optimisticSelected
      ..clear()
      ..addAll(assigned.map((t) => t.id));
  }

  List<TagItem> _mergeTags(List<TagItem> remote) {
    final map = <int, TagItem>{for (final tag in remote) tag.id: tag};
    for (final tag in _createdTags) {
      map.putIfAbsent(tag.id, () => tag);
    }
    return map.values.toList();
  }

  Future<void> _toggleTag(TagItem tag) async {
    if (_pendingTagIds.contains(tag.id)) return;
    final adding = !_optimisticSelected.contains(tag.id);
    Haptics.tap();
    setState(() {
      _pendingTagIds.add(tag.id);
      if (adding) {
        _optimisticSelected.add(tag.id);
      } else {
        _optimisticSelected.remove(tag.id);
      }
    });

    try {
      final api = ref.read(apiProvider);
      if (adding) {
        await api.notepad.addTagToNote(widget.noteId, tag.id);
      } else {
        await api.notepad.removeTagFromNote(widget.noteId, tag.id);
      }
      bumpRevision(ref, const [ContentKind.notes]);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (adding) {
          _optimisticSelected.remove(tag.id);
        } else {
          _optimisticSelected.add(tag.id);
        }
      });
      showError(context, error);
    } finally {
      if (mounted) {
        setState(() => _pendingTagIds.remove(tag.id));
      }
    }
  }

  Future<void> _createAndAttach() async {
    final name = _inputController.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final api = ref.read(apiProvider);
      final tag = await api.notepad.createTag(name);
      _inputController.clear();
      if (!mounted) return;
      setState(() {
        _createdTags.add(tag);
        _optimisticSelected.add(tag.id);
        _pendingTagIds.add(tag.id);
      });
      try {
        await api.notepad.addTagToNote(widget.noteId, tag.id);
        Haptics.success();
        bumpRevision(ref, const [ContentKind.notes]);
      } catch (error) {
        if (mounted) {
          setState(() => _optimisticSelected.remove(tag.id));
          showError(context, error);
        }
      } finally {
        if (mounted) {
          setState(() => _pendingTagIds.remove(tag.id));
        }
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEdit = ref.watch(sessionProvider.select((s) => s.canEdit));
    final allTagsAsync = ref.watch(noteTagsProvider);
    final itemTagsAsync = ref.watch(noteItemTagsProvider(widget.noteId));

    if (itemTagsAsync.hasValue) {
      _syncInitialSelection(itemTagsAsync.requireValue);
    }

    final allTags = _mergeTags(allTagsAsync.valueOrNull ?? const []);
    final isLoading =
        (allTagsAsync.isLoading && allTags.isEmpty) ||
        (itemTagsAsync.isLoading && !_syncedSelection);
    final hasError =
        (allTagsAsync.hasError && allTags.isEmpty) ||
        (itemTagsAsync.hasError && !_syncedSelection);
    final error = allTagsAsync.error ?? itemTagsAsync.error;

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxListHeight = MediaQuery.sizeOf(context).height * 0.45;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('管理标签', style: theme.textTheme.titleLarge),
                ),
                if (_syncedSelection && _optimisticSelected.isNotEmpty)
                  Text(
                    '已选 ${_optimisticSelected.length} 个',
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
                  ),
              ],
            ),
            if (canEdit) ...[
              Gaps.v16,
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      enabled: !_creating,
                      maxLength: 64,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _createAndAttach(),
                      decoration: const InputDecoration(
                        hintText: '新建标签并添加…',
                        counterText: '',
                        isDense: true,
                        prefixIcon: Icon(Icons.add_rounded, size: 20),
                      ),
                    ),
                  ),
                  Gaps.h8,
                  FilledButton.tonal(
                    onPressed: _creating || _inputController.text.trim().isEmpty
                        ? null
                        : _createAndAttach,
                    child: _creating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('新建'),
                  ),
                ],
              ),
            ],
            Gaps.v12,
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: Gaps.xl),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
              )
            else if (hasError)
              ErrorView(
                error: error!,
                compact: true,
                onRetry: () {
                  ref.invalidate(noteTagsProvider);
                  ref.invalidate(noteItemTagsProvider(widget.noteId));
                },
              )
            else if (allTags.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Gaps.xl),
                child: EmptyView(
                  icon: Icons.sell_outlined,
                  title: '还没有标签',
                  message: canEdit ? '在上方输入名称，创建后自动勾选' : null,
                  compact: true,
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxListHeight),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: allTags.length,
                  itemBuilder: (context, index) {
                    final tag = allTags[index];
                    final checked = _optimisticSelected.contains(tag.id);
                    final pending = _pendingTagIds.contains(tag.id);
                    return CheckboxListTile(
                      value: checked,
                      onChanged: canEdit && !pending ? (_) => _toggleTag(tag) : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.xs),
                      shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        tag.name,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: checked ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      secondary: pending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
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
