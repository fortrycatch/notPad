import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';

/// 上传任务状态。
enum UploadStatus { queued, uploading, failed }

/// 单个上传任务（保留原始字节，用于本地缩略图与失败重试）。
class UploadTask {
  const UploadTask({
    required this.id,
    required this.name,
    required this.bytes,
    required this.mime,
    this.folderId,
    this.progress = 0,
    this.status = UploadStatus.queued,
    this.error,
  });

  final int id;
  final String name;
  final Uint8List bytes;
  final String mime;
  final String? folderId;
  final double progress;
  final UploadStatus status;
  final Object? error;

  bool get isImage => mime.startsWith('image/');

  UploadTask copyWith({double? progress, UploadStatus? status, Object? error, bool clearError = false}) {
    return UploadTask(
      id: id,
      name: name,
      bytes: bytes,
      mime: mime,
      folderId: folderId,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// 推断 MIME 类型。
String guessMime(String name, Uint8List bytes, {String fallback = 'application/octet-stream'}) {
  final header = bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
  return lookupMimeType(name, headerBytes: header) ?? fallback;
}

/// 顺序上传队列：子类实现 [perform]（真正上传）与 [onCompleted]（刷新）。
///
/// 成功的任务从队列移除；失败的保留，可 [retry] 或 [dismiss]。
abstract class UploadQueue extends Notifier<List<UploadTask>> {
  int _seq = 0;
  bool _running = false;

  @override
  List<UploadTask> build() => const [];

  Future<void> perform(UploadTask task, void Function(double progress) onProgress);

  void onCompleted(UploadTask task);

  /// 队列中仍在进行（排队 / 上传中）的任务数。
  int get pendingCount => state.where((t) => t.status != UploadStatus.failed).length;

  void enqueue(List<({String name, Uint8List bytes, String mime})> files, {String? folderId}) {
    if (files.isEmpty) return;
    state = [
      ...state,
      for (final file in files)
        UploadTask(id: ++_seq, name: file.name, bytes: file.bytes, mime: file.mime, folderId: folderId),
    ];
    _pump();
  }

  void retry(int id) {
    _update(id, (t) => t.copyWith(status: UploadStatus.queued, progress: 0, clearError: true));
    _pump();
  }

  void dismiss(int id) {
    state = state.where((t) => t.id != id).toList();
  }

  void _update(int id, UploadTask Function(UploadTask task) change) {
    state = [for (final t in state) if (t.id == id) change(t) else t];
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final next = state.where((t) => t.status == UploadStatus.queued).firstOrNull;
        if (next == null) break;
        _update(next.id, (t) => t.copyWith(status: UploadStatus.uploading, progress: 0));
        try {
          var last = 0.0;
          await perform(next, (progress) {
            // 降低刷新频率：每 2% 更新一次。
            if (progress - last >= 0.02 || progress >= 1) {
              last = progress;
              _update(next.id, (t) => t.copyWith(progress: progress));
            }
          });
          state = state.where((t) => t.id != next.id).toList();
          onCompleted(next);
        } catch (error) {
          _update(next.id, (t) => t.copyWith(status: UploadStatus.failed, error: error));
        }
      }
    } finally {
      _running = false;
    }
  }
}
