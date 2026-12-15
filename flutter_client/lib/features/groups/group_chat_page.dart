import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/design.dart';
import '../../core/format.dart';
import '../../core/trpc.dart';
import '../../models/models.dart';
import '../../providers/lists.dart';
import '../../providers/session.dart';
import '../../providers/theme.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';

const _chatPageSize = 50;
final _timeFormat = DateFormat('HH:mm');

enum _SseState { connecting, connected, reconnecting, disconnected }

class GroupChatPage extends ConsumerStatefulWidget {
  const GroupChatPage({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends ConsumerState<GroupChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  final List<ChatMessage> _messages = [];
  final Set<String> _messageIds = {};

  bool _loading = true;
  Object? _loadError;
  bool _loadingMore = false;
  Object? _loadMoreError;
  bool _hasMore = true;
  bool _sending = false;
  int _unreadCount = 0;

  _SseState _sseState = _SseState.connecting;
  bool _disposed = false;
  bool _hasConnectedOnce = false;
  int _connectSeq = 0;
  int _reconnectAttempt = 0;
  CancelToken? _sseCancel;
  StreamSubscription<String>? _sseSub;
  Timer? _reconnectTimer;

  bool get _hasDraft => _input.text.trim().isNotEmpty;

  bool get _isNearBottom => !_scroll.hasClients || _scroll.offset <= 80;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _scroll.addListener(_onScroll);
    _bootstrap();
  }

  @override
  void dispose() {
    _disposed = true;
    _connectSeq++;
    _closeSse();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.offset <= 60 && _unreadCount > 0) {
      setState(() => _unreadCount = 0);
    }
    if (_hasMore &&
        !_loadingMore &&
        _loadMoreError == null &&
        _scroll.position.maxScrollExtent > 0 &&
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 140) {
      _loadOlder();
    }
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final items = await ref.read(apiProvider).groupChat.list(
            groupId: widget.groupId,
            limit: _chatPageSize,
          );
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(items);
        _messageIds
          ..clear()
          ..addAll(items.map((m) => m.id));
        _hasMore = items.length >= _chatPageSize;
        _loading = false;
      });
      _connectSse();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingMore || !_hasMore || _messages.isEmpty) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final older = await ref.read(apiProvider).groupChat.list(
            groupId: widget.groupId,
            beforeId: _messages.first.id,
            limit: _chatPageSize,
          );
      if (!mounted) return;
      final unique = older.where((m) => _messageIds.add(m.id)).toList();
      setState(() {
        if (unique.isNotEmpty) {
          _messages.insertAll(0, unique);
        }
        _hasMore = older.length >= _chatPageSize;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = error;
      });
    }
  }

  Future<void> _backfillLatest() async {
    try {
      final latest = await ref.read(apiProvider).groupChat.list(
            groupId: widget.groupId,
            limit: _chatPageSize,
          );
      if (!mounted || _disposed) return;
      final added = latest.where((m) => _messageIds.add(m.id)).toList();
      if (added.isEmpty) return;
      final nearBottom = _isNearBottom;
      final myId = ref.read(sessionProvider).user?.id;
      final addedOthers = added.where((m) => m.userId != myId).length;
      setState(() {
        _messages.addAll(added);
        _messages.sort((a, b) {
          final cmp = a.createdAt.compareTo(b.createdAt);
          return cmp != 0 ? cmp : a.id.compareTo(b.id);
        });
        if (!nearBottom && addedOthers > 0) {
          _unreadCount += addedOthers;
        }
      });
    } catch (_) {
      // 补拉失败不影响主流程。
    }
  }

  void _closeSse() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _sseSub?.cancel();
    _sseSub = null;
    if (_sseCancel != null && !_sseCancel!.isCancelled) {
      _sseCancel!.cancel('closed');
    }
    _sseCancel = null;
  }

  void _scheduleReconnect(int seq) {
    if (_disposed || seq != _connectSeq) return;
    final delayMs = math.min(2000 * (1 << _reconnectAttempt.clamp(0, 4)), 30000);
    _reconnectAttempt++;
    if (mounted) {
      setState(() => _sseState = _SseState.reconnecting);
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!_disposed && seq == _connectSeq) {
        _connectSse();
      }
    });
  }

  Future<void> _connectSse() async {
    _closeSse();
    if (_disposed) return;
    final seq = ++_connectSeq;
    final session = ref.read(sessionProvider);
    if (session.token == null || session.token!.isEmpty) return;

    if (mounted) {
      setState(() {
        _sseState = _hasConnectedOnce ? _SseState.reconnecting : _SseState.connecting;
      });
    }

    try {
      final api = ref.read(apiProvider);
      final ticket = await api.groupChat.createStreamTicket(widget.groupId);
      if (_disposed || seq != _connectSeq) return;

      final cancel = CancelToken();
      _sseCancel = cancel;
      final base = session.baseUrl.replaceAll(RegExp(r'/+$'), '');
      final response = await api.client.raw.get<ResponseBody>(
        '$base/api/group-chat/stream',
        queryParameters: {'ticket': ticket},
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
          headers: const {
            'accept': 'text/event-stream',
            'cache-control': 'no-cache',
          },
          validateStatus: (status) => status != null && status >= 200 && status < 300,
        ),
        cancelToken: cancel,
      );
      if (_disposed || seq != _connectSeq) return;

      final stream = response.data?.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      if (stream == null) {
        _scheduleReconnect(seq);
        return;
      }

      final wasReconnect = _hasConnectedOnce;
      _hasConnectedOnce = true;
      _reconnectAttempt = 0;
      if (mounted) {
        setState(() => _sseState = _SseState.connected);
      }
      if (wasReconnect) {
        _backfillLatest();
      }

      _sseSub = stream.listen(
        _handleSseLine,
        onError: (_) {
          if (!_disposed && seq == _connectSeq) {
            _scheduleReconnect(seq);
          }
        },
        onDone: () {
          if (!_disposed && seq == _connectSeq) {
            _scheduleReconnect(seq);
          }
        },
        cancelOnError: true,
      );
    } on TrpcException catch (error) {
      if (_disposed || seq != _connectSeq) return;
      if (error.isUnauthorized || error.code == 'FORBIDDEN') {
        if (mounted) setState(() => _sseState = _SseState.disconnected);
        return;
      }
      _scheduleReconnect(seq);
    } on DioException catch (error) {
      if (_disposed || seq != _connectSeq) return;
      if (error.type == DioExceptionType.cancel) return;
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        if (mounted) setState(() => _sseState = _SseState.disconnected);
        return;
      }
      _scheduleReconnect(seq);
    } catch (_) {
      if (_disposed || seq != _connectSeq) return;
      _scheduleReconnect(seq);
    }
  }

  void _handleSseLine(String line) {
    if (!line.startsWith('data:')) return;
    final raw = line.substring(5).trim();
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['type'] == 'message' && decoded['message'] != null) {
        final message = ChatMessage.fromJson(decoded['message']);
        _onIncomingMessage(message);
      }
    } catch (_) {
      // 忽略非 JSON 心跳或格式异常行。
    }
  }

  void _onIncomingMessage(ChatMessage message) {
    if (!mounted || _disposed) return;
    if (!_messageIds.add(message.id)) return;

    final nearBottom = _isNearBottom;
    final myId = ref.read(sessionProvider).user?.id;
    final isMine = message.userId == myId;

    setState(() {
      _messages.add(message);
      if (!nearBottom && !isMine) {
        _unreadCount++;
      }
    });

    if (nearBottom || isMine) {
      _scrollToBottom(animated: true);
    }
  }

  void _scrollToBottom({bool animated = true}) {
    if (_unreadCount > 0) {
      setState(() => _unreadCount = 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (animated) {
        _scroll.animateTo(
          0,
          duration: Motion.medium2,
          curve: Motion.emphasized,
        );
      } else {
        _scroll.jumpTo(0);
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final message = await ref.read(apiProvider).groupChat.send(
            groupId: widget.groupId,
            content: text,
          );
      Haptics.light();
      if (!mounted) return;
      _input.clear();
      if (_messageIds.add(message.id)) {
        setState(() => _messages.add(message));
      }
      _scrollToBottom(animated: true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  List<_ChatEntry> _buildEntries() {
    final entries = <_ChatEntry>[];
    for (var i = 0; i < _messages.length; i++) {
      final msg = _messages[i];
      final prev = i > 0 ? _messages[i - 1] : null;
      final next = i < _messages.length - 1 ? _messages[i + 1] : null;

      if (prev == null || _isDifferentDay(prev.createdAt, msg.createdAt)) {
        entries.add(_DateEntry(msg.createdAt));
      }

      final sameAsPrev = prev != null &&
          prev.userId == msg.userId &&
          !_isDifferentDay(prev.createdAt, msg.createdAt) &&
          msg.createdAt.difference(prev.createdAt).inMinutes.abs() < 5;

      final sameAsNext = next != null &&
          next.userId == msg.userId &&
          !_isDifferentDay(msg.createdAt, next.createdAt) &&
          next.createdAt.difference(msg.createdAt).inMinutes.abs() < 5;

      entries.add(
        _MessageEntry(
          message: msg,
          isFirstInGroup: !sameAsPrev,
          isLastInGroup: !sameAsNext,
        ),
      );
    }
    return entries;
  }

  bool _isDifferentDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year != lb.year || la.month != lb.month || la.day != lb.day;
  }

  void _showMessageActions(ChatMessage message) {
    showActions(
      context,
      [
        SheetAction(
          icon: Icons.copy_rounded,
          label: '复制消息',
          onTap: () {
            Haptics.tap();
            Clipboard.setData(ClipboardData(text: message.content));
            showMessage(context, '已复制');
          },
        ),
      ],
      title: '${message.userName.isEmpty ? message.userId : message.userName} · ${formatDateTime(message.createdAt)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groupAsync = ref.watch(groupProvider(widget.groupId));
    final cachedGroup = ref
        .watch(groupsProvider)
        .valueOrNull
        ?.where((g) => g.id == widget.groupId)
        .firstOrNull;
    final group = groupAsync.valueOrNull ?? cachedGroup;
    final myId = ref.watch(sessionProvider).user?.id;
    final canPost = group?.role != 'viewer';

    final entries = _buildEntries();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            if (group != null) ...[
              GroupAvatar(
                name: group.name,
                color: parseHexColor(group.primaryColor),
                radius: 17,
              ),
              Gaps.h12,
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    group?.name ?? '群聊',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _ConnectionStatusText(state: _sseState),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '群组详情',
            onPressed: () => context.push(Routes.group(widget.groupId)),
            icon: const Icon(Icons.info_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                if (_loading)
                  const SkeletonList(leading: true, count: 6, card: false)
                else if (_loadError != null)
                  ErrorView(error: _loadError!, onRetry: _bootstrap)
                else if (entries.isEmpty)
                  EmptyView(
                    icon: Icons.forum_outlined,
                    title: '还没有消息',
                    message: canPost ? '发一条消息开启群组讨论吧' : '群组成员的讨论会实时显示在这里',
                  )
                else
                  ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(
                      Gaps.md,
                      Gaps.md,
                      Gaps.md,
                      Gaps.lg,
                    ),
                    itemCount: entries.length + 1,
                    itemBuilder: (context, index) {
                      if (index == entries.length) {
                        return _HistoryHeader(
                          loading: _loadingMore,
                          hasMore: _hasMore,
                          error: _loadMoreError,
                          onRetry: _loadOlder,
                        );
                      }
                      final entry = entries[entries.length - 1 - index];
                      return switch (entry) {
                        _DateEntry(:final date) => _DateDivider(date: date),
                        _MessageEntry() => _ChatBubbleRow(
                            entry: entry,
                            mine: entry.message.userId == myId,
                            onLongPress: () => _showMessageActions(entry.message),
                          ),
                      };
                    },
                  ),

                // 不在底部时的新消息浮动按钮
                Positioned(
                  right: Gaps.lg,
                  bottom: Gaps.md,
                  child: AnimatedSlide(
                    offset: _unreadCount > 0 ? Offset.zero : const Offset(0, 1.5),
                    duration: Motion.medium1,
                    curve: Motion.emphasized,
                    child: AnimatedOpacity(
                      opacity: _unreadCount > 0 ? 1 : 0,
                      duration: Motion.short4,
                      child: IgnorePointer(
                        ignoring: _unreadCount == 0,
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            Haptics.tap();
                            _scrollToBottom(animated: true);
                          },
                          style: FilledButton.styleFrom(
                            elevation: 2,
                            backgroundColor: scheme.primaryContainer,
                            foregroundColor: scheme.onPrimaryContainer,
                            padding: const EdgeInsets.symmetric(
                              horizontal: Gaps.md,
                              vertical: Gaps.sm,
                            ),
                          ),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                          label: Text(_unreadCount > 1 ? '$_unreadCount 条新消息' : '新消息'),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 底部输入栏 / 只读提示
          if (canPost)
            _ChatInputBar(
              controller: _input,
              canSend: _hasDraft && !_sending,
              sending: _sending,
              onSend: _send,
            )
          else
            _ReadOnlyBanner(),
        ],
      ),
    );
  }
}

sealed class _ChatEntry {
  const _ChatEntry();
}

class _DateEntry extends _ChatEntry {
  const _DateEntry(this.date);
  final DateTime date;
}

class _MessageEntry extends _ChatEntry {
  const _MessageEntry({
    required this.message,
    required this.isFirstInGroup,
    required this.isLastInGroup,
  });

  final ChatMessage message;
  final bool isFirstInGroup;
  final bool isLastInGroup;
}

class _ConnectionStatusText extends StatelessWidget {
  const _ConnectionStatusText({required this.state});

  final _SseState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color dotColor, String label) = switch (state) {
      _SseState.connected => (scheme.primary, '实时已连接'),
      _SseState.connecting => (scheme.outline, '连接中…'),
      _SseState.reconnecting => (scheme.tertiary, '重连中…'),
      _SseState.disconnected => (scheme.error, '连接已断开'),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ColorDot(color: dotColor, size: 6),
        Gaps.h4,
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _HistoryHeader extends StatelessWidget {
  const _HistoryHeader({
    required this.loading,
    required this.hasMore,
    required this.error,
    required this.onRetry,
  });

  final bool loading;
  final bool hasMore;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Gaps.md),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('加载更早消息失败，点击重试'),
          ),
        ),
      );
    }
    if (!hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Gaps.md),
        child: Center(
          child: Text(
            '已显示全部历史消息',
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
          ),
        ),
      );
    }
    return const SizedBox(height: Gaps.sm);
  }
}

