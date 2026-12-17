import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'services/audio_capture.dart';
import 'services/audio_server.dart';
import 'services/audio_recorder.dart';
import 'services/audio_mixer.dart';
import 'services/mic_capture.dart';
import 'settings_page.dart';

void main() {
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '实时音频广播',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const AudioHomePage(),
    );
  }
}

class AudioHomePage extends StatefulWidget {
  const AudioHomePage({super.key});

  @override
  State<AudioHomePage> createState() => _AudioHomePageState();
}

class _AudioHomePageState extends State<AudioHomePage> {
  final AudioCaptureService _capture = AudioCaptureService();
  final MicCaptureService _mic = MicCaptureService();
  late final AudioMixer _mixer;
  late final AudioBroadcastServer _server;
  late final AudioRecorder _recorder;

  bool _isLive = false;
  bool _isRecording = false;
  String? _serverUrl;
  String? _localIp;
  int _clientCount = 0;
  Duration _recordingDuration = Duration.zero;
  DateTime? _recordingStartTime;
  Timer? _durationTimer;
  String _captureSourceDisplay = 'none';
  String? _captureError;

  @override
  void initState() {
    super.initState();

    // mixer 绑定播放声和麦克风（默认 passthrough）
    _mixer = AudioMixer(_capture, _mic);
    _mixer.start();

    // server 和 recorder 都听 mixer 输出（单一路径，保证同步）
    _server = AudioBroadcastServer(
      () => _mixer.audioStream,
      capturingChecker: () => _capture.isCapturing,
    );
    _recorder = AudioRecorder(
      sourceStream: _mixer.audioStream,
      isActiveChecker: () => _capture.isCapturing,
    );

    _initLocalIp();

    // 监听捕获源变化（比如 Android 用户后来点了 MediaProjection 授权）
    _capture.onSourceChanged.listen((source) {
      if (mounted) setState(() => _captureSourceDisplay = source);
    });

    _capture.audioStream.listen((_) {
      if (mounted && _isLive && _captureSourceDisplay != _capture.captureSource) {
        setState(() => _captureSourceDisplay = _capture.captureSource);
      }
    });

    // 进入软件后提前申请权限，避免首次点击“开启直播”时才弹窗导致首次启动失败
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _capture.requestStartupPermission();
    });
  }

  Future<void> _initLocalIp() async {
    final ip = await AudioBroadcastServer.getLocalIp();
    setState(() => _localIp = ip);
  }

  /// 复制文本到剪贴板
  Future<void> _copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.green, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('已复制: $text')),
            ],
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _toggleLive() async {
    if (_isLive) {
      // 停止
      if (_isRecording) {
        await _stopRecording();
      }
      await _server.stop();
      await _capture.stop();
      setState(() {
        _isLive = false;
        _serverUrl = null;
        _clientCount = 0;
        _captureSourceDisplay = 'none';
        _captureError = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('直播已停止')),
        );
      }
    } else {
      // 启动服务器 —— 始终先把服务器跑起来
      bool ok = await _server.start();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('❌ 服务器启动失败，端口可能被占用'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      setState(() {
        _isLive = true;
        _serverUrl = _server.url;
        _captureSourceDisplay = 'none';
        _captureError = null;
      });
      await _initLocalIp();

      // 尝试启动音频捕获（Android 需要先授予 RECORD_AUDIO，再确认 MediaProjection）
      final captureOk = await _capture.start();

      if (!captureOk) {
        // 捕获失败 —— 服务器仍然运行，只是目前没有声音
        final err = _capture.lastError ?? '请检查音频权限或音频设备';
        if (mounted) {
          setState(() {
            _captureError = err;
            _captureSourceDisplay = _capture.captureSource;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ 服务器已开启，但音频捕获未就绪\n$err'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 6),
            ),
          );
        }
      } else {
        final source = _capture.captureSource;
        if (mounted) {
          setState(() {
            _captureError = null;
            _captureSourceDisplay = source;
          });
          final accessUrl = _localIp != null ? 'http://$_localIp:${_server.port}' : (_serverUrl ?? '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✅ 直播已开启\n捕获源: ${_sourceLabel(source)}\n局域网访问: $accessUrl'),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
    }
  }

  String _sourceLabel(String source) {
    switch (source) {
      case 'system_playback':
        return '🔊 设备播放声';
      case 'microphone':
        return '🎙️ 麦克风';
      case 'none':
        return '未捕获';
      default:
        return '正在初始化';
    }
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      await _stopRecording();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    if (!_isLive) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ 请先开启直播功能'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    // 1. 启动麦克风捕获
    final micOk = await _mic.start();
    if (!micOk) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('❌ 麦克风启动失败，请检查录音权限'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    // 2. 开启混音（过滤后的麦克风 + 播放声 → 一起广播）
    _mixer.enableMic();

    _recordingStartTime = DateTime.now();
    _recordingDuration = Duration.zero;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final start = _recordingStartTime;
      if (start != null && mounted) {
        setState(() => _recordingDuration = DateTime.now().difference(start));
      }
    });

    setState(() => _isRecording = true);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🎙️ 麦克风已开启\n播放声 + 你的声音 一起广播'),
          backgroundColor: Colors.orange,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _stopRecording() async {
    _durationTimer?.cancel();
    _durationTimer = null;
    _recordingStartTime = null;

    // 1. 关闭麦克风混音 → 回到纯播放声广播
    _mixer.disableMic();
    // 2. 停麦克风
    await _mic.stop();

    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🎙️ 麦克风已关闭 → 回到纯播放声广播'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _recorder.dispose();
    _server.dispose();
    _mixer.dispose();
    _mic.dispose();
    _capture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: '设置与开源许可',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsPage()),
              );
            },
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Theme.of(context).colorScheme.surface,
              Theme.of(context).colorScheme.surfaceContainerHighest,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // 标题
                    const Icon(Icons.multitrack_audio, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      '实时音频广播',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '捕获系统音频 · 局域网直播 · 麦克风混音',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),

                    // 状态卡片
                    _buildStatusCard(),
                    const SizedBox(height: 32),

                    // 直播按钮
                    _buildLiveButton(),
                    const SizedBox(height: 16),

                    // 录音按钮
                    _buildRecordButton(),
                    const SizedBox(height: 24),

                    // 底部信息
                    Text(
                      '音频参数: ${AudioCaptureService.sampleRate}Hz · '
                      '${AudioCaptureService.channels}声道 · s16le',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isLive
              ? Colors.green.withValues(alpha: 0.5)
              : Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isLive ? Colors.green : Colors.grey,
                  boxShadow: _isLive
                      ? [
                          BoxShadow(
                            color: Colors.green.withValues(alpha: 0.5),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _isLive ? '直播中' : '未开启',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (_isLive) ...[
            // 捕获源 —— 最重要的信息
            _buildSourceRow(),
            const SizedBox(height: 6),
            _buildCopyableRow('本机地址', _serverUrl ?? '-'),
            const SizedBox(height: 6),
            if (_localIp != null) ...[
              _buildCopyableRow('局域网访问', 'http://$_localIp:${_server.port}'),
              const SizedBox(height: 6),
            ],
            _buildInfoRow('客户端连接', '$_clientCount 个'),
          ],

          if (_isRecording) ...[
            const SizedBox(height: 8),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.red,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '录音中 ${_formatDuration(_recordingDuration)}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSourceRow() {
    final source = _captureSourceDisplay;
    final isSystemPlayback = source == 'system_playback';
    final isMic = source == 'microphone';

    late final String label;
    late final IconData icon;
    late final Color color;

    if (_isRecording) {
      // 只有点击“开始录音”后才混入麦克风
      label = isSystemPlayback ? '🔊 播放声 + 🎙️ 麦克风' : '🎙️ 麦克风（等待播放声）';
      icon = Icons.mic;
      color = Colors.orange;
    } else if (isSystemPlayback) {
      label = '🔊 设备播放声';
      icon = Icons.speaker;
      color = Colors.green;
    } else if (isMic) {
      // 正常流程不会出现；出现则说明捕获源异常
      label = '🎙️ 麦克风（异常）';
      icon = Icons.mic;
      color = Colors.red;
    } else if (_captureError != null) {
      label = '⚠️ 未捕获（检查授权）';
      icon = Icons.warning_amber;
      color = Colors.red;
    } else {
      // source == 'none' / 'unknown'：等待系统授权，绝不显示成麦克风
      label = '⏳ 等待系统授权（仅捕获播放声）';
      icon = Icons.hourglass_top;
      color = Colors.orange;
    }

    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(
            '捕获源',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                ),
          ),
        ),
      ],
    );
  }

  /// 可点击复制的信息行
  Widget _buildCopyableRow(String label, String value) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _copyToClipboard(value),
        borderRadius: BorderRadius.circular(6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 80,
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontFamily: 'monospace',
                            color: Colors.blue.shade300,
                          ),
                    ),
                  ),
                  Icon(
                    Icons.copy,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveButton() {
    return SizedBox(
      width: double.infinity,
      height: 72,
      child: ElevatedButton.icon(
        onPressed: _toggleLive,
        style: ElevatedButton.styleFrom(
          backgroundColor: _isLive
              ? Colors.red
              : Theme.of(context).colorScheme.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: Icon(_isLive ? Icons.stop_circle : Icons.play_circle, size: 32),
        label: Text(
          _isLive ? '关闭直播' : '开启直播',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildRecordButton() {
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: OutlinedButton.icon(
        onPressed: _toggleRecording,
        style: OutlinedButton.styleFrom(
          foregroundColor:
              _isRecording ? Colors.red : Theme.of(context).colorScheme.primary,
          side: BorderSide(
            color: _isRecording
                ? Colors.red
                : Theme.of(context).colorScheme.primary,
            width: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: Icon(
          _isRecording ? Icons.stop : Icons.fiber_manual_record,
          size: 28,
          color: _isRecording ? Colors.red : null,
        ),
        label: Text(
          _isRecording ? '停止录音' : '开始录音',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
