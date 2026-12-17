import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

/// 音频捕获服务 —— 语义严格锁死
/// 只捕获"设备正在播放的声音"：
///   - Linux/macOS/Windows: ffmpeg + PulseAudio/PipeWire monitor source
///   - Android 11+         : MediaProjection + AudioPlaybackCapture
///   - Android 10 及以下   : ❌ 不支持（返回失败，UI 会提示用户）
class AudioCaptureService {
  Process? _process;
  bool _isCapturing = false;
  String _captureSource = 'none';
  String? _lastError;
  final List<List<int>> _buffer = [];
  final int _maxBufferSize = 32;

  static const int sampleRate = 44100;
  static const int channels = 2;
  static const int bitsPerSample = 16;
  static const int bytesPerFrame = channels * (bitsPerSample ~/ 8);

  bool get isCapturing => _isCapturing;

  /// 捕获源类型
  /// "system_playback" = 设备正在播放的声音 ✅
  /// "none"            = 未启动
  String get captureSource => _captureSource;

  String? get lastError => _lastError;

  /// 捕获状态变化流（source 变化时广播）
  final StreamController<String> _sourceController = StreamController<String>.broadcast();
  Stream<String> get onSourceChanged => _sourceController.stream;

  final StreamController<List<int>> _dataController =
      StreamController<List<int>>.broadcast();

  Stream<List<int>> get audioStream => _dataController.stream;

  // Android MethodChannel
  static const _methodChannel = MethodChannel('audio_capture');
  static const _eventChannel = EventChannel('audio_capture/events');
  StreamSubscription<dynamic>? _androidDataSub;

  bool get _isAndroid => Platform.isAndroid;
  bool get _isIOS => Platform.isIOS;

  Future<bool> start() async {
    if (_isCapturing) return true;
    _lastError = null;
    try {
      if (_isAndroid) return await _startAndroid();
      if (_isIOS) return await _startIOS();
      return await _startDesktop();
    } catch (e) {
      _lastError = '启动异常: $e';
      stderr.writeln('[AudioCapture] $_lastError');
      _isCapturing = false;
      return false;
    }
  }

