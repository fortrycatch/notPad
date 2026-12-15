import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../core/media.dart';
import '../../models/models.dart';
import '../../router/navigation.dart';
import '../../widgets/widgets.dart';
import 'check_circle.dart';
import 'todo_colors.dart';

/// 单条待办卡片行。
///
/// 支持：
/// - 自定义动画勾选框 + 标题删除线渐显动画
/// - 右滑完成 / 恢复未完成，左滑删除（交给外层做撤销）
/// - 勾选后经 [exiting] 平滑收起高度并淡出，自然过渡到「已完成」分组
/// - 展示单行描述与可点击的资源引用 chips（`openTodoRef`）
class TodoTile extends StatelessWidget {
  const TodoTile({
    super.key,
    required this.item,
    required this.visualDone,
    required this.accentColor,
    required this.canEdit,
    required this.onToggle,
    required this.onTap,
    required this.onSwipeComplete,
    required this.onSwipeDelete,
    this.exiting = false,
    this.pendingSync = false,
    this.enableSwipe = true,
  });

  final TodoItem item;

  /// 当前视觉完成态（包含勾选后的短暂停留态）。
  final bool visualDone;
  final Color accentColor;
  final bool canEdit;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onSwipeComplete;
  final VoidCallback onSwipeDelete;

  /// 即将从「未完成」移入「已完成」时的折叠淡出态。
  final bool exiting;

  /// 乐观插入后尚未拿到服务端 ID 的短暂同步态。
  final bool pendingSync;

  final bool enableSwipe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final itemAccent = item.color != null && item.color!.trim().isNotEmpty
        ? todoAccentColor(item.color, scheme)
        : accentColor;
    final cleanDesc = item.description.trim().replaceAll(RegExp(r'\s+'), ' ');

    Widget card = Material(
      color: scheme.surfaceContainerLow,
      borderRadius: Radii.lgAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: pendingSync ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckCircle(
                checked: visualDone,
                accentColor: itemAccent,
                onTap: canEdit && !pendingSync ? onToggle : null,
              ),
              Gaps.h4,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: visualDone ? 1.0 : 0.0),
                        duration: Motion.medium1,
                        curve: Motion.standard,
                        builder: (context, t, _) {
                          final textColor = Color.lerp(
                            scheme.onSurface,
                            scheme.onSurfaceVariant,
                            t,
                          )!;
                          return Text(
                            item.title,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: textColor,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                              decoration: t > 0.04
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                              decorationColor: scheme.onSurfaceVariant.withValues(alpha: t * 0.85),
                              decorationThickness: 1.6,
                            ),
                          );
                        },
                      ),
                      if (cleanDesc.isNotEmpty) ...[
                        Gaps.v4,
                        Text(
                          cleanDesc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (item.refs.isNotEmpty) ...[
                        Gaps.v8,
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final refItem in item.refs)
                              _TodoRefChip(refItem: refItem),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (pendingSync)
                Padding(
                  padding: const EdgeInsets.only(top: 13, left: Gaps.sm),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: scheme.outline,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (canEdit && enableSwipe && !pendingSync) {
      final completeBg = item.done ? scheme.secondaryContainer : todoCompleteBgColor(scheme);
      final completeFg = item.done ? scheme.onSecondaryContainer : todoContrastColor(completeBg);

      card = Dismissible(
        key: ValueKey('swipe-${item.id}-${item.done}'),
        direction: DismissDirection.horizontal,
        dismissThresholds: const {
          DismissDirection.startToEnd: 0.32,
          DismissDirection.endToStart: 0.36,
        },
        background: _SwipeBackground(
          alignment: Alignment.centerLeft,
          color: completeBg,
          foreground: completeFg,
          icon: item.done ? Icons.replay_rounded : Icons.check_rounded,
          label: item.done ? '恢复未完成' : '完成',
        ),
        secondaryBackground: _SwipeBackground(
          alignment: Alignment.centerRight,
          color: scheme.error,
          foreground: scheme.onError,
          icon: Icons.delete_outline_rounded,
          label: '删除',
        ),
        onDismissed: (direction) {
          if (direction == DismissDirection.startToEnd) {
            onSwipeComplete();
          } else {
            onSwipeDelete();
          }
        },
        child: card,
      );
    }

    return ClipRect(
      child: AnimatedAlign(
        duration: Motion.medium1,
        curve: Motion.emphasizedAccelerate,
        alignment: Alignment.topCenter,
        heightFactor: exiting ? 0.0 : 1.0,
        child: AnimatedOpacity(
          duration: Motion.short4,
          curve: Motion.standard,
          opacity: exiting ? 0.0 : (visualDone ? 0.68 : 1.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: 3.5),
            child: ClipRRect(
              borderRadius: Radii.lgAll,
              child: card,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.alignment,
    required this.color,
    required this.foreground,
    required this.icon,
    required this.label,
  });

  final Alignment alignment;
  final Color color;
  final Color foreground;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isLeft = alignment == Alignment.centerLeft;
    return Container(
      color: color,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isLeft) ...[
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
            Gaps.h8,
          ],
          Icon(icon, color: foreground, size: 22),
          if (isLeft) ...[
            Gaps.h8,
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TodoRefChip extends StatelessWidget {
  const _TodoRefChip({required this.refItem});

  final TodoRef refItem;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = typeColor(scheme, refItem.type);
    final isImage = (refItem.type == 'image' ||
            (refItem.type == 'bookmark' && refItem.bookmarkType == 'image')) &&
        (refItem.url?.isNotEmpty ?? false);
    final label = refItem.title.trim().isEmpty ? typeLabel(refItem.type) : refItem.title.trim();

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: Radii.smAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          openTodoRef(context, refItem);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isImage)
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: CachedNetworkImage(
                    imageUrl: thumbnailUrl(refItem.url!, width: 72),
                    width: 16,
                    height: 16,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => Icon(todoRefIcon(refItem), size: 14, color: color),
                  ),
                )
              else
                Icon(todoRefIcon(refItem), size: 14, color: color),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 168),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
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
