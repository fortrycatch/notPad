import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import 'capture_logic.dart';

/// 首页 FAB「新建」底部面板：笔记 / 待办 / 书签 / 图片 / 文件 5 个大图标入口。
Future<void> showCreateSheet(BuildContext context, WidgetRef ref) {
  final parentContext = context;
  final container = ProviderScope.containerOf(parentContext);
  final api = ref.read(apiProvider);
  final router = GoRouter.of(parentContext);

  return showModalBottomSheet<void>(
    context: parentContext,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;

      void closeAnd(VoidCallback action) {
        Haptics.tap();
        Navigator.of(sheetContext).pop();
        action();
      }

      final entries = <({String label, IconData icon, Color color, VoidCallback onTap})>[
        (
          label: '笔记',
          icon: typeIcon('note', filled: true),
          color: typeColor(scheme, 'note'),
          onTap: () => closeAnd(() => router.push(Routes.noteNew)),
        ),
        (
          label: '待办',
          icon: typeIcon('todo', filled: true),
          color: typeColor(scheme, 'todo'),
          onTap: () => closeAnd(() {
            if (parentContext.mounted) _showQuickTodoSheet(parentContext);
          }),
        ),
        (
          label: '书签',
          icon: typeIcon('bookmark', filled: true),
          color: typeColor(scheme, 'bookmark'),
          onTap: () => closeAnd(() => router.push(Routes.bookmarkNew)),
        ),
        (
          label: '图片',
          icon: typeIcon('image', filled: true),
          color: typeColor(scheme, 'image'),
          onTap: () => closeAnd(() {
            if (parentContext.mounted) {
              _pickAndUploadImages(parentContext, container: container, api: api, router: router);
            }
          }),
        ),
        (
          label: '文件',
          icon: typeIcon('file', filled: true),
          color: typeColor(scheme, 'file'),
          onTap: () => closeAnd(() {
            if (parentContext.mounted) {
              _pickAndUploadFiles(parentContext, container: container, api: api, router: router);
            }
          }),
        ),
      ];

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('新建', style: theme.textTheme.titleLarge),
              Gaps.v16,
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                mainAxisSpacing: Gaps.md,
                crossAxisSpacing: Gaps.md,
                childAspectRatio: 1.08,
                children: [
                  for (final entry in entries)
                    _CreateGridTile(
                      label: entry.label,
                      icon: entry.icon,
                      color: entry.color,
                      onTap: entry.onTap,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _CreateGridTile extends StatelessWidget {
  const _CreateGridTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: Radii.lgAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: Radii.mdAll,
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            Gaps.v8,
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── 快速添加待办 ────────────────────────────────────────────

Future<void> _showQuickTodoSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _QuickTodoSheet(parentContext: context),
  );
}

class _QuickTodoSheet extends ConsumerStatefulWidget {
  const _QuickTodoSheet({required this.parentContext});

  final BuildContext parentContext;

  @override
  ConsumerState<_QuickTodoSheet> createState() => _QuickTodoSheetState();
}

class _QuickTodoSheetState extends ConsumerState<_QuickTodoSheet> {
  final _titleController = TextEditingController();
  String? _selectedListId;
  bool _saving = false;
  bool _canSubmit = false;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _titleController.removeListener(_onTextChanged);
    _titleController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final next = _titleController.text.trim().isNotEmpty;
    if (next != _canSubmit) setState(() => _canSubmit = next);
  }

  Future<void> _submit(List<TodoList> lists) async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _saving) return;

    setState(() => _saving = true);
    final api = ref.read(apiProvider);
    final container = ProviderScope.containerOf(context);
    final router = GoRouter.of(context);

    try {
      String targetListId;
      if (lists.isNotEmpty) {
        final chosen = lists.where((l) => l.id == _selectedListId).firstOrNull;
        targetListId = (chosen ?? lists.first).id;
      } else {
        final remote = await api.todo.listLists();
        if (remote.isNotEmpty) {
          targetListId = remote.first.id;
        } else {
          final created = await api.todo.createList(name: '待办', color: '#2196f3');
          targetListId = created.id;
        }
      }
      await api.todo.createItem(listId: targetListId, title: title);
      if (!mounted) return;
      Haptics.success();
      bumpRevision(container, const [ContentKind.todos]);
      Navigator.of(context).pop();
      if (widget.parentContext.mounted) {
        showMessage(
          widget.parentContext,
          '已添加待办',
          action: SnackBarAction(
            label: '查看',
            onPressed: () => router.go(Routes.todoList(targetListId)),
          ),
        );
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
    final listsAsync = ref.watch(todoListsProvider);
    final lists = listsAsync.valueOrNull ?? const <TodoList>[];
    final effectiveId = _selectedListId ?? lists.firstOrNull?.id;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('新建待办', style: theme.textTheme.titleLarge),
              Gaps.v16,
              TextField(
                controller: _titleController,
                autofocus: true,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(lists),
                decoration: const InputDecoration(
                  hintText: '要做什么？',
                  prefixIcon: Icon(Icons.check_circle_outline_rounded),
                ),
              ),
              Gaps.v16,
              if (listsAsync.isLoading && lists.isEmpty)
                Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    Gaps.h8,
                    Text(
                      '正在加载清单…',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                )
              else if (lists.isEmpty)
                Text(
                  '将自动创建默认清单「待办」',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                )
              else ...[
                Text(
                  '添加到清单',
                  style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                Gaps.v8,
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  children: [
                    for (final list in lists)
                      ChoiceChip(
                        avatar: ColorDot(
                          color: parseHexColor(list.color) ?? scheme.primary,
                          size: 10,
                        ),
                        label: Text(list.name),
                        selected: list.id == effectiveId,
                        onSelected: _saving
                            ? null
                            : (_) {
                                Haptics.tap();
                                setState(() => _selectedListId = list.id);
                              },
                      ),
                  ],
                ),
              ],
              Gaps.v24,
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  Gaps.h8,
                  FilledButton(
                    onPressed: _canSubmit && !_saving ? () => _submit(lists) : null,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('添加'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── 图片 / 文件批量上传 ─────────────────────────────────────

class _UploadProgress {
  const _UploadProgress({
    required this.current,
    required this.total,
    required this.name,
    required this.progress,
  });

  final int current;
  final int total;
  final String name;
  final double progress;
}

class _UploadSummary {
  const _UploadSummary({
    required this.succeeded,
    required this.failed,
    this.lastError,
  });

  final int succeeded;
  final int failed;
  final Object? lastError;
}

Future<void> _pickAndUploadImages(
  BuildContext context, {
  required ProviderContainer container,
  required Api api,
  required GoRouter router,
}) async {
  final List<XFile> picked;
  try {
    picked = await ImagePicker().pickMultiImage(requestFullMetadata: false);
  } catch (error) {
    if (context.mounted) showError(context, error);
    return;
  }
  if (picked.isEmpty || !context.mounted) return;

  final files = <({String name, Uint8List bytes, String? mime})>[];
  for (var i = 0; i < picked.length; i++) {
    final file = picked[i];
    final bytes = await file.readAsBytes();
    final name = file.name.isEmpty
        ? 'image-${DateTime.now().millisecondsSinceEpoch}-$i.jpg'
        : file.name;
    files.add((name: name, bytes: bytes, mime: file.mimeType));
  }
  if (!context.mounted || files.isEmpty) return;

  final summary = await showDialog<_UploadSummary>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UploadProgressDialog(
      title: '正在上传图片',
      total: files.length,
      run: (onUpdate) async {
        var ok = 0;
        var failed = 0;
        Object? lastError;
        for (var i = 0; i < files.length; i++) {
          final f = files[i];
          onUpdate(_UploadProgress(current: i + 1, total: files.length, name: f.name, progress: 0));
          try {
            await uploadImageToBed(
              api,
              name: f.name,
              bytes: f.bytes,
              mime: f.mime,
              onProgress: (p) => onUpdate(
                _UploadProgress(current: i + 1, total: files.length, name: f.name, progress: p),
              ),
            );
            ok++;
          } catch (error) {
            failed++;
            lastError = error;
          }
        }
        return _UploadSummary(succeeded: ok, failed: failed, lastError: lastError);
      },
    ),
  );

  if (summary == null) return;
  if (summary.succeeded > 0) {
    Haptics.success();
    bumpRevision(container, const [ContentKind.images]);
    if (context.mounted) {
      final msg = summary.failed > 0
          ? '已上传 ${summary.succeeded} 张图片，${summary.failed} 张失败'
          : '已上传 ${summary.succeeded} 张图片';
      showMessage(
        context,
        msg,
        action: SnackBarAction(
          label: '查看',
          onPressed: () => router.go(Routes.libraryTab('images')),
        ),
      );
    }
  } else if (summary.lastError != null && context.mounted) {
    showError(context, summary.lastError!);
  }
}

Future<void> _pickAndUploadFiles(
  BuildContext context, {
  required ProviderContainer container,
  required Api api,
  required GoRouter router,
}) async {
  final FilePickerResult? picked;
  try {
    picked = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
  } catch (error) {
    if (context.mounted) showError(context, error);
    return;
  }
  if (picked == null || picked.files.isEmpty || !context.mounted) return;

  final files = <({String name, Uint8List bytes})>[];
  var skipped = 0;
  for (final file in picked.files) {
    final bytes = file.bytes;
    if (bytes == null) {
      skipped++;
      continue;
    }
    files.add((name: file.name, bytes: bytes));
  }
  if (files.isEmpty) {
    if (skipped > 0 && context.mounted) showMessage(context, '$skipped 个文件无法读取，已跳过');
    return;
  }

  final summary = await showDialog<_UploadSummary>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UploadProgressDialog(
      title: '正在上传文件',
      total: files.length,
      run: (onUpdate) async {
        var ok = 0;
        var failed = 0;
        Object? lastError;
        for (var i = 0; i < files.length; i++) {
          final f = files[i];
          onUpdate(_UploadProgress(current: i + 1, total: files.length, name: f.name, progress: 0));
          try {
            await uploadFileToDrive(
              api,
              name: f.name,
              bytes: f.bytes,
              onProgress: (p) => onUpdate(
                _UploadProgress(current: i + 1, total: files.length, name: f.name, progress: p),
              ),
            );
            ok++;
          } catch (error) {
            failed++;
            lastError = error;
          }
        }
        return _UploadSummary(succeeded: ok, failed: failed, lastError: lastError);
      },
    ),
  );

  if (summary == null) return;
  if (summary.succeeded > 0) {
    Haptics.success();
    bumpRevision(container, const [ContentKind.files]);
    if (context.mounted) {
      final extraFail = summary.failed + skipped;
      final msg = extraFail > 0
          ? '已上传 ${summary.succeeded} 个文件，$extraFail 个未完成'
          : '已上传 ${summary.succeeded} 个文件';
      showMessage(
        context,
        msg,
        action: SnackBarAction(
          label: '查看',
          onPressed: () => router.go(Routes.libraryTab('files')),
        ),
      );
    }
  } else if (summary.lastError != null && context.mounted) {
    showError(context, summary.lastError!);
  }
}

/// 带实时进度条的批量上传弹窗，任务完成后自动关闭并返回汇总结果。
class _UploadProgressDialog extends StatefulWidget {
  const _UploadProgressDialog({
    required this.title,
    required this.total,
    required this.run,
  });

  final String title;
  final int total;
  final Future<_UploadSummary> Function(void Function(_UploadProgress) onUpdate) run;

  @override
  State<_UploadProgressDialog> createState() => _UploadProgressDialogState();
}

class _UploadProgressDialogState extends State<_UploadProgressDialog> {
  late _UploadProgress _progress = _UploadProgress(
    current: 1,
    total: widget.total,
    name: '准备中…',
    progress: 0,
  );

  @override
  void initState() {
    super.initState();
    Future.microtask(_start);
  }

  Future<void> _start() async {
    _UploadSummary? result;
    try {
      result = await widget.run((next) {
        if (mounted) setState(() => _progress = next);
      });
    } finally {
      if (mounted) Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pct = (_progress.progress * 100).round().clamp(0, 100);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Row(
          children: [
            Expanded(child: Text(widget.title)),
            Text(
              '${_progress.current}/${_progress.total}',
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _progress.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gaps.v12,
            ClipRRect(
              borderRadius: Radii.smAll,
              child: LinearProgressIndicator(
                minHeight: 6,
                value: _progress.progress <= 0 ? null : _progress.progress,
              ),
            ),
            Gaps.v8,
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                _progress.progress <= 0 ? '上传中…' : '$pct%',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
