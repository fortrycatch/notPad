import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design.dart';

/// 底部导航的 5 个一级入口。顺序即 StatefulShellRoute 的 branch 顺序。
enum HomeTab {
  home('首页', Icons.home_outlined, Icons.home_rounded),
  notes('笔记', Icons.sticky_note_2_outlined, Icons.sticky_note_2_rounded),
  todos('待办', Icons.check_circle_outline_rounded, Icons.check_circle_rounded),
  library('资料库', Icons.folder_open_outlined, Icons.folder_rounded),
  me('我的', Icons.person_outline_rounded, Icons.person_rounded);

  const HomeTab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 再次点击当前 tab 时递增，页面可监听它来「滚动到顶部」。
final tabReselectProvider = StateProvider<({HomeTab tab, int tick})>(
  (ref) => (tab: HomeTab.home, tick: 0),
);

/// 页面监听「再次点击 tab」并滚回顶部的便捷方法：
///
/// ```dart
/// ref.listen(tabReselectProvider, (_, next) {
///   if (next.tab == HomeTab.notes) scrollToTop(_scrollController);
/// });
/// ```
void scrollToTop(ScrollController controller) {
  if (!controller.hasClients) return;
  controller.animateTo(0, duration: Motion.medium4, curve: Motion.emphasized);
}
