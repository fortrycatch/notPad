import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/theme.dart';
import '../../widgets/widgets.dart';
import 'todo_colors.dart';

/// 弹出「新建 / 编辑清单」底部面板。
///
/// 返回 `true` 表示提交成功。
Future<bool> showTodoListSheet(
  BuildContext context, {
  TodoList? initial,
  String? title,
  bool focusName = true,
  required Future<void> Function(String name, String color) onSubmit,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => _TodoListEditorSheet(
      initial: initial,
      title: title,
      focusName: focusName,
      onSubmit: onSubmit,
    ),
  );
  return saved ?? false;
}

class _TodoListEditorSheet extends StatefulWidget {
  const _TodoListEditorSheet({
    this.initial,
    this.title,
    required this.focusName,
    required this.onSubmit,
  });

  final TodoList? initial;
  final String? title;
  final bool focusName;
  final Future<void> Function(String name, String color) onSubmit;

  @override
  State<_TodoListEditorSheet> createState() => _TodoListEditorSheetState();
}

class _TodoListEditorSheetState extends State<_TodoListEditorSheet> {
  late final TextEditingController _nameController;
  late String _selectedHex;
  late final List<TodoColorPreset> _presets;
  bool _saving = false;

  bool get _isEdit => widget.initial != null;
  bool get _canSubmit => !_saving && _nameController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initial?.name ?? '');
    if (widget.focusName && _nameController.text.isNotEmpty) {
      _nameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _nameController.text.length,
      );
    }
    _nameController.addListener(() => setState(() {}));

    final rawColor = widget.initial?.color.trim().toLowerCase() ?? '';
    final matched = todoColorPresets.any((p) => p.hex == rawColor);
    if (rawColor.isNotEmpty && !matched && parseHexColor(rawColor) != null) {
      _presets = [TodoColorPreset(rawColor, '当前颜色'), ...todoColorPresets];
      _selectedHex = rawColor;
    } else {
      _presets = todoColorPresets;
      _selectedHex = matched ? rawColor : defaultTodoListColor;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await widget.onSubmit(name, _selectedHex);
      Haptics.success();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        showError(context, error);
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final sheetTitle = widget.title ?? (_isEdit ? '编辑清单' : '新建清单');

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ColorDot(color: todoDotColor(_selectedHex, scheme), size: 12),
                  Gaps.h12,
                  Expanded(
                    child: Text(sheetTitle, style: theme.textTheme.titleLarge),
                  ),
                ],
              ),
              Gaps.v16,
              TextField(
                controller: _nameController,
                enabled: !_saving,
                autofocus: widget.focusName,
                maxLength: 60,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: '清单名称',
                  hintText: '例如：工作、购物、读书',
                  counterText: '',
                ),
                onSubmitted: (_) => _submit(),
              ),
              Gaps.v24,
              Text(
                '清单颜色',
                style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              Gaps.v12,
              Wrap(
                spacing: Gaps.md,
                runSpacing: Gaps.md,
                children: [
                  for (final preset in _presets)
                    _ColorSwatchDot(
                      preset: preset,
                      selected: preset.hex == _selectedHex,
                      enabled: !_saving,
                      onTap: () {
                        Haptics.tap();
                        setState(() => _selectedHex = preset.hex);
                      },
                    ),
                ],
              ),
              Gaps.v24,
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                  Gaps.h12,
                  FilledButton(
                    onPressed: _canSubmit ? _submit : null,
                    child: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Text(_isEdit ? '保存' : '创建'),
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

class _ColorSwatchDot extends StatelessWidget {
  const _ColorSwatchDot({
    required this.preset,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final TodoColorPreset preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = parseHexColor(preset.hex) ?? scheme.primary;
    final onColor = todoContrastColor(color);

    return Semantics(
      button: true,
      selected: selected,
      label: preset.label,
      child: Tooltip(
        message: preset.label,
        child: GestureDetector(
          onTap: enabled ? onTap : null,
          child: AnimatedScale(
            scale: selected ? 1.12 : 1.0,
            duration: Motion.medium2,
            curve: Motion.emphasized,
            child: AnimatedContainer(
              duration: Motion.medium1,
              curve: Motion.standard,
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? scheme.onSurface : scheme.outlineVariant,
                  width: selected ? 2 : 1,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: Motion.short4,
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: selected
                        ? Icon(
                            Icons.check_rounded,
                            key: const ValueKey('checked'),
                            size: 20,
                            color: onColor,
                          )
                        : const SizedBox.shrink(key: ValueKey('empty')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
