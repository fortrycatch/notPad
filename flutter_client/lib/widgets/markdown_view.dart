import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../core/design.dart';
import '../core/format.dart';
import '../core/media.dart';
import '../models/models.dart';
import '../router/routes.dart';
import 'common.dart';
import 'feedback.dart';
import 'file_visuals.dart';

/// Markdown 标题条目（用于目录大纲）。
class MarkdownHeading {
  const MarkdownHeading({required this.level, required this.text});

  /// 标题级别：1（#）、2（##）或 3（###）。
  final int level;
  final String text;
}

/// 解析 Markdown 正文中的 # / ## / ### 标题（自动跳过代码块与 notecard/mermaid 块）。
List<MarkdownHeading> extractMarkdownHeadings(String data) {
  if (data.trim().isEmpty) return const [];
  final result = <MarkdownHeading>[];
  for (final segment in _split(data)) {
    if (segment is _MdText) {
      result.addAll(_extractSegmentHeadings(segment.text));
    }
  }
  return result;
}

int? _headingLevelOf(String tag) => switch (tag) {
      'h1' => 1,
      'h2' => 2,
      'h3' => 3,
      _ => null,
    };

List<MarkdownHeading> _extractSegmentHeadings(String text) {
  final doc = md.Document(
    extensionSet: md.ExtensionSet.gitHubWeb,
    encodeHtml: false,
  );
  final nodes = doc.parseLines(const LineSplitter().convert(text));
  final out = <MarkdownHeading>[];
  _collectHeadings(nodes, out);
  return out;
}

void _collectHeadings(List<md.Node> nodes, List<MarkdownHeading> out) {
  for (final node in nodes) {
    if (node is! md.Element) continue;
    final level = _headingLevelOf(node.tag);
    if (level != null) {
      final title = node.textContent.trim();
      if (title.isNotEmpty) {
        out.add(MarkdownHeading(level: level, text: title));
      }
    } else if (node.children != null && node.children!.isNotEmpty) {
      _collectHeadings(node.children!, out);
    }
  }
}

