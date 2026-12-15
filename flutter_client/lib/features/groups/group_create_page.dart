import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

class GroupCreatePage extends ConsumerStatefulWidget {
  const GroupCreatePage({super.key});

  @override
  ConsumerState<GroupCreatePage> createState() => _GroupCreatePageState();
}

class _GroupCreatePageState extends ConsumerState<GroupCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  bool _switchAfterCreate = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() => _saving = true);
    try {
      final group = await ref.read(apiProvider).group.create(
            name: _name.text.trim(),
            description: _description.text.trim(),
          );
      bumpRevision(ref, const [ContentKind.groups]);
      if (_switchAfterCreate) {
        await ref.read(sessionProvider.notifier).setGroup(
              groupId: group.id,
              role: 'owner',
            );
      }
      Haptics.success();
      if (mounted) {
        showMessage(
          context,
          _switchAfterCreate ? '已创建并切换到「${group.name}」' : '群组「${group.name}」已创建',
        );
        Navigator.of(context).pop(group);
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
    final previewName = _name.text.trim().isEmpty ? '新群组' : _name.text.trim();

    return Scaffold(
      appBar: AppBar(title: const Text('新建群组')),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, Gaps.xxl),
            children: [
              // 实时头像预览
              Center(
                child: Column(
                  children: [
                    GroupAvatar(
                      name: previewName,
                      color: scheme.primary,
                      radius: 36,
                    ),
                    Gaps.v8,
                    Text(
                      previewName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Gaps.v24,
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Gaps.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        autofocus: true,
                        maxLength: 255,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '群组名称',
                          hintText: '例如：产品研发组、家庭相册',
                          counterText: '',
                        ),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty) ? '请输入群组名称' : null,
                      ),
                      Gaps.v16,
                      TextFormField(
                        controller: _description,
                        enabled: !_saving,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 2000,
                        decoration: const InputDecoration(
                          labelText: '群组简介（可选）',
                          hintText: '简要介绍群组用途或协作约定',
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Gaps.v12,
              Card(
                child: SwitchListTile(
                  secondary: const Icon(Icons.swap_horiz_rounded),
                  title: const Text('立即切换到该空间'),
                  subtitle: const Text('创建后直接进入新群组开始记录'),
                  value: _switchAfterCreate,
                  onChanged: _saving
                      ? null
                      : (value) {
                          Haptics.tap();
                          setState(() => _switchAfterCreate = value);
                        },
                ),
              ),
              Gaps.v24,
              FilledButton(
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: _saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Text('创建群组'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
