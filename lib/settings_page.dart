import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// 设置页：应用信息、开源协议、第三方许可、隐私与免责声明
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static const String appVersion = '0.1.1';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          const SizedBox(height: 12),
          const ListTile(
            leading: Icon(Icons.multitrack_audio, size: 36),
            title: Text('SimpleListening'),
            subtitle: Text('实时音频广播 · 局域网系统音频共享'),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            subtitle: Text('版本 $appVersion\n'
                '捕获设备播放声，经局域网分享给浏览器或桌面播放器。'),
            isThreeLine: true,
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('本项目开源协议'),
            subtitle: const Text('Apache License 2.0'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openAssetText(
              context,
              title: 'Apache License 2.0',
              assetPath: 'LICENSE',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.assignment_outlined),
            title: const Text('NOTICE 归属声明'),
            subtitle: const Text('Apache License 2.0 要求的版权与归属声明'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openAssetText(
              context,
              title: 'NOTICE',
              assetPath: 'NOTICE',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.library_books_outlined),
            title: const Text('第三方开源许可'),
            subtitle: const Text('Flutter、path_provider、Python 播放器依赖等'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openAssetText(
              context,
              title: '第三方开源声明',
              assetPath: 'THIRD_PARTY_NOTICES.md',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.balance_outlined),
            title: const Text('Apache License 2.0（第三方组件）'),
            subtitle: const Text('websocket-client 等依赖使用'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openAssetText(
              context,
              title: 'Apache License 2.0',
              assetPath: 'LICENSES/Apache-2.0.txt',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Flutter 开源许可证'),
            subtitle: const Text('查看所有 Dart / Flutter 依赖的许可证'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'SimpleListening',
              applicationVersion: appVersion,
              applicationLegalese:
                  'Copyright (c) 2026 Wtoy-deep\n'
                  '本项目基于 Apache License 2.0 开源。',
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('隐私与使用说明'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showInfoDialog(
              context,
              title: '隐私与使用说明',
              content: '• 音频仅在您主动开启直播时采集，并仅发送到同一局域网内的接收端。\n\n'
                  '• Android 的 MediaProjection 授权仅用于捕获音频，本应用不录制、不上传屏幕画面。\n\n'
                  '• 「开始录音」仅开启/关闭麦克风混音广播，当前版本不保存音频文件。\n\n'
                  '• 服务默认监听 TCP 8080，无身份验证、无加密。请勿在公共 Wi-Fi 或不受信任的网络中开启。\n\n'
                  '• 部分应用可能因版权或隐私策略禁止系统音频被捕获，这属于系统限制。\n\n'
                  '• 请勿用于未经授权的录音、传播侵权内容或侵犯他人隐私。',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('免责声明'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showInfoDialog(
              context,
              title: '免责声明',
              content: '本软件按“现状”提供，不附带任何明示或默示担保。\n\n'
                  '在任何情况下，作者或版权持有人均不对因使用本软件而产生的任何索赔、损害或其他责任负责。\n\n'
                  '使用者应确保拥有捕获、传输和播放相关音频的合法权利，并自行遵守所在地区的法律法规。',
            ),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Apache License 2.0 · Copyright © 2026 Wtoy-deep',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _openAssetText(
    BuildContext context, {
    required String title,
    required String assetPath,
  }) async {
    String text;
    try {
      text = await rootBundle.loadString(assetPath);
    } catch (e) {
      text = '无法加载许可文件：$assetPath\n\n$e';
    }
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _LicenseTextPage(title: title, text: text),
      ),
    );
  }

  void _showInfoDialog(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(content)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _LicenseTextPage extends StatelessWidget {
  final String title;
  final String text;

  const _LicenseTextPage({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Scrollbar(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SelectableText(
            text,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}
