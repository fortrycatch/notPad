/// 对象存储公网域名。启动后会被 `publicConfig` 接口返回值覆盖。
String mediaHost = 'https://monika.jkloli.net/';

void setMediaHost(String host) {
  final trimmed = host.trim();
  if (trimmed.isEmpty) return;
  mediaHost = trimmed.endsWith('/') ? trimmed : '$trimmed/';
}

String resolveMediaUrl(String url, {String? host}) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  final base = host ?? mediaHost;
  final normalized = base.endsWith('/') ? base : '$base/';
  return '$normalized${trimmed.replaceFirst(RegExp(r'^/+'), '')}';
}

/// OSS 缩略图（仅对本站无签名的对象存储地址追加处理参数）。
String thumbnailUrl(String url, {int width = 480}) {
  final full = resolveMediaUrl(url);
  if (full.isEmpty) return full;
  final uri = Uri.tryParse(full);
  final host = Uri.tryParse(mediaHost)?.host ?? '';
  if (host.isNotEmpty && (uri?.host ?? '') != host) return full;
  if (full.contains('x-oss-process')) return full;
  // 已带 OSS 临时签名参数时不能再改 query，否则签名失效返回 403。
  final query = uri?.queryParameters ?? const <String, String>{};
  if (query.containsKey('Signature') ||
      query.containsKey('OSSAccessKeyId') ||
      query.containsKey('x-oss-signature')) {
    return full;
  }
  final sep = full.contains('?') ? '&' : '?';
  return '$full${sep}x-oss-process=image/resize,w_$width';
}

bool isImageUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  final lower = url.toLowerCase().split('?').first;
  const exts = ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic', '.avif'];
  return exts.any(lower.endsWith);
}

bool isVideoUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  final lower = url.toLowerCase().split('?').first;
  const exts = ['.mp4', '.webm', '.mov', '.m4v', '.mkv'];
  return exts.any(lower.endsWith);
}
