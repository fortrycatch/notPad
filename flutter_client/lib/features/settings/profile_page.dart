import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../core/media.dart';
import '../../core/trpc.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_widgets.dart';
import 'settings_common.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool _saving = false;
  bool _uploadingAvatar = false;
  double _uploadProgress = 0;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).user;
    _name.text = user?.name ?? '';
    _email.text = user?.email ?? '';
    _newPassword.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  bool get _changingPassword =>
      _newPassword.text.isNotEmpty ||
      _confirmPassword.text.isNotEmpty ||
      _currentPassword.text.isNotEmpty;

  Future<void> _pickAvatar() async {
    if (_uploadingAvatar) return;
    await showActions(
      context,
      [
        SheetAction(
          icon: Icons.photo_library_outlined,
          label: '从相册选择',
          onTap: () => _uploadAvatar(ImageSource.gallery),
        ),
        SheetAction(
          icon: Icons.photo_camera_outlined,
          label: '拍摄照片',
          onTap: () => _uploadAvatar(ImageSource.camera),
        ),
      ],
      title: '更换头像',
    );
  }

  Future<void> _uploadAvatar(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;

      setState(() {
        _uploadingAvatar = true;
        _uploadProgress = 0;
      });

      final bytes = await picked.readAsBytes();
      final filename = picked.name.isNotEmpty ? picked.name : 'avatar.jpg';
      final mime = guessMime(filename, fallback: 'image/jpeg');
      final session = ref.read(sessionProvider);

      // 始终上传到个人图床，避免群组只读或污染群组资料库。
      final personalApi = Api(
        TrpcClient(
          getBaseUrl: () => session.baseUrl,
          getToken: () => session.token,
          getGroupId: () => null,
        ),
      );

      final slot = await personalApi.imageBed.getUploadUrl(
        filename: filename,
        type: mime,
      );
      await personalApi.uploadBytes(
        url: slot.url,
        bytes: bytes,
        contentType: mime,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );
      await personalApi.imageBed.addImage(
        name: filename,
        filename: slot.filename,
        remark: '头像',
      );
      await personalApi.auth.updateMeta({
        'avatar': resolveMediaUrl(slot.filename),
      });
      await ref.read(sessionProvider.notifier).refreshProfile();
      if (session.groupId == null) {
        bumpRevision(ref, const [ContentKind.images]);
      }
      Haptics.success();
      if (mounted) showMessage(context, '头像已更新');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _uploadingAvatar = false;
          _uploadProgress = 0;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _uploadingAvatar) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() => _saving = true);
    try {
      final api = ref.read(apiProvider);
      await updateProfileWithPassword(
        api,
        name: _name.text.trim(),
        email: _email.text.trim(),
        password: _changingPassword ? _newPassword.text : null,
        currentPassword: _changingPassword ? _currentPassword.text : null,
      );
      await ref.read(sessionProvider.notifier).refreshProfile();
      Haptics.success();
      if (mounted) {
        showMessage(
          context,
          _changingPassword ? '资料与密码已更新' : '个人资料已保存',
        );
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
    final user = ref.watch(sessionProvider).user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('个人资料'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: Gaps.sm),
            child: FilledButton.tonal(
              onPressed: _saving || _uploadingAvatar ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, Gaps.xxl),
            children: [
              // 头像区域
              Center(
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _uploadingAvatar ? null : _pickAvatar,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          UserAvatar(
                            url: user?.avatar,
                            name: user?.name,
                            radius: 44,
                          ),
                          if (_uploadingAvatar)
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                color: scheme.scrim.withValues(alpha: 0.48),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: CircularProgressIndicator(
                                  value: _uploadProgress > 0 && _uploadProgress < 1
                                      ? _uploadProgress
                                      : null,
                                  strokeWidth: 3,
                                  color: scheme.onPrimary,
                                ),
                              ),
                            ),
                          if (!_uploadingAvatar)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: scheme.surface,
                                    width: 2.5,
                                  ),
                                ),
                                child: Icon(
                                  Icons.camera_alt_rounded,
                                  size: 16,
                                  color: scheme.onPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Gaps.v8,
                    TextButton(
                      onPressed: _uploadingAvatar ? null : _pickAvatar,
                      child: Text(_uploadingAvatar ? '头像上传中…' : '更换头像'),
                    ),
                  ],
                ),
              ),
              Gaps.v12,
              // 基本信息
              SectionHeader(
                title: '基本信息',
                padding: const EdgeInsets.fromLTRB(Gaps.xs, 0, Gaps.xs, Gaps.sm),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Gaps.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (user != null) ...[
                        InkWell(
                          borderRadius: Radii.smAll,
                          onTap: () {
                            Haptics.tap();
                            Clipboard.setData(ClipboardData(text: user.id));
                            showMessage(context, '已复制用户 ID');
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.badge_outlined,
                                  size: 20,
                                  color: scheme.onSurfaceVariant,
                                ),
                                Gaps.h12,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '用户 ID',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      Text(user.id, style: theme.textTheme.bodyLarge),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.copy_rounded,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: Gaps.xl),
                      ],
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 255,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '昵称',
                          counterText: '',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty) ? '请输入昵称' : null,
                      ),
                      Gaps.v16,
                      TextFormField(
                        controller: _email,
                        enabled: !_saving,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '邮箱',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return '请输入邮箱';
                          if (!isValidEmail(text)) return '邮箱格式不正确';
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Gaps.v16,
              // 修改密码
              SectionHeader(
                title: '修改密码',
                padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.sm, Gaps.xs, Gaps.sm),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Gaps.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '留空则保持原密码；修改后其他设备将自动下线。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Gaps.v12,
                      TextFormField(
                        controller: _currentPassword,
                        enabled: !_saving,
                        obscureText: _obscureCurrent,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: '当前密码',
                          prefixIcon: const Icon(Icons.key_outlined),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureCurrent = !_obscureCurrent),
                            icon: Icon(
                              _obscureCurrent
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (_changingPassword && (value == null || value.isEmpty)) {
                            return '修改密码需填写当前密码';
                          }
                          return null;
                        },
                      ),
                      Gaps.v12,
                      TextFormField(
                        controller: _newPassword,
                        enabled: !_saving,
                        obscureText: _obscureNew,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: '新密码',
                          hintText: '至少 6 位字符',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscureNew = !_obscureNew),
                            icon: Icon(
                              _obscureNew
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (!_changingPassword) return null;
                          if (value == null || value.isEmpty) return '请输入新密码';
                          if (value.length < 6) return '新密码长度至少 6 位';
                          return null;
                        },
                      ),
                      PasswordStrengthBar(password: _newPassword.text),
                      Gaps.v12,
                      TextFormField(
                        controller: _confirmPassword,
                        enabled: !_saving,
                        obscureText: _obscureConfirm,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _save(),
                        decoration: InputDecoration(
                          labelText: '确认新密码',
                          prefixIcon: const Icon(Icons.lock_reset_rounded),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureConfirm = !_obscureConfirm),
                            icon: Icon(
                              _obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (!_changingPassword) return null;
                          if (value != _newPassword.text) return '两次输入的新密码不一致';
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Gaps.v24,
              FilledButton(
                onPressed: _saving || _uploadingAvatar ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: _saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Text('保存更改'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
