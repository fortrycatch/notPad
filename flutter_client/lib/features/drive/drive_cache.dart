import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

/// 网盘列表 / 网格展示模式（根目录与子目录共享）。
enum DriveViewMode { list, grid }

final driveViewModeProvider = StateProvider<DriveViewMode>((ref) => DriveViewMode.list);

/// 轻量内存缓存：在列表页点击文件后存入，供 DriveFilePage 快速读取详情。
final driveFileCacheProvider = StateProvider<Map<int, DriveFile>>((ref) => const {});

void cacheDriveFile(WidgetRef ref, DriveFile file) {
  final current = ref.read(driveFileCacheProvider);
  ref.read(driveFileCacheProvider.notifier).state = {...current, file.id: file};
}

void cacheDriveFiles(WidgetRef ref, Iterable<DriveFile> files) {
  final current = ref.read(driveFileCacheProvider);
  final next = Map<int, DriveFile>.from(current);
  for (final file in files) {
    next[file.id] = file;
  }
  ref.read(driveFileCacheProvider.notifier).state = next;
}

void removeCachedDriveFile(WidgetRef ref, int id) {
  final current = ref.read(driveFileCacheProvider);
  if (!current.containsKey(id)) return;
  final next = Map<int, DriveFile>.from(current)..remove(id);
  ref.read(driveFileCacheProvider.notifier).state = next;
}

/// 弹窗新建文件夹。
Future<bool> promptCreateDriveFolder(
  BuildContext context,
  WidgetRef ref, {
  String? parentId,
}) async {
  final name = await promptText(
    context,
    title: '新建文件夹',
    hint: '输入文件夹名称',
    confirmLabel: '创建',
    maxLength: 255,
  );
  if (name == null || name.trim().isEmpty) return false;
  if (!context.mounted) return false;
  final created = await runGuarded(
    context,
    () => ref.read(apiProvider).fileDrive.createFolder(name: name.trim(), parentId: parentId),
    success: '已创建文件夹',
  );
  if (created != null) {
    bumpRevision(ref, const [ContentKind.files]);
    Haptics.success();
    return true;
  }
  return false;
}
