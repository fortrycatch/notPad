import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../widgets/widgets.dart';

/// Markdown 文本编辑辅助：选区包裹、行首前缀切换、标题循环、资源卡片构建。
abstract final class MarkdownEditHelper {
  static TextSelection _normalizedSelection(TextEditingController c) {
    final len = c.text.length;
    final sel = c.selection;
    if (!sel.isValid) {
      return TextSelection.collapsed(offset: len);
    }
    final start = sel.start.clamp(0, len);
    final end = sel.end.clamp(0, len);
    return TextSelection(baseOffset: start, extentOffset: end);
  }

  /// 循环切换当前行标题级别：无 → # → ## → ### → 无。
  static void cycleHeading(TextEditingController controller) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final lineStart = _lineStartOf(text, sel.start);
    final lineEnd = _lineEndOf(text, sel.start);
    final line = text.substring(lineStart, lineEnd);

    final match = RegExp(r'^(#{1,6})\s+').firstMatch(line);
    final String replacement;
    final int removedLen;
    if (match == null) {
      replacement = '# ';
      removedLen = 0;
    } else {
      final hashes = match.group(1)!.length;
      removedLen = match.end;
      replacement = hashes >= 3 ? '' : '${'#' * (hashes + 1)} ';
    }

    final newLine = '$replacement${line.substring(removedLen)}';
    final nextText = text.replaceRange(lineStart, lineEnd, newLine);
    final delta = replacement.length - removedLen;
    final newStart = (sel.start + delta).clamp(lineStart, lineStart + newLine.length);
    final newEnd = (sel.end + delta).clamp(newStart, nextText.length);
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(baseOffset: newStart, extentOffset: newEnd),
    );
  }

  /// 用 [prefix] 与 [suffix] 包裹选区（已包裹则取消包裹；无选区则插入 [placeholder] 并选中）。
  static void wrapSelection(
    TextEditingController controller, {
    required String prefix,
    required String suffix,
    required String placeholder,
  }) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final start = sel.start;
    final end = sel.end;

    if (start != end) {
      final selected = text.substring(start, end);
      // 选区外侧已被相同标记包裹 → 取消包裹
      if (start >= prefix.length &&
          end + suffix.length <= text.length &&
          text.substring(start - prefix.length, start) == prefix &&
          text.substring(end, end + suffix.length) == suffix) {
        final nextText = text.replaceRange(start - prefix.length, end + suffix.length, selected);
        final nextStart = start - prefix.length;
        controller.value = TextEditingValue(
          text: nextText,
          selection: TextSelection(baseOffset: nextStart, extentOffset: nextStart + selected.length),
        );
        return;
      }
      final wrapped = '$prefix$selected$suffix';
      final nextText = text.replaceRange(start, end, wrapped);
      controller.value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: start + prefix.length,
          extentOffset: end + prefix.length,
        ),
      );
      return;
    }

    final inserted = '$prefix$placeholder$suffix';
    final nextText = text.replaceRange(start, end, inserted);
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start + prefix.length,
        extentOffset: start + prefix.length + placeholder.length,
      ),
    );
  }

  /// 切换选区覆盖行的行首前缀（如 `- `、`> `）。
  static void toggleLinePrefix(TextEditingController controller, String prefix) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final blockStart = _lineStartOf(text, sel.start);
    final blockEnd = _lineEndOf(text, sel.end);
    final lines = text.substring(blockStart, blockEnd).split('\n');

    final allHave = lines.every((l) => l.startsWith(prefix));
    final transformed = [
      for (final line in lines)
        if (allHave) line.substring(prefix.length) else '$prefix$line',
    ];
    _applyLineTransform(controller, text, sel, blockStart, blockEnd, transformed);
  }

  /// 切换任务列表前缀（`- [ ] `）。
  static void toggleTaskList(TextEditingController controller) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final blockStart = _lineStartOf(text, sel.start);
    final blockEnd = _lineEndOf(text, sel.end);
    final lines = text.substring(blockStart, blockEnd).split('\n');
    final taskRe = RegExp(r'^-\s+\[[ xX]\]\s');
    final bulletRe = RegExp(r'^[-*+]\s+');

    final allHave = lines.every(taskRe.hasMatch);
    final transformed = [
      for (final line in lines)
        if (allHave)
          line.replaceFirst(taskRe, '')
        else if (taskRe.hasMatch(line))
          line
        else if (bulletRe.hasMatch(line))
          line.replaceFirst(bulletRe, '- [ ] ')
        else
          '- [ ] $line',
    ];
    _applyLineTransform(controller, text, sel, blockStart, blockEnd, transformed);
  }

  /// 切换有序列表（`1. `、`2. `…）。
  static void toggleOrderedList(TextEditingController controller) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final blockStart = _lineStartOf(text, sel.start);
    final blockEnd = _lineEndOf(text, sel.end);
    final lines = text.substring(blockStart, blockEnd).split('\n');
    final orderedRe = RegExp(r'^\d+\.\s+');

    final allHave = lines.every(orderedRe.hasMatch);
    final transformed = [
      for (var i = 0; i < lines.length; i++)
        if (allHave)
          lines[i].replaceFirst(orderedRe, '')
        else
          '${i + 1}. ${lines[i].replaceFirst(orderedRe, '')}',
    ];
    _applyLineTransform(controller, text, sel, blockStart, blockEnd, transformed);
  }

  /// 插入代码块：有选区时包裹选区，无选区时插入占位并选中。
  static void insertCodeBlock(TextEditingController controller) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    final needLeadNl = sel.start > 0 && text[sel.start - 1] != '\n';
    final needTrailNl = sel.end < text.length && text[sel.end] != '\n';
    final lead = needLeadNl ? '\n```' '\n' : '```\n';
    final trail = needTrailNl ? '\n```\n' : '\n```';

    if (sel.start != sel.end) {
      final selected = text.substring(sel.start, sel.end);
      final inserted = '$lead$selected$trail';
      final nextText = text.replaceRange(sel.start, sel.end, inserted);
      controller.value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: sel.start + lead.length,
          extentOffset: sel.start + lead.length + selected.length,
        ),
      );
      return;
    }

    const placeholder = '代码';
    final inserted = '$lead$placeholder$trail';
    final nextText = text.replaceRange(sel.start, sel.end, inserted);
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: sel.start + lead.length,
        extentOffset: sel.start + lead.length + placeholder.length,
      ),
    );
  }

  /// 插入 Markdown 链接：有选区用选区做文字，无选区插入占位文字并选中。
  static void insertLink(TextEditingController controller, String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;
    final url = _normalizeUrl(trimmed);
    final text = controller.text;
    final sel = _normalizedSelection(controller);

    if (sel.start != sel.end) {
      final label = text.substring(sel.start, sel.end);
      final inserted = '[$label]($url)';
      final nextText = text.replaceRange(sel.start, sel.end, inserted);
      final caret = sel.start + inserted.length;
      controller.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: caret),
      );
      return;
    }

    const placeholder = '链接文字';
    final inserted = '[$placeholder]($url)';
    final nextText = text.replaceRange(sel.start, sel.end, inserted);
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: sel.start + 1,
        extentOffset: sel.start + 1 + placeholder.length,
      ),
    );
  }

  /// 在当前光标位置插入一段文本；[block] 为 true 时确保独占整行。
  static void insertSnippet(
    TextEditingController controller,
    String snippet, {
    bool block = false,
  }) {
    final text = controller.text;
    final sel = _normalizedSelection(controller);
    var lead = '';
    var trail = '';
    if (block) {
      if (sel.start > 0 && text[sel.start - 1] != '\n') lead = '\n';
      if (sel.end < text.length && text[sel.end] != '\n') trail = '\n';
    }
    final inserted = '$lead$snippet$trail';
    final nextText = text.replaceRange(sel.start, sel.end, inserted);
    final caret = sel.start + inserted.length;
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  /// 将资源选择器返回的 [TodoRef] 转成 Markdown（图片语法或 `notecard` 代码块）。
  static String buildResourceMarkdown(TodoRef ref) {
    if (ref.type == 'image') {
      final alt = ref.title.trim().isEmpty ? '图片' : ref.title.trim().replaceAll(']', '');
      final url = resolveMediaUrl(ref.url ?? '');
      return '![$alt]($url)';
    }

    final Map<String, dynamic> payload;
    switch (ref.type) {
      case 'note':
        payload = {
          'type': 'note',
          'id': ref.refId,
          'title': ref.title.trim().isEmpty ? '未命名笔记' : ref.title.trim(),
        };
      case 'file':
        payload = {
          'type': 'file',
          'id': int.tryParse(ref.refId) ?? ref.refId,
          'name': ref.title.trim().isEmpty ? '文件' : ref.title.trim(),
          if (ref.url != null && ref.url!.isNotEmpty) 'url': resolveMediaUrl(ref.url!),
          'mime': ref.mimeType ?? '',
        };
      case 'bookmark':
        payload = {
          'type': 'bookmark',
          'id': int.tryParse(ref.refId) ?? ref.refId,
          'title': ref.title.trim().isEmpty ? '书签' : ref.title.trim(),
          if (ref.url != null && ref.url!.isNotEmpty) 'url': ref.url!,
          if (ref.bookmarkType != null && ref.bookmarkType!.isNotEmpty)
            'kind': ref.bookmarkType!,
        };
      default:
        payload = {
          'type': ref.type,
          'id': ref.refId,
          'title': ref.title,
          if (ref.url != null && ref.url!.isNotEmpty) 'url': ref.url!,
        };
    }

    return '```notecard\n${jsonEncode(payload)}\n```';
  }

  static String _normalizeUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('mailto:') ||
        lower.startsWith('/') ||
        lower.startsWith('#')) {
      return url;
    }
    return 'https://$url';
  }

  static int _lineStartOf(String text, int offset) {
    if (offset <= 0) return 0;
    final idx = text.lastIndexOf('\n', offset - 1);
    return idx < 0 ? 0 : idx + 1;
  }

  static int _lineEndOf(String text, int offset) {
    final idx = text.indexOf('\n', offset);
    return idx < 0 ? text.length : idx;
  }

  static void _applyLineTransform(
    TextEditingController controller,
    String text,
    TextSelection sel,
    int blockStart,
    int blockEnd,
    List<String> transformedLines,
  ) {
    final joined = transformedLines.join('\n');
    final nextText = text.replaceRange(blockStart, blockEnd, joined);

    if (sel.isCollapsed && transformedLines.length == 1) {
      final delta = joined.length - (blockEnd - blockStart);
      final nextOffset = (sel.start + delta).clamp(blockStart, blockStart + joined.length);
      controller.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextOffset),
      );
    } else {
      controller.value = TextEditingValue(
        text: nextText,
        selection: TextSelection(baseOffset: blockStart, extentOffset: blockStart + joined.length),
      );
    }
  }
}

