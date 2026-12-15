import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design.dart';
import 'todo_colors.dart';

/// 自定义动画圆形勾选框：
/// 勾选时呈现「轻微压下 → 填色弹跳 + 细微扩散光环 → 路径描边打勾」的触感动画。
class CheckCircle extends StatefulWidget {
  const CheckCircle({
    super.key,
    required this.checked,
    this.accentColor,
    this.onTap,
    this.size = 24,
    this.tooltip,
  });

  final bool checked;
  final Color? accentColor;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  State<CheckCircle> createState() => _CheckCircleState();
}

class _CheckCircleState extends State<CheckCircle> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.medium3,
    reverseDuration: Motion.short4,
    value: widget.checked ? 1.0 : 0.0,
  );

  /// 仅在由未完成变为完成时播放弹跳与光环扩散，避免初始渲染已选项晃动。
  bool _celebrate = false;

  @override
  void didUpdateWidget(covariant CheckCircle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.checked != widget.checked) {
      if (widget.checked) {
        _celebrate = true;
        _controller.forward(from: _controller.value);
      } else {
        _celebrate = false;
        _controller.reverse(from: _controller.value);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _bounceScale(double t) {
    if (!_celebrate || t <= 0 || t >= 1) return 1.0;
    if (t < 0.22) {
      final p = t / 0.22;
      return 1.0 - 0.12 * math.sin(p * math.pi / 2);
    }
    if (t < 0.62) {
      final p = (t - 0.22) / 0.40;
      return 0.88 + 0.28 * Curves.easeOut.transform(p);
    }
    final p = (t - 0.62) / 0.38;
    return 1.16 - 0.16 * Curves.easeInOut.transform(p);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fillColor = widget.accentColor ?? scheme.primary;
    final borderColor = widget.accentColor != null
        ? Color.lerp(scheme.outline, widget.accentColor!, 0.45)!
        : scheme.outline;
    final checkColor = todoContrastColor(fillColor);

    final painterWidget = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value.clamp(0.0, 1.0);
        final scale = _bounceScale(t);
        return Transform.scale(
          scale: scale,
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _CheckCirclePainter(
              progress: t,
              celebrate: _celebrate,
              borderColor: borderColor,
              fillColor: fillColor,
              checkColor: checkColor,
            ),
          ),
        );
      },
    );

    final hitBox = SizedBox(
      width: 44,
      height: 44,
      child: Center(
        child: Opacity(
          opacity: widget.onTap == null ? 0.55 : 1.0,
          child: painterWidget,
        ),
      ),
    );

    final interactive = Semantics(
      checked: widget.checked,
      button: widget.onTap != null,
      label: widget.tooltip ?? (widget.checked ? '标为未完成' : '标为已完成'),
      child: InkResponse(
        onTap: widget.onTap,
        radius: 22,
        customBorder: const CircleBorder(),
        splashColor: fillColor.withValues(alpha: 0.16),
        highlightColor: fillColor.withValues(alpha: 0.08),
        child: hitBox,
      ),
    );

    if (widget.tooltip == null) return interactive;
    return Tooltip(message: widget.tooltip!, child: interactive);
  }
}

class _CheckCirclePainter extends CustomPainter {
  const _CheckCirclePainter({
    required this.progress,
    required this.celebrate,
    required this.borderColor,
    required this.fillColor,
    required this.checkColor,
  });

  final double progress;
  final bool celebrate;
  final Color borderColor;
  final Color fillColor;
  final Color checkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 1.5;

    // 勾选瞬间向外扩散的细微光环。
    if (celebrate && progress > 0.22 && progress < 0.98) {
      final burst = ((progress - 0.22) / 0.76).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(burst);
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * (1 - eased * 0.5)
        ..color = fillColor.withValues(alpha: (1 - eased) * 0.36);
      canvas.drawCircle(center, radius * (1.0 + 0.45 * eased), ringPaint);
    }

    final fillT = Curves.easeOutCubic.transform((progress / 0.55).clamp(0.0, 1.0));

    // 外圈描边。
    final outlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = Color.lerp(borderColor, fillColor, fillT)!;
    canvas.drawCircle(center, radius, outlinePaint);

    // 中心扩展填充。
    if (fillT > 0) {
      canvas.drawCircle(
        center,
        radius * fillT,
        Paint()..color = fillColor.withValues(alpha: fillT),
      );
    }

    // 路径描边打勾。
    if (progress > 0.32) {
      final checkT = Curves.easeOutCubic.transform(((progress - 0.32) / 0.68).clamp(0.0, 1.0));
      final path = Path()
        ..moveTo(size.width * 0.27, size.height * 0.52)
        ..lineTo(size.width * 0.43, size.height * 0.68)
        ..lineTo(size.width * 0.74, size.height * 0.34);
      final metric = path.computeMetrics().first;
      canvas.drawPath(
        metric.extractPath(0, metric.length * checkT),
        Paint()
          ..color = checkColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide * 0.105
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CheckCirclePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.celebrate != celebrate ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.checkColor != checkColor;
}
