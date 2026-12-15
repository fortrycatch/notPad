import 'package:flutter/material.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../core/json.dart';
import '../../models/models.dart';
import '../../widgets/widgets.dart';

/// 设置分组：可选标题 + 圆角卡片包裹的一组 ListTile（自动加分隔线）。
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children, this.dividerIndent = 56});

  final String? title;
  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          SectionHeader(
            title: title!,
            padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.lg, Gaps.xs, Gaps.sm),
          ),
        Card(
          child: ListTileTheme.merge(
            shape: const RoundedRectangleBorder(),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i < children.length - 1) Divider(height: 1, indent: dividerIndent),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 说明横幅（secondaryContainer）。
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.icon, required this.text, this.tone = EmptyTone.normal});

  final IconData icon;
  final String text;
  final EmptyTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = tone == EmptyTone.error;
    final bg = error ? scheme.errorContainer : scheme.secondaryContainer;
    final fg = error ? scheme.onErrorContainer : scheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
      decoration: BoxDecoration(color: bg, borderRadius: Radii.mdAll),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          Gaps.h12,
          Expanded(
            child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

/// 修改资料（含当前密码）。共享的 `AuthApi.updateProfile` 缺少 `currentPassword` 参数，
/// 后端修改密码时要求提供，这里直接调用底层客户端。
Future<void> updateProfileWithPassword(
  Api api, {
  required String name,
  required String email,
  String? password,
  String? currentPassword,
}) {
  return api.client.mutate<void>(
    'auth.updateProfile',
    input: {
      'name': name,
      'email': email,
      if (password != null && password.isNotEmpty) 'password': password,
      if (currentPassword != null && currentPassword.isNotEmpty) 'currentPassword': currentPassword,
    },
    parse: (_) {},
  );
}

/// 登录设备（带「是否当前设备」标记，共享模型 `AuthToken` 未解析 `is_current`）。
class DeviceSession {
  const DeviceSession({required this.token, required this.isCurrent});

  final AuthToken token;
  final bool isCurrent;

  factory DeviceSession.fromJson(Object? json) {
    return DeviceSession(
      token: AuthToken.fromJson(json),
      isCurrent: asBool(asMap(json)['is_current']),
    );
  }
}

Future<List<DeviceSession>> fetchDeviceSessions(Api api) {
  return api.client.query(
    'auth.getTokens',
    parse: (json) => asList(json, DeviceSession.fromJson),
  );
}

/// 校验邮箱格式。
bool isValidEmail(String value) {
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());
}
