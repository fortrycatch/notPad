import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'settings_common.dart';

final _deviceSessionsProvider = FutureProvider.autoDispose<List<DeviceSession>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.token));
  final list = await fetchDeviceSessions(ref.read(apiProvider));
  // 当前设备排在最前，其余按最近使用时间降序。
  final sorted = [...list]..sort((a, b) {
      if (a.isCurrent != b.isCurrent) return a.isCurrent ? -1 : 1;
      final ta = a.token.usedAt ?? a.token.createdAt;
      final tb = b.token.usedAt ?? b.token.createdAt;
      return tb.compareTo(ta);
    });
  return sorted;
});

class SessionsPage extends ConsumerWidget {
  const SessionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_deviceSessionsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('登录设备')),
      body: AsyncBody(
        value: async,
        onRetry: () => ref.invalidate(_deviceSessionsProvider),
        builder: (sessions) {
          if (sessions.isEmpty) {
            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(_deviceSessionsProvider),
              child: const ScrollableEmpty(
                child: EmptyView(
                  icon: Icons.devices_outlined,
                  title: '暂无登录设备',
                  message: '已登录当前账号的设备会显示在这里',
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_deviceSessionsProvider);
              await ref.read(_deviceSessionsProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
              children: [
                const InfoBanner(
                  icon: Icons.verified_user_outlined,
                  text: '点击设备可设置备注名称，或立即注销陌生设备的登录状态。',
                ),
                Gaps.v16,
                for (var i = 0; i < sessions.length; i++) ...[
                  FadeSlideIn(
                    index: i,
                    child: _SessionCard(
                      session: sessions[i],
                      onTap: () => _showDeviceActions(context, ref, sessions[i]),
                    ),
                  ),
                  if (i < sessions.length - 1) Gaps.v12,
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showDeviceActions(
    BuildContext context,
    WidgetRef ref,
    DeviceSession session,
  ) {
    final parsed = _parseUserAgent(session.token.userAgent);
    final title = session.token.alias?.isNotEmpty == true
        ? session.token.alias!
        : parsed.label;
    return showActions(
      context,
      [
        SheetAction(
          icon: Icons.edit_outlined,
          label: '设置设备别名',
          subtitle: '留空将恢复默认识别名称',
          onTap: () => _rename(context, ref, session),
        ),
        if (!session.isCurrent)
          SheetAction(
            icon: Icons.logout_rounded,
            label: '注销该设备',
            subtitle: '立即下线并要求重新登录',
            destructive: true,
            onTap: () => _revoke(context, ref, session, title),
          ),
      ],
      title: title,
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    DeviceSession session,
  ) async {
    final alias = await promptText(
      context,
      title: '设置设备别名',
      hint: '例如：常用手机、公司电脑',
      initial: session.token.alias ?? '',
      maxLength: 128,
      allowEmpty: true,
      confirmLabel: '保存',
    );
    if (alias == null || !context.mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).auth.setTokenAlias(
              session.token.token,
              alias.trim(),
            );
        ref.invalidate(_deviceSessionsProvider);
        Haptics.success();
      },
      success: alias.trim().isEmpty ? '已清除设备别名' : '设备别名已更新',
    );
  }

  Future<void> _revoke(
    BuildContext context,
    WidgetRef ref,
    DeviceSession session,
    String title,
  ) async {
    final ok = await confirm(
      context,
      title: '注销登录设备',
      message: '确定注销「$title」？该设备将立即下线并需要重新登录。',
      confirmLabel: '注销',
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (!ok || !context.mounted) return;
    await runGuarded(
      context,
      () async {
        await ref.read(apiProvider).auth.revokeToken(session.token.token);
        ref.invalidate(_deviceSessionsProvider);
        Haptics.success();
      },
      success: '已注销该设备',
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session, required this.onTap});

  final DeviceSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final parsed = _parseUserAgent(session.token.userAgent);
    final hasAlias = session.token.alias != null && session.token.alias!.trim().isNotEmpty;
    final title = hasAlias ? session.token.alias!.trim() : parsed.label;
    final lastUsed = session.token.usedAt ?? session.token.createdAt;

    return Card(
      shape: session.isCurrent
          ? RoundedRectangleBorder(
              borderRadius: Radii.lgAll,
              side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: session.isCurrent
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  borderRadius: Radii.mdAll,
                ),
                child: Icon(
                  parsed.icon,
                  color: session.isCurrent
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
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
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (session.isCurrent) ...[
                          Gaps.h8,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Gaps.sm,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: Radii.smAll,
                            ),
                            child: Text(
                              '当前设备',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (hasAlias) ...[
                      Gaps.v4,
                      Text(
                        parsed.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    Gaps.v4,
                    Text(
                      '最近活跃：${formatRelativeTime(lastUsed)} · 登录于 ${formatDateTime(session.token.createdAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Gaps.h4,
              Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

({IconData icon, String label}) _parseUserAgent(String? raw) {
  final ua = (raw ?? '').trim();
  if (ua.isEmpty) {
    return (icon: Icons.devices_other_rounded, label: '未知设备');
  }
  final lower = ua.toLowerCase();

  // Dart / Flutter 客户端
  if (lower.contains('dart/')) {
    if (lower.contains('android')) {
      return (icon: Icons.smartphone_rounded, label: 'notPad · Android 客户端');
    }
    if (lower.contains('ios') || lower.contains('iphone')) {
      return (icon: Icons.smartphone_rounded, label: 'notPad · iOS 客户端');
    }
    return (icon: Icons.smartphone_rounded, label: 'notPad 移动客户端');
  }

  // 识别操作系统与设备形态
  IconData icon = Icons.language_rounded;
  String? os;
  if (lower.contains('ipad')) {
    icon = Icons.tablet_mac_rounded;
    os = 'iPad';
  } else if (lower.contains('iphone')) {
    icon = Icons.smartphone_rounded;
    os = 'iPhone';
  } else if (lower.contains('android')) {
    icon = lower.contains('mobile')
        ? Icons.smartphone_rounded
        : Icons.tablet_android_rounded;
    os = 'Android';
  } else if (lower.contains('windows')) {
    icon = Icons.computer_rounded;
    os = 'Windows';
  } else if (lower.contains('mac os') || lower.contains('macintosh')) {
    icon = Icons.laptop_mac_rounded;
    os = 'macOS';
  } else if (lower.contains('linux') || lower.contains('x11')) {
    icon = Icons.computer_rounded;
    os = 'Linux';
  }

  // 识别浏览器
  String? browser;
  if (lower.contains('edg/') || lower.contains('edge/')) {
    browser = 'Edge';
  } else if (lower.contains('opr/') || lower.contains('opera')) {
    browser = 'Opera';
  } else if (lower.contains('firefox/')) {
    browser = 'Firefox';
  } else if (lower.contains('chrome/') || lower.contains('crios/')) {
    browser = 'Chrome';
  } else if (lower.contains('safari/')) {
    browser = 'Safari';
  } else if (lower.contains('micromessenger')) {
    browser = '微信浏览器';
  }

  if (os != null && browser != null) {
    return (icon: icon, label: '$os · $browser');
  }
  if (os != null) return (icon: icon, label: os);
  if (browser != null) return (icon: Icons.language_rounded, label: '$browser 浏览器');

  final snippet = ua.length > 36 ? '${ua.substring(0, 36)}…' : ua;
  return (icon: Icons.devices_other_rounded, label: snippet);
}
