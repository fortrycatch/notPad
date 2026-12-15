import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'settings_common.dart';

final _settingKeysProvider = FutureProvider.autoDispose<Map<String, String>>((ref) {
  ref.watch(sessionProvider.select((s) => s.token));
  return ref.read(apiProvider).setting.getAll();
});

class SettingKeysPage extends ConsumerWidget {
  const SettingKeysPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_settingKeysProvider);

    return ScrollDirectionListener(
      builder: (context, extended, wrap) => Scaffold(
        appBar: AppBar(title: const Text('高级设置')),
        floatingActionButton: ScrollAwareFab(
          heroTag: 'setting-keys-fab',
          extended: extended,
          icon: const Icon(Icons.add_rounded),
          label: '新增键值',
          onPressed: () => _openEditor(context, ref),
        ),
        body: AsyncBody(
          value: async,
          onRetry: () => ref.invalidate(_settingKeysProvider),
          builder: (all) {
            final visible = all.entries
                .where((entry) => !entry.key.startsWith('stat_'))
                .toList()
              ..sort((a, b) => a.key.compareTo(b.key));

            if (visible.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(_settingKeysProvider);
                  await ref.read(_settingKeysProvider.future);
                },
                child: ScrollableEmpty(
                  child: EmptyView(
                    icon: Icons.tune_rounded,
                    title: '还没有自定义键值',
                    message: '高级设置用于保存账号级自定义键值配置（例如外部工具或扩展参数），会在各端自动同步。',
                    action: FilledButton.tonalIcon(
                      onPressed: () => _openEditor(context, ref),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('新增设置项'),
                    ),
                  ),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(_settingKeysProvider);
                await ref.read(_settingKeysProvider.future);
              },
              child: wrap(
                ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
                  children: [
                    const InfoBanner(
                      icon: Icons.tune_rounded,
                      text: '此处管理账号级键值配置（系统统计项已自动隐藏）。点击即可修改，长按可复制或删除。',
                    ),
                    Gaps.v16,
                    SettingsGroup(
                      dividerIndent: Gaps.lg,
                      children: [
                        for (final entry in visible)
                          ListTile(
                            title: Text(
                              entry.key,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            subtitle: Text(
                              entry.value.isEmpty ? '（空值）' : entry.value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: IconButton(
                              tooltip: '更多操作',
                              icon: const Icon(Icons.more_vert_rounded, size: 20),
                              onPressed: () => _showItemActions(context, ref, entry),
                            ),
                            onTap: () => _openEditor(
                              context,
                              ref,
                              initialKey: entry.key,
                              initialValue: entry.value,
                            ),
                            onLongPress: () => _showItemActions(context, ref, entry),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showItemActions(
    BuildContext context,
    WidgetRef ref,
    MapEntry<String, String> entry,
  ) {
    return showActions(
      context,
      [
        SheetAction(
          icon: Icons.edit_outlined,
          label: '编辑值',
          onTap: () => _openEditor(
            context,
            ref,
            initialKey: entry.key,
            initialValue: entry.value,
          ),
        ),
        SheetAction(
          icon: Icons.copy_rounded,
          label: '复制值',
          onTap: () {
            Haptics.tap();
            Clipboard.setData(ClipboardData(text: entry.value));
            showMessage(context, '已复制设置值');
          },
        ),
        SheetAction(
          icon: Icons.delete_outline_rounded,
          label: '删除',
          destructive: true,
          onTap: () => _remove(context, ref, entry.key),
        ),
      ],
      title: entry.key,
    );
  }

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    String? initialKey,
    String? initialValue,
  }) async {
    final result = await showModalBottomSheet<({String key, String value})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SettingKeyEditorSheet(
        initialKey: initialKey,
        initialValue: initialValue,
      ),
    );
    if (result == null || !context.mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).setting.set(result.key, result.value);
        ref.invalidate(_settingKeysProvider);
        Haptics.success();
      },
      success: initialKey == null ? '已新增设置项' : '已保存修改',
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String key) async {
    final ok = await confirm(
      context,
      title: '删除设置项',
      message: '确定删除键「$key」？',
      confirmLabel: '删除',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !context.mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).setting.remove(key);
        ref.invalidate(_settingKeysProvider);
        Haptics.success();
      },
      success: '已删除',
    );
  }
}

class _SettingKeyEditorSheet extends StatefulWidget {
  const _SettingKeyEditorSheet({this.initialKey, this.initialValue});

  final String? initialKey;
  final String? initialValue;

  @override
  State<_SettingKeyEditorSheet> createState() => _SettingKeyEditorSheetState();
}

class _SettingKeyEditorSheetState extends State<_SettingKeyEditorSheet> {
  late final TextEditingController _keyController;
  late final TextEditingController _valueController;

  bool get _isEditing => widget.initialKey != null;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: widget.initialKey ?? '');
    _valueController = TextEditingController(text: widget.initialValue ?? '');
    _keyController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _keyController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  bool get _canSubmit {
    final key = _keyController.text.trim();
    return key.isNotEmpty && !key.startsWith('stat_') && key.length <= 128;
  }

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop((
      key: _keyController.text.trim(),
      value: _valueController.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyText = _keyController.text.trim();
    final reservedError = keyText.startsWith('stat_') ? '不能使用系统保留前缀 stat_' : null;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? '编辑设置项' : '新增设置项',
              style: theme.textTheme.titleLarge,
            ),
            Gaps.v16,
            TextField(
              controller: _keyController,
              enabled: !_isEditing,
              autofocus: !_isEditing,
              maxLength: 128,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: '键名',
                hintText: '例如：editor_font_size',
                counterText: '',
                errorText: reservedError,
              ),
            ),
            Gaps.v12,
            TextField(
              controller: _valueController,
              autofocus: _isEditing,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '设置值',
                hintText: '输入任意文本内容',
              ),
            ),
            Gaps.v24,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                Gaps.h12,
                Expanded(
                  child: FilledButton(
                    onPressed: _canSubmit ? _submit : null,
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
