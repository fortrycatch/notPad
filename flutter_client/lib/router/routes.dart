import '../models/models.dart';

/// 路由路径集中定义，避免在各处拼接字符串。
abstract final class Routes {
  static const splash = '/splash';
  static const login = '/login';
  static const register = '/register';
  static const server = '/server';

  // 底部导航（5 个一级入口）
  static const home = '/home';
  static const notes = '/notes';
  static const todos = '/todos';
  static const library = '/library';
  static const me = '/me';

  static const search = '/search';

  // 笔记
  static const noteNew = '/notes/new';
  static String note(String id) => '/notes/$id';
  static String noteEdit(String id) => '/notes/$id/edit';

  // 待办：切到待办 tab 并选中某个清单
  static String todoList(String listId) => '/todos?list=$listId';

  // 资料库：tab = bookmarks | images | files
  static String libraryTab(String tab) => '/library?tab=$tab';

  // 书签
  static const bookmarkNew = '/bookmarks/new';
  static String bookmark(int id) => '/bookmarks/$id';
  static String bookmarkEdit(int id) => '/bookmarks/$id/edit';

  // 图片（全屏查看器）
  static String image(int id) => '/images/$id';

  // 网盘
  static String driveFolder(String id) => '/drive/folders/$id';
  static String driveFile(int id) => '/drive/files/$id';

  /// 标签管理：kind = notes | bookmarks | images
  static String tags(String kind) => '/tags/$kind';

  /// 资源选择器：type = note | image | file | bookmark，返回 `TodoRef`
  static String pick(String type) => '/pick/$type';

  // 群组
  static const groups = '/groups';
  static const groupNew = '/groups/new';
  static const invites = '/invites';
  static String group(String id) => '/groups/$id';
  static String groupMembers(String id) => '/groups/$id/members';
  static String groupInvites(String id) => '/groups/$id/invites';
  static String groupChat(String id) => '/groups/$id/chat';

  // 设置
  static const profile = '/settings/profile';
  static const appearance = '/settings/appearance';
  static const stats = '/settings/stats';
  static const sessions = '/settings/sessions';
  static const settingKeys = '/settings/keys';
  static const about = '/settings/about';
}

/// `/images/:id` 的 extra：传入整组图片即可左右滑动切换。
class ImageViewerArgs {
  const ImageViewerArgs({required this.images, this.initialIndex = 0, this.heroPrefix = 'image'});

  final List<BedImage> images;
  final int initialIndex;

  /// Hero 标签前缀，Hero tag = '$heroPrefix-${image.id}'。
  final String heroPrefix;
}

/// `/notes/new` 的 extra：预填内容。
class NoteDraft {
  const NoteDraft({this.title = '', this.content = ''});
  final String title;
  final String content;
}
