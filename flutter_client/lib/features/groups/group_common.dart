import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../core/json.dart';
import '../../models/models.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

/// 角色权限等级（数值越小权限越高，与服务端 `roleOrder` 一致）。
int roleRank(String? role) => switch (role) {
      'owner' => 0,
      'admin' => 1,
      'editor' => 2,
      'viewer' => 3,
      _ => 99,
    };

/// 管理员是否可管理目标成员（必须严格高于目标角色）。
bool canManageMember(String? actorRole, String? targetRole) {
  final actor = roleRank(actorRole);
  final target = roleRank(targetRole);
  return actor <= 1 && actor < target;
}

/// 当前角色可分配给其他成员的角色列表（服务端要求严格低于自身）。
List<String> assignableRolesFor(String? actorRole) => switch (actorRole) {
      'owner' => const ['admin', 'editor', 'viewer'],
      'admin' => const ['editor', 'viewer'],
      _ => const [],
    };

String roleDescription(String role) => switch (role) {
      'owner' => '拥有群组全部权限，可解散群组与转让所有权',
      'admin' => '可管理普通成员、邀请链接及群组设置',
      'editor' => '可创建和编辑笔记、待办、资料并在群聊中发言',
      'viewer' => '仅可查看群组内容，不能编辑或发言',
      _ => '',
    };

/// 带头像解析的群组成员模型（服务端 `listMembers` 返回 `user_meta.avatar`，共享模型未解析）。
class GroupMemberDetail {
  const GroupMemberDetail({required this.member, this.avatar = ''});

  final GroupMember member;
  final String avatar;

  String get userId => member.userId;
  String get role => member.role;
  String get displayName =>
      (member.userName != null && member.userName!.trim().isNotEmpty)
          ? member.userName!.trim()
          : member.userId;
  String? get email => member.userEmail;
  DateTime get joinedAt => member.joinedAt;

  factory GroupMemberDetail.fromJson(Object? json) {
    final map = asMap(json);
    final meta = asMeta(map['user_meta']);
    return GroupMemberDetail(
      member: GroupMember.fromJson(json),
      avatar: asString(meta['avatar']),
    );
  }
}

Future<List<GroupMemberDetail>> fetchGroupMembersDetail(Api api, String groupId) {
  return api.client.query(
    'group.listMembers',
    input: groupId,
    parse: (json) => asList(json, GroupMemberDetail.fromJson),
  );
}

final groupMembersDetailProvider =
    FutureProvider.autoDispose.family<List<GroupMemberDetail>, String>((ref, id) {
  ref.watch(sessionProvider.select((s) => s.token));
  watchRevisions(ref, const [ContentKind.groups]);
  return fetchGroupMembersDetail(ref.read(apiProvider), id);
});

/// 群组邀请链接。
String inviteUrlOf(String baseUrl, String code) {
  final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  return '$base/group/join/$code';
}

/// 从完整链接或原始字符串中提取邀请码。
String extractInviteCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final match = RegExp(r'/group/join/([^/?#\s]+)').firstMatch(trimmed);
  if (match != null) {
    return Uri.decodeComponent(match.group(1) ?? '').trim();
  }
  return trimmed;
}

/// 角色胶囊标签。
class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.role, this.compact = false});

  final String? role;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color bg, Color fg) = switch (role) {
      'owner' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'admin' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      'editor' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? Gaps.sm : Gaps.md,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: Radii.smAll,
      ),
      child: Text(
        roleLabel(role),
        style: (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 邀请指定用户加入群组的底部表单（供成员页和邀请管理页共用）。
Future<bool> showInviteUserSheet(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required String? myRole,
}) async {
  final roles = assignableRolesFor(myRole);
  if (roles.isEmpty) return false;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _InviteUserSheet(groupId: groupId, roles: roles),
  );
  return result ?? false;
}

class _InviteUserSheet extends ConsumerStatefulWidget {
  const _InviteUserSheet({required this.groupId, required this.roles});

  final String groupId;
  final List<String> roles;

  @override
  ConsumerState<_InviteUserSheet> createState() => _InviteUserSheetState();
}

class _InviteUserSheetState extends ConsumerState<_InviteUserSheet> {
  final _userId = TextEditingController();
  late String _role = widget.roles.contains('editor') ? 'editor' : widget.roles.first;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _userId.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _userId.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final target = _userId.text.trim();
    if (target.isEmpty || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await ref.read(apiProvider).group.inviteUser(
            groupId: widget.groupId,
            userId: target,
            role: _role,
          );
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (mounted) {
        showMessage(context, '已向 $target 发送邀请');
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _submitting = false);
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
            Text('邀请成员', style: theme.textTheme.titleLarge),
            Gaps.v4,
            Text(
              '输入对方用户 ID，对方同意后即可加入群组',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gaps.v16,
            TextField(
              controller: _userId,
              enabled: !_submitting,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: '对方用户 ID',
                hintText: '输入准确的用户 ID',
                prefixIcon: Icon(Icons.person_search_outlined),
              ),
            ),
            Gaps.v16,
            Text(
              '分配角色',
              style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Gaps.v8,
            RadioGroup<String>(
              groupValue: _role,
              onChanged: (value) {
                if (_submitting || value == null) return;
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
            FilledButton(
              onPressed: _userId.text.trim().isEmpty || _submitting ? null : _submit,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: _submitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Text('发送邀请'),
            ),
          ],
        ),
      ),
    );
  }
}
