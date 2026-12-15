import 'package:flutter/material.dart';

import '../../core/design.dart';

/// 品牌图标徽章（启动页 / 登录页 / 关于页复用）。
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = size * 0.28;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer,
            Color.lerp(scheme.primaryContainer, scheme.tertiaryContainer, 0.45)!,
          ],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.18),
        ),
      ),
      child: Icon(
        Icons.edit_note_rounded,
        size: size * 0.54,
        color: scheme.onPrimaryContainer,
      ),
    );
  }
}

/// 密码强度计算结果。
enum PasswordStrength {
  empty(0, '', 0),
  weak(1, '偏弱', 0.33),
  medium(2, '适中', 0.66),
  strong(3, '较强', 1.0);

  const PasswordStrength(this.level, this.label, this.progress);

  final int level;
  final String label;
  final double progress;
}

PasswordStrength evaluatePasswordStrength(String password) {
  if (password.isEmpty) return PasswordStrength.empty;
  if (password.length < 6) return PasswordStrength.weak;
  var score = 0;
  if (password.length >= 8) score++;
  if (password.length >= 12) score++;
  if (RegExp(r'[a-z]').hasMatch(password) && RegExp(r'[A-Z]').hasMatch(password)) {
    score++;
  }
  if (RegExp(r'\d').hasMatch(password)) score++;
  if (RegExp(r'[^a-zA-Z0-9]').hasMatch(password)) score++;
  if (score >= 3) return PasswordStrength.strong;
  if (score >= 1) return PasswordStrength.medium;
  return PasswordStrength.weak;
}

/// 密码强度条：根据输入实时反馈弱/中/强。
class PasswordStrengthBar extends StatelessWidget {
  const PasswordStrengthBar({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final strength = evaluatePasswordStrength(password);
    if (strength == PasswordStrength.empty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Color color = switch (strength) {
      PasswordStrength.weak => scheme.error,
      PasswordStrength.medium => scheme.tertiary,
      PasswordStrength.strong => scheme.primary,
      PasswordStrength.empty => scheme.outlineVariant,
    };

    return Padding(
      padding: const EdgeInsets.only(top: Gaps.sm),
      child: Row(
        children: [
          for (var i = 1; i <= 3; i++) ...[
            Expanded(
              child: AnimatedContainer(
                duration: Motion.medium1,
                curve: Motion.standard,
                height: 4,
                decoration: BoxDecoration(
                  color: i <= strength.level ? color : scheme.surfaceContainerHighest,
                  borderRadius: Radii.smAll,
                ),
              ),
            ),
            if (i < 3) Gaps.h4,
          ],
          Gaps.h8,
          Text(
            '强度：${strength.label}',
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

/// 认证页内联错误提示条。
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, required this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AnimatedSize(
      duration: Motion.medium1,
      curve: Motion.emphasized,
      child: message == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: Gaps.lg),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gaps.lg,
                  vertical: Gaps.md,
                ),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: Radii.mdAll,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 20,
                      color: scheme.onErrorContainer,
                    ),
                    Gaps.h12,
                    Expanded(
                      child: Text(
                        message!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
