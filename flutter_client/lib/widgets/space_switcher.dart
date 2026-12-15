import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design.dart';
import '../models/models.dart';
import '../providers/lists.dart';
import '../providers/session.dart';
import '../providers/theme.dart';
import '../router/routes.dart';
import 'common.dart';
import 'feedback.dart';

/// 当前空间的显示信息。
({String name, String subtitle, bool personal, Group? group}) currentSpaceOf(WidgetRef ref) {
  final session = ref.watch(sessionProvider);
  final groups = ref.watch(groupsProvider).valueOrNull ?? const <Group>[];
  final group = groups.where((g) => g.id == session.groupId).firstOrNull;
  if (session.groupId == null || group == null) {
    return (name: '个人空间', subtitle: session.user?.name ?? '', personal: true, group: null);
  }
  return (name: group.name, subtitle: roleLabel(group.role), personal: false, group: group);
}

/// 空间切换面板（个人空间 / 群组空间）。
Future<void> showSpaceSwitcher(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => const _SpaceSwitcherSheet(),
  );
}

class _SpaceSwitcherSheet extends ConsumerWidget {
  const _SpaceSwitcherSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = ref.watch(sessionProvider);
    final groupsAsync = ref.watch(groupsProvider);
    final groups = groupsAsync.valueOrNull ?? const <Group>[];
    final user = session.user;

    Future<void> select({String? groupId, String? role}) async {
      Haptics.tap();
      Navigator.of(context).pop();
      if (groupId == session.groupId) return;
      await ref.read(sessionProvider.notifier).setGroup(groupId: groupId, role: role);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xs),
              child: Text('切换空间', style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.md),
              child: Text(
                '笔记、待办、资料库的内容按空间隔离',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
                children: [
                  _SpaceTile(
                    leading: UserAvatar(url: user?.avatar, name: user?.name, radius: 20),
                    title: '个人空间',
                    subtitle: user?.name ?? '',
                    selected: session.groupId == null,
                    onTap: () => select(),
                  ),
                  if (groupsAsync.isLoading && groups.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(Gaps.lg),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  for (final group in groups)
                    _SpaceTile(
                      leading: GroupAvatar(
                        name: group.name,
                        color: parseHexColor(group.primaryColor),
                        radius: 20,
                      ),
                      title: group.name,
                      subtitle: roleLabel(group.role),
                      selected: session.groupId == group.id,
                      onTap: () => select(groupId: group.id, role: group.role),
                    ),
                ],
              ),
            ),
            const Divider(height: Gaps.lg),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.md),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        context.push(Routes.invites);
                      },
                      icon: const Icon(Icons.group_add_outlined),
                      label: const Text('加入群组'),
                    ),
                  ),
                  Gaps.h12,
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        context.push(Routes.groups);
                      },
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('管理群组'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpaceTile extends StatelessWidget {
  const _SpaceTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        selected: selected,
        selectedTileColor: scheme.secondaryContainer,
        selectedColor: scheme.onSecondaryContainer,
        leading: leading,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle.isEmpty ? null : Text(subtitle),
        trailing: AnimatedSwitcher(
          duration: Motion.short4,
          child: selected
              ? Icon(Icons.check_circle_rounded, key: const ValueKey(true), color: scheme.primary)
              : const SizedBox(key: ValueKey(false), width: 24),
        ),
        onTap: onTap,
      ),
    );
  }
}
