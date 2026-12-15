import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../widgets/widgets.dart';
import 'todo_colors.dart';

/// 固定在底部的快速添加栏（参考 Google Tasks）。
///
/// - 随键盘弹起自然顶起（置于 Scaffold body Column 底部）
/// - 有内容时发送按钮淡入放大并高亮可用
/// - 回车提交后立即清空并保持焦点，方便连续录入多条待办
class TodoQuickAddBar extends StatefulWidget {
  const TodoQuickAddBar({
    super.key,
    required this.accentColor,
    required this.onAdd,
    this.hintText = '添加待办',
    this.focusNode,
  });

  final Color accentColor;
  final Future<void> Function(String title) onAdd;
  final String hintText;
  final FocusNode? focusNode;

  @override
  State<TodoQuickAddBar> createState() => _TodoQuickAddBarState();
}

class _TodoQuickAddBarState extends State<TodoQuickAddBar> {
  final _controller = TextEditingController();
  FocusNode? _ownedFocusNode;

  FocusNode get _focusNode => widget.focusNode ?? (_ownedFocusNode ??= FocusNode());
  bool get _hasText => _controller.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    Haptics.tap();
    _controller.clear();
    // 保持焦点便于连续输入下一条待办。
    _focusNode.requestFocus();
    widget.onAdd(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasText = _hasText;
    final sendBg = hasText ? widget.accentColor : scheme.surfaceContainerHighest;
    final sendFg = hasText ? todoContrastColor(widget.accentColor) : scheme.onSurfaceVariant;

    return Material(
      color: scheme.surfaceContainerLow,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.sm, Gaps.sm),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    maxLength: 512,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: scheme.surfaceContainerHigh,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: Gaps.lg,
                        vertical: 11,
                      ),
                      prefixIcon: Icon(
                        Icons.add_circle_outline_rounded,
                        size: 20,
                        color: hasText ? widget.accentColor : scheme.onSurfaceVariant,
                      ),
                      border: const OutlineInputBorder(
                        borderRadius: Radii.xlAll,
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: const OutlineInputBorder(
                        borderRadius: Radii.xlAll,
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: Radii.xlAll,
                        borderSide: BorderSide(
                          color: widget.accentColor.withValues(alpha: 0.65),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                Gaps.h8,
                AnimatedScale(
                  scale: hasText ? 1.0 : 0.84,
                  duration: Motion.short4,
                  curve: Motion.emphasizedDecelerate,
                  child: AnimatedOpacity(
                    opacity: hasText ? 1.0 : 0.45,
                    duration: Motion.short4,
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: Material(
                        color: sendBg,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: hasText ? _submit : null,
                          child: Tooltip(
                            message: '添加待办',
                            child: Icon(
                              Icons.arrow_upward_rounded,
                              size: 22,
                              color: sendFg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
