import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/preferences.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../providers/shell.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../settings/settings_common.dart';

class MePage extends ConsumerStatefulWidget {
  const MePage({super.key});

  @override
  ConsumerState<MePage> createState() => _MePageState();
}

class _MePageState extends ConsumerState<MePage> {
  final _scrollController = ScrollController();
  bool _loggingOut = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    bumpRevision(ref, const [ContentKind.groups]);
    ref.invalidate(usageStatsProvider);
    try {
      await Future.wait([
        ref.read(sessionProvider.notifier).refreshProfile(),
        ref.read(usageStatsProvider.future),
      ]);
    } catch (_) {
      // 局部加载态会展示错误。
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    final ok = await confirm(
      context,
      title: '退出登录',
      message: '退出后需重新登录当前账号。确定退出吗？',
      confirmLabel: '退出登录',
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (!ok || !mounted) return;
    setState(() => _loggingOut = true);
    try {
      await ref.read(sessionProvider.notifier).logout();
      Haptics.light();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectProvider, (_, next) {
      if (next.tab == HomeTab.me) scrollToTop(_scrollController);
    });

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = ref.watch(sessionProvider);
    final user = session.user;
    final space = currentSpaceOf(ref);
    final statsAsync = ref.watch(usageStatsProvider);
    final groupsCount = ref.watch(groupsProvider).valueOrNull?.length;
    final invitesCount = ref.watch(myInvitesProvider).valueOrNull?.length ?? 0;
    final themeColor = ref.watch(themeColorProvider);
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverAppBar.medium(title: Text('我的')),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xxl),
              sliver: SliverList.list(
                children: [
                  // 资料卡
                  FadeSlideIn(
                    index: 0,
                    child: _ProfileCard(
                      user: user,
                      onTap: () => context.push(Routes.profile),
                    ),
                  ),
                  Gaps.v12,
                  // 当前空间卡片
                  FadeSlideIn(
                    index: 1,
                    child: _CurrentSpaceCard(
                      spaceName: space.name,
                      subtitle: space.personal
                          ? '个人专属空间'
                          : '群组空间 · ${space.subtitle}',
                      personal: space.personal,
                      avatarUrl: user?.avatar,
                      userName: user?.name,
                      groupColor: parseHexColor(space.group?.primaryColor),
                      onSwitch: () => showSpaceSwitcher(context),
                    ),
                  ),
                  Gaps.v12,
                  // 用量概览
                  FadeSlideIn(
                    index: 2,
                    child: _UsageOverviewCard(
                      statsAsync: statsAsync,
                      spaceName: space.name,
                      onTap: () => context.push(Routes.stats),
                      onRetry: () => ref.invalidate(usageStatsProvider),
                    ),
                  ),

                  // 空间与协作
                  FadeSlideIn(
                    index: 3,
                    child: SettingsGroup(
                      title: '空间与协作',
                      children: [
                        ListTile(
                          leading: const Icon(Icons.groups_outlined),
                          title: const Text('我的群组'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (groupsCount != null && groupsCount > 0)
                                Text(
                                  '$groupsCount',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              Gaps.h4,
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => context.push(Routes.groups),
                        ),
                        ListTile(
                          leading: const Icon(Icons.mail_outline_rounded),
                          title: const Text('群组邀请'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (invitesCount > 0) ...[
                                Badge.count(count: invitesCount),
                                Gaps.h8,
                              ],
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => context.push(Routes.invites),
                        ),
                        if (session.groupId != null)
                          ListTile(
                            leading: const Icon(Icons.forum_outlined),
                            title: const Text('群聊'),
                            subtitle: Text(
                              space.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push(Routes.groupChat(session.groupId!)),
                          ),
                      ],
                    ),
                  ),

                  // 偏好
                  FadeSlideIn(
                    index: 4,
                    child: SettingsGroup(
                      title: '偏好',
                      children: [
                        ListTile(
                          leading: const Icon(Icons.palette_outlined),
                          title: const Text('外观与主题'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ColorDot(color: themeColor, size: 12),
                              Gaps.h8,
                              Text(
                                themeModeLabel(themeMode),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              Gaps.h4,
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => context.push(Routes.appearance),
                        ),
                      ],
                    ),
                  ),

                  // 账号与安全
                  FadeSlideIn(
                    index: 5,
                    child: SettingsGroup(
                      title: '账号与安全',
                      children: [
                        ListTile(
                          leading: const Icon(Icons.person_outline_rounded),
                          title: const Text('个人资料'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(Routes.profile),
                        ),
                        ListTile(
                          leading: const Icon(Icons.devices_outlined),
                          title: const Text('登录设备'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(Routes.sessions),
                        ),
                        ListTile(
                          leading: const Icon(Icons.dns_outlined),
                          title: const Text('服务器地址'),
                          subtitle: Text(
                            hostOf(session.baseUrl) ?? session.baseUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(Routes.server),
                        ),
                        ListTile(
                          leading: const Icon(Icons.tune_rounded),
                          title: const Text('高级设置'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(Routes.settingKeys),
                        ),
                      ],
                    ),
                  ),

                  // 关于
                  FadeSlideIn(
                    index: 6,
                    child: SettingsGroup(
                      title: '关于',
                      children: [
                        ListTile(
                          leading: const Icon(Icons.info_outline_rounded),
                          title: const Text('关于 notPad'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '1.0.0',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              Gaps.h4,
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          onTap: () => context.push(Routes.about),
                        ),
                      ],
                    ),
                  ),

                  Gaps.v24,
                  // 退出登录
                  OutlinedButton.icon(
                    onPressed: _loggingOut ? null : _logout,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: scheme.error,
                      side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
                    ),
                    icon: _loggingOut
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.error,
                            ),
                          )
                        : const Icon(Icons.logout_rounded),
                    label: Text(_loggingOut ? '正在退出…' : '退出登录'),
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

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.user, required this.onTap});

  final UserProfile? user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = user?.name.isNotEmpty == true ? user!.name : (user?.id ?? '未命名用户');
    final metaLine = [
      if (user != null && user!.id.isNotEmpty) '@${user!.id}',
      if (user != null && user!.email.isNotEmpty) user!.email,
    ].join(' · ');

    return PressableScale(
      child: Card(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Row(
              children: [
                UserAvatar(
                  url: user?.avatar,
                  name: name,
                  radius: 30,
                ),
                Gaps.h16,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (metaLine.isNotEmpty) ...[
                        Gaps.v4,
                        Text(
                          metaLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Gaps.h8,
                Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentSpaceCard extends StatelessWidget {
  const _CurrentSpaceCard({
    required this.spaceName,
    required this.subtitle,
    required this.personal,
    required this.onSwitch,
    this.avatarUrl,
    this.userName,
    this.groupColor,
  });

  final String spaceName;
  final String subtitle;
  final bool personal;
  final String? avatarUrl;
  final String? userName;
  final Color? groupColor;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      color: scheme.secondaryContainer.withValues(alpha: 0.65),
      child: InkWell(
        onTap: onSwitch,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.lg,
            vertical: Gaps.md,
          ),
          child: Row(
            children: [
              if (personal)
                UserAvatar(url: avatarUrl, name: userName, radius: 20)
              else
                GroupAvatar(name: spaceName, color: groupColor, radius: 20),
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      spaceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              Gaps.h8,
              FilledButton.tonalIcon(
                onPressed: onSwitch,
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.surface,
                  foregroundColor: scheme.onSurface,
                  padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('切换'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UsageOverviewCard extends StatelessWidget {
  const _UsageOverviewCard({
    required this.statsAsync,
    required this.spaceName,
    required this.onTap,
    required this.onRetry,
  });

  final AsyncValue<UsageStats> statsAsync;
  final String spaceName;
  final VoidCallback onTap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.bar_chart_rounded, size: 18, color: scheme.primary),
                  Gaps.h8,
                  Expanded(
                    child: Text(
                      '用量概览',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '详情',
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
              if (statsAsync.hasValue)
                _UsageStatsContent(stats: statsAsync.requireValue)
              else if (statsAsync.hasError)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '用量加载失败',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ),
                    TextButton(onPressed: onRetry, child: const Text('重试')),
                  ],
                )
              else
                const _UsageSkeleton(),
            ],
          ),
        ),
      ),
    );
  }
}

class _UsageStatsContent extends StatelessWidget {
  const _UsageStatsContent({required this.stats});

  final UsageStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final imageColor = typeColor(scheme, 'image');
    final fileColor = typeColor(scheme, 'file');
    final totalBytes = stats.imagesSize + stats.filesSize;
    final imageRatio = totalBytes > 0 ? stats.imagesSize / totalBytes : 0.0;
    final fileRatio = totalBytes > 0 ? stats.filesSize / totalBytes : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 四宫格
        Row(
          children: [
            Expanded(
              child: _MiniStatCell(
                label: '笔记',
                value: stats.notesCount,
                color: typeColor(scheme, 'note'),
                icon: typeIcon('note'),
              ),
            ),
            Gaps.h8,
            Expanded(
              child: _MiniStatCell(
                label: '书签',
                value: stats.bookmarksCount,
                color: typeColor(scheme, 'bookmark'),
                icon: typeIcon('bookmark'),
              ),
            ),
          ],
        ),
        Gaps.v8,
        Row(
          children: [
            Expanded(
              child: _MiniStatCell(
                label: '图片',
                value: stats.imagesCount,
                color: imageColor,
                icon: typeIcon('image'),
              ),
            ),
            Gaps.h8,
            Expanded(
              child: _MiniStatCell(
                label: '文件',
                value: stats.filesCount,
                color: fileColor,
                icon: typeIcon('file'),
              ),
            ),
          ],
        ),
        Gaps.v16,
        // 存储占用条
        Row(
          children: [
            Text(
              '存储占用',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              formatBytes(totalBytes),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Gaps.v8,
        ClipRRect(
          borderRadius: Radii.smAll,
          child: Container(
            height: 8,
            color: scheme.surfaceContainerHighest,
            child: totalBytes == 0
                ? null
                : Row(
                    children: [
                      if (stats.imagesSize > 0)
                        Expanded(
                          flex: (imageRatio * 1000).round().clamp(1, 1000),
                          child: Container(color: imageColor),
                        ),
                      if (stats.imagesSize > 0 && stats.filesSize > 0)
                        Container(width: 2, color: scheme.surfaceContainerLow),
                      if (stats.filesSize > 0)
                        Expanded(
                          flex: (fileRatio * 1000).round().clamp(1, 1000),
                          child: Container(color: fileColor),
                        ),
                    ],
                  ),
          ),
        ),
        Gaps.v8,
        Row(
          children: [
            ColorDot(color: imageColor, size: 8),
            Gaps.h4,
            Text(
              '图片 ${formatBytes(stats.imagesSize)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Gaps.h16,
            ColorDot(color: fileColor, size: 8),
            Gaps.h4,
            Text(
              '文件 ${formatBytes(stats.filesSize)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniStatCell extends StatelessWidget {
  const _MiniStatCell({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: Radii.mdAll,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          Gaps.h8,
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            '$value',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageSkeleton extends StatelessWidget {
  const _UsageSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Column(
        children: [
          Row(
            children: const [
              Expanded(child: SkeletonBox(height: 40, radius: Radii.md)),
              Gaps.h8,
              Expanded(child: SkeletonBox(height: 40, radius: Radii.md)),
            ],
          ),
          Gaps.v8,
          Row(
            children: const [
              Expanded(child: SkeletonBox(height: 40, radius: Radii.md)),
              Gaps.h8,
              Expanded(child: SkeletonBox(height: 40, radius: Radii.md)),
            ],
          ),
          Gaps.v16,
          const SkeletonBox(height: 8),
        ],
      ),
    );
  }
}
