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
import 'group_common.dart';

export 'group_create_page.dart';
export 'my_invites_page.dart';

class GroupsPage extends ConsumerWidget {
  const GroupsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(groupsProvider);
    final session = ref.watch(sessionProvider);
    final invitesCount = ref.watch(myInvitesProvider).valueOrNull?.length ?? 0;

    return ScrollDirectionListener(
      builder: (context, extended, wrap) => Scaffold(
        appBar: AppBar(
          title: const Text('我的群组'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: Gaps.sm),
              child: TextButton.icon(
                onPressed: () => context.push(Routes.invites),
                icon: Badge(
                  isLabelVisible: invitesCount > 0,
                  label: Text('$invitesCount'),
                  child: const Icon(Icons.group_add_outlined, size: 20),
                ),
                label: const Text('加入群组'),
              ),
            ),
          ],
        ),
        floatingActionButton: (async.valueOrNull?.isNotEmpty ?? false)
            ? ScrollAwareFab(
                heroTag: 'groups-fab',
                extended: extended,
                icon: const Icon(Icons.add_rounded),
                label: '新建群组',
                onPressed: () => context.push(Routes.groupNew),
              )
            : null,
        body: AsyncBody(
          value: async,
          onRetry: () => ref.invalidate(groupsProvider),
          loading: const SkeletonList(leading: true),
          builder: (groups) {
            if (groups.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async {
                  bumpRevision(ref, const [ContentKind.groups]);
                  await ref.read(groupsProvider.future);
                },
                child: ScrollableEmpty(
                  child: EmptyView(
                    icon: Icons.groups_outlined,
                    title: '还没有加入任何群组',
                    message: '在群组中可以与成员共享笔记、待办、书签、图片和文件，并支持实时群聊协作。',
                    action: Wrap(
                      spacing: Gaps.md,
                      runSpacing: Gaps.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => context.push(Routes.groupNew),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('新建群组'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => context.push(Routes.invites),
                          icon: const Icon(Icons.group_add_outlined),
                          label: const Text('加入群组'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                bumpRevision(ref, const [ContentKind.groups]);
                await ref.read(groupsProvider.future);
              },
              child: wrap(
                ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => Gaps.v12,
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    final isCurrent = session.groupId == group.id;
                    return FadeSlideIn(
                      index: index,
                      child: _GroupCard(
                        group: group,
                        isCurrent: isCurrent,
                        onTap: () => context.push(Routes.group(group.id)),
                        onLongPress: () => _showQuickActions(context, ref, group, isCurrent),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showQuickActions(
    BuildContext context,
    WidgetRef ref,
    Group group,
    bool isCurrent,
  ) {
    return showActions(
      context,
      [
        if (!isCurrent)
          SheetAction(
            icon: Icons.swap_horiz_rounded,
            label: '切换到此空间',
            onTap: () async {
              Haptics.tap();
              await ref
                  .read(sessionProvider.notifier)
                  .setGroup(groupId: group.id, role: group.role);
              if (context.mounted) showMessage(context, '已切换到「${group.name}」');
            },
          )
        else
          SheetAction(
            icon: Icons.person_outline_rounded,
            label: '切回个人空间',
            onTap: () async {
              Haptics.tap();
              await ref.read(sessionProvider.notifier).setGroup();
              if (context.mounted) showMessage(context, '已切换到个人空间');
            },
          ),
        SheetAction(
          icon: Icons.forum_outlined,
          label: '进入群聊',
          onTap: () => context.push(Routes.groupChat(group.id)),
        ),
        SheetAction(
          icon: Icons.info_outline_rounded,
          label: '群组详情',
          onTap: () => context.push(Routes.group(group.id)),
        ),
      ],
      title: group.name,
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.isCurrent,
    required this.onTap,
    required this.onLongPress,
  });

  final Group group;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groupColor = parseHexColor(group.primaryColor);

    return PressableScale(
      child: Card(
        shape: isCurrent
            ? RoundedRectangleBorder(
                borderRadius: Radii.lgAll,
                side: BorderSide(color: scheme.primary.withValues(alpha: 0.5)),
              )
            : null,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GroupAvatar(
                  name: group.name,
                  color: groupColor,
                  radius: 24,
                ),
                Gaps.h16,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Gaps.h8,
                          RoleBadge(role: group.role, compact: true),
                        ],
                      ),
                      if (group.description.trim().isNotEmpty) ...[
                        Gaps.v4,
                        Text(
                          group.description.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (isCurrent) ...[
                        Gaps.v8,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gaps.sm,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: Radii.smAll,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 13,
                                color: scheme.onPrimaryContainer,
                              ),
                              Gaps.h4,
                              Text(
                                '当前空间',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Gaps.h4,
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.sm),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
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
