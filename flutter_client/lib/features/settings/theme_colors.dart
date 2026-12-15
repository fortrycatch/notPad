import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../widgets/widgets.dart';

class ThemePreset {
  const ThemePreset(this.label, this.hex);
  final String label;
  final String hex;
}

/// 预设主题色（与旧版保持一致）。
const themePresets = [
  ThemePreset('猛男粉', '#ff9edd'),
  ThemePreset('胖次蓝', '#00a1d6'),
  ThemePreset('早苗绿', '#43a047'),
  ThemePreset('咸蛋黄', '#ffb300'),
  ThemePreset('基佬紫', '#7b1fa2'),
  ThemePreset('姨妈红', '#d32f2f'),
  ThemePreset('高级黑', '#455a64'),
  ThemePreset('原谅绿', '#8bc34a'),
  ThemePreset('土豪金', '#c0a060'),
  ThemePreset('橙汁儿', '#ff9800'),
];

String presetLabelOf(String hex) {
  final lower = hex.toLowerCase();
  return themePresets.where((p) => p.hex == lower).firstOrNull?.label ?? '自定义';
}

/// 保存主题色：群组空间写群组 meta，个人空间写用户 meta。`hex` 为空表示恢复默认。
Future<void> saveThemeColor(WidgetRef ref, {String? groupId, required String hex}) async {
  final api = ref.read(apiProvider);
  if (groupId != null) {
    await api.group.updateMeta(groupId: groupId, meta: {'primaryColor': hex});
    bumpRevision(ref, const [ContentKind.groups]);
  } else {
    await api.auth.updateMeta({'primaryColor': hex});
    await ref.read(sessionProvider.notifier).refreshProfile();
  }
}

/// 预设色板：圆形色块，选中带勾 + 放大动画。
class ThemeSwatchGrid extends StatelessWidget {
  const ThemeSwatchGrid({
    super.key,
    required this.selectedHex,
    required this.onSelect,
    this.busyHex,
  });

  final String selectedHex;

  /// 为 null 时禁用。
  final ValueChanged<String>? onSelect;
  final String? busyHex;

  @override
  Widget build(BuildContext context) {
    final selected = selectedHex.toLowerCase();
    return Wrap(
      spacing: Gaps.md,
      runSpacing: Gaps.md,
      children: [
        for (final preset in themePresets)
          _Swatch(
            preset: preset,
            selected: preset.hex == selected,
            busy: busyHex?.toLowerCase() == preset.hex,
            onTap: onSelect == null ? null : () => onSelect!(preset.hex),
          ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.preset, required this.selected, required this.busy, this.onTap});

  final ThemePreset preset;
  final bool selected;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = parseHexColor(preset.hex)!;
    // 色块上的对勾需要与色块本身形成对比。
    final onColor = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Semantics(
      button: true,
      selected: selected,
      label: preset.label,
      child: Tooltip(
        message: preset.label,
        child: Opacity(
          opacity: onTap == null ? 0.5 : 1,
          child: GestureDetector(
            onTap: onTap == null
                ? null
                : () {
                    Haptics.tap();
                    onTap!();
                  },
            child: AnimatedScale(
              scale: selected ? 1.12 : 1,
              duration: Motion.medium2,
              curve: Motion.emphasized,
              child: AnimatedContainer(
                duration: Motion.medium1,
                curve: Motion.standard,
                width: 44,
                height: 44,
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
                      child: busy
                          ? SizedBox(
                              key: const ValueKey('busy'),
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: onColor),
                            )
                          : selected
                              ? Icon(Icons.check_rounded, key: const ValueKey('check'), size: 20, color: onColor)
                              : const SizedBox.shrink(key: ValueKey('none')),
                    ),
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

/// 自定义 #RRGGBB 输入：前缀实时预览色块 + 应用按钮。
class CustomColorField extends StatefulWidget {
  const CustomColorField({super.key, required this.onApply, this.enabled = true});

  final Future<void> Function(String hex) onApply;
  final bool enabled;

  @override
  State<CustomColorField> createState() => _CustomColorFieldState();
}

class _CustomColorFieldState extends State<CustomColorField> {
  final _controller = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _normalized {
    var text = _controller.text.trim();
    if (text.isNotEmpty && !text.startsWith('#')) text = '#$text';
    return text.toLowerCase();
  }

  bool get _valid => RegExp(r'^#[0-9a-f]{6}$').hasMatch(_normalized);

  Future<void> _apply() async {
    if (!_valid || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await widget.onApply(_normalized);
      _controller.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final preview = _valid ? parseHexColor(_normalized) : null;
    final showError = _controller.text.isNotEmpty && !_valid && _normalized.length >= 7;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            enabled: widget.enabled && !_busy,
            maxLength: 7,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]'))],
            decoration: InputDecoration(
              hintText: '#RRGGBB',
              counterText: '',
              errorText: showError ? '格式应为 #RRGGBB' : null,
              prefixIcon: Padding(
                padding: const EdgeInsets.all(Gaps.md),
                child: AnimatedContainer(
                  duration: Motion.short4,
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: preview ?? scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                ),
              ),
            ),
            onSubmitted: (_) => _apply(),
          ),
        ),
        Gaps.h12,
        Padding(
          padding: const EdgeInsets.only(top: Gaps.xs),
          child: FilledButton.tonal(
            onPressed: widget.enabled && _valid && !_busy ? _apply : null,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('应用'),
          ),
        ),
      ],
    );
  }
}
