import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  bool _recalculating = false;

  Future<void> _recalculate() async {
    if (_recalculating) return;
    setState(() => _recalculating = true);
    try {
      await ref.read(apiProvider).setting.recalculateStats();
      ref.invalidate(usageStatsProvider);
      await ref.read(usageStatsProvider.future);
      Haptics.success();
      if (mounted) showMessage(context, '用量统计已重新计算');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _recalculating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(usageStatsProvider);
    final space = currentSpaceOf(ref);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('用量统计'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: Gaps.sm),
            child: TextButton.icon(
              onPressed: _recalculating ? null : _recalculate,
              icon: _recalculating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_recalculating ? '计算中…' : '重新计算'),
            ),
          ),
        ],
      ),
      body: AsyncBody(
        value: async,
        onRetry: () => ref.invalidate(usageStatsProvider),
        builder: (stats) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(usageStatsProvider);
            await ref.read(usageStatsProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
            children: [
              // 当前空间标识
              Row(
                children: [
                  Icon(
                    space.personal ? Icons.person_outline_rounded : Icons.groups_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  Gaps.h8,
                  Text(
                    '统计范围：${space.name}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Gaps.v12,
              // 数量四宫格
              FadeSlideIn(
                index: 0,
                child: _StatsCountGrid(stats: stats),
              ),
              Gaps.v16,
              // 存储占用卡片
              FadeSlideIn(
                index: 1,
                child: _StorageCard(stats: stats),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsCountGrid extends StatelessWidget {
  const _StatsCountGrid({required this.stats});

  final UsageStats stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = [
      (
        label: '笔记',
        count: stats.notesCount,
        icon: typeIcon('note', filled: true),
        color: typeColor(scheme, 'note'),
      ),
      (
        label: '书签',
        count: stats.bookmarksCount,
        icon: typeIcon('bookmark', filled: true),
        color: typeColor(scheme, 'bookmark'),
      ),
      (
        label: '图片',
        count: stats.imagesCount,
        icon: typeIcon('image', filled: true),
        color: typeColor(scheme, 'image'),
      ),
      (
        label: '文件',
        count: stats.filesCount,
        icon: typeIcon('file', filled: true),
        color: typeColor(scheme, 'file'),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: Gaps.md,
        mainAxisSpacing: Gaps.md,
        childAspectRatio: 1.55,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        final theme = Theme.of(context);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(Gaps.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: item.color.withValues(alpha: 0.14),
                        borderRadius: Radii.smAll,
                      ),
                      child: Icon(item.icon, size: 18, color: item.color),
                    ),
                    Gaps.h8,
                    Text(
                      item.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Text(
                  '${item.count}',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StorageCard extends StatelessWidget {
  const _StorageCard({required this.stats});

  final UsageStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final imageColor = typeColor(scheme, 'image');
    final fileColor = typeColor(scheme, 'file');
    final totalBytes = stats.imagesSize + stats.filesSize;
    final imageRatio = totalBytes > 0 ? stats.imagesSize / totalBytes : 0.0;
    final fileRatio = totalBytes > 0 ? stats.filesSize / totalBytes : 0.0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.storage_rounded, size: 20, color: scheme.primary),
                Gaps.h8,
                Text(
                  '存储空间占用',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  formatBytes(totalBytes),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Gaps.v16,
            // 比例条
            ClipRRect(
              borderRadius: Radii.smAll,
              child: Container(
                height: 12,
                color: scheme.surfaceContainerHighest,
                child: totalBytes == 0
                    ? null
                    : Row(
                        children: [
                          if (stats.imagesSize > 0)
                            Expanded(
                              flex: (imageRatio * 1000).round().clamp(1, 1000),
                              child: Container(color: imageColor),
                            ),
                          if (stats.imagesSize > 0 && stats.filesSize > 0)
                            Container(width: 2, color: scheme.surfaceContainerLow),
                          if (stats.filesSize > 0)
                            Expanded(
                              flex: (fileRatio * 1000).round().clamp(1, 1000),
                              child: Container(color: fileColor),
                            ),
                        ],
                      ),
              ),
            ),
            Gaps.v16,
            _StorageBreakdownRow(
              color: imageColor,
              label: '图片存储',
              countText: '${stats.imagesCount} 张',
              sizeText: formatBytes(stats.imagesSize),
              percentText: totalBytes > 0 ? '${(imageRatio * 100).toStringAsFixed(1)}%' : '0%',
            ),
            const Divider(height: Gaps.xl),
            _StorageBreakdownRow(
              color: fileColor,
              label: '文件存储',
              countText: '${stats.filesCount} 个',
              sizeText: formatBytes(stats.filesSize),
              percentText: totalBytes > 0 ? '${(fileRatio * 100).toStringAsFixed(1)}%' : '0%',
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageBreakdownRow extends StatelessWidget {
  const _StorageBreakdownRow({
    required this.color,
    required this.label,
    required this.countText,
    required this.sizeText,
    required this.percentText,
  });

  final Color color;
  final String label;
  final String countText;
  final String sizeText;
  final String percentText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        ColorDot(color: color, size: 10),
        Gaps.h12,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodyLarge),
              Text(
                '$countText · 占比 $percentText',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Text(
          sizeText,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
