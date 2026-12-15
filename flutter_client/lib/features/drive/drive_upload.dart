import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import '../library/upload_queue.dart';

/// 网盘上传队列：getUploadUrl → uploadBytes(onProgress) → addFile。
class DriveUploadQueue extends UploadQueue {
  @override
  Future<void> perform(UploadTask task, void Function(double progress) onProgress) async {
    final api = ref.read(apiProvider);
    final slot = await api.fileDrive.getUploadUrl(filename: task.name, type: task.mime, folderId: task.folderId);
    await api.uploadBytes(url: slot.url, bytes: task.bytes, contentType: task.mime, onProgress: onProgress);
    await api.fileDrive.addFile(
      name: task.name,
      filename: slot.filename,
      folderId: task.folderId,
      mimeType: task.mime,
    );
  }

  @override
  void onCompleted(UploadTask task) => bumpRevision(ref, const [ContentKind.files]);
}

final driveUploadProvider = NotifierProvider<DriveUploadQueue, List<UploadTask>>(DriveUploadQueue.new);

/// 选择多个文件并上传到 [folderId]（null = 根目录）。
Future<void> pickAndUploadFiles(BuildContext context, WidgetRef ref, {String? folderId}) async {
  try {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    if (result == null || result.files.isEmpty) return;
    final files = <({String name, Uint8List bytes, String mime})>[];
    var skipped = 0;
    for (final file in result.files) {
      var bytes = file.bytes;
      if (bytes == null && !kIsWeb && file.path != null) {
        try {
          bytes = await File(file.path!).readAsBytes();
        } catch (_) {}
      }
      if (bytes == null) {
        skipped++;
        continue;
      }
      files.add((name: file.name, bytes: bytes, mime: guessMime(file.name, bytes)));
    }
    if (files.isNotEmpty) {
      ref.read(driveUploadProvider.notifier).enqueue(files, folderId: folderId);
      Haptics.light();
    }
    if (skipped > 0 && context.mounted) showMessage(context, '$skipped 个文件无法读取，已跳过');
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}
