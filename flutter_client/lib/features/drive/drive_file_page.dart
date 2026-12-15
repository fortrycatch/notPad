import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../library/library_common.dart';
import 'drive_cache.dart';
import 'folder_picker_sheet.dart';

/// 文本预览大小上限（2 MB）。
const _maxTextPreviewBytes = 2 * 1024 * 1024;

/// 网盘文件详情与预览页。
class DriveFilePage extends ConsumerStatefulWidget {
  const DriveFilePage({super.key, required this.id});

  final int id;

  @override
  ConsumerState<DriveFilePage> createState() => _DriveFilePageState();
}

class _DriveFilePageState extends ConsumerState<DriveFilePage> {
  DriveFile? _file;
  String? _resolvedName;
  String? _downloadUrl;
  bool _loading = false;
  Object? _error;

  bool _downloading = false;
  bool _previewing = false;
  bool _bookmarkBusy = false;
  BookmarkState? _bookmarkState;

  String get _name => _file?.name ?? _resolvedName ?? '文件 #${widget.id}';
  String get _mime => _file?.mimeType ?? '';
  FileKind get _kind => fileKindOf(_name, _mime);

  @override
  void initState() {
    super.initState();
    _file = ref.read(driveFileCacheProvider)[widget.id];
    if (_file == null) {
      _loadFallback();
    }
    _checkBookmark();
  }

  Future<void> _loadFallback() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dl = await ref.read(apiProvider).fileDrive.getDownloadUrl(widget.id);
      if (!mounted) return;
      setState(() {
        _resolvedName = dl.name;
        _downloadUrl = dl.url;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _checkBookmark() async {
    try {
      final state = await ref.read(apiProvider).bookmark.isBookmarked(
            type: 'file',
            refId: '${widget.id}',
          );
      if (mounted) setState(() => _bookmarkState = state);
    } catch (_) {}
  }

  Future<String?> _ensureUrl({bool preferDownload = false}) async {
    if (!preferDownload) {
      final pub = _file?.publicUrl;
      if (pub != null && pub.isNotEmpty) return resolveMediaUrl(pub);
      if (_downloadUrl != null && _downloadUrl!.isNotEmpty) return _downloadUrl;
    }
    final dl = await runGuarded(
      context,
      () => ref.read(apiProvider).fileDrive.getDownloadUrl(widget.id),
    );
    if (dl != null && mounted) {
      setState(() {
        _resolvedName ??= dl.name;
        _downloadUrl = dl.url;
      });
    }
    return dl?.url;
  }

  Future<void> _downloadAndOpen() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final url = await _ensureUrl(preferDownload: true);
      if (url != null && mounted) {
        await openExternal(context, url);
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  bool get _isSmallTextPreviewable {
    final size = _file?.size ?? 0;
    if (size > _maxTextPreviewBytes) return false;
    return _kind == FileKind.text || _kind == FileKind.code;
  }

  Future<void> _preview() async {
    if (_previewing) return;
    setState(() => _previewing = true);
    try {
      final url = await _ensureUrl();
      if (url == null || !mounted) return;

      if (_kind == FileKind.image) {
        context.push(
          Routes.image(0),
          extra: ImageViewerArgs(
            heroPrefix: 'drive-file',
            images: [
              BedImage(
                id: -widget.id,
                name: _name,
                url: url,
                publicUrl: url,
                size: _file?.size ?? 0,
                userId: _file?.userId ?? '',
                createdAt: _file?.createdAt ?? DateTime.now(),
                remark: '',
              ),
            ],
          ),
        );
        return;
      }

      if (_isSmallTextPreviewable) {
        final response = await ref.read(apiProvider).client.raw.get<String>(
              url,
              options: Options(
                responseType: ResponseType.plain,
                receiveTimeout: const Duration(seconds: 20),
              ),
            );
        final text = response.data ?? '';
        if (!mounted) return;
        final isMarkdown = (fileExtOf(_name)?.toLowerCase() ?? '') == 'md';
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _TextPreviewPage(
              title: _name,
              content: text,
              isMarkdown: isMarkdown,
            ),
          ),
        );
        return;
      }

      await openExternal(context, url);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Future<void> _copyLink() async {
    final url = await _ensureUrl();
    if (url != null && mounted) await copyText(context, url);
  }

  Future<void> _share() async {
    final url = await _ensureUrl();
    if (url != null && mounted) await shareLink(context, url, subject: _name);
  }

  Future<void> _toggleBookmark() async {
    if (_bookmarkBusy) return;
    setState(() => _bookmarkBusy = true);
    Haptics.light();
    try {
      final api = ref.read(apiProvider);
      final current = _bookmarkState ??
          await api.bookmark.isBookmarked(type: 'file', refId: '${widget.id}');
      if (current.bookmarked && current.id != null) {
        await api.bookmark.remove(current.id!);
        if (mounted) {
          setState(() => _bookmarkState = const BookmarkState(bookmarked: false));
          showMessage(context, '已取消收藏');
        }
      } else {
        final created = await api.bookmark.add(
          type: 'file',
          title: _name,
          url: _file?.publicUrl != null && _file!.publicUrl!.isNotEmpty
              ? resolveMediaUrl(_file!.publicUrl!)
              : _downloadUrl,
          refId: '${widget.id}',
        );
        if (mounted) {
          setState(() => _bookmarkState = BookmarkState(bookmarked: true, id: created.id));
          showMessage(context, '已加入书签收藏');
        }
      }
      bumpRevision(ref, const [ContentKind.bookmarks]);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _bookmarkBusy = false);
    }
  }

  Future<void> _rename() async {
    final next = await promptText(
      context,
      title: '重命名文件',
      initial: _name,
      confirmLabel: '保存',
      maxLength: 255,
    );
    if (next == null || next.trim().isEmpty || next.trim() == _name || !mounted) return;
    final trimmed = next.trim();
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.renameFile(widget.id, trimmed);
        return true;
      },
      success: '已重命名',
    );
    if (ok == true && mounted) {
      final file = _file;
      if (file != null) {
        final updated = DriveFile(
          id: file.id,
          name: trimmed,
          ossKey: file.ossKey,
          size: file.size,
          mimeType: file.mimeType,
          folderId: file.folderId,
          userId: file.userId,
          createdAt: file.createdAt,
          publicUrl: file.publicUrl,
          folderName: file.folderName,
        );
        cacheDriveFile(ref, updated);
        setState(() => _file = updated);
      } else {
        setState(() => _resolvedName = trimmed);
      }
      bumpRevision(ref, const [ContentKind.files]);
    }
  }

