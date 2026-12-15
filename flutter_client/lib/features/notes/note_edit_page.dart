import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/design.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'markdown_toolbar.dart';
import 'notes_providers.dart';

class NoteEditPage extends ConsumerStatefulWidget {
  const NoteEditPage({super.key, this.id, this.draft});

  final String? id;
  final NoteDraft? draft;

  @override
  ConsumerState<NoteEditPage> createState() => _NoteEditPageState();
}

class _NoteEditPageState extends ConsumerState<NoteEditPage> {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _undoController = UndoHistoryController();
  final _titleFocus = FocusNode();
  final _contentFocus = FocusNode();
  final _draftDebouncer = Debouncer(const Duration(seconds: 2));

  final Set<int> _selectedTagIds = {};
  String _initialTitle = '';
  String _initialContent = '';
  bool _loading = false;
  Object? _loadError;
  bool _saving = false;
  bool _previewMode = false;
  bool _suppressListeners = false;
  int _uploadingCount = 0;
  double _uploadProgress = 0;
  int _uploadSeq = 0;

  bool get _isNew => widget.id == null;

  String get _draftKey => 'note_draft_${widget.id ?? 'new'}';

  bool get _hasChanges =>
      _titleController.text != _initialTitle ||
      _contentController.text != _initialContent ||
      (_isNew && _selectedTagIds.isNotEmpty);

  bool get _isBothEmpty =>
      _titleController.text.trim().isEmpty && _contentController.text.trim().isEmpty;

