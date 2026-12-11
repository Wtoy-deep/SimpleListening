import 'dart:async';
import 'dart:typed_data';

import 'audio_capture.dart';
import 'mic_capture.dart';

/// 极简混音器 —— 零缓冲对齐问题
///
/// 策略：谁先来就拿谁当锚点，按长度混
///   playback 到达长度 L → 用 L 字节 mic 数据（不够补零）→ 混 → 消费
///   mic 到达长度 M     → 用 M 字节 playback 数据（不够补零）→ 混 → 消费
///
/// 每条路径**只做一种操作**：追加自己的缓冲 → 取对方数据 → 输出 → 消费
/// 没有帧对齐、没有偏移、没有 sublist 循环。
///
/// 过滤管线（对麦克风，逐样本）：DC消除 → 噪音门 → 低通 → 限幅
class AudioMixer {
  final AudioCaptureService playback;
  final MicCaptureService mic;

  bool _micEnabled = false;

  // 两路独立缓冲（累计对方来不及消费的数据）
  final List<int> _pbBuf = [];
  final List<int> _mcBuf = [];
  static const int _maxBufBytes = 65536;

  // 过滤状态（每个通道独立）
  double _dcL = 0, _dcR = 0;
  double _noiseFloorL = 0.01, _noiseFloorR = 0.01;
  double _lpL = 0, _lpR = 0;

  AudioMixer(this.playback, this.mic);

  bool get micEnabled => _micEnabled;

  final StreamController<List<int>> _mixedController =
      StreamController<List<int>>.broadcast();
  Stream<List<int>> get audioStream => _mixedController.stream;

  StreamSubscription<List<int>>? _playbackSub;
  StreamSubscription<List<int>>? _micSub;

  void start() {
    _playbackSub ??= playback.audioStream.listen((chunk) {
      if (_micEnabled) {
        _pbBuf.addAll(chunk);
        if (_pbBuf.length > _maxBufBytes) {
          _pbBuf.removeRange(0, _pbBuf.length - _maxBufBytes);
        }
        _mixFromPlayback();
      } else {
        _mixedController.add(chunk);
      }
    });
  }

  void enableMic() {
    if (_micEnabled) return;
    _micEnabled = true;
    _pbBuf.clear();
    _mcBuf.clear();
    _dcL = _dcR = 0;
    _noiseFloorL = 0.01;
    _noiseFloorR = 0.01;
    _lpL = _lpR = 0;

    _micSub ??= mic.audioStream.listen((chunk) {
      if (_micEnabled) {
        _mcBuf.addAll(chunk);
        if (_mcBuf.length > _maxBufBytes) {
          _mcBuf.removeRange(0, _mcBuf.length - _maxBufBytes);
        }
        _mixFromMic();
      }
    });
  }

  void disableMic() {
    _micEnabled = false;
    _pbBuf.clear();
    _mcBuf.clear();
  }

  /// 播放声到达 → 拿 N 字节 mic 混，不够补零
  void _mixFromPlayback() {
    while (_pbBuf.isNotEmpty) {
      final pbLen = _pbBuf.length;
      final mcLen = _mcBuf.length;
      // 取能混的最小长度（偶数对齐 16bit）
      final useLen = (mcLen >= pbLen ? pbLen : mcLen) & ~1;
      if (useLen < 2) break;

      // 切片
      final pbChunk = _pbBuf.sublist(0, useLen);
      final mcChunk = _mcBuf.sublist(0, useLen);

      final mixed = _filterAndMix(pbChunk, mcChunk);
      _mixedController.add(mixed);

      // 消费
      _pbBuf.removeRange(0, useLen);
      _mcBuf.removeRange(0, useLen);
    }
    // 剩余播放声（麦克风还没到）→ 等麦克风，暂时不输出
    // （下次 mic 到达时 _mixFromMic 会处理）
  }

