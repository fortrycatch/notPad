import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'group_common.dart';

class GroupMembersPage extends ConsumerWidget {
  const GroupMembersPage({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membersAsync = ref.watch(groupMembersDetailProvider(groupId));
    final groupAsync = ref.watch(groupProvider(groupId));
    final session = ref.watch(sessionProvider);
    final myId = session.user?.id;
    final myRole = groupAsync.valueOrNull?.role;
    final isAdmin = myRole == 'owner' || myRole == 'admin';
    final isOwner = myRole == 'owner';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          membersAsync.hasValue ? '成员 (${membersAsync.requireValue.length})' : '成员',
        ),
        actions: [
          if (isAdmin)
            Padding(
              padding: const EdgeInsets.only(right: Gaps.sm),
              child: TextButton.icon(
                onPressed: () => showInviteUserSheet(
                  context,
                  ref,
                  groupId: groupId,
                  myRole: myRole,
                ),
                icon: const Icon(Icons.person_add_outlined, size: 20),
                label: const Text('邀请成员'),
              ),
            ),
        ],
      ),
      body: AsyncBody(
        value: membersAsync,
        onRetry: () => ref.invalidate(groupMembersDetailProvider(groupId)),
        loading: const SkeletonList(leading: true),
        builder: (members) {
          if (members.isEmpty) {
            return const EmptyView(
              icon: Icons.people_outline_rounded,
              title: '暂无成员',
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              bumpRevision(ref, const [ContentKind.groups]);
              await ref.read(groupMembersDetailProvider(groupId).future);
            },
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
              itemCount: members.length,
              separatorBuilder: (_, _) => Gaps.v8,
              itemBuilder: (context, index) {
                final member = members[index];
                final isMe = member.userId == myId;
                final manageable = !isMe && canManageMember(myRole, member.role);

                return FadeSlideIn(
                  index: index,
                  child: _MemberCard(
                    member: member,
                    isMe: isMe,
                    manageable: manageable,
                    onTap: manageable
                        ? () => _showMemberActions(
                              context,
                              ref,
                              member: member,
                              myRole: myRole,
                              isOwner: isOwner,
                            )
                        : null,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _showMemberActions(
    BuildContext context,
    WidgetRef ref, {
    required GroupMemberDetail member,
    required String? myRole,
    required bool isOwner,
  }) {
    return showActions(
      context,
      [
        SheetAction(
          icon: Icons.manage_accounts_outlined,
          label: '修改角色',
          subtitle: '当前：${roleLabel(member.role)}',
          onTap: () => _changeRole(context, ref, member, myRole),
        ),
        if (isOwner)
          SheetAction(
            icon: Icons.workspace_premium_outlined,
            label: '转让所有权',
            subtitle: '转让后你将变为管理员',
            onTap: () => _transferOwnership(context, ref, member),
          ),
        SheetAction(
          icon: Icons.person_remove_outlined,
          label: '移出群组',
          destructive: true,
          onTap: () => _removeMember(context, ref, member),
        ),
      ],
      title: member.displayName,
    );
  }

  Future<void> _changeRole(
    BuildContext context,
    WidgetRef ref,
    GroupMemberDetail member,
    String? myRole,
  ) async {
    final roles = assignableRolesFor(myRole);
    if (roles.isEmpty) return;

    final nextRole = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('修改 ${member.displayName} 的角色', style: theme.textTheme.titleLarge),
                Gaps.v12,
                RadioGroup<String>(
                  groupValue: member.role,
                  onChanged: (value) {
                    if (value == null) return;
                    Haptics.tap();
                    Navigator.of(sheetContext).pop(value);
                  },
                  child: Column(
                    children: [
                      for (final role in roles)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: role,
                          title: Text(roleLabel(role)),
                          subtitle: Text(
                            roleDescription(role),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (nextRole == null || nextRole == member.role || !context.mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).group.updateMemberRole(
              groupId: groupId,
              userId: member.userId,
              role: nextRole,
            );
        bumpRevision(ref, const [ContentKind.groups]);
        Haptics.success();
      },
      success: '已将 ${member.displayName} 设为${roleLabel(nextRole)}',
    );
  }

  Future<void> _transferOwnership(
    BuildContext context,
    WidgetRef ref,
    GroupMemberDetail member,
  ) async {
    final ok = await confirm(
      context,
      title: '转让群组所有权',
      message: '确定将群组所有权转让给「${member.displayName}」？转让后你的角色将变为管理员，无法自行撤销。',
      confirmLabel: '确认转让',
      destructive: true,
      icon: Icons.workspace_premium_outlined,
    );
    if (!ok || !context.mounted) return;

    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).group.transferOwnership(
              groupId: groupId,
              newOwnerId: member.userId,
            );
        if (ref.read(sessionProvider).groupId == groupId) {
          await ref.read(sessionProvider.notifier).setGroup(
                groupId: groupId,
                role: 'admin',
              );
        }
        bumpRevision(ref, const [ContentKind.groups]);
        Haptics.success();
      },
      success: '已转让所有权给 ${member.displayName}',
    );
  }

  Future<void> _removeMember(
    BuildContext context,
    WidgetRef ref,
    GroupMemberDetail member,
  ) async {
    final ok = await confirm(
      context,
      title: '移出群组',
      message: '确定将「${member.displayName}」移出群组？',
      confirmLabel: '移出',
      destructive: true,
      icon: Icons.person_remove_outlined,
    );
    if (!ok || !context.mounted) return;

    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).group.removeMember(
              groupId: groupId,
              userId: member.userId,
            );
        bumpRevision(ref, const [ContentKind.groups]);
        Haptics.success();
      },
      success: '已移出 ${member.displayName}',
    );
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({
    required this.member,
    required this.isMe,
    required this.manageable,
    this.onTap,
  });

  final GroupMemberDetail member;
  final bool isMe;
  final bool manageable;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sub = [
      '@${member.userId}',
      if (member.email != null && member.email!.isNotEmpty) member.email!,
    ].join(' · ');

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.lg,
            vertical: Gaps.md,
          ),
          child: Row(
            children: [
              UserAvatar(
                url: member.avatar,
                name: member.displayName,
                radius: 22,
              ),
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            member.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (isMe) ...[
                          Gaps.h8,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: Radii.smAll,
                            ),
                            child: Text(
                              '我',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Gaps.v4,
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Gaps.h8,
              RoleBadge(role: member.role, compact: true),
              if (manageable) ...[
                Gaps.h4,
                Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
