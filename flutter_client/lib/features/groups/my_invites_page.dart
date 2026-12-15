import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'group_common.dart';

class MyInvitesPage extends ConsumerStatefulWidget {
  const MyInvitesPage({super.key, this.code});

  final String? code;

  @override
  ConsumerState<MyInvitesPage> createState() => _MyInvitesPageState();
}

class _MyInvitesPageState extends ConsumerState<MyInvitesPage> {
  final _codeController = TextEditingController();
  bool _querying = false;
  bool _joiningCode = false;
  String? _acceptingInviteId;
  InviteInfo? _preview;
  String? _previewCode;
  String? _lookupError;

  @override
  void initState() {
    super.initState();
    final initial = widget.code?.trim() ?? '';
    if (initial.isNotEmpty) {
      final extracted = extractInviteCode(initial);
      _codeController.text = extracted;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _lookupInvite();
      });
    }
    _codeController.addListener(_onCodeChanged);
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _onCodeChanged() {
    final current = extractInviteCode(_codeController.text);
    if (current != _previewCode && (_preview != null || _lookupError != null)) {
      setState(() {
        _preview = null;
        _previewCode = null;
        _lookupError = null;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (mounted) showMessage(context, '剪贴板为空');
      return;
    }
    final code = extractInviteCode(raw);
    _codeController.text = code;
    _codeController.selection = TextSelection.collapsed(offset: code.length);
    Haptics.tap();
    await _lookupInvite();
  }

  Future<void> _lookupInvite() async {
    final code = extractInviteCode(_codeController.text);
    if (code.isEmpty || _querying) return;
    if (code != _codeController.text.trim()) {
      _codeController.text = code;
      _codeController.selection = TextSelection.collapsed(offset: code.length);
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _querying = true;
      _lookupError = null;
      _preview = null;
      _previewCode = null;
    });
    try {
      final info = await ref.read(apiProvider).group.getInviteInfo(code);
      if (!mounted) return;
      setState(() {
        _preview = info;
        _previewCode = code;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _lookupError = friendlyError(error));
      }
    } finally {
      if (mounted) setState(() => _querying = false);
    }
  }

  Future<void> _joinByPreview() async {
    final info = _preview;
    final code = _previewCode;
    if (info == null || code == null || _joiningCode) return;
    setState(() => _joiningCode = true);
    try {
      final group = await ref.read(apiProvider).group.acceptInvite(inviteCode: code);
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (!mounted) return;
      _codeController.clear();
      setState(() {
        _preview = null;
        _previewCode = null;
        _lookupError = null;
      });
      _showJoinedSnackBar(group, info.role);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _joiningCode = false);
    }
  }

  Future<void> _acceptDirectInvite(GroupInvite invite) async {
    if (_acceptingInviteId != null) return;
    setState(() => _acceptingInviteId = invite.id);
    try {
      final group = await ref.read(apiProvider).group.acceptInvite(inviteId: invite.id);
      bumpRevision(ref, const [ContentKind.groups]);
      Haptics.success();
      if (!mounted) return;
      _showJoinedSnackBar(group, invite.role);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _acceptingInviteId = null);
    }
  }

  void _showJoinedSnackBar(Group group, String role) {
    final notifier = ref.read(sessionProvider.notifier);
    showMessage(
      context,
      '已加入「${group.name}」',
      action: SnackBarAction(
        label: '切换',
        onPressed: () {
          Haptics.tap();
          notifier.setGroup(groupId: group.id, role: role);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(myInvitesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('群组邀请')),
      body: RefreshIndicator(
        onRefresh: () async {
          bumpRevision(ref, const [ContentKind.groups]);
          await ref.read(myInvitesProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
          children: [
            // 顶部：输入邀请码卡片
            FadeSlideIn(
              index: 0,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Gaps.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.link_rounded, size: 20, color: scheme.primary),
                          Gaps.h8,
                          Expanded(
                            child: Text(
                              '通过邀请码或链接加入',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _querying || _joiningCode ? null : _pasteFromClipboard,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.content_paste_rounded, size: 16),
                            label: const Text('粘贴'),
                          ),
                        ],
                      ),
                      Gaps.v8,
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeController,
                              enabled: !_querying && !_joiningCode,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _lookupInvite(),
                              decoration: InputDecoration(
                                hintText: '粘贴邀请链接或邀请码',
                                suffixIcon: _codeController.text.isEmpty
                                    ? null
                                    : IconButton(
                                        onPressed: _querying || _joiningCode
                                            ? null
                                            : _codeController.clear,
                                        icon: const Icon(Icons.close_rounded, size: 18),
                                      ),
                              ),
                            ),
                          ),
                          Gaps.h8,
                          Padding(
                            padding: const EdgeInsets.only(top: Gaps.xs),
                            child: FilledButton.tonal(
                              onPressed:
                                  _codeController.text.trim().isEmpty || _querying || _joiningCode
                                      ? null
                                      : _lookupInvite,
                              child: _querying
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Text('查询'),
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: Motion.medium1,
                        curve: Motion.emphasized,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_lookupError != null) ...[
                              Gaps.v12,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Gaps.md,
                                  vertical: Gaps.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer,
                                  borderRadius: Radii.mdAll,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      size: 18,
                                      color: scheme.onErrorContainer,
                                    ),
                                    Gaps.h8,
                                    Expanded(
                                      child: Text(
                                        _lookupError!,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: scheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (_preview != null) ...[
                              Gaps.v12,
                              Container(
                                padding: const EdgeInsets.all(Gaps.md),
                                decoration: BoxDecoration(
                                  color: scheme.secondaryContainer.withValues(alpha: 0.6),
                                  borderRadius: Radii.mdAll,
                                ),
                                child: Row(
                                  children: [
                                    GroupAvatar(
                                      name: _preview!.groupName,
                                      color: scheme.primary,
                                      radius: 22,
                                    ),
                                    Gaps.h12,
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _preview!.groupName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall?.copyWith(
                                              fontWeight: FontWeight.w600,
                                              color: scheme.onSecondaryContainer,
                                            ),
                                          ),
                                          Gaps.v4,
                                          Row(
                                            children: [
                                              Text(
                                                '加入角色：',
                                                style: theme.textTheme.bodySmall?.copyWith(
                                                  color: scheme.onSecondaryContainer
                                                      .withValues(alpha: 0.8),
                                                ),
                                              ),
                                              RoleBadge(
                                                role: _preview!.role,
                                                compact: true,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    Gaps.h8,
                                    FilledButton(
                                      onPressed: _joiningCode ? null : _joinByPreview,
                                      child: _joiningCode
                                          ? SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: scheme.onPrimary,
                                              ),
                                            )
                                          : const Text('加入'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 待接受邀请列表
            SectionHeader(
              title: '待接受的邀请',
              padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.xl, Gaps.xs, Gaps.sm),
            ),
            async.when(
              loading: () => const _InvitesSkeleton(),
              error: (error, _) => ErrorView(
                error: error,
                compact: true,
                onRetry: () => ref.invalidate(myInvitesProvider),
              ),
              data: (invites) {
                if (invites.isEmpty) {
                  return const Card(
                    child: EmptyView(
                      icon: Icons.mail_outline_rounded,
                      title: '暂无待处理邀请',
                      message: '别人直接邀请你的群组会显示在这里，也可以在上方输入邀请链接加入。',
                      compact: true,
                    ),
                  );
                }
                return Column(
                  children: [
                    for (var i = 0; i < invites.length; i++) ...[
                      FadeSlideIn(
                        index: i + 1,
                        child: _DirectInviteCard(
                          invite: invites[i],
                          busy: _acceptingInviteId == invites[i].id,
                          disabled: _acceptingInviteId != null,
                          onAccept: () => _acceptDirectInvite(invites[i]),
                        ),
                      ),
                      if (i < invites.length - 1) Gaps.v12,
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectInviteCard extends StatelessWidget {
  const _DirectInviteCard({
    required this.invite,
    required this.busy,
    required this.disabled,
    required this.onAccept,
  });

  final GroupInvite invite;
  final bool busy;
  final bool disabled;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = invite.groupName?.isNotEmpty == true ? invite.groupName! : invite.groupId;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: Row(
          children: [
            GroupAvatar(name: name, radius: 22),
            Gaps.h12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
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
                      Flexible(
                        child: Text(
                          formatRelativeTime(invite.createdAt),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Gaps.h12,
            FilledButton.tonal(
              onPressed: disabled ? null : onAccept,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('接受'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InvitesSkeleton extends StatelessWidget {
  const _InvitesSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Column(
        children: const [
          SkeletonBox(height: 76, radius: Radii.lg),
          Gaps.v12,
          SkeletonBox(height: 76, radius: Radii.lg),
        ],
      ),
    );
  }
}