/// 贴合键盘上方的 Markdown 格式工具栏。
class MarkdownToolbar extends StatelessWidget {
  const MarkdownToolbar({
    super.key,
    required this.undoController,
    required this.charCount,
    required this.uploadingImage,
    required this.onHeading,
    required this.onBold,
    required this.onItalic,
    required this.onStrikethrough,
    required this.onBulletList,
    required this.onOrderedList,
    required this.onTaskList,
    required this.onQuote,
    required this.onInlineCode,
    required this.onCodeBlock,
    required this.onLink,
    required this.onImage,
    required this.onResourceCard,
    required this.onHideKeyboard,
  });

  final UndoHistoryController undoController;
  final int charCount;
  final bool uploadingImage;
  final VoidCallback onHeading;
  final VoidCallback onBold;
  final VoidCallback onItalic;
  final VoidCallback onStrikethrough;
  final VoidCallback onBulletList;
  final VoidCallback onOrderedList;
  final VoidCallback onTaskList;
  final VoidCallback onQuote;
  final VoidCallback onInlineCode;
  final VoidCallback onCodeBlock;
  final VoidCallback onLink;
  final VoidCallback onImage;
  final VoidCallback onResourceCard;
  final VoidCallback onHideKeyboard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gaps.xs),
                child: Row(
                  children: [
                    ValueListenableBuilder<UndoHistoryValue>(
                      valueListenable: undoController,
                      builder: (context, value, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ToolbarButton(
                            icon: Icons.undo_rounded,
                            tooltip: '撤销',
                            onPressed: value.canUndo
                                ? () {
                                    Haptics.tap();
                                    undoController.undo();
                                  }
                                : null,
                          ),
                          _ToolbarButton(
                            icon: Icons.redo_rounded,
                            tooltip: '重做',
                            onPressed: value.canRedo
                                ? () {
                                    Haptics.tap();
                                    undoController.redo();
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                    _ToolbarDivider(color: scheme.outlineVariant),
                    _ToolbarButton(icon: Icons.title_rounded, tooltip: '标题', onPressed: onHeading),
                    _ToolbarButton(
                      icon: Icons.format_bold_rounded,
                      tooltip: '加粗',
                      onPressed: onBold,
                    ),
                    _ToolbarButton(
                      icon: Icons.format_italic_rounded,
                      tooltip: '斜体',
                      onPressed: onItalic,
                    ),
                    _ToolbarButton(
                      icon: Icons.format_strikethrough_rounded,
                      tooltip: '删除线',
                      onPressed: onStrikethrough,
                    ),
                    _ToolbarDivider(color: scheme.outlineVariant),
                    _ToolbarButton(
                      icon: Icons.format_list_bulleted_rounded,
                      tooltip: '无序列表',
                      onPressed: onBulletList,
                    ),
                    _ToolbarButton(
                      icon: Icons.format_list_numbered_rounded,
                      tooltip: '有序列表',
                      onPressed: onOrderedList,
                    ),
                    _ToolbarButton(
                      icon: Icons.check_box_outlined,
                      tooltip: '任务列表',
                      onPressed: onTaskList,
                    ),
                    _ToolbarButton(
                      icon: Icons.format_quote_rounded,
                      tooltip: '引用',
                      onPressed: onQuote,
                    ),
                    _ToolbarDivider(color: scheme.outlineVariant),
                    _ToolbarButton(
                      icon: Icons.code_rounded,
                      tooltip: '行内代码',
                      onPressed: onInlineCode,
                    ),
                    _ToolbarButton(
                      icon: Icons.data_object_rounded,
                      tooltip: '代码块',
                      onPressed: onCodeBlock,
                    ),
                    _ToolbarButton(
                      icon: Icons.link_rounded,
                      tooltip: '插入链接',
                      onPressed: onLink,
                    ),
                    _ToolbarButton(
                      icon: Icons.add_photo_alternate_outlined,
                      tooltip: '插入图片',
                      busy: uploadingImage,
                      onPressed: onImage,
                    ),
                    _ToolbarButton(
                      icon: Icons.widgets_outlined,
                      tooltip: '插入资源卡片',
                      onPressed: onResourceCard,
                    ),
                  ],
                ),
              ),
            ),
            _ToolbarDivider(color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
              child: Text(
                '$charCount 字',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            _ToolbarButton(
              icon: Icons.keyboard_hide_rounded,
              tooltip: '收起键盘',
              onPressed: onHideKeyboard,
            ),
            Gaps.h4,
          ],
        ),
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      onPressed: onPressed,
      icon: busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon),
    );
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: color.withValues(alpha: 0.6),
    );
  }
}
