import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'capture_logic.dart';

enum _UploadStatus { uploading, done, error }

/// 快速记录中的一张图片附件。
class _Attachment {
  _Attachment({required this.uid, required this.name, required this.bytes, required this.mime});

  final String uid;
  final String name;
  final Uint8List bytes;
  final String mime;
  _UploadStatus status = _UploadStatus.uploading;
  double progress = 0;
  UploadedImage? result;
}

/// 首页「快速记录」卡片：闪念 / 笔记 / 链接书签 / 图片一步到位。
class QuickCaptureCard extends ConsumerStatefulWidget {
  const QuickCaptureCard({super.key, this.onCaptured});

  /// 发布成功后的回调，参数为 `murmur | note | image | bookmark`。
  final ValueChanged<String>? onCaptured;

  @override
  ConsumerState<QuickCaptureCard> createState() => _QuickCaptureCardState();
}

class _QuickCaptureCardState extends ConsumerState<QuickCaptureCard> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final List<_Attachment> _attachments = [];
  final List<TagItem> _tags = [];
  bool _submitting = false;
  int _uidSeed = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _lastText = '';

  void _onTextChanged() {
    // 只在影响按钮状态时重建。
    final text = _controller.text;
    final changed = text.trim().isEmpty != _lastText.trim().isEmpty || isPureUrl(text) != isPureUrl(_lastText);
    _lastText = text;
    if (changed) setState(() {});
  }

  bool get _hasUploading => _attachments.any((a) => a.status == _UploadStatus.uploading);

  List<UploadedImage> get _uploaded => [
        for (final a in _attachments)
          if (a.status == _UploadStatus.done && a.result != null) a.result!,
      ];

  bool get _pureUrl => _attachments.isEmpty && isPureUrl(_controller.text);

  bool get _canSubmit =>
      !_submitting && !_hasUploading && (_controller.text.trim().isNotEmpty || _uploaded.isNotEmpty);

  void _reset({bool keepText = false}) {
    setState(() {
      if (!keepText) _controller.clear();
      _attachments.clear();
      _tags.clear();
    });
  }

  // ─── 图片 ───────────────────────────────────────────────

  Future<void> _pickImages() async {
    final List<XFile> files;
    try {
      files = await ImagePicker().pickMultiImage();
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (files.isEmpty || !mounted) return;
    for (final file in files) {
      final bytes = await file.readAsBytes();
      final name = file.name.isEmpty ? 'image-${DateTime.now().millisecondsSinceEpoch}.jpg' : file.name;
      final attachment = _Attachment(
        uid: '${_uidSeed++}',
        name: name,
        bytes: bytes,
        mime: file.mimeType ?? guessMime(name, bytes, fallback: 'image/jpeg'),
      );
      if (!mounted) return;
      setState(() => _attachments.add(attachment));
      _upload(attachment);
    }
  }

  Future<void> _upload(_Attachment attachment) async {
    setState(() {
      attachment.status = _UploadStatus.uploading;
      attachment.progress = 0;
    });
    try {
      final result = await uploadImageToBed(
        ref.read(apiProvider),
        name: attachment.name,
        bytes: attachment.bytes,
        mime: attachment.mime,
        onProgress: (p) {
          if (mounted && _attachments.contains(attachment)) {
            setState(() => attachment.progress = p);
          }
        },
      );
      if (!mounted || !_attachments.contains(attachment)) return;
      setState(() {
        attachment.result = result;
        attachment.status = _UploadStatus.done;
      });
    } catch (error) {
      if (!mounted || !_attachments.contains(attachment)) return;
      setState(() => attachment.status = _UploadStatus.error);
      showError(context, error);
    }
  }

  void _removeAttachment(_Attachment attachment) {
    setState(() => _attachments.remove(attachment));
  }

  // ─── 标签 ───────────────────────────────────────────────

  Future<void> _pickTags() async {
    final selected = await showModalBottomSheet<List<TagItem>>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _TagPickerSheet(initial: List.of(_tags)),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _tags
        ..clear()
        ..addAll(selected);
    });
  }

  // ─── 发布 ───────────────────────────────────────────────

  Future<void> _submit() async {
    if (_pureUrl) return _saveBookmark();
    return _publishNote();
  }

  Future<void> _publishNote() async {
    if (!_canSubmit) return;
    final raw = _controller.text.trim();
    final uploaded = _uploaded;
    final container = ProviderScope.containerOf(context);
    final router = GoRouter.of(context);

    if (raw.isEmpty) {
      // 只有图片：已经在图床里了。
      _reset();
      Haptics.success();
      bumpRevision(container, const [ContentKind.images]);
      widget.onCaptured?.call('image');
      showMessage(
        context,
        '已上传到图床',
        action: SnackBarAction(label: '查看', onPressed: () => router.go(Routes.libraryTab('images'))),
      );
      return;
    }

    setState(() => _submitting = true);
    final api = ref.read(apiProvider);
    try {
      final parts = splitCaptureText(raw);
      final body = appendImages(parts.body, uploaded);
      final note = await api.notepad.createNote(
        title: parts.title,
        content: body,
      );
      var tagFailed = false;
      if (_tags.isNotEmpty) {
        try {
          await Future.wait([for (final tag in _tags) api.notepad.addTagToNote(note.id, tag.id)]);
        } catch (_) {
          tagFailed = true;
        }
      }
      if (!mounted) return;
      _reset();
      _focus.unfocus();
      Haptics.success();
      bumpRevision(container, [ContentKind.notes, if (uploaded.isNotEmpty) ContentKind.images]);
      widget.onCaptured?.call(body.isEmpty ? 'murmur' : 'note');
      showMessage(
        context,
        tagFailed ? '已发布，但标签添加失败' : '已发布',
        action: SnackBarAction(label: '查看', onPressed: () => router.push(Routes.note(note.id))),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _saveBookmark() async {
    final url = detectUrl(_controller.text.trim());
    if (url == null || _submitting) return;
    setState(() => _submitting = true);
    final api = ref.read(apiProvider);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    final extra = _controller.text.replaceFirst(url, '').trim();
    var title = fallbackTitleFromUrl(url);
    var description = extra;
    String? content;
    try {
      // 服务器可能没有配置抓取，失败时静默回退。
      final preview = await api.bookmark.fetchUrl(url);
      if (preview.title.trim().isNotEmpty) title = preview.title.trim();
      if (preview.description.trim().isNotEmpty) {
        description = extra.isEmpty ? preview.description.trim() : '$extra\n${preview.description.trim()}';
      }
      if (preview.content.isNotEmpty) content = preview.content;
    } catch (_) {}
    try {
      final bookmark = await api.bookmark.add(
        type: 'url',
        title: title.characters.take(255).toString(),
        description: description,
        content: content,
        url: url,
      );
      if (!mounted) return;
      _reset();
      _focus.unfocus();
      Haptics.success();
      bumpRevision(container, const [ContentKind.bookmarks]);
      widget.onCaptured?.call('bookmark');
      showMessage(
        context,
        '已存为书签',
        action: SnackBarAction(label: '查看', onPressed: () => router.push(Routes.bookmark(bookmark.id))),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 「展开」：带着当前内容进入完整编辑器；编辑器保存后清空卡片。
  Future<void> _expand() async {
    final parts = splitCaptureText(_controller.text);
    final draft = NoteDraft(title: parts.title, content: appendImages(parts.body, _uploaded));
    final before = ref.read(revisionProvider(ContentKind.notes));
    _focus.unfocus();
    await context.push(Routes.noteNew, extra: draft);
    if (!mounted) return;
    if (ref.read(revisionProvider(ContentKind.notes)) != before) _reset();
  }

  @override
  Widget build(BuildContext context) {
    // 切换空间时清掉附件与标签（它们属于旧空间）。
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) => _reset(keepText: true));
    final scheme = Theme.of(context).colorScheme;
    final pureUrl = _pureUrl;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.sm, Gaps.sm, Gaps.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: Gaps.sm),
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: '记点什么…',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                  hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
            _Collapsible(visible: pureUrl, child: const _UrlHint()),
            _Collapsible(
              visible: _attachments.isNotEmpty,
              child: _AttachmentStrip(
                attachments: _attachments,
                onRemove: _removeAttachment,
                onRetry: _upload,
              ),
            ),
            _Collapsible(
              visible: _tags.isNotEmpty,
              child: Padding(
                padding: const EdgeInsets.only(top: Gaps.xs, right: Gaps.sm),
                child: Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  children: [
                    for (final tag in _tags)
                      InputChip(
                        label: Text(tag.name),
                        avatar: const Icon(Icons.tag_rounded, size: 16),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => setState(() => _tags.remove(tag)),
                      ),
                  ],
                ),
              ),
            ),
            _CaptureToolbar(
              busy: _submitting,
              uploading: _hasUploading,
              canSubmit: _canSubmit,
              pureUrl: pureUrl,
              tagCount: _tags.length,
              onPickImages: _pickImages,
              onPickTags: _pickTags,
              onExpand: _expand,
              onSubmit: _submit,
              onPublishAsNote: _publishNote,
            ),
          ],
        ),
      ),
    );
  }
}

