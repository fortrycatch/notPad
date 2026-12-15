import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design.dart';
import '../../providers/session.dart';
import '../../router/routes.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_widgets.dart';
import 'settings_common.dart';

const _appVersion = '1.0.0';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _openWeb(BuildContext context, String baseUrl) async {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null) {
      showMessage(context, '服务器地址无效');
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        showMessage(context, '无法打开浏览器');
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = ref.watch(sessionProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('关于 notPad')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xl, Gaps.page, Gaps.xxl),
          children: [
            FadeSlideIn(
              index: 0,
              child: Column(
                children: [
                  const BrandLogo(size: 80),
                  Gaps.v16,
                  Text(
                    'notPad',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Gaps.v4,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Gaps.md,
                      vertical: Gaps.xs,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: Radii.xlAll,
                    ),
                    child: Text(
                      '版本 $_appVersion',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Gaps.v12,
                  Text(
                    '笔记、待办、书签、图床与文件网盘一体化协作空间',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Gaps.v24,
            FadeSlideIn(
              index: 1,
              child: SettingsGroup(
                children: [
                  ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: const Text('当前服务器'),
                    subtitle: Text(
                      session.baseUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(Routes.server),
                    onLongPress: () {
                      Haptics.tap();
                      Clipboard.setData(ClipboardData(text: session.baseUrl));
                      showMessage(context, '已复制服务器地址');
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.open_in_browser_rounded),
                    title: const Text('打开 Web 版'),
                    subtitle: Text(
                      hostOf(session.baseUrl) ?? session.baseUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openWeb(context, session.baseUrl),
                  ),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('开源许可'),
                    subtitle: const Text('查看第三方开源组件许可协议'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'notPad',
                      applicationVersion: _appVersion,
                      applicationIcon: const Padding(
                        padding: EdgeInsets.only(top: Gaps.md, bottom: Gaps.sm),
                        child: BrandLogo(size: 56),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
