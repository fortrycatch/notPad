import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'routes.dart';

/// 接收 Android 系统分享与桌面快捷方式（见 MainActivity.kt）。
///
/// - 分享链接 → 新建书签；分享文字 → 新建笔记
/// - 快捷方式：新建笔记 / 我的待办 / 搜索
class IntentListener extends StatefulWidget {
  const IntentListener({super.key, required this.child});

  final Widget child;

  @override
  State<IntentListener> createState() => _IntentListenerState();
}

class _IntentListenerState extends State<IntentListener> {
  static const _channel = MethodChannel('notpad/intent');

  @override
  void initState() {
    super.initState();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIntent') _handle(call.arguments);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final initial = await _channel.invokeMethod<Object?>(
          'getInitialIntent',
        );
        if (initial != null) _handle(initial);
      } on PlatformException catch (_) {
      } on MissingPluginException catch (_) {}
    });
  }

  @override
  void dispose() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  void _handle(Object? raw) {
    if (!mounted || raw is! Map) return;
    final action = raw['action']?.toString();
    final router = GoRouter.of(context);
    if (action == 'shortcut') {
      switch (raw['target']?.toString()) {
        case 'new-note':
          router.push(Routes.noteNew);
        case 'todos':
          router.go(Routes.todos);
        case 'search':
          router.push(Routes.search);
      }
      return;
    }
    if (action == 'share') {
      final text = (raw['text']?.toString() ?? '').trim();
      final subject = (raw['subject']?.toString() ?? '').trim();
      if (text.isEmpty) return;
      final url = RegExp(r'https?://[^\s]+').firstMatch(text)?.group(0);
      // 文本基本就是一个链接（允许带标题）→ 书签
      if (url != null && text.replaceFirst(url, '').trim().length <= 80) {
        router.push(Routes.bookmarkNew, extra: url);
      } else {
        router.push(
          Routes.noteNew,
          extra: NoteDraft(title: subject, content: text),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
