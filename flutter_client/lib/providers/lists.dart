import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import 'revision.dart';
import 'session.dart';

/// 服务端分页大小（与后端保持一致）。
const pageSize = 30;

/// 当前工作空间（个人 / 群组）或登录态变化时重新加载。
void watchWorkspace(Ref ref) {
  ref.watch(sessionProvider.select((s) => '${s.groupId}|${s.token}'));
}

class PagedItems<T> {
  const PagedItems({
    required this.items,
    required this.page,
    required this.hasMore,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<T> items;
  final int page;
  final bool hasMore;
  final bool loadingMore;
  final Object? loadMoreError;

  PagedItems<T> copyWith({
    List<T>? items,
    int? page,
    bool? hasMore,
    bool? loadingMore,
    Object? loadMoreError,
    bool clearError = false,
  }) {
    return PagedItems<T>(
      items: items ?? this.items,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }
}

/// 通用分页控制器：子类只需实现 [fetchPage]。
///
/// - `refresh()`：下拉刷新，保留旧数据直到新数据返回（不闪屏）。
/// - `loadMore()`：加载下一页，失败时记录在 `loadMoreError`，不会冲掉已有列表。
/// - `mutate()`：本地乐观更新列表。
abstract class PagedController<T, A> extends AutoDisposeFamilyAsyncNotifier<PagedItems<T>, A> {
  Future<List<T>> fetchPage(A arg, int page);

  /// 在 build 中额外 watch 的依赖（如 revision）。
  void watchDependencies(A arg) {}

  @override
  Future<PagedItems<T>> build(A arg) async {
    watchWorkspace(ref);
    watchDependencies(arg);
    final items = await fetchPage(arg, 0);
    return PagedItems(items: items, page: 0, hasMore: items.length >= pageSize);
  }

  Future<void> refresh() async {
    final next = await AsyncValue.guard(() async {
      final items = await fetchPage(arg, 0);
      return PagedItems(items: items, page: 0, hasMore: items.length >= pageSize);
    });
    if (next.hasError && state.hasValue) {
      // 保留旧数据，错误交给调用方提示。
      throw next.error!;
    }
    state = next;
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      final nextPage = current.page + 1;
      final extra = await fetchPage(arg, nextPage);
      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...extra],
          page: nextPage,
          hasMore: extra.length >= pageSize,
          loadingMore: false,
          clearError: true,
        ),
      );
    } catch (error) {
      state = AsyncData(current.copyWith(loadingMore: false, loadMoreError: error));
    }
  }

  /// 本地修改列表（乐观更新），例如删除后立即移除。
  void mutate(List<T> Function(List<T> items) change) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(items: change(current.items)));
  }
}

// ─── 首页时间线 ───────────────────────────────────────────────

/// 时间线筛选：all / note / murmur / image / file / bookmark
class TimelineController extends PagedController<TimelineItem, String> {
  @override
  void watchDependencies(String arg) => watchRevisions(ref, timelineKinds);

  @override
  Future<List<TimelineItem>> fetchPage(String arg, int page) {
    return ref.read(apiProvider).timeline(page, type: arg);
  }
}

final timelineProvider =
    AutoDisposeAsyncNotifierProvider.family<TimelineController, PagedItems<TimelineItem>, String>(
  TimelineController.new,
);

// ─── 笔记 ───────────────────────────────────────────────────

class NotesQuery {
  const NotesQuery({this.tagId, this.search = ''});
  final int? tagId;
  final String search;

  @override
  bool operator ==(Object other) =>
      other is NotesQuery && other.tagId == tagId && other.search == search;

  @override
  int get hashCode => Object.hash(tagId, search);
}

class NotesController extends PagedController<NoteListItem, NotesQuery> {
  @override
  void watchDependencies(NotesQuery arg) => watchRevisions(ref, const [ContentKind.notes]);

  @override
  Future<List<NoteListItem>> fetchPage(NotesQuery arg, int page) {
    return ref.read(apiProvider).notepad.getNotes(page: page, tagId: arg.tagId, search: arg.search);
  }
}

final notesProvider =
    AutoDisposeAsyncNotifierProvider.family<NotesController, PagedItems<NoteListItem>, NotesQuery>(
  NotesController.new,
);

final noteTagsProvider = FutureProvider.autoDispose<List<TagItem>>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.notes]);
  return ref.read(apiProvider).notepad.listTags();
});

final noteProvider = FutureProvider.autoDispose.family<Note, String>((ref, id) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.notes]);
  return ref.read(apiProvider).notepad.getNoteById(id);
});

final noteItemTagsProvider = FutureProvider.autoDispose.family<List<TagItem>, String>((ref, noteId) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.notes]);
  return ref.read(apiProvider).notepad.getNoteTags(noteId);
});

// ─── 待办 ───────────────────────────────────────────────────