  /// 应用启动时提前申请 Android 录音权限。
  /// AudioPlaybackCapture 和麦克风录音都需要 RECORD_AUDIO，
  /// 这里只申请权限，不会启动麦克风或系统播放声捕获。
  Future<void> requestStartupPermission() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod<bool>('requestAudioPermission');
    } catch (e) {
      stderr.writeln('[AudioCapture] 启动权限申请失败: $e');
    }
  }

  // ================================================================
  // Android
  // ================================================================

  Future<bool> _startAndroid() async {
    // 取消上一次残留订阅，避免重复监听/重复推送
    await _androidDataSub?.cancel();
    _androidDataSub = null;

    final completer = Completer<bool>();

    Timer? timeoutTimer;
    void completeSoon(bool val) {
      if (!completer.isCompleted) {
        timeoutTimer?.cancel();
        completer.complete(val);
      }
    }

    // 先启动超时计时，再发起原生调用，避免异常路径遗留定时器
    timeoutTimer = Timer(const Duration(seconds: 90), () {
      _lastError = '等待系统音频捕获授权超时';
      completeSoon(false);
    });

    _androidDataSub = _eventChannel.receiveBroadcastStream().listen((data) {
      if (data == null) return;

      if (data is Map) {
        final type = data['type'] as String?;
        if (type == 'status') {
          final started = data['captureStarted'] as bool? ?? false;
          if (started) {
            _isCapturing = true;
            _setSource(data['captureSource'] as String? ?? 'unknown');
            completeSoon(true);
          } else {
            _lastError = data['error'] as String? ?? '未知错误';
            completeSoon(false);
          }
          return;
        }
      }

      // 音频数据 → 如果原生是直接启动成功的场景
      if (!_isCapturing) {
        _isCapturing = true;
        if (_captureSource == 'none') _setSource('system_playback');
        completeSoon(true);
      }
      final bytes = List<int>.from(data as List);
      _pushData(bytes);
    }, onError: (err) {
      _lastError = 'EventChannel 错误: $err';
      completeSoon(false);
    });

    // 先不 cancel，因为 MediaProjection 场景原生可能先返回 false 再异步发 status
    // 订阅要一直保持，不管 MethodChannel 返回什么
    try {
      await _methodChannel.invokeMethod<bool>('startCapture', {
        'sampleRate': sampleRate,
        'channels': channels,
        'bitsPerSample': bitsPerSample,
      });
    } catch (e) {
      _lastError = 'MethodChannel 错误: $e';
      completeSoon(false);
    }

    // 等最多 90 秒让用户完成 RECORD_AUDIO + MediaProjection 系统授权
    final success = await completer.future;
    timeoutTimer.cancel();

    if (success) {
      _isCapturing = true;
      _buffer.clear();
      stdout.writeln('[AudioCapture] Android 启动成功, source=$_captureSource');
      return true;
    }

    // 失败 → 保留订阅不 cancel，让下次 start 可以继续用
    // （stop 时才 cancel）
    return false;
  }

  // ================================================================
  // iOS（暂不支持系统音频捕获）
  // ================================================================

  Future<bool> _startIOS() async {
    _lastError = 'iOS 暂不支持捕获系统播放声音';
    return false;
  }

  // ================================================================
  // 桌面平台
  // ================================================================

  Future<bool> _startDesktop() async {
    final cmd = await _findMonitorSourceCommand();
    if (cmd == null) {
      _lastError = _desktopDetectError ?? '未找到音频源';
      stderr.writeln('[AudioCapture] $_lastError');
      return false;
    }

    stdout.writeln('[AudioCapture] 使用: ffmpeg ${cmd.join(' ')}');

    _process = await Process.start('ffmpeg', cmd,
        mode: ProcessStartMode.normal);

    _isCapturing = true;
    _setSource('system_playback');
    _buffer.clear();

    _process!.stdout.listen((data) {
      if (!_isCapturing) return;
      _pushData(data);
    }, onError: (err) {
      stderr.writeln('[AudioCapture] stdout error: $err');
    });

    _process!.stderr.listen((_) {});

    _process!.exitCode.then((code) {
      _isCapturing = false;
      stdout.writeln('[AudioCapture] ffmpeg 退出, code=$code');
    });

    await Future.delayed(const Duration(milliseconds: 400));
    return _isCapturing;
  }

  /// 设置捕获源并广播状态变化
  void _setSource(String source) {
    _captureSource = source;
    _sourceController.add(source);
  }

  void _pushData(List<int> data) {
    _buffer.add(data);
    if (_buffer.length > _maxBufferSize) {
      _buffer.removeAt(0);
    }
    _dataController.add(data);
  }

  // ================================================================
  // Linux/macOS/Windows —— 只找 monitor source
  // ================================================================

  String? _desktopDetectError;

  Future<List<String>?> _findMonitorSourceCommand() async {
    if (Platform.isLinux) return await _findLinuxMonitorSource();
    if (Platform.isMacOS) return await _findMacOSMonitorSource();
    if (Platform.isWindows) return await _findWindowsMonitorSource();
    _desktopDetectError = '不支持的平台';
    return null;
  }

  // ---- Linux ----

  Future<List<String>?> _findLinuxMonitorSource() async {
    // 方法 1: pactl (PulseAudio / PipeWire 兼容层)
    if (await _commandExists('pactl')) {
      final monitor = await _tryPactlMonitor();
      if (monitor != null) {
        stdout.writeln('[AudioCapture] ✅ pactl 找到 monitor source: $monitor');
        return [
          '-f', 'pulse', '-i', monitor,
          '-ac', '$channels', '-ar', '$sampleRate', '-f', 's16le', '-',
        ];
      }
      _desktopDetectError = '音频服务（PulseAudio/PipeWire）运行中，但没有 monitor source。\n'
          '请启动一个播放器播放声音后再试，或检查 `pactl list short sources` 输出。';
      return null;
    }

    // 方法 2: pw-cli (纯 PipeWire)
    if (await _commandExists('pw-cli')) {
      final monitor = await _tryPwCliMonitor();
      if (monitor != null) {
        stdout.writeln('[AudioCapture] ✅ pw-cli 找到 monitor source: $monitor');
        return [
          '-f', 'pulse', '-i', monitor,
          '-ac', '$channels', '-ar', '$sampleRate', '-f', 's16le', '-',
        ];
      }
      _desktopDetectError = 'PipeWire 运行中但未找到 monitor source。';
      return null;
    }

    // 方法 3: wpctl (WirePlumber)
    if (await _commandExists('wpctl')) {
      final monitor = await _tryWpctlMonitor();
      if (monitor != null) {
        stdout.writeln('[AudioCapture] ✅ wpctl 找到 monitor source: $monitor');
        return [
          '-f', 'pulse', '-i', monitor,
          '-ac', '$channels', '-ar', '$sampleRate', '-f', 's16le', '-',
        ];
      }
    }

    // 都没有 → 提示用户安装
    _desktopDetectError =
        '未检测到音频后端 (PulseAudio/PipeWire)。\n'
        'Ubuntu/Debian: sudo apt install pipewire pipewire-pulse wireplumber\n'
        '然后运行: systemctl --user enable --now pipewire pipewire-pulse wireplumber';
    return null;
  }

  // ---- macOS ----
  Future<List<String>?> _findMacOSMonitorSource() async {
    // macOS 用 Loopback Audio 之类的虚拟声卡，ffmpeg -f avfoundation 可以捕获
    final cmd = ['-f', 'avfoundation', '-i', ':0',
      '-ac', '$channels', '-ar', '$sampleRate', '-f', 's16le', '-'];
    if (await _quickTestFfmpeg(cmd)) return cmd;
    _desktopDetectError = 'macOS 需要安装 Loopback Audio 或类似虚拟声卡才能捕获系统播放声。';
    return null;
  }

  // ---- Windows ----
  Future<List<String>?> _findWindowsMonitorSource() async {
    // WASAPI loopback 捕获扬声器
    final cmd = ['-f', 'wasapi', '-i', 'default',
      '-ac', '$channels', '-ar', '$sampleRate', '-f', 's16le', '-'];
    if (await _quickTestFfmpeg(cmd)) return cmd;
    _desktopDetectError = 'Windows WASAPI loopback 捕获失败，请确认 ffmpeg 支持 WASAPI。';
    return null;
  }

  // ---- 工具方法 ----

  Future<bool> _commandExists(String cmd) async {
    try {
      final r = await Process.run('which', [cmd]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _tryPactlMonitor() async {
    try {
      final r = await Process.run('pactl', ['list', 'short', 'sources']);
      if (r.exitCode != 0) return null;
      final lines = (r.stdout as String).split('\n');
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length >= 2 && parts[1].contains('.monitor')) {
          return parts[1];
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _tryPwCliMonitor() async {
    try {
      final r = await Process.run('pw-cli', ['list', 'sources']);
      if (r.exitCode != 0) return null;
      final output = r.stdout as String;
      final m = RegExp(r'name:\s*([\w.\-]+monitor)').firstMatch(output);
      return m?.group(1);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _tryWpctlMonitor() async {
    try {
      final r = await Process.run('wpctl', ['status']);
      if (r.exitCode != 0) return null;
      final output = r.stdout as String;
      // wpctl 输出需要结合 pactl 使用更可靠
      if (await _commandExists('pactl')) return await _tryPactlMonitor();
    } catch (_) {}
    return null;
  }

  Future<bool> _quickTestFfmpeg(List<String> cmd) async {
    try {
      final test = await Process.start(
        'ffmpeg',
        [...cmd, '-t', '0.4', '-nostats', '-loglevel', 'error'],
        mode: ProcessStartMode.normal,
      );
      await Future.delayed(const Duration(milliseconds: 800));
      final still = test.kill();
      if (still) {
        try {
          await test.exitCode.timeout(
            const Duration(seconds: 2),
            onTimeout: () { test.kill(ProcessSignal.sigkill); return -1; },
          );
        } catch (_) {}
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ================================================================
  // Stop / Dispose
  // ================================================================

  Future<void> stop() async {
    _isCapturing = false;
    _setSource('none');
    _buffer.clear();

    if (_isAndroid) {
      try {
        await _methodChannel.invokeMethod('stopCapture');
      } catch (_) {}
      await _androidDataSub?.cancel();
      _androidDataSub = null;
    }

    if (_process != null) {
      try {
        _process!.kill(ProcessSignal.sigterm);
        await _process!.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            _process!.kill(ProcessSignal.sigkill);
            return -1;
          },
        );
      } catch (_) {}
      _process = null;
    }
  }

  List<List<int>> getBufferedData() => List.unmodifiable(_buffer);

  Future<void> dispose() async {
    await stop();
    await _dataController.close();
    await _sourceController.close();
  }
}
