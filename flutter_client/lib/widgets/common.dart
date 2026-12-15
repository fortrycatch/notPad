import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/design.dart';
import '../core/media.dart';

/// 分组标题（列表 / 表单内的小节）。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.action,
    this.padding = const EdgeInsets.fromLTRB(Gaps.page, Gaps.lg, Gaps.sm, Gaps.sm),
    this.icon,
  });

  final String title;
  final Widget? action;
  final EdgeInsetsGeometry padding;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            Gaps.h8,
          ],
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, this.url, this.name, this.radius = 20});

  final String? url;
  final String? name;
  final double radius;

  String get _initial {
    final text = name?.trim() ?? '';
    return text.isEmpty ? '?' : text.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: Text(
        _initial,
        style: TextStyle(fontSize: radius * 0.85, fontWeight: FontWeight.w600),
      ),
    );
    final raw = url?.trim() ?? '';
    if (raw.isEmpty) return fallback;
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: resolveMediaUrl(raw),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}

/// 群组头像：名称首字 + 群组主题色。
class GroupAvatar extends StatelessWidget {
  const GroupAvatar({super.key, required this.name, this.color, this.radius = 20});

  final String name;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = color ?? scheme.tertiary;
    final text = name.trim().isEmpty ? '群' : name.trim().characters.first;
    return Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(radius * 0.6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: base,
          fontSize: radius * 0.85,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 小圆点（清单颜色等）。
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// 标签胶囊（只读展示）。
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.label, this.onTap, this.selected = false});

  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: selected ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
      borderRadius: Radii.smAll,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.smAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Text(
            '# $label',
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// 详情页的「标签 : 值」行。
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.label, required this.value, this.onTap});

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(value),
      onTap: onTap,
    );
  }
}

String roleLabel(String? role) {
  switch (role) {
    case 'owner':
      return '所有者';
    case 'admin':
      return '管理员';
    case 'editor':
      return '编辑者';
    case 'viewer':
      return '只读';
    default:
      return '成员';
  }
}

/// 资源类型图标。
IconData typeIcon(String type, {bool filled = false}) {
  switch (type) {
    case 'note':
      return filled ? Icons.sticky_note_2_rounded : Icons.sticky_note_2_outlined;
    case 'murmur':
      return filled ? Icons.bolt_rounded : Icons.bolt_outlined;
    case 'image':
      return filled ? Icons.image_rounded : Icons.image_outlined;
    case 'file':
      return filled ? Icons.description_rounded : Icons.description_outlined;
    case 'todo':
      return filled ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded;
    case 'bookmark':
    case 'url':
      return filled ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded;
    default:
      return Icons.article_outlined;
  }
}

String typeLabel(String type) {
  switch (type) {
    case 'note':
      return '笔记';
    case 'murmur':
      return '闪念';
    case 'image':
      return '图片';
    case 'file':
      return '文件';
    case 'todo':
      return '待办';
    case 'bookmark':
      return '书签';
    case 'url':
      return '链接';
    default:
      return type;
  }
}

/// 每种内容类型的强调色（基于当前配色方案，保证深浅色都协调）。
Color typeColor(ColorScheme scheme, String type) {
  switch (type) {
    case 'note':
      return scheme.primary;
    case 'murmur':
      return scheme.tertiary;
    case 'image':
      return Color.lerp(scheme.tertiary, const Color(0xFF00897B), 0.5)!;
    case 'file':
      return Color.lerp(scheme.secondary, const Color(0xFF1E88E5), 0.55)!;
    case 'todo':
      return Color.lerp(scheme.primary, const Color(0xFF43A047), 0.55)!;
    case 'bookmark':
    case 'url':
      return Color.lerp(scheme.secondary, const Color(0xFFF4511E), 0.5)!;
    default:
      return scheme.outline;
  }
}

/// 去掉 Markdown 标记，得到适合列表摘要的纯文本。
String plainTextOf(String raw) {
  return raw
      .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
      .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' [图片] ')
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
      .replaceAll(RegExp(r'^\s*[-*+]\s+\[[ xX]\]\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*([-*+]|\d+\.)\s+', multiLine: true), '')
      .replaceAll(RegExp(r'[*_~`]+'), '')
      .replaceAll(RegExp(r'[#>|]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Markdown 正文中的第一张图片地址。
String? firstImageOf(String raw) {
  final match = RegExp(r'!\[[^\]]*\]\(([^)\s]+)').firstMatch(raw);
  return match?.group(1);
}

/// 链接的域名。
String? hostOf(String? url) {
  if (url == null || url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  return uri.host.replaceFirst(RegExp(r'^www\.'), '');
}
