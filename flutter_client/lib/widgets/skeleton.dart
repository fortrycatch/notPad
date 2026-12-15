import 'package:flutter/material.dart';

import '../core/design.dart';

/// 骨架屏微光效果。包裹任意由 [SkeletonBox] 组成的布局。
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest;
    final highlight = Color.lerp(base, scheme.surface, 0.6)!;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [base, highlight, base],
              stops: const [0.1, 0.5, 0.9],
              transform: _SlideGradient(t),
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.t);
  final double t;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final dx = bounds.width * (t * 2 - 1);
    return Matrix4.translationValues(dx, 0, 0);
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = Radii.sm,
    this.shape = BoxShape.rectangle,
  });

  final double? width;
  final double height;
  final double radius;
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        shape: shape,
        borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// 列表骨架：模拟「标题 + 两行摘要」的条目。
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.count = 6,
    this.leading = false,
    this.padding = const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
    this.card = true,
  });

  final int count;
  final bool leading;
  final EdgeInsetsGeometry padding;
  final bool card;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView.separated(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: Gaps.sm),
        itemBuilder: (context, index) {
          final row = Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (leading) ...[
                  const SkeletonBox(width: 44, height: 44, radius: Radii.md),
                  Gaps.h16,
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: index.isEven ? 180 : 140, height: 16),
                      Gaps.v12,
                      const SkeletonBox(height: 12),
                      Gaps.v8,
                      SkeletonBox(width: index.isEven ? 220 : 160, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          );
          if (!card) return row;
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              border: Border.all(color: Theme.of(context).colorScheme.surfaceContainerHighest),
            ),
            child: row,
          );
        },
      ),
    );
  }
}

/// 网格骨架（图片墙）。
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.columns = 3, this.count = 12, this.spacing = 4});

  final int columns;
  final int count;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: GridView.builder(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(spacing),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
        ),
        itemCount: count,
        itemBuilder: (_, _) => const SkeletonBox(height: double.infinity, radius: Radii.md),
      ),
    );
  }
}
