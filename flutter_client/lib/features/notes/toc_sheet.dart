import 'package:flutter/material.dart';

import '../../core/design.dart';
import '../../widgets/widgets.dart';

/// 目录底部面板：列出 Markdown 标题，点击定位至正文对应位置。
Future<void> showNoteTocSheet(
  BuildContext context, {
  required List<MarkdownHeading> headings,
  required ValueChanged<int> onSelect,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.55;
      final minLevel = headings.fold<int>(3, (acc, h) => h.level < acc ? h.level : acc);

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
                child: Row(
                  children: [
                    Icon(Icons.format_list_bulleted_rounded, size: 20, color: scheme.primary),
                    Gaps.h8,
                    Expanded(
                      child: Text('目录', style: theme.textTheme.titleLarge),
                    ),
                    Text(
                      '共 ${headings.length} 节',
                      style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Gaps.v12,
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: headings.length,
                  itemBuilder: (context, index) {
                    final item = headings[index];
                    final depth = (item.level - minLevel).clamp(0, 2);
                    final indent = depth * 18.0;
                    final style = switch (item.level) {
                      1 => theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      2 => theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                      _ => theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    };
                    return InkWell(
                      borderRadius: Radii.mdAll,
                      onTap: () {
                        Haptics.tap();
                        Navigator.of(sheetContext).pop();
                        onSelect(index);
                      },
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(Gaps.sm + indent, 11, Gaps.sm, 11),
                        child: Row(
                          children: [
                            Container(
                              width: depth == 0 ? 6 : 4,
                              height: depth == 0 ? 6 : 4,
                              decoration: BoxDecoration(
                                color: depth == 0
                                    ? scheme.primary
                                    : scheme.outlineVariant,
                                shape: BoxShape.circle,
                              ),
                            ),
                            Gaps.h12,
                            Expanded(
                              child: Text(
                                item.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: style,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
