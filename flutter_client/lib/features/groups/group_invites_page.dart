import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'group_common.dart';

typedef _GroupInvitesData = ({
  List<GroupInvite> links,
  List<GroupInvite> directPending,
});

final _groupInvitesProvider =
    FutureProvider.autoDispose.family<_GroupInvitesData, String>((ref, groupId) async {
  ref.watch(sessionProvider.select((s) => s.token));
  watchRevisions(ref, const [ContentKind.groups]);
  final api = ref.read(apiProvider);
  final results = await Future.wait([
    api.group.listInviteCodes(groupId),
    api.group.listPendingInvites(groupId),
  ]);
  final links = results[0];
  // 后端 listPendingInvites 返回全部未使用邀请，这里过滤出直接邀请用户的记录避免重复展示。
  final directPending = results[1]
      .where((item) => item.invitedUserId != null && item.invitedUserId!.isNotEmpty)
      .toList();
  return (links: links, directPending: directPending);
});

class GroupInvitesPage extends ConsumerWidget {
  const GroupInvitesPage({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_groupInvitesProvider(groupId));
    final group = ref.watch(groupProvider(groupId)).valueOrNull;
    final session = ref.watch(sessionProvider);
    final myRole = group?.role;
    final groupName = group?.name ?? '群组';

    return ScrollDirectionListener(
      builder: (context, extended, wrap) => Scaffold(
        appBar: AppBar(
          title: const Text('邀请管理'),
          actions: [
            if (assignableRolesFor(myRole).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: Gaps.sm),
                child: TextButton.icon(
                  onPressed: () async {
                    final invited = await showInviteUserSheet(
                      context,
                      ref,
                      groupId: groupId,
                      myRole: myRole,
                    );
                    if (invited) ref.invalidate(_groupInvitesProvider(groupId));
                  },
                  icon: const Icon(Icons.person_add_outlined, size: 20),
                  label: const Text('邀请用户'),
                ),
              ),
          ],
        ),
        floatingActionButton: ScrollAwareFab(
          heroTag: 'group-invites-fab',
          extended: extended,
          icon: const Icon(Icons.add_link_rounded),
          label: '新建邀请链接',
          onPressed: () => _openCreateLinkSheet(
            context,
            ref,
            myRole: myRole,
            baseUrl: session.baseUrl,
            groupName: groupName,
          ),
        ),
        body: AsyncBody(
          value: async,
          onRetry: () => ref.invalidate(_groupInvitesProvider(groupId)),
          builder: (data) {
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(_groupInvitesProvider(groupId));
                await ref.read(_groupInvitesProvider(groupId).future);
              },
              child: wrap(
                ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 96),
                  children: [
                    SectionHeader(
                      title: '邀请链接 (${data.links.length})',
                      padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.sm, Gaps.xs, Gaps.sm),
                    ),
                    if (data.links.isEmpty)
                      Card(
                        child: EmptyView(
                          icon: Icons.link_off_rounded,
                          title: '还没有邀请链接',
                          message: '创建邀请链接后可复制或分享给好友加入群组',
                          compact: true,
                          action: FilledButton.tonalIcon(
                            onPressed: () => _openCreateLinkSheet(
                              context,
                              ref,
                              myRole: myRole,
                              baseUrl: session.baseUrl,
                              groupName: groupName,
                            ),
                            icon: const Icon(Icons.add_link_rounded),
                            label: const Text('新建邀请链接'),
                          ),
                        ),
                      )
                    else
                      for (var i = 0; i < data.links.length; i++) ...[
                        FadeSlideIn(
                          index: i,
                          child: _InviteLinkCard(
                            invite: data.links[i],
                            baseUrl: session.baseUrl,
                            groupName: groupName,
                            onRevoke: () => _revoke(context, ref, data.links[i].id, '邀请链接'),
                          ),
                        ),
                        if (i < data.links.length - 1) Gaps.v12,
                      ],

                    SectionHeader(
                      title: '待处理的用户邀请 (${data.directPending.length})',
                      padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xl, Gaps.xs, Gaps.sm),
                    ),
                    if (data.directPending.isEmpty)
                      const Card(
                        child: EmptyView(
                          icon: Icons.mark_email_read_outlined,
                          title: '暂无待处理的用户邀请',
                          message: '直接按用户 ID 发起的邀请在对方接受前会显示在这里',
                          compact: true,
                        ),
                      )
                    else
                      for (var i = 0; i < data.directPending.length; i++) ...[
                        FadeSlideIn(
                          index: i,
                          child: _PendingUserInviteCard(
                            invite: data.directPending[i],
                            onRevoke: () =>
                                _revoke(context, ref, data.directPending[i].id, '用户邀请'),
                          ),
                        ),
                        if (i < data.directPending.length - 1) Gaps.v8,
                      ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openCreateLinkSheet(
    BuildContext context,
    WidgetRef ref, {
    required String? myRole,
    required String baseUrl,
    required String groupName,
  }) async {
    final roles = assignableRolesFor(myRole);
    if (roles.isEmpty) {
      showMessage(context, '当前角色无法创建邀请链接');
      return;
    }
    final created = await showModalBottomSheet<GroupInvite>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CreateInviteLinkSheet(
        groupId: groupId,
        roles: roles,
      ),
    );
    if (created == null || !context.mounted) return;
    ref.invalidate(_groupInvitesProvider(groupId));
    final code = created.inviteCode;
    if (code != null && code.isNotEmpty) {
      final url = inviteUrlOf(baseUrl, code);
      showMessage(
        context,
        '已创建邀请链接',
        action: SnackBarAction(
          label: '复制链接',
          onPressed: () {
            Haptics.tap();
            Clipboard.setData(ClipboardData(text: url));
          },
        ),
      );
    }
  }

  Future<void> _revoke(
    BuildContext context,
    WidgetRef ref,
    String inviteId,
    String kind,
  ) async {
    final ok = await confirm(
      context,
      title: '撤销$kind',
      message: '撤销后该邀请将立即失效，无法再用于加入群组。',
      confirmLabel: '撤销',
      destructive: true,
      icon: Icons.link_off_rounded,
    );
    if (!ok || !context.mounted) return;

    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).group.removeInvite(inviteId);
        ref.invalidate(_groupInvitesProvider(groupId));
        Haptics.success();
      },
      success: '已撤销$kind',
    );
  }
}

