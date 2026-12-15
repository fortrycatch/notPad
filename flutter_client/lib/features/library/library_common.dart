import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design.dart';
import '../../widgets/widgets.dart';

/// 列表底部留白：给 FAB 与导航栏让出空间。
const double libraryBottomPadding = 104;

/// 资料库通用排序选项（书签 / 图片 / 网盘后端一致）。
const librarySorts = <(String, String, IconData)>[
  ('time_desc', '最新', Icons.arrow_downward_rounded),
  ('time', '最早', Icons.arrow_upward_rounded),
  ('name', '名称', Icons.sort_by_alpha_rounded),
];

String sortLabelOf(String sort) =>
    librarySorts.firstWhere((s) => s.$1 == sort, orElse: () => librarySorts.first).$2;

/// 排序菜单项（配合 PopupMenuButton 使用）。
List<PopupMenuEntry<String>> sortMenuItems(String current) => [
      for (final (value, label, icon) in librarySorts)
        CheckedPopupMenuItem<String>(
          value: 'sort:$value',
          checked: current == value,
          child: Row(
            children: [
              Icon(icon, size: 18),
              Gaps.h12,
              Text('按$label'),
            ],
          ),
        ),
    ];

/// 复制文本到剪贴板并提示。
Future<void> copyText(BuildContext context, String text, {String message = '已复制链接'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  Haptics.light();
  if (context.mounted) showMessage(context, message);
}

/// 调起系统分享。
Future<void> shareLink(BuildContext context, String url, {String? subject}) async {
  try {
    await SharePlus.instance.share(ShareParams(text: url, subject: subject));
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

/// 用外部应用（浏览器 / 其他应用）打开链接。
Future<void> openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme) {
    showMessage(context, '链接无效');
    return;
  }
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) showMessage(context, '没有可以打开此链接的应用');
  } catch (_) {
    if (context.mounted) showMessage(context, '没有可以打开此链接的应用');
  }
}

/// 整页状态（空 / 错误 / 骨架）在 CustomScrollView 中占满剩余空间，仍可下拉刷新。
class SliverFillState extends StatelessWidget {
  const SliverFillState({super.key, required this.child, this.scrollBody = false});

  final Widget child;

  /// 子组件自身可滚动（如骨架列表）时设为 true。
  final bool scrollBody;

  @override
  Widget build(BuildContext context) {
    if (scrollBody) {
      return SliverFillRemaining(hasScrollBody: true, child: child);
    }
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: libraryBottomPadding),
        child: child,
      ),
    );
  }
}

/// 横向可滚动的 chips 行。
class ChipsRow extends StatelessWidget {
  const ChipsRow({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding ?? const EdgeInsets.symmetric(horizontal: Gaps.page),
        itemCount: children.length,
        separatorBuilder: (_, _) => Gaps.h8,
        itemBuilder: (_, index) => Center(child: children[index]),
      ),
    );
  }
}

/// 无限滚动：接近底部时触发 [onLoadMore]。
class LoadMoreListener extends StatelessWidget {
  const LoadMoreListener({super.key, required this.onLoadMore, required this.child, this.threshold = 600});

  final VoidCallback onLoadMore;
  final Widget child;
  final double threshold;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.metrics.maxScrollExtent > 0 &&
            notification.metrics.extentAfter < threshold) {
          onLoadMore();
        }
        return false;
      },
      child: child,
    );
  }
}

/// NestedScrollView 中的下拉刷新：指示器避开吸顶的 AppBar + TabBar。
///
/// 通过帧后回调同步 `SliverOverlapAbsorberHandle.layoutExtent`，
/// 避免在 layout/build 阶段同步触发 `setState`。
class NestedRefresh extends StatefulWidget {
  const NestedRefresh({super.key, required this.onRefresh, required this.child, this.nested = true});

  final Future<void> Function() onRefresh;
  final Widget child;
  final bool nested;

  @override
  State<NestedRefresh> createState() => _NestedRefreshState();
}

class _NestedRefreshState extends State<NestedRefresh> {
  SliverOverlapAbsorberHandle? _handle;
  double _edgeOffset = 0;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.nested) {
      _detach();
      return;
    }
    final next = NestedScrollView.sliverOverlapAbsorberHandleFor(context);
    if (next == _handle) return;
    _detach();
    _handle = next..addListener(_onHandleChanged);
    _edgeOffset = next.layoutExtent ?? 0;
  }

  void _detach() {
    _handle?.removeListener(_onHandleChanged);
    _handle = null;
  }

  void _onHandleChanged() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final next = _handle?.layoutExtent ?? 0;
      if ((next - _edgeOffset).abs() > 0.5) {
        setState(() => _edgeOffset = next);
      }
    });
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      edgeOffset: widget.nested ? _edgeOffset : 0,
      onRefresh: widget.onRefresh,
      child: widget.child,
    );
  }
}

/// 下拉刷新时调用 provider 的 refresh，失败提示但保留旧数据。
Future<void> guardedRefresh(BuildContext context, Future<void> Function() refresh) async {
  try {
    await refresh();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}
