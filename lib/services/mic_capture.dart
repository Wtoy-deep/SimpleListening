import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import 'audio_capture.dart';

/// 麦克风捕获服务（Android AudioRecord + Linux ffmpeg）
/// 独立于 audio_capture，专门捕获麦克风输入
class MicCaptureService {
  Process? _process;
  bool _isCapturing = false;
  static const int _blockSize = 8192; // s16le 每块采样数

  final StreamController<List<int>> _dataController =
      StreamController<List<int>>.broadcast();

  Stream<List<int>> get audioStream => _dataController.stream;

  // Android EventChannel
  static const _eventChannel = EventChannel('mic_capture/events');
  StreamSubscription<dynamic>? _androidSub;

  Future<bool> start() async {
    if (_isCapturing) return true;
    try {
      if (Platform.isAndroid) return await _startAndroid();
      return await _startDesktop();
    } catch (e) {
      stderr.writeln('[MicCapture] 启动失败: $e');
      return false;
    }
  }

  Future<void> stop() async {
    _isCapturing = false;
    await _androidSub?.cancel();
    _androidSub = null;
    if (_process != null) {
      try {
        _process!.kill(ProcessSignal.sigterm);
        await _process!.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () { _process!.kill(ProcessSignal.sigkill); return -1; },
        );
      } catch (_) {}
      _process = null;
    }
  }

  // ---- Android（复用 MainActivity 里 Mic 源 AudioRecord）----

  Future<bool> _startAndroid() async {
    _androidSub = _eventChannel.receiveBroadcastStream().listen((data) {
      if (!_isCapturing || data == null) return;
      if (data is List) _dataController.add(List<int>.from(data));
    });

    try {
      final ok = await const MethodChannel('mic_capture').invokeMethod<bool>(
        'startMicCapture',
        {
          'sampleRate': AudioCaptureService.sampleRate,
          'channels': AudioCaptureService.channels,
          'bitsPerSample': AudioCaptureService.bitsPerSample,
        },
      );
      if (ok == true) {
        _isCapturing = true;
        stdout.writeln('[MicCapture] Android 麦克风启动成功');
        return true;
      }
    } catch (e) {
      stderr.writeln('[MicCapture] Android 启动异常: $e');
    }
    await _androidSub?.cancel();
    _androidSub = null;
    return false;
  }

  // ---- 桌面（ffmpeg）----

  Future<bool> _startDesktop() async {
    String? source;

    if (Platform.isLinux) {
      // 用 pactl 找第一个非 monitor 的 source（即麦克风）
      try {
        final r = await Process.run('pactl', ['list', 'short', 'sources']);
        if (r.exitCode == 0) {
          for (final line in (r.stdout as String).split('\n')) {
            if (line.trim().isEmpty) continue;
            final parts = line.split(RegExp(r'\s+'));
            if (parts.length >= 2 && !parts[1].contains('.monitor')) {
              source = parts[1];
              break;
            }
          }
        }
      } catch (_) {}
      source ??= 'default';
    } else if (Platform.isMacOS) {
      source = ':1'; // avfoundation index 1 通常是麦克风
    }

    final cmd = [
      '-f', 'pulse', '-i', source!,
      '-ac', '${AudioCaptureService.channels}',
      '-ar', '${AudioCaptureService.sampleRate}',
      '-f', 's16le', '-',
    ];

    try {
      _process = await Process.start('ffmpeg', cmd, mode: ProcessStartMode.normal);
      _isCapturing = true;

      _process!.stdout.listen((data) {
        if (_isCapturing) _dataController.add(data);
      });
      _process!.stderr.listen((_) {});
      _process!.exitCode.then((_) => _isCapturing = false);

      await Future.delayed(const Duration(milliseconds: 500));
      return _isCapturing;
    } catch (e) {
      stderr.writeln('[MicCapture] 桌面启动失败: $e');
      return false;
    }
  }

  Future<void> dispose() async {
    await stop();
    await _dataController.close();
  }
}
