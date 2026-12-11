import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'audio_capture.dart';

/// 录音服务
/// 将混音后的音频数据保存为 WAV 文件
class AudioRecorder {
  final Stream<List<int>> sourceStream;
  final bool Function() isActiveChecker;
  RandomAccessFile? _file;
  File? _wavFile;
  bool _isRecording = false;
  DateTime? _startTime;
  StreamSubscription<List<int>>? _subscription;

  bool get isRecording => _isRecording;
  DateTime? get startTime => _startTime;

  AudioRecorder({
    required this.sourceStream,
    required this.isActiveChecker,
  });

  /// 兼容旧构造：直接从 audio_capture 取流
  factory AudioRecorder.fromCapture(AudioCaptureService capture) {
    return AudioRecorder(
      sourceStream: capture.audioStream,
      isActiveChecker: () => capture.isCapturing,
    );
  }

  /// 获取录音文件保存目录
  Future<Directory> _getRecordDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final recordDir = Directory('${appDir.path}/recordings');
    if (!await recordDir.exists()) {
      await recordDir.create(recursive: true);
    }
    return recordDir;
  }

  /// 开始录音
  Future<String?> start() async {
    if (_isRecording) return null;
    if (!isActiveChecker()) {
      stderr.writeln('[AudioRecorder] 音频源未就绪');
      return null;
    }

    try {
      final dir = await _getRecordDir();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      _wavFile = File('${dir.path}/recording_$timestamp.wav');
      _file = await _wavFile!.open(mode: FileMode.write);

      // 先写 WAV 文件头（占位，录音结束后再回填正确大小）
      await _writeWavHeader(_file!, dataSize: 0);

      _isRecording = true;
      _startTime = DateTime.now();

      // 订阅音频流，写入文件
      _subscription = sourceStream.listen((data) async {
        if (_isRecording && _file != null) {
          try {
            await _file!.writeFrom(data);
          } catch (e) {
            stderr.writeln('[AudioRecorder] 写入错误: $e');
          }
        }
      });

      stdout.writeln('[AudioRecorder] 开始录音: ${_wavFile!.path}');
      return _wavFile!.path;
    } catch (e) {
      stderr.writeln('[AudioRecorder] 启动失败: $e');
      _isRecording = false;
      return null;
    }
  }

  /// 停止录音
  Future<String?> stop() async {
    if (!_isRecording) return null;

    _isRecording = false;
    final path = _wavFile?.path;

    try {
      await _subscription?.cancel();
      _subscription = null;

      if (_file != null) {
        // 回填 WAV 文件头中的数据大小
        await _updateWavHeader(_file!);
        await _file!.close();
        _file = null;
      }

      final duration = _startTime != null
          ? DateTime.now().difference(_startTime!)
          : Duration.zero;
      _startTime = null;

      stdout.writeln(
          '[AudioRecorder] 录音停止: $path, 时长: ${duration.inSeconds}秒');
    } catch (e) {
      stderr.writeln('[AudioRecorder] 停止失败: $e');
    }

    return path;
  }

  /// 写入 WAV 文件头
  Future<void> _writeWavHeader(RandomAccessFile file,
      {required int dataSize}) async {
    final bytes = <int>[];

    // RIFF header
    bytes.addAll('RIFF'.codeUnits);
    final fileSize = 36 + dataSize;
    bytes.addAll(_intToLittleEndian(fileSize, 4));

    // WAVE header
    bytes.addAll('WAVE'.codeUnits);

    // fmt sub-chunk
    bytes.addAll('fmt '.codeUnits);
    bytes.addAll(_intToLittleEndian(16, 4)); // sub-chunk size
    bytes.addAll(_intToLittleEndian(1, 2)); // PCM format
    bytes.addAll(_intToLittleEndian(AudioCaptureService.channels, 2));
    bytes.addAll(_intToLittleEndian(AudioCaptureService.sampleRate, 4));
    final byteRate = AudioCaptureService.sampleRate *
        AudioCaptureService.channels *
        (AudioCaptureService.bitsPerSample ~/ 8);
    bytes.addAll(_intToLittleEndian(byteRate, 4));
    final blockAlign =
        AudioCaptureService.channels * (AudioCaptureService.bitsPerSample ~/ 8);
    bytes.addAll(_intToLittleEndian(blockAlign, 2));
    bytes.addAll(_intToLittleEndian(AudioCaptureService.bitsPerSample, 2));

    // data sub-chunk
    bytes.addAll('data'.codeUnits);
    bytes.addAll(_intToLittleEndian(dataSize, 4));

    await file.writeFrom(bytes);
  }

  /// 更新 WAV 文件头中的大小信息
  Future<void> _updateWavHeader(RandomAccessFile file) async {
    final fileSize = await file.length();
    final dataSize = fileSize - 44; // WAV header 占 44 字节

    await file.setPosition(4);
    await file.writeFrom(_intToLittleEndian(36 + dataSize, 4));

    await file.setPosition(40);
    await file.writeFrom(_intToLittleEndian(dataSize, 4));
  }

  List<int> _intToLittleEndian(int value, int length) {
    final bytes = <int>[];
    for (int i = 0; i < length; i++) {
      bytes.add((value >> (i * 8)) & 0xFF);
    }
    return bytes;
  }

  /// 释放资源
  Future<void> dispose() async {
    await stop();
  }
}