/// Markdown 渲染（笔记详情、书签正文等）。
///
/// 除标准 GFM 外，额外支持：
/// - ```notecard {json}``` 站内资源卡片（笔记 / 文件 / 书签 / 图片）
/// - ```mermaid``` 以代码卡片展示
/// - 图片点击全屏查看，视频链接显示为可点击卡片
/// - 可选传入 [headingKeys]，与 [extractMarkdownHeadings] 按序一一绑定，用于目录跳转
class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    this.selectable = true,
    this.textScale = 1.0,
    this.headingKeys,
  });

  final String data;
  final bool selectable;
  final double textScale;
  final List<GlobalKey>? headingKeys;

  @override
  Widget build(BuildContext context) {
    final segments = _split(data);
    final sheet = markdownStyleSheet(context, scale: textScale);
    final images = <String>[
      for (final m in RegExp(r'!\[[^\]]*\]\(([^)\s]+)').allMatches(data)) resolveMediaUrl(m.group(1)!),
    ];
    final keys = headingKeys;
    final hasKeys = keys != null && keys.isNotEmpty;
    var headingOffset = 0;

    final children = <Widget>[];
    for (final segment in segments) {
      switch (segment) {
        case _MdText(:final text):
          Map<String, MarkdownElementBuilder> builders = const {};
          Key? bodyKey;
          if (hasKeys) {
            final segCount = _extractSegmentHeadings(text).length;
            final start = headingOffset.clamp(0, keys.length);
            final end = (headingOffset + segCount).clamp(0, keys.length);
            final segKeys = start < end ? keys.sublist(start, end) : const <GlobalKey>[];
            headingOffset += segCount;
            if (segCount > 0 && segKeys.isNotEmpty) {
              final hb = _HeadingBuilder(
                keys: segKeys,
                expectedCount: segCount,
                sheet: sheet,
                selectable: selectable,
              );
              builders = {'h1': hb, 'h2': hb, 'h3': hb};
              bodyKey = ValueKey(Object.hashAll(segKeys));
            }
          }
          children.add(
            MarkdownBody(
              key: bodyKey,
              data: text,
              selectable: selectable,
              styleSheet: sheet,
              extensionSet: md.ExtensionSet.gitHubWeb,
              builders: builders,
              onTapLink: (text, href, title) => _openLink(context, href),
              imageBuilder: (uri, title, alt) => _MarkdownImage(
                url: uri.toString(),
                alt: alt,
                gallery: images,
              ),
              checkboxBuilder: (value) => Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  value ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  size: 20 * textScale,
                  color: value
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
          );
        case _MdCard(:final json):
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
              child: NoteResourceCard(json: json),
            ),
          );
        case _MdMermaid(:final code):
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
              child: _CodeCard(label: 'Mermaid 图表', icon: Icons.account_tree_outlined, code: code),
            ),
          );
        case _MdCode(:final language, :final code):
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
              child: _CodeCard(
                label: language.isEmpty ? '代码' : language.toUpperCase(),
                icon: Icons.code_rounded,
                code: code,
              ),
            ),
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _HeadingBuilder extends MarkdownElementBuilder {
  _HeadingBuilder({
    required this.keys,
    required this.expectedCount,
    required this.sheet,
    required this.selectable,
  });

  final List<GlobalKey> keys;
  final int expectedCount;
  final MarkdownStyleSheet sheet;
  final bool selectable;
  int _index = 0;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final text = element.textContent.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final slot = expectedCount > 0 ? _index % expectedCount : _index;
    _index++;
    final key = slot < keys.length ? keys[slot] : null;
    final padding = switch (element.tag) {
      'h1' => sheet.h1Padding ?? EdgeInsets.zero,
      'h2' => sheet.h2Padding ?? EdgeInsets.zero,
      'h3' => sheet.h3Padding ?? EdgeInsets.zero,
      _ => EdgeInsets.zero,
    };
    final span = _buildSpan(element, preferredStyle);
    final child = selectable
        ? SelectableText.rich(span)
        : Text.rich(span);
    return Padding(
      key: key,
      padding: padding,
      child: child,
    );
  }

  TextSpan _buildSpan(md.Node node, TextStyle? base) {
    if (node is md.Text) {
      return TextSpan(text: node.text, style: base);
    }
    if (node is md.Element) {
      final style = switch (node.tag) {
        'strong' => base?.merge(sheet.strong ?? const TextStyle(fontWeight: FontWeight.bold)),
        'em' => base?.merge(sheet.em ?? const TextStyle(fontStyle: FontStyle.italic)),
        'del' => base?.merge(sheet.del ?? const TextStyle(decoration: TextDecoration.lineThrough)),
        'code' => sheet.code?.copyWith(
            fontSize: base?.fontSize != null ? base!.fontSize! * 0.85 : null,
          ),
        'a' => base?.merge(sheet.a),
        _ => base,
      };
      final children = node.children;
      if (children == null || children.isEmpty) {
        return TextSpan(text: node.textContent, style: style);
      }
      return TextSpan(
        style: style,
        children: [for (final c in children) _buildSpan(c, style)],
      );
    }
    return TextSpan(style: base);
  }
}

