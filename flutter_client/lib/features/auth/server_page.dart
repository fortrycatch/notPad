import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api.dart';
import '../../core/design.dart';
import '../../core/trpc.dart';
import '../../providers/session.dart';
import '../../widgets/widgets.dart';
import '../settings/settings_common.dart';

class ServerPage extends ConsumerStatefulWidget {
  const ServerPage({super.key});

  @override
  ConsumerState<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends ConsumerState<ServerPage> {
  late final TextEditingController _controller;
  bool _saving = false;
  bool _testing = false;
  _TestResult? _testResult;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(sessionProvider).baseUrl);
    _controller.addListener(() {
      if (_testResult != null) {
        setState(() => _testResult = null);
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _normalizedUrl => _controller.text.trim().replaceAll(RegExp(r'/+$'), '');

  bool get _isValidUrl {
    final uri = Uri.tryParse(_normalizedUrl);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _testConnection() async {
    if (!_isValidUrl || _testing) {
      showMessage(context, '请输入有效的 http:// 或 https:// 服务器地址');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final watch = Stopwatch()..start();
    try {
      final probe = Api(
        TrpcClient(
          getBaseUrl: () => _normalizedUrl,
          getToken: () => null,
          getGroupId: () => null,
        ),
      );
      await probe.publicMediaHost();
      watch.stop();
      Haptics.success();
      if (mounted) {
        setState(() {
          _testResult = _TestResult(
            ok: true,
            elapsedMs: watch.elapsedMilliseconds,
            message: '连接成功',
          );
        });
      }
    } catch (error) {
      watch.stop();
      Haptics.medium();
      if (mounted) {
        setState(() {
          _testResult = _TestResult(
            ok: false,
            elapsedMs: watch.elapsedMilliseconds,
            message: friendlyError(error),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_isValidUrl) {
      showMessage(context, '请输入有效的 http:// 或 https:// 服务器地址');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await ref.read(sessionProvider.notifier).setBaseUrl(_normalizedUrl);
      Haptics.success();
      if (mounted) {
        showMessage(context, '服务器地址已保存');
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _applyPreset(String url) {
    Haptics.tap();
    _controller.text = url;
    _controller.selection = TextSelection.collapsed(offset: url.length);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isOfficial = _normalizedUrl.toLowerCase() == officialBaseUrl.toLowerCase();

    return Scaffold(
      appBar: AppBar(title: const Text('服务器地址')),
      body: SafeArea(
        top: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.xxl),
          children: [
            const InfoBanner(
              icon: Icons.dns_outlined,
              text: '支持连接官方服务或自托管的 notPad 实例。切换后请先测试连接确认可用。',
            ),
            Gaps.v16,
            TextField(
              controller: _controller,
              enabled: !_saving && !_testing,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _testConnection(),
              decoration: InputDecoration(
                labelText: '服务器地址',
                hintText: officialBaseUrl,
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        onPressed: _saving || _testing ? null : _controller.clear,
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            Gaps.v16,
            SectionHeader(
              title: '预设服务器',
              padding: const EdgeInsets.fromLTRB(Gaps.xs, 0, Gaps.xs, Gaps.sm),
            ),
            Card(
              child: ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: Radii.mdAll,
                  ),
                  child: Icon(
                    Icons.cloud_done_outlined,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                title: const Text('官方服务器'),
                subtitle: const Text(officialBaseUrl),
                trailing: isOfficial
                    ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                    : TextButton(
                        onPressed: _saving || _testing
                            ? null
                            : () => _applyPreset(officialBaseUrl),
                        child: const Text('使用'),
                      ),
                onTap: _saving || _testing ? null : () => _applyPreset(officialBaseUrl),
              ),
            ),
            Gaps.v16,
            AnimatedSize(
              duration: Motion.medium1,
              curve: Motion.emphasized,
              child: _testResult == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.lg),
                      child: _TestResultBanner(result: _testResult!),
                    ),
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testing || _saving || !_isValidUrl ? null : _testConnection,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: _testing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check_rounded),
                    label: Text(_testing ? '测试中…' : '测试连接'),
                  ),
                ),
                Gaps.h12,
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving || _testing || !_isValidUrl ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.check_rounded),
                    label: const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TestResult {
  const _TestResult({
    required this.ok,
    required this.elapsedMs,
    required this.message,
  });

  final bool ok;
  final int elapsedMs;
  final String message;
}

class _TestResultBanner extends StatelessWidget {
  const _TestResultBanner({required this.result});

  final _TestResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = result.ok ? scheme.primaryContainer : scheme.errorContainer;
    final fg = result.ok ? scheme.onPrimaryContainer : scheme.onErrorContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
      decoration: BoxDecoration(color: bg, borderRadius: Radii.mdAll),
      child: Row(
        children: [
          Icon(
            result.ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
            color: fg,
          ),
          Gaps.h12,
          Expanded(
            child: Text(
              result.ok ? '服务器可达' : '连接失败：${result.message}',
              style: theme.textTheme.bodyMedium?.copyWith(color: fg),
            ),
          ),
          Gaps.h8,
          Text(
            '${result.elapsedMs} ms',
            style: theme.textTheme.labelMedium?.copyWith(
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