  /// 麦克风到达 → 拿 N 字节 playback 混，不够补零
  /// (播放声停了只剩麦克风时，pbBuf 为空 → 混出来就是纯麦克风)
  void _mixFromMic() {
    while (_mcBuf.isNotEmpty) {
      final pbLen = _pbBuf.length;
      final mcLen = _mcBuf.length;
      final useLen = (pbLen >= mcLen ? mcLen : pbLen) & ~1;
      if (useLen < 2) break;

      final pbChunk = _pbBuf.sublist(0, useLen);
      final mcChunk = _mcBuf.sublist(0, useLen);

      final mixed = _filterAndMix(pbChunk, mcChunk);
      _mixedController.add(mixed);

      _pbBuf.removeRange(0, useLen);
      _mcBuf.removeRange(0, useLen);
    }
    // 剩余麦克风（播放声还没到或已停）→ 补零静音混进去
    if (_mcBuf.isNotEmpty) {
      final len = _mcBuf.length & ~1;
      if (len >= 2) {
        final pbSilence = List<int>.filled(len, 0);
        final mcChunk = _mcBuf.sublist(0, len);
        final mixed = _filterAndMix(pbSilence, mcChunk);
        _mixedController.add(mixed);
        _mcBuf.removeRange(0, len);
      }
    }
  }

  /// 过滤 + 混音 —— 逐样本，无偏移
  List<int> _filterAndMix(List<int> pbList, List<int> mcList) {
    final n = pbList.length;
    final out = List<int>.filled(n, 0);
    // 用 Uint8List 包装避免重复 alloc
    final pb = Uint8List.fromList(pbList);
    final mc = Uint8List.fromList(mcList);
    final outBuf = Uint8List.view(Uint8List.fromList(out).buffer, 0, n);

    for (int i = 0; i < n; i += 2) {
      // 播放声：直接转 double（原始 PCM）
      final pbS = _s16toD(pb, i);

      // 麦克风：过滤后再转
      final mcRaw = _s16toD(mc, i);
      final mcFilt = _filterMic(mcRaw, i);

      // 混音：播放声 85% + 过滤后麦克风 65%
      // 加软限幅防止叠加削波
      var mix = pbS * 0.25 + mcFilt * 0.95;
      if (mix > 1.0) mix = 1.0;
      if (mix < -1.0) mix = -1.0;

      _dToS16(outBuf, i, mix);
    }
    return outBuf;
  }

  /// 麦克风过滤：DC消除 → 自适应噪音门 → 低通 → 限幅
  double _filterMic(double x, int i) {
    final isLeft = (i ~/ 2).isEven;

    // DC 消除（一阶高通 fc≈35Hz）
    final prevDc = isLeft ? _dcL : _dcR;
    final dcFree = x - prevDc + 0.997 * prevDc;
    if (isLeft) _dcL = dcFree; else _dcR = dcFree;

    // 自适应噪音门
    final prevFloor = isLeft ? _noiseFloorL : _noiseFloorR;
    final absV = dcFree.abs();
    double gated;
    if (absV < prevFloor * 2.5 && absV < 0.05) {
      gated = 0.0;
      // 缓慢上升底噪
      if (isLeft) _noiseFloorL = prevFloor + 0.0001;
      else _noiseFloorR = prevFloor + 0.0001;
    } else {
      gated = dcFree;
      // 快速衰减底噪
      final newFloor = prevFloor * 0.98 + absV * 0.02;
      if (isLeft) _noiseFloorL = newFloor;
      else _noiseFloorR = newFloor;
    }

    // 一阶低通（平滑残留高频）
    final prevLp = isLeft ? _lpL : _lpR;
    final lp = prevLp + 0.10 * (gated - prevLp);
    if (isLeft) _lpL = lp; else _lpR = lp;

    // 限幅
    if (lp > 0.85) return 0.85;
    if (lp < -0.85) return -0.85;
    return lp;
  }

  // ---- PCM 编解码 ----

  static double _s16toD(Uint8List b, int i) {
    final lo = b[i];
    final hi = b[i + 1];
    final raw = (hi << 8) | lo;
    return (raw > 32767 ? raw - 65536 : raw) / 32768.0;
  }

  static void _dToS16(Uint8List b, int i, double v) {
    final n = (v * 32767).toInt().clamp(-32768, 32767);
    b[i] = n & 0xFF;
    b[i + 1] = (n >> 8) & 0xFF;
  }

  Future<void> dispose() async {
    _micEnabled = false;
    _pbBuf.clear();
    _mcBuf.clear();
    await _playbackSub?.cancel();
    await _micSub?.cancel();
    await _mixedController.close();
  }
}