  bool get _canSave => !_saving && !_loading && _uploadingCount == 0 && _hasChanges && !_isBothEmpty;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onTextChanged);

    if (_isNew) {
      final incoming = widget.draft;
      if (incoming != null && (incoming.title.isNotEmpty || incoming.content.isNotEmpty)) {
        _suppressListeners = true;
        _titleController.text = incoming.title;
        _contentController.text = incoming.content;
        _suppressListeners = false;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => _checkSavedDraft());
      }
    } else {
      _loadNote();
    }
  }

  @override
  void dispose() {
    _draftDebouncer.dispose();
    _titleController.removeListener(_onTextChanged);
    _contentController.removeListener(_onTextChanged);
    _titleController.dispose();
    _contentController.dispose();
    _undoController.dispose();
    _titleFocus.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (_suppressListeners) return;
    setState(() {});
    _scheduleDraftSave();
  }

  void _scheduleDraftSave() {
    _draftDebouncer(() async {
      final prefs = await SharedPreferences.getInstance();
      if (_titleController.text == _initialTitle && _contentController.text == _initialContent) {
        await prefs.remove(_draftKey);
        return;
      }
      if (_isBothEmpty) {
        await prefs.remove(_draftKey);
        return;
      }
      await prefs.setString(
        _draftKey,
        jsonEncode({
          'title': _titleController.text,
          'content': _contentController.text,
        }),
      );
    });
  }

  Future<void> _clearDraft() async {
    _draftDebouncer.dispose();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_draftKey);
  }

  Future<void> _checkSavedDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty || !mounted) return;
    String draftTitle = '';
    String draftContent = '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      draftTitle = '${decoded['title'] ?? ''}';
      draftContent = '${decoded['content'] ?? ''}';
    } catch (_) {
      await prefs.remove(_draftKey);
      return;
    }

    if (draftTitle.trim().isEmpty && draftContent.trim().isEmpty) {
      await prefs.remove(_draftKey);
      return;
    }
    if (draftTitle == _initialTitle && draftContent == _initialContent) {
      await prefs.remove(_draftKey);
      return;
    }
    if (!mounted) return;

    final restore = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.restore_rounded),
        title: const Text('恢复草稿？'),
        content: const Text('发现上次未保存的编辑内容，是否继续编辑？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('丢弃'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('恢复草稿'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (restore == true) {
      _suppressListeners = true;
      _titleController.text = draftTitle;
      _contentController.text = draftContent;
      _suppressListeners = false;
      setState(() {});
    } else if (restore == false) {
      await prefs.remove(_draftKey);
    }
  }

  Future<void> _loadNote() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final note = await ref.read(apiProvider).notepad.getNoteById(widget.id!);
      if (!mounted) return;
      _suppressListeners = true;
      _titleController.text = note.title;
      _contentController.text = note.content;
      _initialTitle = note.title;
      _initialContent = note.content;
      _suppressListeners = false;
      setState(() => _loading = false);
      await _checkSavedDraft();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  // ─── 保存与退出 ─────────────────────────────────────────────

  Future<bool> _save() async {
    if (_saving || _uploadingCount > 0) return false;
    final content = _contentController.text;
    var title = _titleController.text.trim();
    if (title.isEmpty) {
      title = deriveTitleFromContent(content, maxChars: 60);
    }
    if (title.isEmpty && content.trim().isEmpty) {
      showMessage(context, '请先输入标题或内容');
      return false;
    }

    _draftDebouncer.dispose();
    setState(() => _saving = true);
    final api = ref.read(apiProvider);
    try {
      if (_isNew) {
        final created = await api.notepad.createNote(title: title, content: content);
        var tagError = false;
        if (_selectedTagIds.isNotEmpty) {
          try {
            await Future.wait([
              for (final tagId in _selectedTagIds) api.notepad.addTagToNote(created.id, tagId),
            ]);
          } catch (_) {
            tagError = true;
          }
        }
        await _clearDraft();
        bumpRevision(ref, const [ContentKind.notes]);
        Haptics.success();
        if (!mounted) return true;
        if (tagError) {
          showMessage(context, '笔记已创建，但部分标签添加失败');
        }
        context.pushReplacement(Routes.note(created.id));
        return true;
      } else {
        await api.notepad.updateNote(id: widget.id!, title: title, content: content);
        await _clearDraft();
        bumpRevision(ref, const [ContentKind.notes]);
        Haptics.success();
        if (!mounted) return true;
        showMessage(context, '已保存');
        context.pop();
        return true;
      }
    } catch (error) {
      if (mounted) showError(context, error);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handleClose() async {
    if (_saving) return;
    if (!_hasChanges) {
      context.pop();
      return;
    }
    final action = await showDialog<_ExitAction>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('有未保存的更改'),
          content: const Text('离开前是否保存当前内容？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_ExitAction.cancel),
              child: const Text('继续编辑'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_ExitAction.discard),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              child: const Text('放弃'),
            ),
            if (!_isBothEmpty && _uploadingCount == 0)
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(_ExitAction.save),
                child: const Text('保存'),
              ),
          ],
        );
      },
    );
    if (!mounted || action == null || action == _ExitAction.cancel) return;
    if (action == _ExitAction.discard) {
      await _clearDraft();
      if (mounted) context.pop();
    } else if (action == _ExitAction.save) {
      await _save();
    }
  }

  // ─── 工具栏动作 ─────────────────────────────────────────────

  void _applyFormat(VoidCallback action) {
    Haptics.tap();
    if (!_contentFocus.hasFocus) {
      _contentFocus.requestFocus();
    }
    action();
  }

  Future<void> _insertLink() async {
    Haptics.tap();
    final url = await promptText(
      context,
      title: '插入链接',
      hint: 'https://example.com',
      confirmLabel: '插入',
      keyboardType: TextInputType.url,
    );
    if (url == null || url.trim().isEmpty || !mounted) return;
    _contentFocus.requestFocus();
    MarkdownEditHelper.insertLink(_contentController, url);
  }

  Future<void> _pickAndUploadImage() async {
    Haptics.tap();
    ImageSource? source;
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.photo_library_outlined,
          label: '从相册选择',
          onTap: () => source = ImageSource.gallery,
        ),
        SheetAction(
          icon: Icons.photo_camera_outlined,
          label: '拍照',
          onTap: () => source = ImageSource.camera,
        ),
      ],
      title: '插入图片',
    );
    if (source == null || !mounted) return;

    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: source!, requestFullMetadata: false);
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (picked == null || !mounted) return;

    final Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (!mounted) return;

    final rawName = picked.name.trim().isEmpty
        ? 'image-${DateTime.now().millisecondsSinceEpoch}.jpg'
        : picked.name.trim();
    final header = bytes.length > 16 ? bytes.sublist(0, 16) : bytes;
    final mime = lookupMimeType(rawName, headerBytes: header) ?? picked.mimeType ?? 'image/jpeg';

    final seq = ++_uploadSeq;
    final placeholder = _uploadingCount == 0 ? '![上传中…]()' : '![上传中… #$seq]()';
    MarkdownEditHelper.insertSnippet(_contentController, placeholder, block: true);

    setState(() {
      _uploadingCount++;
      _uploadProgress = 0;
    });

    final api = ref.read(apiProvider);
    try {
      final slot = await api.imageBed.getUploadUrl(filename: rawName, type: mime);
      await api.uploadBytes(
        url: slot.url,
        bytes: bytes,
        contentType: mime,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );
      await api.imageBed.addImage(name: rawName, filename: slot.filename);
      bumpRevision(ref, const [ContentKind.images]);
      final publicUrl = resolveMediaUrl(slot.filename);
      final safeAlt = rawName.replaceAll(RegExp(r'[\[\]]'), '');
      if (mounted) {
        _replacePlaceholder(placeholder, '![$safeAlt]($publicUrl)');
        Haptics.success();
      }
    } catch (error) {
      if (mounted) {
        _replacePlaceholder(placeholder, '');
        showError(context, error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploadingCount = (_uploadingCount - 1).clamp(0, 999);
          if (_uploadingCount == 0) _uploadProgress = 0;
        });
      }
    }
  }

  void _replacePlaceholder(String placeholder, String replacement) {
    final text = _contentController.text;
    final idx = text.indexOf(placeholder);
    if (idx < 0) {
      if (replacement.isNotEmpty) {
        MarkdownEditHelper.insertSnippet(_contentController, replacement, block: true);
      }
      return;
    }
    final nextText = text.replaceRange(idx, idx + placeholder.length, replacement);
    final sel = _contentController.selection;
    var nextSel = sel;
    if (sel.isValid) {
      final delta = replacement.length - placeholder.length;
      int shift(int offset) {
        if (offset <= idx) return offset;
        if (offset >= idx + placeholder.length) return offset + delta;
        return idx + replacement.length;
      }

      nextSel = TextSelection(
        baseOffset: shift(sel.baseOffset).clamp(0, nextText.length),
        extentOffset: shift(sel.extentOffset).clamp(0, nextText.length),
      );
    }
    _contentController.value = TextEditingValue(text: nextText, selection: nextSel);
  }

  Future<void> _pickAndInsertResource() async {
    Haptics.tap();
    String? type;
    await showActions(
      context,
      [
        SheetAction(
          icon: typeIcon('note'),
          label: '笔记',
          onTap: () => type = 'note',
        ),
        SheetAction(
          icon: typeIcon('file'),
          label: '网盘文件',
          onTap: () => type = 'file',
        ),
        SheetAction(
          icon: typeIcon('bookmark'),
          label: '书签',
          onTap: () => type = 'bookmark',
        ),
        SheetAction(
          icon: typeIcon('image'),
          label: '图床图片',
          onTap: () => type = 'image',
        ),
      ],
      title: '插入资源卡片',
    );
    if (type == null || !mounted) return;

    final picked = await context.push<TodoRef>(Routes.pick(type!));
    if (picked == null || !mounted) return;

    final snippet = MarkdownEditHelper.buildResourceMarkdown(picked);
    _contentFocus.requestFocus();
    MarkdownEditHelper.insertSnippet(_contentController, snippet, block: true);
    Haptics.success();
  }

  Future<void> _quickCreateTag() async {
    final name = await promptText(
      context,
      title: '新建标签',
      hint: '输入标签名称',
      confirmLabel: '创建',
      maxLength: 64,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final created = await ref.read(apiProvider).notepad.createTag(name.trim());
      bumpRevision(ref, const [ContentKind.notes]);
      Haptics.success();
      if (mounted) {
        setState(() => _selectedTagIds.add(created.id));
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tags = _isNew ? (ref.watch(noteTagsProvider).valueOrNull ?? const <TagItem>[]) : const <TagItem>[];
    final charCount = countNoteChars(_contentController.text);

    return PopScope(
      canPop: !_hasChanges || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleClose();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          leading: IconButton(
            tooltip: '关闭',
            onPressed: _saving ? null : _handleClose,
            icon: const Icon(Icons.close_rounded),
          ),
          titleSpacing: 0,
          title: Text(
            _isNew ? '新建笔记' : '编辑笔记',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          actions: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('编辑')),
                ButtonSegment(value: true, label: Text('预览')),
              ],
              selected: {_previewMode},
              onSelectionChanged: (selection) {
                Haptics.tap();
                final next = selection.first;
                if (next) FocusScope.of(context).unfocus();
                setState(() => _previewMode = next);
              },
            ),
            Gaps.h8,
            FilledButton.tonal(
              onPressed: _canSave ? _save : null,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
            Gaps.h12,
          ],
        ),
        body: _buildBody(theme, scheme, tags, charCount),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme scheme, List<TagItem> tags, int charCount) {
    if (_loading) {
      return const _EditSkeleton();
    }
    if (_loadError != null) {
      return ErrorView(error: _loadError!, onRetry: _loadNote);
    }

    return Column(
      children: [
        if (_uploadingCount > 0)
          LinearProgressIndicator(
            value: _uploadProgress > 0 && _uploadProgress < 1 ? _uploadProgress : null,
            minHeight: 2,
          ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.short4,
            switchInCurve: Motion.standardDecelerate,
            switchOutCurve: Motion.standardAccelerate,
            child: _previewMode
                ? _buildPreview(theme, scheme)
                : _buildEditor(theme, scheme, tags),
          ),
        ),
        if (!_previewMode)
          SafeArea(
            top: false,
            child: MarkdownToolbar(
              undoController: _undoController,
              charCount: charCount,
              uploadingImage: _uploadingCount > 0,
              onHeading: () => _applyFormat(() => MarkdownEditHelper.cycleHeading(_contentController)),
              onBold: () => _applyFormat(
                () => MarkdownEditHelper.wrapSelection(
                  _contentController,
                  prefix: '**',
                  suffix: '**',
                  placeholder: '粗体文字',
                ),
              ),
              onItalic: () => _applyFormat(
                () => MarkdownEditHelper.wrapSelection(
                  _contentController,
                  prefix: '*',
                  suffix: '*',
                  placeholder: '斜体文字',
                ),
              ),
              onStrikethrough: () => _applyFormat(
                () => MarkdownEditHelper.wrapSelection(
                  _contentController,
                  prefix: '~~',
                  suffix: '~~',
                  placeholder: '删除线',
                ),
              ),
              onBulletList: () =>
                  _applyFormat(() => MarkdownEditHelper.toggleLinePrefix(_contentController, '- ')),
              onOrderedList: () =>
                  _applyFormat(() => MarkdownEditHelper.toggleOrderedList(_contentController)),
              onTaskList: () =>
                  _applyFormat(() => MarkdownEditHelper.toggleTaskList(_contentController)),
              onQuote: () =>
                  _applyFormat(() => MarkdownEditHelper.toggleLinePrefix(_contentController, '> ')),
              onInlineCode: () => _applyFormat(
                () => MarkdownEditHelper.wrapSelection(
                  _contentController,
                  prefix: '`',
                  suffix: '`',
                  placeholder: '代码',
                ),
              ),
              onCodeBlock: () =>
                  _applyFormat(() => MarkdownEditHelper.insertCodeBlock(_contentController)),
              onLink: _insertLink,
              onImage: _pickAndUploadImage,
              onResourceCard: _pickAndInsertResource,
              onHideKeyboard: () => FocusScope.of(context).unfocus(),
            ),
          ),
      ],
    );
  }

  Widget _buildEditor(ThemeData theme, ColorScheme scheme, List<TagItem> tags) {
    return SingleChildScrollView(
      key: const ValueKey('edit'),
      padding: const EdgeInsets.fromLTRB(20, Gaps.sm, 20, Gaps.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _titleController,
            focusNode: _titleFocus,
            maxLines: null,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _contentFocus.requestFocus(),
            textCapitalization: TextCapitalization.sentences,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
            decoration: InputDecoration(
              hintText: '标题',
              hintStyle: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
              ),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const Divider(height: 24),
          TextField(
            controller: _contentController,
            focusNode: _contentFocus,
            undoController: _undoController,
            minLines: 14,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
            decoration: InputDecoration(
              hintText: '开始书写，支持 Markdown 语法…',
              hintStyle: theme.textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
              ),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (_isNew) ...[
            Gaps.v24,
            const Divider(height: 1),
            Gaps.v12,
            Row(
              children: [
                Icon(Icons.sell_outlined, size: 16, color: scheme.onSurfaceVariant),
                Gaps.h8,
                Text(
                  '标签',
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            Gaps.v8,
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              children: [
                for (final tag in tags)
                  FilterChip(
                    label: Text(tag.name),
                    selected: _selectedTagIds.contains(tag.id),
                    visualDensity: VisualDensity.compact,
                    onSelected: (selected) {
                      Haptics.tap();
                      setState(() {
                        if (selected) {
                          _selectedTagIds.add(tag.id);
                        } else {
                          _selectedTagIds.remove(tag.id);
                        }
                      });
                    },
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('新建标签'),
                  visualDensity: VisualDensity.compact,
                  onPressed: _quickCreateTag,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreview(ThemeData theme, ColorScheme scheme) {
    final title = noteDisplayTitle(_titleController.text, _contentController.text);
    final content = _contentController.text;
    return SingleChildScrollView(
      key: const ValueKey('preview'),
      padding: const EdgeInsets.fromLTRB(20, Gaps.sm, 20, Gaps.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
          const Divider(height: 24),
          if (content.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gaps.xl),
              child: Text(
                '暂无正文内容',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            MarkdownView(data: content, selectable: true),
        ],
      ),
    );
  }
}

enum _ExitAction { save, discard, cancel }

class _EditSkeleton extends StatelessWidget {
  const _EditSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, Gaps.md, 20, Gaps.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            SkeletonBox(width: 220, height: 28),
            Gaps.v24,
            SkeletonBox(height: 16),
            Gaps.v12,
            SkeletonBox(height: 16),
            Gaps.v12,
            SkeletonBox(width: 240, height: 16),
          ],
        ),
      ),
    );
  }
}
