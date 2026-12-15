import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../settings/settings_common.dart';
import '../settings/theme_colors.dart';
import 'group_common.dart';

export 'group_invites_page.dart';
export 'group_members_page.dart';

class GroupDetailPage extends ConsumerStatefulWidget {
  const GroupDetailPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends ConsumerState<GroupDetailPage> {
  bool _dangerBusy = false;

  Future<void> _enterSpace(Group group) async {
    Haptics.tap();
    final session = ref.read(sessionProvider);
    if (session.groupId == group.id) {
      showMessage(context, '已在「${group.name}」空间中');
      return;
    }
    await ref.read(sessionProvider.notifier).setGroup(
          groupId: group.id,
          role: group.role,
        );
    Haptics.success();
    if (mounted) showMessage(context, '已切换到「${group.name}」');
  }

  Future<void> _editInfo(Group group) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditGroupSheet(group: group),
    );
  }

  Future<void> _editThemeColor(Group group) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _GroupThemeSheet(group: group),
    );
  }

  Future<void> _leaveGroup(Group group) async {
    if (_dangerBusy) return;
    final ok = await confirm(
      context,
      title: '退出群组',
      message: '退出「${group.name}」后，你将无法访问该群组内的笔记、待办、资料和群聊。',
      confirmLabel: '退出群组',
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (!ok || !mounted) return;
    setState(() => _dangerBusy = true);
    try {
      await ref.read(apiProvider).group.leave(group.id);
      if (ref.read(sessionProvider).groupId == group.id) {
        await ref.read(sessionProvider.notifier).setGroup();
      }
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (mounted) {
        showMessage(context, '已退出群组');
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _dangerBusy = false);
    }
  }

  Future<void> _deleteGroup(Group group) async {
    if (_dangerBusy) return;
    final ok = await confirm(
      context,
      title: '解散群组',
      message: '解散「${group.name}」将永久删除该群组下的所有笔记、待办、资料与聊天记录，此操作不可恢复。',
      confirmLabel: '确认解散',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (!ok || !mounted) return;
    setState(() => _dangerBusy = true);
    try {
      await ref.read(apiProvider).group.delete(group.id);
      if (ref.read(sessionProvider).groupId == group.id) {
        await ref.read(sessionProvider.notifier).setGroup();
      }
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (mounted) {
        showMessage(context, '群组已解散');
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _dangerBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupAsync = ref.watch(groupProvider(widget.id));
    final membersAsync = ref.watch(groupMembersDetailProvider(widget.id));
    final session = ref.watch(sessionProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('群组详情')),
      body: AsyncBody(
        value: groupAsync,
        onRetry: () => ref.invalidate(groupProvider(widget.id)),
        builder: (group) {
          final isAdmin = group.role == 'owner' || group.role == 'admin';
          final isOwner = group.role == 'owner';
          final isCurrent = session.groupId == group.id;
          final groupColor = parseHexColor(group.primaryColor);
          final colorHex = group.primaryColor.isNotEmpty
              ? group.primaryColor.toLowerCase()
              : colorToHex(defaultPrimaryColor).toLowerCase();

          return RefreshIndicator(
            onRefresh: () async {
              bumpRevision(ref, const [ContentKind.groups]);
              await ref.read(groupProvider(widget.id).future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
              children: [
                // 头部信息卡
                FadeSlideIn(
                  index: 0,
                  child: _GroupHeaderCard(
                    group: group,
                    groupColor: groupColor,
                    isCurrent: isCurrent,
                  ),
                ),
                Gaps.v12,
                // 快捷操作行
                FadeSlideIn(
                  index: 1,
                  child: _QuickActionRow(
                    isCurrent: isCurrent,
                    isAdmin: isAdmin,
                    onEnterSpace: () => _enterSpace(group),
                    onChat: () => context.push(Routes.groupChat(group.id)),
                    onMembers: () => context.push(Routes.groupMembers(group.id)),
                    onInvites: () => context.push(Routes.groupInvites(group.id)),
                  ),
                ),
                Gaps.v12,
                // 成员头像预览
                FadeSlideIn(
                  index: 2,
                  child: _MembersPreviewCard(
                    membersAsync: membersAsync,
                    onTap: () => context.push(Routes.groupMembers(group.id)),
                  ),
                ),

                // 管理区（仅管理员）
                if (isAdmin)
                  FadeSlideIn(
                    index: 3,
                    child: SettingsGroup(
                      title: '群组管理',
                      children: [
                        ListTile(
                          leading: const Icon(Icons.edit_outlined),
                          title: const Text('编辑名称与简介'),
                          subtitle: Text(
                            group.description.trim().isEmpty
                                ? '尚未设置群组简介'
                                : group.description.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _editInfo(group),
                        ),
                        ListTile(
                          leading: const Icon(Icons.palette_outlined),
                          title: const Text('群组主题色'),
                          subtitle: Text(
                            group.primaryColor.isEmpty
                                ? '使用默认主题色'
                                : '${presetLabelOf(colorHex)} ($colorHex)',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ColorDot(
                                color: groupColor ?? defaultPrimaryColor,
                                size: 16,
                              ),
                              Gaps.h8,
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => _editThemeColor(group),
                        ),
                      ],
                    ),
                  ),

                // 危险区
                FadeSlideIn(
                  index: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader(
                        title: '危险操作',
                        padding: EdgeInsets.fromLTRB(Gaps.xs, Gaps.xl, Gaps.xs, Gaps.sm),
                      ),
                      OutlinedButton.icon(
                        onPressed: _dangerBusy
                            ? null
                            : () => isOwner ? _deleteGroup(group) : _leaveGroup(group),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: Theme.of(context).colorScheme.error,
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.error.withValues(alpha: 0.5),
                          ),
                        ),
                        icon: _dangerBusy
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              )
                            : Icon(
                                isOwner
                                    ? Icons.delete_forever_outlined
                                    : Icons.logout_rounded,
                              ),
                        label: Text(isOwner ? '解散群组' : '退出群组'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _GroupHeaderCard extends StatelessWidget {
  const _GroupHeaderCard({
    required this.group,
    required this.groupColor,
    required this.isCurrent,
  });

  final Group group;
  final Color? groupColor;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.xl),
        child: Column(
          children: [
            GroupAvatar(
              name: group.name,
              color: groupColor,
              radius: 36,
            ),
            Gaps.v12,
            Text(
              group.name,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Gaps.v8,
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              alignment: WrapAlignment.center,
              children: [
                RoleBadge(role: group.role),
                if (isCurrent)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 3),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: Radii.smAll,
                    ),
                    child: Text(
                      '当前空间',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            if (group.description.trim().isNotEmpty) ...[
              Gaps.v12,
              Text(
                group.description.trim(),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickActionRow extends StatelessWidget {
  const _QuickActionRow({
    required this.isCurrent,
    required this.isAdmin,
    required this.onEnterSpace,
    required this.onChat,
    required this.onMembers,
    required this.onInvites,
  });

  final bool isCurrent;
  final bool isAdmin;
  final VoidCallback onEnterSpace;
  final VoidCallback onChat;
  final VoidCallback onMembers;
  final VoidCallback onInvites;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _QuickActionButton(
            icon: isCurrent ? Icons.check_circle_rounded : Icons.login_rounded,
            label: isCurrent ? '当前空间' : '进入空间',
            highlighted: isCurrent,
            onTap: onEnterSpace,
          ),
        ),
        Gaps.h8,
        Expanded(
          child: _QuickActionButton(
            icon: Icons.forum_outlined,
            label: '群聊',
            onTap: onChat,
          ),
        ),
        Gaps.h8,
        Expanded(
          child: _QuickActionButton(
            icon: Icons.people_outline_rounded,
            label: '成员',
            onTap: onMembers,
          ),
        ),
        if (isAdmin) ...[
          Gaps.h8,
          Expanded(
            child: _QuickActionButton(
              icon: Icons.link_rounded,
              label: '邀请',
              onTap: onInvites,
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = highlighted ? scheme.primaryContainer : scheme.surfaceContainerLow;
    final fg = highlighted ? scheme.onPrimaryContainer : scheme.onSurface;

    return Card(
      color: bg,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Gaps.md, horizontal: Gaps.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: highlighted ? fg : scheme.primary),
              Gaps.v4,
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MembersPreviewCard extends StatelessWidget {
  const _MembersPreviewCard({
    required this.membersAsync,
    required this.onTap,
  });

  final AsyncValue<List<GroupMemberDetail>> membersAsync;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final members = membersAsync.valueOrNull;

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '群组成员',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (members != null) ...[
                    Gaps.h8,
                    Text(
                      '${members.length} 人',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    '全部',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              Gaps.v12,
              if (members == null)
                const Shimmer(
                  child: Row(
                    children: [
                      SkeletonBox(width: 40, height: 40, shape: BoxShape.circle),
                      Gaps.h8,
                      SkeletonBox(width: 40, height: 40, shape: BoxShape.circle),
                      Gaps.h8,
                      SkeletonBox(width: 40, height: 40, shape: BoxShape.circle),
                    ],
                  ),
                )
              else
                Wrap(
                  spacing: Gaps.md,
                  runSpacing: Gaps.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final m in members.take(5))
                      SizedBox(
                        width: 48,
                        child: Column(
                          children: [
                            UserAvatar(
                              url: m.avatar,
                              name: m.displayName,
                              radius: 20,
                            ),
                            Gaps.v4,
                            Text(
                              m.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (members.length > 5)
                      SizedBox(
                        width: 48,
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: scheme.surfaceContainerHighest,
                              foregroundColor: scheme.onSurfaceVariant,
                              child: Text(
                                '+${members.length - 5}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Gaps.v4,
                            Text(
                              '更多',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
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

class _EditGroupSheet extends ConsumerStatefulWidget {
  const _EditGroupSheet({required this.group});

  final Group group;

  @override
  ConsumerState<_EditGroupSheet> createState() => _EditGroupSheetState();
}

class _EditGroupSheetState extends ConsumerState<_EditGroupSheet> {
  late final TextEditingController _name;
  late final TextEditingController _desc;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.group.name);
    _desc = TextEditingController(text: widget.group.description);
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).group.update(
            groupId: widget.group.id,
            name: name,
            description: _desc.text.trim(),
          );
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (mounted) {
        showMessage(context, '群组资料已更新');
        Navigator.of(context).pop();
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('编辑群组信息', style: theme.textTheme.titleLarge),
            Gaps.v16,
            TextField(
              controller: _name,
              enabled: !_saving,
              autofocus: true,
              maxLength: 255,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '群组名称',
                counterText: '',
              ),
            ),
            Gaps.v12,
            TextField(
              controller: _desc,
              enabled: !_saving,
              minLines: 3,
              maxLines: 5,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: '群组简介',
                alignLabelWithHint: true,
              ),
            ),
            Gaps.v16,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                Gaps.h12,
                Expanded(
                  child: FilledButton(
                    onPressed: _name.text.trim().isEmpty || _saving ? null : _save,
                    child: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Text('保存'),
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

class _GroupThemeSheet extends ConsumerStatefulWidget {
  const _GroupThemeSheet({required this.group});

  final Group group;

  @override
  ConsumerState<_GroupThemeSheet> createState() => _GroupThemeSheetState();
}

class _GroupThemeSheetState extends ConsumerState<_GroupThemeSheet> {
  String? _busyHex;
  bool _resetting = false;
  late String _selectedHex;

  @override
  void initState() {
    super.initState();
    _selectedHex = widget.group.primaryColor.isNotEmpty
        ? widget.group.primaryColor.toLowerCase()
        : colorToHex(defaultPrimaryColor).toLowerCase();
  }

  bool get _busy => _busyHex != null || _resetting;

  Future<void> _apply(String hex, {bool reset = false}) async {
    if (_busy) return;
    setState(() {
      if (reset) {
        _resetting = true;
      } else {
        _busyHex = hex;
      }
    });
    try {
      await saveThemeColor(ref, groupId: widget.group.id, hex: hex);
      Haptics.success();
      if (mounted) {
        setState(() {
          _selectedHex = hex.isEmpty
              ? colorToHex(defaultPrimaryColor).toLowerCase()
              : hex.toLowerCase();
        });
        showMessage(context, reset ? '已恢复默认群组主题色' : '群组主题色已更新');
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
    final defaultHex = colorToHex(defaultPrimaryColor).toLowerCase();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('群组主题色', style: theme.textTheme.titleLarge),
                ),
                if (_selectedHex != defaultHex)
                  TextButton(
                    onPressed: _busy ? null : () => _apply('', reset: true),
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
            Gaps.v4,
            Text(
              '切换到该群组空间时，所有成员都将应用此主题色。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Gaps.v16,
            ThemeSwatchGrid(
              selectedHex: _selectedHex,
              busyHex: _busyHex,
              onSelect: _busy ? null : (hex) => _apply(hex),
            ),
            Gaps.v16,
            CustomColorField(
              enabled: !_busy,
              onApply: (hex) => _apply(hex),
            ),
          ],
        ),
      ),
    );
  }
}
