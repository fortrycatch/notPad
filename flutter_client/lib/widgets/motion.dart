import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/design.dart';

/// 列表条目入场动画：淡入 + 轻微上移，按 [index] 错开。
///
/// 仅前 [maxStaggered] 个条目做错峰，之后的条目（滚动加载出来的）立即显示，
/// 避免长列表滚动时到处在动。
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.maxStaggered = 10,
    this.offset = 24,
  });

  final Widget child;
  final int index;
  final int maxStaggered;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.medium4,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Motion.emphasizedDecelerate,
  );

  @override
  void initState() {
    super.initState();
    if (widget.index >= widget.maxStaggered) {
      _controller.value = 1;
    } else {
      Future.delayed(Duration(milliseconds: 35 * widget.index), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, widget.offset * (1 - t)), child: child),
        );
      },
    );
  }
}

/// 根据滚动方向自动展开 / 收起的 Extended FAB（Material 3 推荐行为）。
///
/// 用法：把页面的滚动区域包在 [ScrollFabController.listen] 里，
/// 或直接用 [ScrollAwareFab] + [NotificationListener]。
class ScrollAwareFab extends StatefulWidget {
  const ScrollAwareFab({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.extended,
    this.heroTag,
    this.tooltip,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;
  final bool extended;
  final Object? heroTag;
  final String? tooltip;

  @override
  State<ScrollAwareFab> createState() => _ScrollAwareFabState();
}

class _ScrollAwareFabState extends State<ScrollAwareFab> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fab = Material(
      color: scheme.primaryContainer,
      elevation: 3,
      shadowColor: scheme.shadow,
      shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56, minWidth: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: IconThemeData(color: scheme.onPrimaryContainer, size: 24),
                  child: widget.icon,
                ),
                AnimatedSize(
                  duration: Motion.medium2,
                  curve: Motion.emphasized,
                  alignment: Alignment.centerLeft,
                  child: AnimatedOpacity(
                    duration: Motion.short4,
                    opacity: widget.extended ? 1 : 0,
                    child: widget.extended
                        ? Padding(
                            padding: const EdgeInsets.only(left: 12, right: 4),
                            child: Text(
                              widget.label,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          )
                        : const SizedBox(height: 24),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final wrapped = Tooltip(message: widget.tooltip ?? widget.label, child: fab);
    if (widget.heroTag == null) return wrapped;
    return Hero(tag: widget.heroTag!, child: wrapped);
  }
}

/// 监听滚动方向，向下滚动时返回 false（收起 FAB），向上 / 到顶时返回 true。
class ScrollDirectionListener extends StatefulWidget {
  const ScrollDirectionListener({super.key, required this.builder});

  final Widget Function(BuildContext context, bool extended, Widget Function(Widget child) wrap) builder;

  @override
  State<ScrollDirectionListener> createState() => _ScrollDirectionListenerState();
}

class _ScrollDirectionListenerState extends State<ScrollDirectionListener> {
  bool _extended = true;

  bool _onNotification(UserScrollNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    var next = _extended;
    if (notification.direction == ScrollDirection.reverse) {
      next = false;
    } else if (notification.direction == ScrollDirection.forward || metrics.pixels <= 0) {
      next = true;
    }
    if (next != _extended) setState(() => _extended = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      _extended,
      (child) => NotificationListener<UserScrollNotification>(
        onNotification: _onNotification,
        child: child,
      ),
    );
  }
}

/// 按压时轻微缩小的容器（卡片的触感反馈）。
class PressableScale extends StatefulWidget {
  const PressableScale({super.key, required this.child, this.scale = 0.97});

  final Widget child;
  final double scale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: Motion.short3,
        curve: Motion.standard,
        child: widget.child,
      ),
    );
  }
}

/// 在两个子组件之间做 Material 「淡入淡出 + 缩放」切换。
class FadeScaleSwitcher extends StatelessWidget {
  const FadeScaleSwitcher({super.key, required this.child, this.duration = Motion.medium1});

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Motion.emphasizedDecelerate,
      switchOutCurve: Motion.emphasizedAccelerate,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.85, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
