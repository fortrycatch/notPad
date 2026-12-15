import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design.dart';
import '../../providers/lists.dart';
import '../../providers/shell.dart';
import '../../router/intent_listener.dart';

/// 应用主框架：底部 NavigationBar + 5 个一级页面（淡入切换，保留各自状态）。
class HomeShell extends ConsumerWidget {
  const HomeShell({
    super.key,
    required this.navigationShell,
    required this.children,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 预热群组列表（空间切换器 / 主题色依赖它）。
    ref.watch(groupsProvider);
    final invites = ref.watch(myInvitesProvider).valueOrNull?.length ?? 0;
    final index = navigationShell.currentIndex;
    final current = HomeTab.values[index];

    return IntentListener(
      child: PopScope(
        canPop: current == HomeTab.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) navigationShell.goBranch(HomeTab.home.index);
        },
        child: Scaffold(
          body: _FadeThroughStack(index: index, children: children),
          bottomNavigationBar: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (next) {
              if (next == index) {
                final notifier = ref.read(tabReselectProvider.notifier);
                notifier.state = (tab: current, tick: notifier.state.tick + 1);
                navigationShell.goBranch(next, initialLocation: true);
                return;
              }
              navigationShell.goBranch(next);
            },
            destinations: [
              for (final tab in HomeTab.values)
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: tab == HomeTab.me && invites > 0,
                    smallSize: 8,
                    child: Icon(tab.icon),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: tab == HomeTab.me && invites > 0,
                    smallSize: 8,
                    child: Icon(tab.selectedIcon),
                  ),
                  label: tab.label,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Material 「Fade through」：新页面淡入并从 92% 缩放到 100%，旧页面立即淡出。
class _FadeThroughStack extends StatefulWidget {
  const _FadeThroughStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_FadeThroughStack> createState() => _FadeThroughStackState();
}

class _FadeThroughStackState extends State<_FadeThroughStack>
    with TickerProviderStateMixin {
  late final List<AnimationController> _controllers = [
    for (var i = 0; i < widget.children.length; i++)
      AnimationController(
        vsync: this,
        duration: Motion.medium2,
        value: i == widget.index ? 1 : 0,
      ),
  ];

  @override
  void didUpdateWidget(covariant _FadeThroughStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _controllers[oldWidget.index].value = 0;
      _controllers[widget.index].forward(from: 0);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [for (var i = 0; i < widget.children.length; i++) _branch(i)],
    );
  }

  Widget _branch(int i) {
    final active = i == widget.index;
    final animation = CurvedAnimation(
      parent: _controllers[i],
      curve: Motion.emphasizedDecelerate,
    );
    return Offstage(
      offstage: !active && _controllers[i].value == 0,
      child: TickerMode(
        enabled: active,
        child: IgnorePointer(
          ignoring: !active,
          child: FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween(begin: 0.96, end: 1.0).animate(animation),
              child: widget.children[i],
            ),
          ),
        ),
      ),
    );
  }
}