/// 带高度动画的显隐。
class _Collapsible extends StatelessWidget {
  const _Collapsible({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: Motion.medium2,
      curve: Motion.emphasized,
      alignment: Alignment.topCenter,
      child: visible ? child : const SizedBox(width: double.infinity),
    );
  }
}

class _UrlHint extends StatelessWidget {
  const _UrlHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: Gaps.xs, bottom: Gaps.xs, right: Gaps.sm),
      child: Row(
        children: [
          Icon(Icons.link_rounded, size: 16, color: scheme.primary),
          Gaps.h8,
          Expanded(
            child: Text(
              '识别到链接，可直接存为书签',
              style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentStrip extends StatelessWidget {
  const _AttachmentStrip({required this.attachments, required this.onRemove, required this.onRetry});

  final List<_Attachment> attachments;
  final ValueChanged<_Attachment> onRemove;
  final ValueChanged<_Attachment> onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 80,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
        itemCount: attachments.length,
        separatorBuilder: (_, _) => Gaps.h8,
        itemBuilder: (context, index) {
          final attachment = attachments[index];
          return _AttachmentThumb(
            key: ValueKey(attachment.uid),
            attachment: attachment,
            onRemove: () => onRemove(attachment),
            onRetry: () => onRetry(attachment),
          );
        },
      ),
    );
  }
}

class _AttachmentThumb extends StatelessWidget {
  const _AttachmentThumb({super.key, required this.attachment, required this.onRemove, required this.onRetry});

  final _Attachment attachment;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = attachment.status;
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: Radii.mdAll,
            child: Image.memory(attachment.bytes, fit: BoxFit.cover, cacheWidth: 216, gaplessPlayback: true),
          ),
          if (status != _UploadStatus.done)
            ClipRRect(
              borderRadius: Radii.mdAll,
              child: Material(
                color: scheme.scrim.withValues(alpha: 0.45),
                child: InkWell(
                  onTap: status == _UploadStatus.error ? onRetry : null,
                  child: Center(
                    child: status == _UploadStatus.error
                        ? Icon(Icons.refresh_rounded, color: scheme.onPrimary)
                        : SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(
                              value: attachment.progress <= 0 ? null : attachment.progress,
                              strokeWidth: 2.5,
                              color: scheme.onPrimary,
                              backgroundColor: scheme.onPrimary.withValues(alpha: 0.25),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 2,
            right: 2,
            child: Material(
              color: scheme.inverseSurface.withValues(alpha: 0.7),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close_rounded, size: 14, color: scheme.onInverseSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CaptureToolbar extends StatelessWidget {
  const _CaptureToolbar({
    required this.busy,
    required this.uploading,
    required this.canSubmit,
    required this.pureUrl,
    required this.tagCount,
    required this.onPickImages,
    required this.onPickTags,
    required this.onExpand,
    required this.onSubmit,
    required this.onPublishAsNote,
  });

  final bool busy;
  final bool uploading;
  final bool canSubmit;
  final bool pureUrl;
  final int tagCount;
  final VoidCallback onPickImages;
  final VoidCallback onPickTags;
  final VoidCallback onExpand;
  final VoidCallback onSubmit;
  final VoidCallback onPublishAsNote;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final String label;
    final IconData icon;
    if (uploading) {
      label = '上传中';
      icon = Icons.cloud_upload_outlined;
    } else if (pureUrl) {
      label = '存为书签';
      icon = Icons.bookmark_add_outlined;
    } else {
      label = '发布';
      icon = Icons.send_rounded;
    }
    final enabled = pureUrl ? !busy : canSubmit;

    return Row(
      children: [
        IconButton(
          tooltip: '添加图片',
          onPressed: busy ? null : onPickImages,
          icon: const Icon(Icons.add_photo_alternate_outlined),
        ),
        IconButton(
          tooltip: '标签',
          onPressed: busy ? null : onPickTags,
          color: tagCount > 0 ? scheme.primary : null,
          icon: Badge(
            isLabelVisible: tagCount > 0,
            label: Text('$tagCount'),
            child: const Icon(Icons.sell_outlined),
          ),
        ),
        IconButton(
          tooltip: '展开编辑',
          onPressed: busy ? null : onExpand,
          icon: const Icon(Icons.open_in_full_rounded),
        ),
        const Spacer(),
        if (pureUrl && !busy)
          TextButton(onPressed: onPublishAsNote, child: const Text('发闪念')),
        Gaps.h4,
        FilledButton.icon(
          onPressed: enabled ? onSubmit : null,
          icon: AnimatedSwitcher(
            duration: Motion.short4,
            child: busy || uploading
                ? SizedBox(
                    key: const ValueKey('busy'),
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
                  )
                : Icon(icon, key: ValueKey(icon), size: 18),
          ),
          label: Text(label),
        ),
      ],
    );
  }
}

/// 选择笔记标签的底部面板，返回选中的标签。
class _TagPickerSheet extends ConsumerStatefulWidget {
  const _TagPickerSheet({required this.initial});

  final List<TagItem> initial;

  @override
  ConsumerState<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends ConsumerState<_TagPickerSheet> {
  late final Set<int> _selected = widget.initial.map((t) => t.id).toSet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tagsAsync = ref.watch(noteTagsProvider);
    final tags = tagsAsync.valueOrNull ?? const <TagItem>[];

    Widget body;
    if (tagsAsync.isLoading && tags.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.all(Gaps.xl),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (tagsAsync.hasError && tags.isEmpty) {
      body = ErrorView(error: tagsAsync.error!, compact: true, onRetry: () => ref.invalidate(noteTagsProvider));
    } else if (tags.isEmpty) {
      body = EmptyView(
        icon: Icons.sell_outlined,
        title: '还没有笔记标签',
        compact: true,
        action: FilledButton.tonalIcon(
          onPressed: () {
            Navigator.of(context).pop();
            context.push(Routes.tags('notes'));
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('创建标签'),
        ),
      );
    } else {
      body = Wrap(
        spacing: Gaps.sm,
        runSpacing: Gaps.sm,
        children: [
          for (final tag in tags)
            FilterChip(
              label: Text(tag.name),
              selected: _selected.contains(tag.id),
              onSelected: (on) {
                Haptics.tap();
                setState(() => on ? _selected.add(tag.id) : _selected.remove(tag.id));
              },
            ),
        ],
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('添加标签', style: theme.textTheme.titleLarge),
            Gaps.v16,
            Flexible(child: SingleChildScrollView(child: body)),
            Gaps.v16,
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop([
                  for (final tag in tags)
                    if (_selected.contains(tag.id)) tag,
                ]),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