class _DateDivider extends StatelessWidget {
  const _DateDivider({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gaps.md),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.xs),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: Radii.xlAll,
          ),
          child: Text(
            formatDayLabel(date),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatBubbleRow extends StatelessWidget {
  const _ChatBubbleRow({
    required this.entry,
    required this.mine,
    required this.onLongPress,
  });

  final _MessageEntry entry;
  final bool mine;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final msg = entry.message;
    final senderName = msg.userName.isNotEmpty ? msg.userName : msg.userId;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.74;

    final bubbleRadius = mine
        ? BorderRadius.only(
            topLeft: const Radius.circular(18),
            bottomLeft: const Radius.circular(18),
            topRight: Radius.circular(entry.isFirstInGroup ? 18 : 6),
            bottomRight: Radius.circular(entry.isLastInGroup ? 6 : 6),
          )
        : BorderRadius.only(
            topRight: const Radius.circular(18),
            bottomRight: const Radius.circular(18),
            topLeft: Radius.circular(entry.isFirstInGroup ? 18 : 6),
            bottomLeft: Radius.circular(entry.isLastInGroup ? 6 : 6),
          );

    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      child: Material(
        color: mine ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: bubbleRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              msg.content,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: mine ? scheme.onPrimaryContainer : scheme.onSurface,
                height: 1.4,
              ),
            ),
          ),
        ),
      ),
    );

    final timeLabel = entry.isLastInGroup
        ? Padding(
            padding: const EdgeInsets.only(top: Gaps.xs, left: Gaps.xs, right: Gaps.xs),
            child: Text(
              _timeFormat.format(msg.createdAt.toLocal()),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.outline,
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          )
        : const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: entry.isFirstInGroup ? Gaps.md : 3),
      child: mine
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [bubble, timeLabel],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 34,
                  child: entry.isFirstInGroup
                      ? Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: UserAvatar(
                            url: msg.userAvatar,
                            name: senderName,
                            radius: 17,
                          ),
                        )
                      : null,
                ),
                Gaps.h8,
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entry.isFirstInGroup)
                        Padding(
                          padding: const EdgeInsets.only(left: Gaps.xs, bottom: Gaps.xs),
                          child: Text(
                            senderName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      bubble,
                      timeLabel,
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _ChatInputBar extends StatelessWidget {
  const _ChatInputBar({
    required this.controller,
    required this.canSend,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool canSend;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, Gaps.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: '输入消息…',
                    counterText: '',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: Gaps.lg,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: Radii.xlAll,
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: Radii.xlAll,
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: Radii.xlAll,
                      borderSide: BorderSide(color: scheme.primary, width: 1.5),
                    ),
                  ),
                ),
              ),
              Gaps.h8,
              AnimatedScale(
                scale: canSend || sending ? 1.0 : 0.92,
                duration: Motion.short4,
                curve: Motion.emphasized,
                child: AnimatedContainer(
                  duration: Motion.short4,
                  curve: Motion.standard,
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: canSend || sending
                        ? scheme.primary
                        : scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: canSend ? onSend : null,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: Motion.short3,
                          child: sending
                              ? SizedBox(
                                  key: const ValueKey('sending'),
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: scheme.onPrimary,
                                  ),
                                )
                              : Icon(
                                  Icons.send_rounded,
                                  key: const ValueKey('send'),
                                  size: 20,
                                  color: canSend
                                      ? scheme.onPrimary
                                      : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.lg,
            vertical: Gaps.md,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              Gaps.h8,
              Text(
                '只读成员不能发言',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