MarkdownStyleSheet markdownStyleSheet(BuildContext context, {double scale = 1.0}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final text = theme.textTheme;
  final body = text.bodyLarge?.copyWith(height: 1.7, fontSize: (text.bodyLarge?.fontSize ?? 16) * scale);
  return MarkdownStyleSheet.fromTheme(theme).copyWith(
    p: body,
    pPadding: const EdgeInsets.only(bottom: 4),
    h1: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.4),
    h1Padding: const EdgeInsets.only(top: 16, bottom: 6),
    h2: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.4),
    h2Padding: const EdgeInsets.only(top: 14, bottom: 4),
    h3: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.4),
    h3Padding: const EdgeInsets.only(top: 12, bottom: 4),
    listBullet: body,
    listIndent: 22,
    blockSpacing: 10,
    a: body?.copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary.withValues(alpha: 0.4),
    ),
    code: text.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      fontSize: (text.bodyMedium?.fontSize ?? 14) * 0.95 * scale,
      color: scheme.onSecondaryContainer,
      backgroundColor: scheme.secondaryContainer.withValues(alpha: 0.6),
    ),
    codeblockPadding: const EdgeInsets.all(Gaps.md),
    codeblockDecoration: BoxDecoration(
      color: scheme.surfaceContainerHigh,
      borderRadius: Radii.mdAll,
    ),
    blockquote: body?.copyWith(color: scheme.onSurfaceVariant),
    blockquotePadding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.sm, Gaps.sm),
    blockquoteDecoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      border: Border(left: BorderSide(color: scheme.primary, width: 3)),
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(Radii.sm)),
    ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: scheme.outlineVariant)),
    ),
    tableHead: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
    tableBody: text.bodyMedium,
    tableBorder: TableBorder.all(color: scheme.outlineVariant, borderRadius: Radii.smAll),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    tableHeadAlign: TextAlign.left,
  );
}

Future<void> _openLink(BuildContext context, String? href) async {
  if (href == null || href.isEmpty) return;
  final uri = Uri.tryParse(resolveMediaUrl(href));
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, '无法打开链接');
}

sealed class _Segment {
  const _Segment();
}

class _MdText extends _Segment {
  const _MdText(this.text);
  final String text;
}

class _MdCard extends _Segment {
  const _MdCard(this.json);
  final Map<String, dynamic> json;
}

class _MdMermaid extends _Segment {
  const _MdMermaid(this.code);
  final String code;
}

class _MdCode extends _Segment {
  const _MdCode(this.language, this.code);
  final String language;
  final String code;
}

List<_Segment> _split(String source) {
  final pattern = RegExp(r'^```([^\n`]*)\r?\n([\s\S]*?)^```[ \t]*$', multiLine: true);
  final result = <_Segment>[];
  var cursor = 0;
  for (final match in pattern.allMatches(source)) {
    if (match.start > cursor) {
      final chunk = source.substring(cursor, match.start);
      if (chunk.trim().isNotEmpty) result.add(_MdText(chunk));
    }
    final lang = (match.group(1) ?? '').trim().toLowerCase();
    final rawBody = match.group(2) ?? '';
    final body = rawBody.endsWith('\n') ? rawBody.substring(0, rawBody.length - 1) : rawBody;
    if (lang == 'notecard') {
      try {
        final decoded = jsonDecode(body.trim());
        if (decoded is Map) {
          result.add(_MdCard(Map<String, dynamic>.from(decoded)));
        } else {
          result.add(_MdCode(lang, body));
        }
      } catch (_) {
        result.add(_MdCode(lang, body));
      }
    } else if (lang == 'mermaid') {
      result.add(_MdMermaid(body.trim()));
    } else {
      result.add(_MdCode(lang, body));
    }
    cursor = match.end;
  }
  if (cursor < source.length) {
    final rest = source.substring(cursor);
    if (rest.trim().isNotEmpty) result.add(_MdText(rest));
  }
  return result;
}

class _MarkdownImage extends StatelessWidget {
  const _MarkdownImage({required this.url, this.alt, required this.gallery});

  final String url;
  final String? alt;
  final List<String> gallery;