  Future<void> _move() async {
    final picked = await showFolderPickerSheet(
      context,
      currentFolderId: _file?.folderId,
      title: '移动「$_name」到…',
    );
    if (picked == null || !mounted) return;
    final ok = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.moveFile(widget.id, picked.folderId);
        return true;
      },
      success: '已移动文件',
    );
    if (ok == true && mounted) {
      final file = _file;
      if (file != null) {
        final updated = DriveFile(
          id: file.id,
          name: file.name,
          ossKey: file.ossKey,
          size: file.size,
          mimeType: file.mimeType,
          folderId: picked.folderId,
          userId: file.userId,
          createdAt: file.createdAt,
          publicUrl: file.publicUrl,
          folderName: file.folderName,
        );
        cacheDriveFile(ref, updated);
        setState(() => _file = updated);
      }
      bumpRevision(ref, const [ContentKind.files]);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: '删除文件',
      message: '确定删除「$_name」吗？删除后无法恢复。',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).fileDrive.deleteFile(widget.id);
        return true;
      },
      success: '已删除文件',
    );
    if (done == true) {
      removeCachedDriveFile(ref, widget.id);
      bumpRevision(ref, const [ContentKind.files]);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(sessionProvider).canEdit;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isBookmarked = _bookmarkState?.bookmarked ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('文件详情'),
        actions: [
          if (!_loading && _error == null) ...[
            IconButton(
              tooltip: '分享',
              onPressed: _share,
              icon: const Icon(Icons.share_outlined),
            ),
            if (canEdit)
              IconButton(
                tooltip: isBookmarked ? '取消收藏' : '收藏',
                onPressed: _bookmarkBusy ? null : _toggleBookmark,
                icon: Icon(
                  isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  color: isBookmarked ? scheme.primary : null,
                ),
              ),
          ],
        ],
      ),
      body: _buildBody(context, theme, scheme, canEdit, isBookmarked),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    bool canEdit,
    bool isBookmarked,
  ) {
    if (_loading) {
      return const SkeletonList(count: 4, leading: true);
    }
    if (_error != null) {
      return ErrorView(error: _error!, onRetry: _loadFallback);
    }

    final file = _file;
    // 公开地址支持 OSS 缩略图参数；签名下载链接不可拼接参数（会破坏签名）。
    final String? imagePreviewUrl;
    if (_kind == FileKind.image) {
      if (file?.publicUrl != null && file!.publicUrl!.isNotEmpty) {
        imagePreviewUrl = thumbnailUrl(resolveMediaUrl(file.publicUrl!), width: 1080);
      } else if (_downloadUrl != null && _downloadUrl!.isNotEmpty) {
        imagePreviewUrl = _downloadUrl;
      } else {
        imagePreviewUrl = null;
      }
    } else {
      imagePreviewUrl = null;
    }

    final previewLabel = switch (_kind) {
      FileKind.image => '查看图片',
      FileKind.text || FileKind.code when _isSmallTextPreviewable => '预览文本',
      _ => '浏览器预览',
    };

    return ListView(
      padding: EdgeInsets.fromLTRB(
        Gaps.page,
        Gaps.sm,
        Gaps.page,
        MediaQuery.paddingOf(context).bottom + Gaps.xxl,
      ),
      children: [
        // 顶部文件概览卡片
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Gaps.xl),
            child: Column(
              children: [
                if (imagePreviewUrl != null)
                  GestureDetector(
                    onTap: _preview,
                    child: Hero(
                      tag: 'drive-file-${-widget.id}',
                      child: ClipRRect(
                        borderRadius: Radii.mdAll,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: CachedNetworkImage(
                            imageUrl: imagePreviewUrl,
                            fit: BoxFit.contain,
                            placeholder: (_, _) => FileTypeIcon(
                              name: _name,
                              mime: _mime,
                              size: 72,
                            ),
                            errorWidget: (_, _, _) => FileTypeIcon(
                              name: _name,
                              mime: _mime,
                              size: 72,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  FileTypeIcon(name: _name, mime: _mime, size: 72),
                Gaps.v16,
                Text(
                  _name,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (file != null) ...[
                  Gaps.v8,
                  Text(
                    '${formatBytes(file.size)} · ${formatDateTime(file.createdAt)}',
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                Gaps.v24,
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _downloading ? null : _downloadAndOpen,
                    icon: _downloading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.download_rounded),
                    label: const Text('下载 / 用其他应用打开'),
                  ),
                ),
                Gaps.v12,
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _previewing ? null : _preview,
                        icon: _previewing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.visibility_outlined),
                        label: Text(previewLabel),
                      ),
                    ),
                    Gaps.h8,
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _copyLink,
                        icon: const Icon(Icons.link_rounded),
                        label: const Text('复制链接'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // 文件信息
        if (file != null) ...[
          const SectionHeader(
            title: '详细信息',
            icon: Icons.info_outline_rounded,
            padding: EdgeInsets.fromLTRB(Gaps.xs, Gaps.lg, Gaps.xs, Gaps.sm),
          ),
          Card(
            child: Column(
              children: [
                InfoRow(
                  icon: Icons.data_usage_rounded,
                  label: '文件大小',
                  value: formatBytes(file.size),
                ),
                if (file.mimeType.isNotEmpty) ...[
                  const Divider(height: 1),
                  InfoRow(
                    icon: Icons.category_outlined,
                    label: '文件类型',
                    value: file.mimeType,
                  ),
                ],
                const Divider(height: 1),
                InfoRow(
                  icon: Icons.schedule_rounded,
                  label: '上传时间',
                  value: formatDateTime(file.createdAt),
                ),
              ],
            ),
          ),
        ],

        // 操作列表
        const SectionHeader(
          title: '更多操作',
          icon: Icons.tune_rounded,
          padding: EdgeInsets.fromLTRB(Gaps.xs, Gaps.lg, Gaps.xs, Gaps.sm),
        ),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('分享文件链接'),
                onTap: _share,
              ),
              if (canEdit) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    color: isBookmarked ? scheme.primary : null,
                  ),
                  title: Text(isBookmarked ? '取消收藏' : '加入书签收藏'),
                  onTap: _bookmarkBusy ? null : _toggleBookmark,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline_rounded),
                  title: const Text('重命名'),
                  onTap: _rename,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.drive_file_move_outlined),
                  title: const Text('移动到其他文件夹'),
                  onTap: _move,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
                  title: Text('删除文件', style: TextStyle(color: scheme.error)),
                  onTap: _delete,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 文本 / Markdown 文件在线预览页。
class _TextPreviewPage extends StatelessWidget {
  const _TextPreviewPage({
    required this.title,
    required this.content,
    required this.isMarkdown,
  });

  final String title;
  final String content;
  final bool isMarkdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '复制全文',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () => copyText(context, content, message: '已复制全文'),
          ),
        ],
      ),
      body: content.isEmpty
          ? const EmptyView(
              icon: Icons.description_outlined,
              title: '文件内容为空',
            )
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                Gaps.page,
                Gaps.md,
                Gaps.page,
                MediaQuery.paddingOf(context).bottom + Gaps.xxl,
              ),
              child: isMarkdown
                  ? MarkdownView(data: content)
                  : SelectableText(
                      content,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        height: 1.55,
                      ),
                    ),
            ),
    );
  }
}