final todoListsProvider = FutureProvider.autoDispose<List<TodoList>>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.todos]);
  return ref.read(apiProvider).todo.listLists();
});

/// 跨清单未完成待办（首页小组件）。
final activeTodosProvider = FutureProvider.autoDispose<ActiveTodos>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.todos]);
  return ref.read(apiProvider).todo.listActive(limit: 6);
});

class TodoListController extends AutoDisposeFamilyAsyncNotifier<TodoList, String> {
  @override
  Future<TodoList> build(String arg) async {
    watchWorkspace(ref);
    watchRevisions(ref, const [ContentKind.todos]);
    return ref.read(apiProvider).todo.getList(arg);
  }

  void _replace(TodoList list) => state = AsyncData(list);

  Future<void> setDone(String itemId, bool done) async {
    final current = state.valueOrNull;
    if (current == null) return;
    _replace(current.copyWith(
      items: [
        for (final item in current.items)
          if (item.id == itemId) item.copyWith(done: done) else item,
      ],
    ));
    try {
      await ref.read(apiProvider).todo.updateItem(id: itemId, done: done ? 1 : 0);
    } catch (_) {
      _replace(current);
      rethrow;
    }
  }

  /// 仅本地移除（配合撤销使用），返回被移除项。
  TodoItem? removeLocal(String itemId) {
    final current = state.valueOrNull;
    if (current == null) return null;
    final item = current.items.where((it) => it.id == itemId).firstOrNull;
    _replace(current.copyWith(items: current.items.where((it) => it.id != itemId).toList()));
    return item;
  }

  /// 恢复本地移除的项。
  void restoreLocal(TodoItem item) {
    final current = state.valueOrNull;
    if (current == null) return;
    final items = [...current.items, item]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _replace(current.copyWith(items: items));
  }

  Future<void> removeItem(String itemId) async {
    final current = state.valueOrNull;
    removeLocal(itemId);
    try {
      await ref.read(apiProvider).todo.deleteItem(itemId);
    } catch (_) {
      if (current != null) _replace(current);
      rethrow;
    }
  }

  /// 本地插入新建项。
  void addLocal(TodoItem item) {
    final current = state.valueOrNull;
    if (current == null) return;
    _replace(current.copyWith(items: [...current.items, item]));
  }

  void updateLocal(TodoItem item) {
    final current = state.valueOrNull;
    if (current == null) return;
    _replace(current.copyWith(
      items: [for (final it in current.items) if (it.id == item.id) item else it],
    ));
  }

  void reorderLocal(List<TodoItem> items) {
    final current = state.valueOrNull;
    if (current == null) return;
    _replace(current.copyWith(items: items));
  }
}

final todoListProvider =
    AutoDisposeAsyncNotifierProvider.family<TodoListController, TodoList, String>(TodoListController.new);

// ─── 书签 ───────────────────────────────────────────────────

class BookmarksQuery {
  const BookmarksQuery({this.sort = 'time_desc', this.search = '', this.tagId, this.type});
  final String sort;
  final String search;
  final int? tagId;
  final String? type;

  @override
  bool operator ==(Object other) =>
      other is BookmarksQuery &&
      other.sort == sort &&
      other.search == search &&
      other.tagId == tagId &&
      other.type == type;

  @override
  int get hashCode => Object.hash(sort, search, tagId, type);
}

class BookmarksController extends PagedController<Bookmark, BookmarksQuery> {
  @override
  void watchDependencies(BookmarksQuery arg) => watchRevisions(ref, const [ContentKind.bookmarks]);

  @override
  Future<List<Bookmark>> fetchPage(BookmarksQuery arg, int page) {
    return ref.read(apiProvider).bookmark.list(
          offset: page,
          sort: arg.sort,
          search: arg.search,
          tagId: arg.tagId,
          type: arg.type,
        );
  }
}

final bookmarksProvider = AutoDisposeAsyncNotifierProvider.family<BookmarksController,
    PagedItems<Bookmark>, BookmarksQuery>(BookmarksController.new);

final bookmarkTagsProvider = FutureProvider.autoDispose<List<TagItem>>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.bookmarks]);
  return ref.read(apiProvider).bookmark.listTags();
});

final bookmarkProvider = FutureProvider.autoDispose.family<Bookmark, int>((ref, id) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.bookmarks]);
  return ref.read(apiProvider).bookmark.getById(id);
});

final bookmarkItemTagsProvider = FutureProvider.autoDispose.family<List<TagItem>, int>((ref, id) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.bookmarks]);
  return ref.read(apiProvider).bookmark.getBookmarkTags(id);
});

// ─── 图片 ───────────────────────────────────────────────────

class ImagesQuery {
  const ImagesQuery({this.sort = 'time_desc', this.search = '', this.tagId});
  final String sort;
  final String search;
  final int? tagId;

  @override
  bool operator ==(Object other) =>
      other is ImagesQuery && other.sort == sort && other.search == search && other.tagId == tagId;

