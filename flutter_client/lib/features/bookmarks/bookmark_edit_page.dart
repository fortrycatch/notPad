import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

enum _FetchState { idle, loading, success, fallback }

class BookmarkEditPage extends ConsumerStatefulWidget {
  const BookmarkEditPage({super.key, this.id, this.initialUrl});

  final int? id;
  final String? initialUrl;

  @override
  ConsumerState<BookmarkEditPage> createState() => _BookmarkEditPageState();
}

class _BookmarkEditPageState extends ConsumerState<BookmarkEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _urlFocus = FocusNode();
  final _pasteDebouncer = Debouncer(const Duration(milliseconds: 420));

  bool _loadingInitial = false;
  Object? _loadError;
  bool _saving = false;
  bool _creatingTag = false;
  _FetchState _fetchState = _FetchState.idle;

  String _bookmarkType = 'url';
  String? _content;
  String? _clipboardUrl;
  String _lastUrlText = '';
  String? _lastFetchedUrl;
  bool _titleManuallyEdited = false;
  bool _descManuallyEdited = false;
  int _fetchTicket = 0;

  final Set<int> _selectedTagIds = {};
  Set<int> _initialTagIds = const {};

  bool get _isEdit => widget.id != null;

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(_onUrlFocusChanged);
    if (_isEdit) {
      _loadExisting();
    } else if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      final initial = widget.initialUrl!.trim();
      _urlController.text = initial;
      _lastUrlText = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchUrl(manual: false);
      });
    } else {
      _checkClipboard();
    }
  }

  @override
  void dispose() {
    _urlFocus.removeListener(_onUrlFocusChanged);
    _urlFocus.dispose();
    _pasteDebouncer.dispose();
    _urlController.dispose();
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _loadExisting() async {
    setState(() {
      _loadingInitial = true;
      _loadError = null;
    });
    try {
      final api = ref.read(apiProvider);
      final results = await Future.wait([
        api.bookmark.getById(widget.id!),
        api.bookmark.getBookmarkTags(widget.id!),
      ]);
      if (!mounted) return;
      final item = results[0] as Bookmark;
      final tags = results[1] as List<TagItem>;
      _bookmarkType = item.type;
      _urlController.text = item.url;
      _lastUrlText = item.url;
      _lastFetchedUrl = item.url;
      _titleController.text = item.title;
      _descController.text = item.description;
      _content = item.content;
      _titleManuallyEdited = true;
      _descManuallyEdited = true;
      _initialTagIds = {for (final t in tags) t.id};
      _selectedTagIds
        ..clear()
        ..addAll(_initialTagIds);
    } catch (error) {
      if (mounted) _loadError = error;
    } finally {
      if (mounted) setState(() => _loadingInitial = false);
    }
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text?.trim() ?? '';
      if (raw.isEmpty) return;
      final match = RegExp(r'https?://[^\s<>"]+').firstMatch(raw);
      final candidate = match?.group(0);
      if (candidate != null && mounted && _urlController.text.trim().isEmpty) {
        setState(() => _clipboardUrl = candidate);
      }
    } catch (_) {
      // 部分平台可能拒绝读取剪贴板，静默忽略。
    }
  }

  void _onUrlFocusChanged() {
    if (!_urlFocus.hasFocus && !_isEdit) {
      final normalized = _normalizeUrl(_urlController.text);
      if (normalized != null && normalized != _lastFetchedUrl) {
        _fetchUrl(manual: false);
      }
    }
  }

  void _onUrlChanged(String value) {
    final prevLen = _lastUrlText.length;
    _lastUrlText = value;
    if (_clipboardUrl != null && value.trim().isNotEmpty) {
      setState(() => _clipboardUrl = null);
    }
    // 识别粘贴操作（一次输入较长 URL）后自动抓取。
    if (!_isEdit && value.length - prevLen >= 8 && _normalizeUrl(value) != null) {
      _pasteDebouncer(() {
        if (mounted) _fetchUrl(manual: false);
      });
    }
  }

  /// 将输入规整为 http/https 链接，非法时返回 null。
  String? _normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final withScheme = trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? trimmed
        : (trimmed.contains('.') && !trimmed.contains(' ') ? 'https://$trimmed' : trimmed);
    final uri = Uri.tryParse(withScheme);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return null;
    }
    return withScheme;
  }

  Future<void> _fetchUrl({required bool manual}) async {
    final normalized = _normalizeUrl(_urlController.text);
    if (normalized == null) {
      if (manual) showMessage(context, '请输入有效的 http/https 链接');
      return;
    }
    if (!manual && normalized == _lastFetchedUrl) return;
    _lastFetchedUrl = normalized;
    if (_urlController.text.trim() != normalized) {
      _urlController.text = normalized;
      _lastUrlText = normalized;
    }

    final ticket = ++_fetchTicket;
    setState(() => _fetchState = _FetchState.loading);
    try {
      final preview = await ref.read(apiProvider).bookmark.fetchUrl(normalized);
      if (!mounted || ticket != _fetchTicket) return;
      if (preview.url.isNotEmpty) {
        _urlController.text = preview.url;
        _lastUrlText = preview.url;
        _lastFetchedUrl = preview.url;
      }
      if (preview.title.trim().isNotEmpty &&
          (manual || !_titleManuallyEdited || _titleController.text.trim().isEmpty)) {
        _titleController.text = preview.title.trim();
      } else if (_titleController.text.trim().isEmpty) {
        _titleController.text = hostOf(normalized) ?? '';
      }
      if (preview.description.trim().isNotEmpty &&
          (manual || !_descManuallyEdited || _descController.text.trim().isEmpty)) {
        _descController.text = preview.description.trim();
      }
      if (preview.content.trim().isNotEmpty) {
        _content = preview.content;
      }
      setState(() => _fetchState = _FetchState.success);
    } catch (_) {
      // 服务端可能未配置抓取服务：静默回退为域名标题，不弹错误弹窗。
      if (!mounted || ticket != _fetchTicket) return;
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = hostOf(normalized) ?? '';
      }
      setState(() => _fetchState = _FetchState.fallback);
    }
  }

  void _applyClipboardUrl() {
    final url = _clipboardUrl;
    if (url == null) return;
    Haptics.tap();
    _urlController.text = url;
    _lastUrlText = url;
    setState(() => _clipboardUrl = null);
    _fetchUrl(manual: false);
  }

  Future<void> _createInlineTag() async {
    if (_creatingTag) return;
    final name = await promptText(
      context,
      title: '新建书签标签',
      hint: '输入标签名称',
      confirmLabel: '创建',
      maxLength: 64,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _creatingTag = true);
    try {
      final created = await ref.read(apiProvider).bookmark.createTag(name.trim());
      bumpRevision(ref, const [ContentKind.bookmarks]);
      if (mounted) {
        setState(() => _selectedTagIds.add(created.id));
        Haptics.success();
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creatingTag = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final rawUrl = _urlController.text.trim();
    String finalUrl = rawUrl;
    if (_bookmarkType == 'url' && rawUrl.isNotEmpty) {
      final normalized = _normalizeUrl(rawUrl);
      if (normalized == null) {
        showMessage(context, '请输入有效的 http/https 链接');
        return;
      }
      finalUrl = normalized;
    }

    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      if (_isEdit) {
        await api.bookmark.update(
          id: widget.id!,
          title: _titleController.text.trim(),
          description: _descController.text.trim(),
          url: _bookmarkType == 'url' ? finalUrl : null,
          content: _content,
        );
        final toAdd = _selectedTagIds.difference(_initialTagIds);
        final toRemove = _initialTagIds.difference(_selectedTagIds);
        if (toAdd.isNotEmpty || toRemove.isNotEmpty) {
          await Future.wait([
            for (final tagId in toAdd) api.bookmark.addTagToBookmark(widget.id!, tagId),
            for (final tagId in toRemove) api.bookmark.removeTagFromBookmark(widget.id!, tagId),
          ]);
        }
      } else {
        await api.bookmark.add(
          type: 'url',
          title: _titleController.text.trim(),
          description: _descController.text.trim(),
          content: _content,
          url: finalUrl,
          tagIds: _selectedTagIds.toList(),
        );
      }
      bumpRevision(ref, const [ContentKind.bookmarks]);
      Haptics.success();
      if (mounted) {
        Navigator.of(context).pop(true);
        showMessage(context, _isEdit ? '已保存书签' : '已添加书签');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tagsAsync = ref.watch(bookmarkTagsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑书签' : '添加书签'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: Gaps.sm),
            child: FilledButton(
              onPressed: _loadingInitial || _saving ? null : _save,
              child: _saving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary),
                    )
                  : const Text('保存'),
            ),
          ),
        ],
      ),
      body: _buildBody(context, theme, scheme, tagsAsync),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    AsyncValue<List<TagItem>> tagsAsync,
  ) {
    if (_loadingInitial) {
      return const SkeletonList(count: 4, card: false);
    }
    if (_loadError != null) {
      return ErrorView(error: _loadError!, onRetry: _loadExisting);
    }

    final tags = tagsAsync.valueOrNull ?? const <TagItem>[];
    final showUrlField = !_isEdit || _bookmarkType == 'url';

    return Form(
      key: _formKey,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          Gaps.page,
          Gaps.sm,
          Gaps.page,
          MediaQuery.paddingOf(context).bottom + Gaps.xxl,
        ),
        children: [
          if (showUrlField) ...[
            TextFormField(
              controller: _urlController,
              focusNode: _urlFocus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autofocus: !_isEdit && widget.initialUrl == null,
              decoration: InputDecoration(
                labelText: '网页链接',
                hintText: 'https://example.com',
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: IconButton(
                  tooltip: '获取网页信息',
                  onPressed: _fetchState == _FetchState.loading ? null : () => _fetchUrl(manual: true),
                  icon: _fetchState == _FetchState.loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_fix_high_rounded),
                ),
              ),
              onChanged: _onUrlChanged,
              onFieldSubmitted: (_) => _fetchUrl(manual: true),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (!_isEdit && text.isEmpty) return '请输入网页链接';
                if (text.isNotEmpty && _normalizeUrl(text) == null) {
                  return '请输入有效的 http/https 链接';
                }
                return null;
              },
            ),
            AnimatedSize(
              duration: Motion.medium1,
              curve: Motion.emphasized,
              alignment: Alignment.topCenter,
              child: _buildUrlAuxBanner(theme, scheme),
            ),
            Gaps.v16,
          ],
          TextFormField(
            controller: _titleController,
            textInputAction: TextInputAction.next,
            maxLength: 255,
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            decoration: const InputDecoration(
              labelText: '标题',
              hintText: '输入书签标题',
              prefixIcon: Icon(Icons.title_rounded),
            ),
            onChanged: (_) => _titleManuallyEdited = true,
            validator: (value) => (value == null || value.trim().isEmpty) ? '请输入标题' : null,
          ),
          Gaps.v16,
          TextFormField(
            controller: _descController,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(
              labelText: '描述 / 摘要',
              hintText: '选填，记录收藏原因或内容摘要',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => _descManuallyEdited = true,
          ),
          if (_content != null && _content!.trim().isNotEmpty) ...[
            Gaps.v12,
            Card(
              color: scheme.surfaceContainerLow,
              child: ListTile(
                dense: true,
                leading: Icon(Icons.article_outlined, color: scheme.primary),
                title: const Text('已附带网页正文'),
                subtitle: Text('约 ${_content!.trim().length} 字，可在详情页展开阅读'),
                trailing: IconButton(
                  tooltip: '清除正文',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _content = null),
                ),
              ),
            ),
          ],
          Gaps.v24,
          Row(
            children: [
              Icon(Icons.label_outline_rounded, size: 18, color: scheme.primary),
              Gaps.h8,
              Text(
                '标签',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Gaps.v12,
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [
              for (final tag in tags)
                FilterChip(
                  label: Text(tag.name),
                  selected: _selectedTagIds.contains(tag.id),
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
                avatar: _creatingTag
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建标签'),
                onPressed: _creatingTag ? null : _createInlineTag,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUrlAuxBanner(ThemeData theme, ColorScheme scheme) {
    if (_fetchState == _FetchState.loading) {
      return Padding(
        padding: const EdgeInsets.only(top: Gaps.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: Radii.smAll,
              child: const LinearProgressIndicator(minHeight: 3),
            ),
            Gaps.v4,
            Text(
              '正在获取网页标题与摘要…',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
            ),
          ],
        ),
      );
    }

    if (_fetchState == _FetchState.fallback) {
      return Padding(
        padding: const EdgeInsets.only(top: Gaps.sm),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: scheme.onSurfaceVariant),
            Gaps.h8,
            Expanded(
              child: Text(
                '未能自动获取，请手动填写',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }

    if (_fetchState == _FetchState.success) {
      return Padding(
        padding: const EdgeInsets.only(top: Gaps.sm),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 16, color: scheme.primary),
            Gaps.h8,
            Expanded(
              child: Text(
                '已自动获取网页信息',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
              ),
            ),
          ],
        ),
      );
    }

    if (_clipboardUrl != null) {
      final host = hostOf(_clipboardUrl);
      return Padding(
        padding: const EdgeInsets.only(top: Gaps.sm),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: Icon(Icons.content_paste_go_rounded, size: 18, color: scheme.primary),
            label: Text(
              host == null || host.isEmpty ? '粘贴剪贴板链接' : '粘贴剪贴板链接（$host）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: _applyClipboardUrl,
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
