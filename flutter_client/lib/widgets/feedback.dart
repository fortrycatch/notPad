import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/design.dart';
import '../core/trpc.dart';

/// 把异常转换成用户能看懂的文案。
String friendlyError(Object error) {
  if (error is TrpcException) {
    final msg = error.message;
    if (error.httpStatus == null && (msg.contains('SocketException') || msg.contains('connection'))) {
      return '网络连接失败，请检查网络后重试';
    }
    if (msg.contains('timed out') || msg.contains('timeout')) return '请求超时，请稍后重试';
    if (error.isUnauthorized) return '登录已失效，请重新登录';
    if (error.code == 'FORBIDDEN') return msg.isEmpty ? '没有权限执行此操作' : msg;
    return msg;
  }
  final text = error.toString();
  if (text.contains('SocketException')) return '网络连接失败，请检查网络后重试';
  return text;
}

void showError(BuildContext context, Object error) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  HapticFeedback.heavyImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(friendlyError(error))));
}

void showMessage(BuildContext context, String message, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action, persist: false));
}

/// 显示带「撤销」的提示。返回 true 表示用户点了撤销。
///
/// 典型用法：先在本地移除，再 `if (!await showUndo(...)) await api.delete()`。
Future<bool> showUndo(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return false;
  var undone = false;
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: duration,
      persist: false,
      action: SnackBarAction(label: '撤销', onPressed: () => undone = true),
    ),
  );
  await controller.closed;
  return undone;
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        icon: icon == null ? null : Icon(icon, color: destructive ? scheme.error : null),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// 单行（或多行）文本输入对话框。返回 null 表示取消。
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? hint,
  String? initial,
  String? label,
  String confirmLabel = '确定',
  int? maxLength,
  int maxLines = 1,
  bool allowEmpty = false,
  TextInputType? keyboardType,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _PromptDialog(
      title: title,
      hint: hint,
      label: label,
      initial: initial,
      confirmLabel: confirmLabel,
      maxLength: maxLength,
      maxLines: maxLines,
      allowEmpty: allowEmpty,
      keyboardType: keyboardType,
    ),
  );
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    this.hint,
    this.label,
    this.initial,
    required this.confirmLabel,
    this.maxLength,
    this.maxLines = 1,
    this.allowEmpty = false,
    this.keyboardType,
  });

  final String title;
  final String? hint;
  final String? label;
  final String? initial;
  final String confirmLabel;
  final int? maxLength;
  final int maxLines;
  final bool allowEmpty;
  final TextInputType? keyboardType;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial ?? '');
    _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => widget.allowEmpty || _controller.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        maxLines: widget.maxLines,
        minLines: 1,
        keyboardType: widget.keyboardType,
        decoration: InputDecoration(hintText: widget.hint, labelText: widget.label),
        textInputAction: widget.maxLines == 1 ? TextInputAction.done : TextInputAction.newline,
        onSubmitted: widget.maxLines == 1 ? (_) => _submit() : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _valid ? _submit : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class SheetAction {
  const SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;
}

/// 底部操作菜单（长按 / 更多）。
Future<void> showActions(
  BuildContext context,
  List<SheetAction> actions, {
  String? title,
  Widget? header,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: Gaps.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?header,
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.sm),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              for (final action in actions)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gaps.xl),
                  leading: Icon(action.icon, color: action.destructive ? scheme.error : null),
                  title: Text(
                    action.label,
                    style: action.destructive ? TextStyle(color: scheme.error) : null,
                  ),
                  subtitle: action.subtitle == null ? null : Text(action.subtitle!),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    action.onTap();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// 统一的触感反馈。
abstract final class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
  static void success() => HapticFeedback.lightImpact();
}

/// 防止重复点击的异步执行。
Future<T?> runGuarded<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  try {
    final result = await action();
    if (success != null && context.mounted) showMessage(context, success);
    return result;
  } catch (error) {
    if (context.mounted) showError(context, error);
    return null;
  }
}

/// 简单的去抖器。
class Debouncer {
  Debouncer(this.duration);
  final Duration duration;
  Timer? _timer;

  void call(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(duration, action);
  }

  void cancel() => _timer?.cancel();

  void dispose() => _timer?.cancel();
}