  @override
  int get hashCode => Object.hash(sort, search, tagId);
}

class ImagesController extends PagedController<BedImage, ImagesQuery> {
  @override
  void watchDependencies(ImagesQuery arg) => watchRevisions(ref, const [ContentKind.images]);

  @override
  Future<List<BedImage>> fetchPage(ImagesQuery arg, int page) {
    return ref.read(apiProvider).imageBed.list(
          userId: ref.read(sessionProvider).user?.id ?? '',
          offset: page,
          sort: arg.sort,
          search: arg.search,
          tagId: arg.tagId,
        );
  }
}

final imagesProvider =
    AutoDisposeAsyncNotifierProvider.family<ImagesController, PagedItems<BedImage>, ImagesQuery>(
  ImagesController.new,
);

final imageTagsProvider = FutureProvider.autoDispose<List<TagItem>>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.images]);
  return ref.read(apiProvider).imageBed.listTags();
});

final imageItemTagsProvider = FutureProvider.autoDispose.family<List<TagItem>, int>((ref, id) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.images]);
  return ref.read(apiProvider).imageBed.getImageTags(id);
});

// ─── 网盘 ───────────────────────────────────────────────────

class DriveQuery {
  const DriveQuery({
    this.folderId,
    this.sort = 'time_desc',
    this.search = '',
    this.searchScope = 'current',
  });
  final String? folderId;
  final String sort;
  final String search;
  final String searchScope;

  @override
  bool operator ==(Object other) =>
      other is DriveQuery &&
      other.folderId == folderId &&
      other.sort == sort &&
      other.search == search &&
      other.searchScope == searchScope;

  @override
  int get hashCode => Object.hash(folderId, sort, search, searchScope);
}

class DriveController extends AutoDisposeFamilyAsyncNotifier<DriveListing, DriveQuery> {
  int _offset = 0;
  bool _loadingMore = false;

  @override
  Future<DriveListing> build(DriveQuery arg) async {
    watchWorkspace(ref);
    watchRevisions(ref, const [ContentKind.files]);
    _offset = 0;
    return _fetch(0);
  }

  Future<DriveListing> _fetch(int offset) {
    return ref.read(apiProvider).fileDrive.list(
          folderId: arg.folderId,
          offset: offset,
          sort: arg.sort,
          search: arg.search,
          searchScope: arg.searchScope,
        );
  }

  Future<void> refresh() async {
    _offset = 0;
    final next = await AsyncValue.guard(() => _fetch(0));
    if (next.hasError && state.hasValue) throw next.error!;
    state = next;
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final next = await _fetch(_offset + 1);
      _offset += 1;
      state = AsyncData(DriveListing(
        currentFolder: current.currentFolder,
        breadcrumbs: current.breadcrumbs,
        folders: [...current.folders, ...next.folders],
        files: [...current.files, ...next.files],
        hasMore: next.hasMore,
      ));
    } finally {
      _loadingMore = false;
    }
  }
}

final driveProvider =
    AutoDisposeAsyncNotifierProvider.family<DriveController, DriveListing, DriveQuery>(
  DriveController.new,
);

final allFoldersProvider = FutureProvider.autoDispose<List<DriveFolder>>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, const [ContentKind.files]);
  return ref.read(apiProvider).fileDrive.listAllFolders();
});

// ─── 群组 / 账号 ─────────────────────────────────────────────

final groupsProvider = FutureProvider<List<Group>>((ref) {
  final token = ref.watch(sessionProvider.select((s) => s.token));
  watchRevisions(ref, const [ContentKind.groups]);
  if (token == null || token.isEmpty) return <Group>[];
  return ref.read(apiProvider).group.list();
});

final groupProvider = FutureProvider.autoDispose.family<Group, String>((ref, id) {
  watchRevisions(ref, const [ContentKind.groups]);
  return ref.read(apiProvider).group.getById(id);
});

final groupMembersProvider = FutureProvider.autoDispose.family<List<GroupMember>, String>((ref, id) {
  watchRevisions(ref, const [ContentKind.groups]);
  return ref.read(apiProvider).group.listMembers(id);
});

final myInvitesProvider = FutureProvider.autoDispose<List<GroupInvite>>((ref) {
  ref.watch(sessionProvider.select((s) => s.token));
  watchRevisions(ref, const [ContentKind.groups]);
  return ref.read(apiProvider).group.myInvites();
});

final usageStatsProvider = FutureProvider.autoDispose<UsageStats>((ref) {
  watchWorkspace(ref);
  watchRevisions(ref, ContentKind.values);
  return ref.read(apiProvider).setting.getUsageStats();
});

final tokensProvider = FutureProvider.autoDispose<List<AuthToken>>((ref) {
  ref.watch(sessionProvider.select((s) => s.token));
  return ref.read(apiProvider).auth.getTokens();
});
