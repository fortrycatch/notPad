import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/models.dart';
import 'routes.dart';

/// 打开首页时间线 / 搜索结果中的条目。
void openTimelineItem(BuildContext context, TimelineItem item, {List<TimelineItem>? siblings}) {
  switch (item.type) {
    case 'note':
      context.push(Routes.note(item.id));
    case 'image':
      final images = (siblings ?? [item])
          .where((it) => it.type == 'image')
          .map(BedImage.fromTimeline)
          .toList();
      final index = images.indexWhere((img) => '${img.id}' == item.id);
      context.push(
        Routes.image(int.tryParse(item.id) ?? 0),
        extra: ImageViewerArgs(
          images: images,
          initialIndex: index < 0 ? 0 : index,
          heroPrefix: 'timeline',
        ),
      );
    case 'file':
      context.push(Routes.driveFile(int.tryParse(item.id) ?? 0));
    case 'bookmark':
      context.push(Routes.bookmark(int.tryParse(item.id) ?? 0));
    default:
      break;
  }
}

/// 打开书签指向的原始内容（站内资源）或书签详情。
void openBookmarkTarget(BuildContext context, Bookmark bookmark) {
  final refId = bookmark.refId;
  if (refId == null || refId.isEmpty) {
    context.push(Routes.bookmark(bookmark.id));
    return;
  }
  switch (bookmark.type) {
    case 'note':
      context.push(Routes.note(refId));
    case 'image':
      context.push(
        Routes.image(int.tryParse(refId) ?? 0),
        extra: ImageViewerArgs(
          images: [
            BedImage(
              id: int.tryParse(refId) ?? 0,
              name: bookmark.title,
              url: bookmark.url,
              size: 0,
              userId: bookmark.userId,
              createdAt: bookmark.createdAt,
              remark: '',
            ),
          ],
        ),
      );
    case 'file':
      context.push(Routes.driveFile(int.tryParse(refId) ?? 0));
    default:
      context.push(Routes.bookmark(bookmark.id));
  }
}

/// 打开待办引用的资源。
void openTodoRef(BuildContext context, TodoRef ref) {
  switch (ref.type) {
    case 'note':
      context.push(Routes.note(ref.refId));
    case 'image':
      final id = int.tryParse(ref.refId) ?? 0;
      context.push(
        Routes.image(id),
        extra: ImageViewerArgs(
          images: [
            BedImage(
              id: id,
              name: ref.title,
              url: ref.url ?? '',
              size: 0,
              userId: '',
              createdAt: DateTime.now(),
              remark: '',
            ),
          ],
        ),
      );
    case 'file':
      context.push(Routes.driveFile(int.tryParse(ref.refId) ?? 0));
    case 'bookmark':
      context.push(Routes.bookmark(int.tryParse(ref.refId) ?? 0));
  }
}
