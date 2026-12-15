import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 内容类型。任意页面修改了某类数据后调用 [bumpRevision]，
/// 所有 watch 了对应 [revisionProvider] 的列表都会自动刷新。
enum ContentKind { notes, todos, bookmarks, images, files, groups }

final revisionProvider = StateProvider.family<int, ContentKind>((ref, kind) => 0);

/// 首页时间线依赖的内容类型。
const timelineKinds = {
  ContentKind.notes,
  ContentKind.bookmarks,
  ContentKind.images,
  ContentKind.files,
};

/// 在 provider 的 build 中调用，使其在相关内容变更后重新加载。
void watchRevisions(Ref ref, Iterable<ContentKind> kinds) {
  for (final kind in kinds) {
    ref.watch(revisionProvider(kind));
  }
}

/// 标记内容已变更（[ref] 可以是 `Ref` 或 `WidgetRef`）。
void bumpRevision(dynamic ref, Iterable<ContentKind> kinds) {
  for (final kind in kinds) {
    final notifier = ref.read(revisionProvider(kind).notifier) as StateController<int>;
    notifier.state++;
  }
}
