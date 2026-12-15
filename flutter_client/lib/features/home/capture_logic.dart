import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:mime/mime.dart';

import '../../api/api.dart';
import '../../core/media.dart';
import '../../models/models.dart';

// ─── 文本解析（与 Web QuickCaptureBox 保持一致） ─────────────────

final _urlExtract = RegExp(r'''https?://[^\s<>"'`]+''', caseSensitive: false);
final _trailingPunct = RegExp(r'[.,;:!?)\]}]+$');

/// 文本中第一个合法的 http(s) 链接。
String? detectUrl(String text) {
  final match = _urlExtract.firstMatch(text);
  if (match == null) return null;
  final candidate = match.group(0)!.replaceAll(_trailingPunct, '');
  final uri = Uri.tryParse(candidate);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return candidate;
}

/// 整段文字就是一个链接。
bool isPureUrl(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  return detectUrl(trimmed) == trimmed;
}

/// 抓取失败时的书签标题：域名 + 路径（最多 60 字）。
String fallbackTitleFromUrl(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty) return _take(raw, 120);
  final path = uri.path.isNotEmpty && uri.path != '/' ? _take(uri.path, 60) : '';
  return '${uri.host}$path';
}

String _take(String text, int count) => text.characters.take(count).toString();

/// 把输入拆成标题 + 正文：
/// - 单行且 ≤200 字 → 闪念（只有标题）
/// - 多行 → 首行标题，其余正文
/// - 超长单行 → 标题取前 120 字 + …，正文为全文
({String title, String body}) splitCaptureText(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return (title: '', body: '');
  final lines = text.split(RegExp(r'\r?\n'));
  if (lines.length == 1 && text.characters.length <= 200) {
    return (title: text, body: '');
  }
  if (lines.length > 1) {
    var title = _take(lines.first.trim(), 200);
    if (title.isEmpty) title = _take(text, 120);
    return (title: title, body: lines.skip(1).join('\n').trim());
  }
  return (title: '${_take(text, 120)}…', body: text);
}

/// 把图片以 Markdown 形式追加到正文末尾。
String appendImages(String body, List<UploadedImage> images) {
  if (images.isEmpty) return body;
  final md = images.map((img) => '![${img.name}](${img.publicUrl})').join('\n\n');
  return body.isEmpty ? md : '$body\n\n$md';
}

// ─── 上传 ─────────────────────────────────────────────────

class UploadedImage {
  const UploadedImage({required this.name, required this.filename, required this.publicUrl});

  final String name;
  final String filename;
  final String publicUrl;
}

String guessMime(String name, Uint8List bytes, {String? fallback}) {
  final header = bytes.length > 16 ? bytes.sublist(0, 16) : bytes;
  return lookupMimeType(name, headerBytes: header) ?? fallback ?? 'application/octet-stream';
}

/// 上传图片到图床：申请上传地址 → PUT → 登记。
Future<UploadedImage> uploadImageToBed(
  Api api, {
  required String name,
  required Uint8List bytes,
  String? mime,
  void Function(double progress)? onProgress,
}) async {
  final type = mime ?? guessMime(name, bytes, fallback: 'image/jpeg');
  final slot = await api.imageBed.getUploadUrl(filename: name, type: type);
  await api.uploadBytes(url: slot.url, bytes: bytes, contentType: type, onProgress: onProgress);
  await api.imageBed.addImage(name: name, filename: slot.filename);
  return UploadedImage(name: name, filename: slot.filename, publicUrl: resolveMediaUrl(slot.filename));
}

/// 上传文件到网盘（默认根目录）。
Future<DriveFile> uploadFileToDrive(
  Api api, {
  required String name,
  required Uint8List bytes,
  String? folderId,
  void Function(double progress)? onProgress,
}) async {
  final type = guessMime(name, bytes);
  final slot = await api.fileDrive.getUploadUrl(filename: name, type: type, folderId: folderId);
  await api.uploadBytes(url: slot.url, bytes: bytes, contentType: type, onProgress: onProgress);
  return api.fileDrive.addFile(name: name, filename: slot.filename, folderId: folderId, mimeType: type);
}