class _InviteLinkCard extends StatelessWidget {
  const _InviteLinkCard({
    required this.invite,
    required this.baseUrl,
    required this.groupName,
    required this.onRevoke,
  });

  final GroupInvite invite;
  final String baseUrl;
  final String groupName;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final code = invite.inviteCode ?? '';
    final url = inviteUrlOf(baseUrl, code);
    final isUsed = invite.usedAt != null;
    final isExpired = invite.expiresAt != null && invite.expiresAt!.isBefore(DateTime.now());
    final isActive = !isUsed && !isExpired && code.isNotEmpty;

    final statusLabel = isUsed
        ? '已使用'
        : isExpired
            ? '已过期'
            : '有效';
    final statusBg = isActive ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final statusFg = isActive ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    final expiryText = invite.expiresAt == null
        ? '永久有效'
        : isExpired
            ? '已于 ${formatDateTime(invite.expiresAt!)} 过期'
            : '有效期至 ${formatDateTime(invite.expiresAt!)}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RoleBadge(role: invite.role, compact: true),
                Gaps.h8,
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: Radii.smAll,
                  ),
                  child: Text(
                    statusLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: statusFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  expiryText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isExpired ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Gaps.v12,
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Gaps.md,
                vertical: Gaps.sm,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: Radii.smAll,
              ),
              child: Text(
                url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: isActive ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
            Gaps.v12,
            Row(
              children: [
                if (isActive) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Haptics.tap();
                        Clipboard.setData(ClipboardData(text: url));
                        showMessage(context, '已复制邀请链接');
                      },
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制链接'),
                    ),
                  ),
                  Gaps.h8,
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        Haptics.tap();
                        SharePlus.instance.share(
                          ShareParams(text: '邀请你加入群组「$groupName」：$url'),
                        );
                      },
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.share_outlined, size: 16),
                      label: const Text('分享'),
                    ),
                  ),
                  Gaps.h8,
                ],
                IconButton(
                  tooltip: '撤销邀请链接',
                  onPressed: onRevoke,
                  color: scheme.error,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingUserInviteCard extends StatelessWidget {
  const _PendingUserInviteCard({
    required this.invite,
    required this.onRevoke,
  });

  final GroupInvite invite;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final userId = invite.invitedUserId ?? invite.id;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gaps.lg,
          vertical: Gaps.md,
        ),
        child: Row(
          children: [
            UserAvatar(name: userId, radius: 20),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    userId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Gaps.v4,
                  Row(
                    children: [
                      RoleBadge(role: invite.role, compact: true),
                      Gaps.h8,
                      Text(
                        '发出于 ${formatRelativeTime(invite.createdAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onRevoke,
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              child: const Text('撤销'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateInviteLinkSheet extends ConsumerStatefulWidget {
  const _CreateInviteLinkSheet({required this.groupId, required this.roles});

  final String groupId;
  final List<String> roles;

  @override
  ConsumerState<_CreateInviteLinkSheet> createState() => _CreateInviteLinkSheetState();
}

enum _InviteExpiry {
  oneDay('1 天', 24),
  sevenDays('7 天', 24 * 7),
  never('永久', null);

  const _InviteExpiry(this.label, this.hours);
  final String label;
  final int? hours;
}

class _CreateInviteLinkSheetState extends ConsumerState<_CreateInviteLinkSheet> {
  late String _role = widget.roles.contains('editor') ? 'editor' : widget.roles.first;
  _InviteExpiry _expiry = _InviteExpiry.sevenDays;
  bool _creating = false;

  Future<void> _create() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final invite = await ref.read(apiProvider).group.createInviteLink(
            groupId: widget.groupId,
            role: _role,
            expiresInHours: _expiry.hours,
          );
      Haptics.success();
      if (mounted) Navigator.of(context).pop(invite);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('新建邀请链接', style: theme.textTheme.titleLarge),
            Gaps.v16,
            Text(
              '加入角色',
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gaps.v8,
            RadioGroup<String>(
              groupValue: _role,
              onChanged: (value) {
                if (_creating || value == null) return;
                Haptics.tap();
                setState(() => _role = value);
              },
              child: Column(
                children: [
                  for (final role in widget.roles)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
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
            Gaps.v16,
            Text(
              '链接有效期',
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gaps.v8,
            SegmentedButton<_InviteExpiry>(
              showSelectedIcon: false,
              selected: {_expiry},
              onSelectionChanged: _creating
                  ? null
                  : (selection) {
                      Haptics.tap();
                      setState(() => _expiry = selection.first);
                    },
              segments: [
                for (final option in _InviteExpiry.values)
                  ButtonSegment(
                    value: option,
                    label: Text(option.label),
                  ),
              ],
            ),
            Gaps.v24,
            FilledButton(
              onPressed: _creating ? null : _create,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: _creating
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Text('生成邀请链接'),
            ),
          ],
        ),
      ),
    );
  }
}
