import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/design.dart';
import '../../models/models.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import 'search_results.dart';

const _recentSearchesKey = 'global_recent_searches';
const _maxRecentSearches = 10;

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _debouncer = Debouncer(const Duration(milliseconds: 300));

  List<String> _history = const [];
  String _activeQuery = '';
  String _resultQuery = '';
  GlobalSearchResult? _result;
  Object? _error;
  bool _loading = false;
  bool _hasText = false;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _loadHistory();
  }

  @override
  void dispose() {
    _debouncer.dispose();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ─── 最近搜索（SharedPreferences，最多 10 条） ─────────────

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_recentSearchesKey) ?? const <String>[];
    if (!mounted) return;
    setState(() => _history = saved.take(_maxRecentSearches).toList());
  }

  Future<void> _saveHistory(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    final next = [
      q,
      for (final item in _history)
        if (item != q) item,
    ].take(_maxRecentSearches).toList();
    if (mounted) setState(() => _history = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentSearchesKey, next);
  }

  Future<void> _removeHistoryItem(String term) async {
    Haptics.tap();
    final next = _history.where((item) => item != term).toList();
    setState(() => _history = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentSearchesKey, next);
  }

  Future<void> _clearHistory() async {
    Haptics.light();
    setState(() => _history = const []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_recentSearchesKey);
  }

  // ─── 搜索逻辑（300ms 去抖 + 递增请求序号防乱序） ──────────

  void _onTextChanged() {
    final text = _controller.text;
    final trimmed = text.trim();
    final hasText = text.isNotEmpty;

    if (trimmed.isEmpty) {
      _debouncer.dispose();
      _requestSeq++;
      setState(() {
        _hasText = hasText;
        _activeQuery = '';
        _resultQuery = '';
        _result = null;
        _error = null;
        _loading = false;
      });
      return;
    }

    if (trimmed == _activeQuery && _hasText == hasText) return;

    // 取消尚未执行的去抖并使在途旧请求失效。
    _debouncer.dispose();
    _requestSeq++;
    setState(() {
      _hasText = hasText;
      _loading = false;
    });
    _debouncer(() => _runSearch(trimmed));
  }

  Future<void> _runSearch(String query, {bool force = false}) async {
    _debouncer.dispose();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    if (!force && trimmed == _activeQuery && _result != null && _error == null && !_loading) {
      return;
    }

    final seq = ++_requestSeq;
    setState(() {
      _activeQuery = trimmed;
      _loading = true;
      _error = null;
    });

    try {
      final result = await ref.read(apiProvider).globalSearch(trimmed, limitPerType: 8);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _result = result;
        _resultQuery = trimmed;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _result = null;
        _resultQuery = '';
        _error = error;
        _loading = false;
      });
    }
  }

  void _submitSearch(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    _debouncer.dispose();
    _saveHistory(trimmed);
    _runSearch(trimmed, force: true);
  }

  void _selectHistory(String term) {
    Haptics.tap();
    _debouncer.dispose();
    _controller.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _focusNode.unfocus();
    _saveHistory(term);
    _runSearch(term, force: true);
  }

  void _clearInput() {
    Haptics.tap();
    _controller.clear();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => s.groupId), (_, _) {
      final q = _controller.text.trim();
      if (q.isNotEmpty) _runSearch(q, force: true);
    });

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final space = currentSpaceOf(ref);
    final trimmedInput = _controller.text.trim();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          focusNode: _focusNode,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: _submitSearch,
          style: theme.textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: '搜索笔记、待办、书签、文件…',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: Gaps.md),
            hintStyle: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        actions: [
          AnimatedSwitcher(
            duration: Motion.short3,
            child: _hasText
                ? IconButton(
                    key: const ValueKey('clear'),
                    tooltip: '清除',
                    onPressed: _clearInput,
                    icon: const Icon(Icons.close_rounded),
                  )
                : const SizedBox(key: ValueKey('empty'), width: Gaps.sm),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _loading
              ? const LinearProgressIndicator(minHeight: 3)
              : Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      body: AnimatedSwitcher(
        duration: Motion.short4,
        switchInCurve: Motion.emphasizedDecelerate,
        switchOutCurve: Motion.emphasizedAccelerate,
        child: _buildBody(context, trimmedInput: trimmedInput, spaceName: space.name, personal: space.personal),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required String trimmedInput,
    required String spaceName,
    required bool personal,
  }) {
    if (trimmedInput.isEmpty) {
      return _SearchIdleView(
        key: const ValueKey('idle'),
        spaceName: spaceName,
        personal: personal,
        history: _history,
        onSelect: _selectHistory,
        onRemove: _removeHistoryItem,
        onClearAll: _clearHistory,
      );
    }

    if (_error != null) {
      return KeyedSubtree(
        key: const ValueKey('error'),
        child: ErrorView(
          error: _error!,
          onRetry: () => _runSearch(_activeQuery.isEmpty ? trimmedInput : _activeQuery, force: true),
        ),
      );
    }

    final result = _result;
    if (result == null || result.isEmpty) {
      if (_loading) {
        return const SkeletonList(key: ValueKey('loading'), count: 5);
      }
      if (result != null && _resultQuery == trimmedInput) {
        return EmptyView(
          key: ValueKey('empty-$_resultQuery'),
          icon: Icons.search_off_rounded,
          title: '没有找到 “$_resultQuery”',
          message: '换个关键词试试，或切换到其他空间',
        );
      }
      return const SizedBox.shrink(key: ValueKey('waiting'));
    }

    return SearchResultList(
      key: ValueKey('results-$_resultQuery'),
      query: _resultQuery,
      result: result,
      onBeforeNavigate: () => _saveHistory(_resultQuery),
    );
  }
}

/// 未输入关键词时的视图：当前空间提示 + 最近搜索记录。
class _SearchIdleView extends StatelessWidget {
  const _SearchIdleView({
    super.key,
    required this.spaceName,
    required this.personal,
    required this.history,
    required this.onSelect,
    required this.onRemove,
    required this.onClearAll,
  });

  final String spaceName;
  final bool personal;
  final List<String> history;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onRemove;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (history.isEmpty) {
      return EmptyView(
        icon: Icons.search_rounded,
        title: '在 $spaceName 中搜索',
        message: '支持搜索笔记、闪念、待办、书签、文件与图片',
        compact: true,
      );
    }

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Gaps.lg),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.page, Gaps.xs),
          child: Row(
            children: [
              Icon(
                personal ? Icons.person_outline_rounded : Icons.groups_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              Gaps.h8,
              Expanded(
                child: Text(
                  '在 $spaceName 中搜索',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        SectionHeader(
          title: '最近搜索',
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.md, Gaps.sm, Gaps.xs),
          action: TextButton(
            onPressed: onClearAll,
            child: const Text('清空'),
          ),
        ),
        for (final term in history)
          ListTile(
            leading: Icon(Icons.history_rounded, color: scheme.onSurfaceVariant),
            title: Text(term, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              tooltip: '删除记录',
              icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
              onPressed: () => onRemove(term),
            ),
            onTap: () => onSelect(term),
          ),
      ],
    );
  }
}
