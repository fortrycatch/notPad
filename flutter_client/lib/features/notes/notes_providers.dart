import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/revision.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';

const _viewModeKey = 'notes_view_mode';

/// 笔记列表视图模式：单列列表 / 双列瀑布流卡片。
enum NoteViewMode { list, grid }

final noteViewModeProvider = NotifierProvider<NoteViewModeNotifier, NoteViewMode>(
  NoteViewModeNotifier.new,
);

class NoteViewModeNotifier extends Notifier<NoteViewMode> {
  @override
  NoteViewMode build() {
    Future.microtask(_restore);
    return NoteViewMode.list;
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_viewModeKey);
    if (raw == NoteViewMode.grid.name) {
      state = NoteViewMode.grid;
    } else if (raw == NoteViewMode.list.name) {
      state = NoteViewMode.list;
    }
  }

  Future<void> toggle() => set(state == NoteViewMode.list ? NoteViewMode.grid : NoteViewMode.list);

  Future<void> set(NoteViewMode mode) async {
    if (state == mode) return;
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_viewModeKey, mode.name);
  }
}

/// 笔记的收藏状态。
final noteBookmarkProvider = FutureProvider.autoDispose.family<BookmarkState, String>((ref, noteId) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.bookmarks]);
  return ref.read(apiProvider).bookmark.isBookmarked(type: 'note', refId: noteId);
});

/// 是否为闪念（无正文内容）。
bool isMurmurContent(String content) => content.trim().isEmpty;

/// 计算展示标题及是否为占位兜底。
({String text, bool isFallback}) noteDisplayTitleInfo(String title, String content) {
  final trimmed = title.trim();
  if (trimmed.isNotEmpty) return (text: trimmed, isFallback: false);
  final fromBody = deriveTitleFromContent(content, maxChars: 80);
  if (fromBody.isNotEmpty) return (text: fromBody, isFallback: false);
  return (text: '未命名笔记', isFallback: true);
}

String noteDisplayTitle(String title, String content) =>
    noteDisplayTitleInfo(title, content).text;

/// 从正文首个非空行提取标题（最多 [maxChars] 字）。
String deriveTitleFromContent(String content, {int maxChars = 60}) {
  for (final rawLine in content.split(RegExp(r'\r?\n'))) {
    final cleaned = plainTextOf(rawLine);
    if (cleaned.isNotEmpty) {
      return cleaned.characters.take(maxChars).toString();
    }
  }
  final fallback = plainTextOf(content);
  if (fallback.isNotEmpty) {
    return fallback.characters.take(maxChars).toString();
  }
  return '';
}

/// 构造用于分享或复制的纯文本（保证非空）。
String noteShareText(String title, String content) {
  final t = title.trim();
  final c = content.trim();
  if (t.isNotEmpty && c.isNotEmpty) return '$t\n\n$c';
  if (t.isNotEmpty) return t;
  if (c.isNotEmpty) return c;
  return '未命名笔记';
}

/// 统计有效字数（去除空白符）。
int countNoteChars(String text) => text.replaceAll(RegExp(r'\s+'), '').characters.length;

/// 切换笔记收藏状态；返回切换后的收藏结果（true = 已收藏，false = 已取消）。
Future<bool> toggleNoteBookmark(
  WidgetRef ref, {
  required String id,
  required String title,
  required String content,
  BookmarkState? knownState,
}) async {
  final api = ref.read(apiProvider);
  final current = knownState ?? await api.bookmark.isBookmarked(type: 'note', refId: id);
  if (current.bookmarked && current.id != null) {
    await api.bookmark.remove(current.id!);
    bumpRevision(ref, const [ContentKind.bookmarks]);
    return false;
  }
  final safeTitle = noteDisplayTitle(title, content).characters.take(255).toString();
  final desc = plainTextOf(content).characters.take(200).toString();
  await api.bookmark.add(
    type: 'note',
    title: safeTitle.isEmpty ? '未命名笔记' : safeTitle,
    description: desc,
    refId: id,
  );
  bumpRevision(ref, const [ContentKind.bookmarks]);
  return true;
}