  @override
  Widget build(BuildContext context) {
    final full = resolveMediaUrl(url);
    final scheme = Theme.of(context).colorScheme;
    if (isVideoUrl(full)) {
      return _LinkCard(
        icon: Icons.play_circle_fill_rounded,
        title: alt?.isNotEmpty == true ? alt! : '视频',
        subtitle: hostOf(full) ?? full,
        onTap: () => _openLink(context, full),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
      child: GestureDetector(
        onTap: () {
          final index = gallery.indexOf(full);
          context.push(
            Routes.image(0),
            extra: ImageViewerArgs(
              heroPrefix: 'md',
              initialIndex: index < 0 ? 0 : index,
              images: [
                for (final (i, src) in (index < 0 ? [full] : gallery).indexed)
                  BedImage(
                    id: -(i + 1),
                    name: src.split('/').last.split('?').first,
                    url: src,
                    publicUrl: src,
                    size: 0,
                    userId: '',
                    createdAt: DateTime.now(),
                    remark: '',
                  ),
              ],
            ),
          );
        },
        child: ClipRRect(
          borderRadius: Radii.mdAll,
          child: CachedNetworkImage(
            imageUrl: thumbnailUrl(full, width: 1080),
            fit: BoxFit.cover,
            placeholder: (_, _) => Container(
              height: 180,
              color: scheme.surfaceContainerHigh,
              alignment: Alignment.center,
              child: const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
            errorWidget: (_, _, _) => Container(
              height: 120,
              color: scheme.surfaceContainerHigh,
              alignment: Alignment.center,
              child: Icon(Icons.broken_image_outlined, color: scheme.outline),
            ),
          ),
        ),
      ),
    );
  }
}

/// ```notecard``` 资源卡片。
class NoteResourceCard extends StatelessWidget {
  const NoteResourceCard({super.key, required this.json});

  final Map<String, dynamic> json;

  @override
  Widget build(BuildContext context) {
    final type = '${json['type'] ?? ''}';
    final title = '${json['title'] ?? json['name'] ?? '未命名'}';
    final url = json['url']?.toString();
    final size = int.tryParse('${json['size'] ?? ''}') ?? 0;
    final mime = '${json['mime'] ?? ''}';
    final id = '${json['id'] ?? ''}';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget leading;
    String subtitle;
    VoidCallback? onTap;
    switch (type) {
      case 'file':
        leading = FileTypeIcon(name: title, mime: mime, size: 40);
        subtitle = [if (size > 0) formatBytes(size), if (mime.isNotEmpty) mime].join(' · ');
        onTap = id.isNotEmpty && int.tryParse(id) != null
            ? () => context.push(Routes.driveFile(int.parse(id)))
            : (url == null ? null : () => _openLink(context, url));
      case 'note':
        leading = _iconBox(scheme, typeIcon('note', filled: true), typeColor(scheme, 'note'));
        subtitle = '笔记';
        onTap = id.isEmpty ? null : () => context.push(Routes.note(id));
      case 'bookmark':
        leading = _iconBox(scheme, typeIcon('bookmark', filled: true), typeColor(scheme, 'bookmark'));
        subtitle = hostOf(url) ?? '书签';
        onTap = id.isNotEmpty && int.tryParse(id) != null
            ? () => context.push(Routes.bookmark(int.parse(id)))
            : (url == null ? null : () => _openLink(context, url));
      case 'image':
        leading = _iconBox(scheme, typeIcon('image', filled: true), typeColor(scheme, 'image'));
        subtitle = '图片';
        onTap = url == null ? null : () => _openLink(context, url);
      default:
        leading = _iconBox(scheme, Icons.link_rounded, scheme.outline);
        subtitle = type;
        onTap = url == null ? null : () => _openLink(context, url);
    }
    return _LinkCard(leading: leading, title: title, subtitle: subtitle, onTap: onTap);
  }

  Widget _iconBox(ColorScheme scheme, IconData icon, Color color) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: Radii.mdAll),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({this.icon, this.leading, required this.title, required this.subtitle, this.onTap});

  final IconData? icon;
  final Widget? leading;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.mdAll,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Row(
            children: [
              leading ?? Icon(icon, color: scheme.primary, size: 36),
              Gaps.h12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (onTap != null) Icon(Icons.chevron_right_rounded, color: scheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.label, required this.icon, required this.code});

  final String label;
  final IconData icon;
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Radii.mdAll),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.xs, 0),
            child: Row(
              children: [
                Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                Gaps.h8,
                Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '复制',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    showMessage(context, '已复制');
                  },
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.md, Gaps.md),
            child: SelectableText(
              code,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
