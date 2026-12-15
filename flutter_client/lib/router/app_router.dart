import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/auth/server_page.dart';
import '../features/auth/splash_page.dart';
import '../features/bookmarks/bookmark_detail_page.dart';
import '../features/bookmarks/bookmark_edit_page.dart';
import '../features/drive/drive_file_page.dart';
import '../features/drive/drive_folder_page.dart';
import '../features/groups/group_chat_page.dart';
import '../features/groups/group_detail_page.dart';
import '../features/groups/groups_page.dart';
import '../features/home/home_page.dart';
import '../features/images/image_viewer_page.dart';
import '../features/library/library_page.dart';
import '../features/me/me_page.dart';
import '../features/notes/note_detail_page.dart';
import '../features/notes/note_edit_page.dart';
import '../features/notes/notes_page.dart';
import '../features/pickers/resource_picker_page.dart';
import '../features/search/search_page.dart';
import '../features/settings/settings_pages.dart';
import '../features/shell/home_shell.dart';
import '../features/tags/tag_manager_page.dart';
import '../features/todos/todos_page.dart';
import '../providers/session.dart';
import 'routes.dart';

class _RouterRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// 共享 Z 轴转场（搜索等「进入一个新层级」的页面）。
Page<void> _sharedAxisPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: Motion.medium2,
    reverseTransitionDuration: Motion.medium1,
    transitionsBuilder: (context, animation, secondary, child) => SharedAxisTransition(
      animation: animation,
      secondaryAnimation: secondary,
      transitionType: SharedAxisTransitionType.scaled,
      fillColor: Theme.of(context).colorScheme.surface,
      child: child,
    ),
  );
}

/// 淡入（全屏图片查看器，配合 Hero）。
Page<void> _fadePage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: Motion.medium2,
    reverseTransitionDuration: Motion.medium1,
    transitionsBuilder: (context, animation, secondary, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Motion.standard),
      child: child,
    ),
  );
}

/// 从底部滑入的全屏页面（新建 / 编辑类）。
Page<void> _slideUpPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: Motion.medium3,
    reverseTransitionDuration: Motion.medium1,
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Motion.emphasizedDecelerate,
        reverseCurve: Motion.emphasizedAccelerate,
      );
      return SlideTransition(
        position: Tween(begin: const Offset(0, 0.12), end: Offset.zero).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  ref.onDispose(refresh.dispose);
  ref.listen(sessionProvider.select((s) => '${s.ready}|${s.isLoggedIn}'), (_, _) => refresh.ping());

  GoRoute route(String path, Widget Function(GoRouterState state) builder) => GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: path,
        builder: (context, state) => builder(state),
      );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final loc = state.matchedLocation;
      final authPage = loc == Routes.login || loc == Routes.register || loc == Routes.server;
      if (!session.ready) return loc == Routes.splash ? null : Routes.splash;
      if (!session.isLoggedIn) return authPage ? null : Routes.login;
      if (loc == Routes.splash || loc == Routes.login || loc == Routes.register) return Routes.home;
      return null;
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginPage()),
      GoRoute(path: Routes.register, builder: (_, _) => const RegisterPage()),
      GoRoute(path: Routes.server, builder: (_, _) => const ServerPage()),
      StatefulShellRoute(
        builder: (context, state, shell) => shell,
        navigatorContainerBuilder: (context, shell, children) =>
            HomeShell(navigationShell: shell, children: children),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.notes, builder: (_, _) => const NotesPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.todos,
              builder: (_, state) => TodosPage(initialListId: state.uri.queryParameters['list']),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.library,
              builder: (_, state) => LibraryPage(initialTab: state.uri.queryParameters['tab']),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.me, builder: (_, _) => const MePage()),
          ]),
        ],
      ),

      // 搜索
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.search,
        pageBuilder: (_, state) => _sharedAxisPage(state, const SearchPage()),
      ),

      // 笔记
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.noteNew,
        pageBuilder: (_, state) => _slideUpPage(
          state,
          NoteEditPage(draft: state.extra is NoteDraft ? state.extra as NoteDraft : null),
        ),
      ),
      route('/notes/:id', (s) => NoteDetailPage(id: s.pathParameters['id']!)),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/notes/:id/edit',
        pageBuilder: (_, state) => _slideUpPage(state, NoteEditPage(id: state.pathParameters['id'])),
      ),

      // 书签
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.bookmarkNew,
        pageBuilder: (_, state) => _slideUpPage(
          state,
          BookmarkEditPage(initialUrl: state.extra is String ? state.extra as String : null),
        ),
      ),
      route('/bookmarks/:id', (s) => BookmarkDetailPage(id: int.parse(s.pathParameters['id']!))),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/bookmarks/:id/edit',
        pageBuilder: (_, state) =>
            _slideUpPage(state, BookmarkEditPage(id: int.parse(state.pathParameters['id']!))),
      ),

      // 图片查看器
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/images/:id',
        pageBuilder: (_, state) => _fadePage(
          state,
          ImageViewerPage(
            id: int.tryParse(state.pathParameters['id']!) ?? 0,
            args: state.extra is ImageViewerArgs ? state.extra as ImageViewerArgs : null,
          ),
        ),
      ),

      // 网盘
      route('/drive/folders/:folderId', (s) => DriveFolderPage(folderId: s.pathParameters['folderId']!)),
      route('/drive/files/:id', (s) => DriveFilePage(id: int.parse(s.pathParameters['id']!))),

      // 标签 / 选择器
      route('/tags/:kind', (s) => TagManagerPage(kind: s.pathParameters['kind']!)),
      route('/pick/:type', (s) => ResourcePickerPage(type: s.pathParameters['type']!)),

      // 群组
      route(Routes.groups, (_) => const GroupsPage()),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: Routes.groupNew,
        pageBuilder: (_, state) => _slideUpPage(state, const GroupCreatePage()),
      ),
      route(Routes.invites, (s) => MyInvitesPage(code: s.uri.queryParameters['code'])),
      route('/groups/:id', (s) => GroupDetailPage(id: s.pathParameters['id']!)),
      route('/groups/:id/members', (s) => GroupMembersPage(groupId: s.pathParameters['id']!)),
      route('/groups/:id/invites', (s) => GroupInvitesPage(groupId: s.pathParameters['id']!)),
      route('/groups/:id/chat', (s) => GroupChatPage(groupId: s.pathParameters['id']!)),

      // 设置
      route(Routes.profile, (_) => const ProfilePage()),
      route(Routes.appearance, (_) => const AppearancePage()),
      route(Routes.stats, (_) => const StatsPage()),
      route(Routes.sessions, (_) => const SessionsPage()),
      route(Routes.settingKeys, (_) => const SettingKeysPage()),
      route(Routes.about, (_) => const AboutPage()),
    ],
  );
});
