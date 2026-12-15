import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design.dart';
import '../core/trpc.dart';
import 'feedback.dart';
import 'skeleton.dart';

/// 异步内容容器：加载 → 骨架屏；失败 → 友好错误页；成功 → builder。
///
/// 刷新时（已有数据）不会闪回骨架屏。
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.value,
    required this.builder,
    this.onRetry,
    this.loading,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;

  /// 自定义加载态，默认 [SkeletonList]。
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (value.hasValue) {
      child = KeyedSubtree(key: const ValueKey('data'), child: builder(value.requireValue));
    } else if (value.hasError) {
      child = KeyedSubtree(
        key: const ValueKey('error'),
        child: ErrorView(error: value.error!, onRetry: onRetry),
      );
    } else {
      child = KeyedSubtree(key: const ValueKey('loading'), child: loading ?? const SkeletonList());
    }
    return AnimatedSwitcher(
      duration: Motion.medium1,
      switchInCurve: Motion.emphasizedDecelerate,
      switchOutCurve: Motion.emphasizedAccelerate,
      child: child,
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry, this.compact = false});

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final message = friendlyError(error);
    final offline = message.contains('网络') || message.contains('超时');
    final unauthorized = error is TrpcException && (error as TrpcException).isUnauthorized;
    return EmptyView(
      icon: offline
          ? Icons.cloud_off_rounded
          : unauthorized
              ? Icons.lock_outline_rounded
              : Icons.error_outline_rounded,
      title: offline ? '网络不太顺畅' : '加载失败',
      message: message,
      tone: EmptyTone.error,
      compact: compact,
      action: onRetry == null
          ? null
          : FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
    );
  }
}

enum EmptyTone { normal, error }

/// 空状态：图标 + 标题 + 说明 + 可选操作。
class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.tone = EmptyTone.normal,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final EmptyTone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = tone == EmptyTone.error ? scheme.errorContainer : scheme.secondaryContainer;
    final fg = tone == EmptyTone.error ? scheme.onErrorContainer : scheme.onSecondaryContainer;
    final size = compact ? 56.0 : 88.0;
    return Center(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: Gaps.xl, vertical: compact ? Gaps.lg : Gaps.xxl),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Motion.medium4,
          curve: Motion.emphasizedDecelerate,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, size: size * 0.46, color: fg),
              ),
              SizedBox(height: compact ? Gaps.md : Gaps.xl),
              Text(
                title,
                textAlign: TextAlign.center,
                style: (compact ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
                    ?.copyWith(color: scheme.onSurface),
              ),
              if (message != null && message!.isNotEmpty) ...[
                Gaps.v8,
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
              if (action != null) ...[
                SizedBox(height: compact ? Gaps.md : Gaps.xl),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 可下拉刷新的空状态（放在 RefreshIndicator 内）。
class ScrollableEmpty extends StatelessWidget {
  const ScrollableEmpty({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: child,
        ),
      ),
    );
  }
}

/// 列表底部：加载更多 / 失败重试 / 到底了。
class LoadMoreFooter extends StatelessWidget {
  const LoadMoreFooter({
    super.key,
    required this.loading,
    required this.hasMore,
    this.error,
    this.onRetry,
    this.endText = '没有更多了',
  });

  final bool loading;
  final bool hasMore;
  final Object? error;
  final VoidCallback? onRetry;
  final String endText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget child;
    if (loading) {
      child = const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      );
    } else if (error != null) {
      child = TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('加载失败，点击重试'),
      );
    } else if (!hasMore) {
      child = Text(
        endText,
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
      );
    } else {
      child = const SizedBox(height: 24);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gaps.lg),
      child: Center(child: child),
    );
  }
}
