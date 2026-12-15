import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../providers/image_grid.dart';
import '../../providers/preferences.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../widgets/widgets.dart';
import 'settings_common.dart';
import 'theme_colors.dart';

class AppearancePage extends ConsumerStatefulWidget {
  const AppearancePage({super.key});

  @override
  ConsumerState<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends ConsumerState<AppearancePage> {
  String? _busyHex;
  bool _resetting = false;

  bool get _colorBusy => _busyHex != null || _resetting;

  Future<void> _selectColor(String hex, {bool reset = false}) async {
    if (_colorBusy) return;
    setState(() {
      if (reset) {
        _resetting = true;
      } else {
        _busyHex = hex;
      }
    });
    try {
      final groupId = ref.read(sessionProvider).groupId;
      await saveThemeColor(ref, groupId: groupId, hex: hex);
      Haptics.success();
      if (mounted) {
        showMessage(context, reset ? '已恢复默认主题色' : '主题色已更新');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _busyHex = null;
          _resetting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mode = ref.watch(themeModeProvider);
    final session = ref.watch(sessionProvider);
    final space = currentSpaceOf(ref);
    final currentColor = ref.watch(themeColorProvider);
    final currentHex = colorToHex(currentColor).toLowerCase();
    final defaultHex = colorToHex(defaultPrimaryColor).toLowerCase();
    final imageGrid = ref.watch(imageGridProvider);

    final inGroup = session.groupId != null;
    final canEditColor = !inGroup || session.isAdmin;

    return Scaffold(
      appBar: AppBar(title: const Text('外观与主题')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
          children: [
            // 深色模式
            SectionHeader(
              title: '深色模式',
              padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xs, Gaps.xs, Gaps.sm),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Gaps.lg),
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  selected: {mode},
                  onSelectionChanged: (selection) {
                    final next = selection.first;
                    Haptics.tap();
                    ref.read(themeModeProvider.notifier).set(next);
                  },
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.brightness_auto_outlined, size: 18),
                      label: Text('跟随系统'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_outlined, size: 18),
                      label: Text('浅色'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_outlined, size: 18),
                      label: Text('深色'),
                    ),
                  ],
                ),
              ),
            ),

            // 主题色
            SectionHeader(
              title: inGroup ? '主题色 · ${space.name}' : '主题色',
              padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xl, Gaps.xs, Gaps.sm),
            ),
            if (inGroup) ...[
              const InfoBanner(
                icon: Icons.groups_outlined,
                text: '群组主题色对所有成员生效，仅管理员可改。',
              ),
              Gaps.v12,
            ],
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Gaps.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AnimatedContainer(
                          duration: Motion.medium2,
                          curve: Motion.standard,
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: currentColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                        ),
                        Gaps.h12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                presetLabelOf(currentHex),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                currentHex.toUpperCase(),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (currentHex != defaultHex)
                          TextButton(
                            onPressed: canEditColor && !_colorBusy
                                ? () => _selectColor('', reset: true)
                                : null,
                            child: _resetting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Text('恢复默认'),
                          ),
                      ],
                    ),
                    Gaps.v16,
                    ThemeSwatchGrid(
                      selectedHex: currentHex,
                      busyHex: _busyHex,
                      onSelect: canEditColor && !_colorBusy ? _selectColor : null,
                    ),
                    Gaps.v16,
                    const Divider(),
                    Gaps.v16,
                    Text(
                      '自定义颜色',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Gaps.v8,
                    CustomColorField(
                      enabled: canEditColor && !_colorBusy,
                      onApply: (hex) => _selectColor(hex),
                    ),
                  ],
                ),
              ),
            ),

            // 图床显示
            SettingsGroup(
              title: '图床显示',
              dividerIndent: Gaps.lg,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.grid_view_rounded,
                            size: 22,
                            color: scheme.onSurfaceVariant,
                          ),
                          Gaps.h16,
                          Expanded(
                            child: Text('每行显示列数', style: theme.textTheme.bodyLarge),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Gaps.sm,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: Radii.smAll,
                            ),
                            child: Text(
                              '${imageGrid.columns} 列',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        min: imageGridMinColumns.toDouble(),
                        max: imageGridMaxColumns.toDouble(),
                        divisions: imageGridMaxColumns - imageGridMinColumns,
                        value: imageGrid.columns.toDouble(),
                        label: '${imageGrid.columns} 列',
                        onChanged: (value) {
                          final next = value.round();
                          if (next != imageGrid.columns) {
                            Haptics.tap();
                            ref.read(imageGridProvider.notifier).setColumns(next);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.subtitles_outlined),
                  title: const Text('显示图片名称'),
                  subtitle: const Text('在图床网格底部叠加显示文件名'),
                  value: imageGrid.showNames,
                  onChanged: (value) {
                    Haptics.tap();
                    ref.read(imageGridProvider.notifier).setShowNames(value);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
