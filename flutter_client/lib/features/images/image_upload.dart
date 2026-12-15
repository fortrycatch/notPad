import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import '../library/upload_queue.dart';

/// 图片上传队列：getUploadUrl → uploadBytes(onProgress) → addImage。
class ImageUploadQueue extends UploadQueue {
  @override
  Future<void> perform(UploadTask task, void Function(double progress) onProgress) async {
    final api = ref.read(apiProvider);
    final slot = await api.imageBed.getUploadUrl(filename: task.name, type: task.mime);
    await api.uploadBytes(url: slot.url, bytes: task.bytes, contentType: task.mime, onProgress: onProgress);
    await api.imageBed.addImage(name: task.name, filename: slot.filename);
  }

  @override
  void onCompleted(UploadTask task) => bumpRevision(ref, const [ContentKind.images]);
}

final imageUploadProvider = NotifierProvider<ImageUploadQueue, List<UploadTask>>(ImageUploadQueue.new);

/// 从相册多选图片并加入上传队列。
Future<void> pickAndUploadImages(BuildContext context, WidgetRef ref) async {
  try {
    final picked = await ImagePicker().pickMultiImage(requestFullMetadata: false);
    if (picked.isEmpty) return;
    final files = <({String name, Uint8List bytes, String mime})>[];
    for (final x in picked) {
      final bytes = await x.readAsBytes();
      files.add((name: x.name, bytes: bytes, mime: guessMime(x.name, bytes, fallback: 'image/jpeg')));
    }
    ref.read(imageUploadProvider.notifier).enqueue(files);
    Haptics.light();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}
