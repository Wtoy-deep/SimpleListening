import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'audio_capture.dart';

/// 局域网音频广播 HTTP 服务器
/// 提供：
///   GET  /              - 网页播放器
///   GET  /stream        - 实时 PCM 音频流（chunked transfer）
///   GET  /status        - JSON 状态信息
class AudioBroadcastServer {
  final Stream<List<int>> Function() audioStreamProvider;
  final bool Function() capturingChecker; // 可选：查询是否正在捕获
  HttpServer? _server;
  bool _isRunning = false;
  final int port;
  final List<WebSocket> _clients = [];
  StreamSubscription<List<int>>? _audioSub;

  bool get isRunning => _isRunning;
  String? get url {
    if (_server == null) return null;
    final address = _server!.address;
    return 'http://${address.host}:${_server!.port}';
  }

  AudioBroadcastServer(this.audioStreamProvider, {
    this.port = 8080,
    this.capturingChecker = _defaultCapturingChecker,
  });

  static bool _defaultCapturingChecker() => false;

  /// 启动 HTTP 服务器
  Future<bool> start() async {
    if (_isRunning) return true;

    try {
      // 绑定到 0.0.0.0 以便局域网访问
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _isRunning = true;

      // 监听 WebSocket 升级
      _server!.listen((HttpRequest request) {
        // 检查是否是 WebSocket 升级请求
        if (request.headers.value('upgrade')?.toLowerCase() == 'websocket') {
          _handleWebSocket(request);
          return;
        }

        _handleHttpRequest(request);
      });

      stdout.writeln(
          '[AudioServer] 服务器启动: http://0.0.0.0:${_server!.port}');

      return true;
    } catch (e) {
      stderr.writeln('[AudioServer] 启动失败: $e');
      _isRunning = false;
      return false;
    }
  }

  /// 处理普通 HTTP 请求
  void _handleHttpRequest(HttpRequest request) {
    final path = request.uri.path;

    switch (path) {
      case '/':
      case '/index.html':
        _serveHtml(request);
        break;
      case '/stream':
        _serveStream(request);
        break;
      case '/status':
        _serveStatus(request);
        break;
      default:
        request.response.statusCode = HttpStatus.notFound;
        request.response.close();
    }
  }

  /// 处理 WebSocket 连接（用于低延迟实时流）
  void _handleWebSocket(HttpRequest request) async {
    try {
      final socket = await WebSocketTransformer.upgrade(request);
      _clients.add(socket);
      stdout.writeln('[AudioServer] WebSocket 客户端连接: ${_clients.length}');

      // 发送音频参数
      socket.add(jsonEncode({
        'type': 'params',
        'sampleRate': AudioCaptureService.sampleRate,
        'channels': AudioCaptureService.channels,
        'bitsPerSample': AudioCaptureService.bitsPerSample,
      }));

      // 发送历史缓冲数据让客户端快速开始
      // (mixer 没有历史缓冲，用播放声的；不影响，因为 mixer passthrough 时就是同一份)
      // 留空—— mixer 本身没有历史缓冲

      // 订阅混音后的新数据
      late final StreamSubscription<List<int>> sub;
      sub = audioStreamProvider().listen((data) {
        if (_clients.contains(socket)) {
          try {
            socket.add(data);
          } catch (_) {}
        }
      });

      socket.listen(
        (_) {},
        onDone: () {
          _clients.remove(socket);
          sub.cancel();
          stdout.writeln(
              '[AudioServer] WebSocket 客户端断开: ${_clients.length}');
        },
        onError: (_) {
          _clients.remove(socket);
          sub.cancel();
        },
      );
    } catch (e) {
      stderr.writeln('[AudioServer] WebSocket 错误: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.close();
      } catch (_) {}
    }
  }

  /// 提供网页播放器
  void _serveHtml(HttpRequest request) {
    final html = _buildHtml();
    request.response.headers.contentType = ContentType('text', 'html',
        charset: 'utf-8');
    request.response.headers.add('Cache-Control', 'no-cache, no-store');
    request.response.writeln(html);
    request.response.close();
  }

  /// 提供实时音频流（HTTP chunked）
  void _serveStream(HttpRequest request) {
    request.response.headers.contentType = ContentType('application', 'octet-stream');
    request.response.headers.add('Cache-Control', 'no-cache, no-store, must-revalidate');
    request.response.headers.add('Transfer-Encoding', 'chunked');
    request.response.headers.add('X-Sample-Rate', '${AudioCaptureService.sampleRate}');
    request.response.headers.add('X-Channels', '${AudioCaptureService.channels}');
    request.response.headers.add('X-Bits-Per-Sample', '${AudioCaptureService.bitsPerSample}');

    // 先发送一些历史缓冲 —— mixer 没缓冲，跳过

    late final StreamSubscription<List<int>> sub;
    sub = audioStreamProvider().listen((data) {
      try {
        request.response.add(data);
      } catch (_) {
        sub.cancel();
      }
    });

    request.response.done.catchError((_) {
      sub.cancel();
    });
  }

  /// 返回服务器状态
  void _serveStatus(HttpRequest request) {
    final status = {
      'isRunning': _isRunning,
      'capturing': capturingChecker(),
      'clients': _clients.length,
      'audio': {
        'sampleRate': AudioCaptureService.sampleRate,
        'channels': AudioCaptureService.channels,
        'bitsPerSample': AudioCaptureService.bitsPerSample,
      },
    };
    request.response.headers.contentType = ContentType('application', 'json');
    request.response.writeln(jsonEncode(status));
    request.response.close();
  }

  /// 停止服务器
  Future<void> stop() async {
    for (final client in _clients) {
      try {
        await client.close();
      } catch (_) {}
    }
    _clients.clear();

    if (_server != null) {
      await _server!.close(force: true);
      _server = null;
    }
    _isRunning = false;
    stdout.writeln('[AudioServer] 服务器已停止');
  }

  /// 获取局域网 IP（过滤 docker/vpn/虚拟接口，优先物理/无线网卡）
  static Future<String?> getLocalIp() async {
    try {
      // 常见需要过滤的虚拟接口名
      final blacklist = <String>[
        'docker', 'veth', 'br-', 'cni', 'flannel', 'calico',
        'tun', 'tap', 'utun', 'ppp', 'vpn', 'wg', 'zerotier',
        'lo', 'vmnet', 'vboxnet', 'virbr', 'vnet', 'macvtap',
        'mlx', 'ib', 'docker0',
      ];

      // 优先的物理/无线接口关键字
      final priorityList = <String>[
        'wlan', 'wifi', 'eth', 'enp', 'ens', 'eno',
        'bond', 'team', 'br0',
      ];

      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );

      // 第一轮：按优先级列表找物理网卡
      for (final prio in priorityList) {
        for (final interface in interfaces) {
          final name = interface.name.toLowerCase();
          if (name.startsWith(prio) && !name.startsWith('virbr') && !name.startsWith('vnet')) {
            for (final addr in interface.addresses) {
              if (!addr.isLoopback) return addr.address;
            }
          }
        }
      }

      // 第二轮：排除黑名单后取第一个
      for (final interface in interfaces) {
        final name = interface.name.toLowerCase();
        bool blacklisted = blacklist.any((b) => name.contains(b));
        if (blacklisted) continue;
        for (final addr in interface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }

      // 第三轮：实在没有就返回第一个可用的（排除 loopback）
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 构建网页播放器 HTML
  String _buildHtml() {
    return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>实时音频流播放器</title>
  <style>
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
      background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%);
      color: #eee;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    .container {
      text-align: center;
      padding: 40px;
      background: rgba(255,255,255,0.05);
      border-radius: 20px;
      backdrop-filter: blur(10px);
      border: 1px solid rgba(255,255,255,0.1);
      max-width: 400px;
      width: 90%;
    }
    h1 { font-size: 24px; margin-bottom: 10px; }
    .status {
      font-size: 14px;
      color: #aaa;
      margin-bottom: 30px;
    }
    .visualizer {
      width: 100%;
      height: 150px;
      background: rgba(0,0,0,0.3);
      border-radius: 10px;
      margin-bottom: 20px;
    }
    button {
      padding: 14px 40px;
      font-size: 18px;
      border: none;
      border-radius: 30px;
      cursor: pointer;
      transition: all 0.3s;
      font-weight: 600;
    }
    .btn-play {
      background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
      color: white;
    }
    .btn-play:hover { transform: scale(1.05); }
    .btn-play.playing {
      background: linear-gradient(135deg, #f093fb 0%, #f5576c 100%);
    }
    .volume-control {
      margin-top: 18px;
      display: flex;
      align-items: center;
      gap: 10px;
      padding: 12px 16px;
      background: rgba(255,255,255,0.06);
      border-radius: 10px;
    }
    .volume-control label {
      font-size: 13px;
      color: #bbb;
      white-space: nowrap;
      min-width: 48px;
    }
    .volume-control input[type="range"] {
      flex: 1;
      -webkit-appearance: none;
      height: 6px;
      background: rgba(255,255,255,0.15);
      border-radius: 3px;
      outline: none;
    }
    .volume-control input[type="range"]::-webkit-slider-thumb {
      -webkit-appearance: none;
      width: 18px;
      height: 18px;
      border-radius: 50%;
      background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
      cursor: pointer;
    }
    .volume-control .vol-val {
      font-size: 13px;
      color: #ddd;
      font-variant-numeric: tabular-nums;
      min-width: 36px;
      text-align: right;
    }
    .info {
      margin-top: 20px;
      font-size: 12px;
      color: #666;
    }
  </style>
</head>
<body>
  <div class="container">
    <h1>🎵 实时音频流</h1>
    <div class="status" id="status">正在连接...</div>
    <canvas class="visualizer" id="visualizer"></canvas>
    <button class="btn-play" id="playBtn">▶ 开始播放</button>
    <div class="volume-control">
      <label for="vol">🔊 音量</label>
      <input type="range" id="vol" min="0" max="100" value="80">
      <span class="vol-val" id="volVal">80%</span>
    </div>
    <div class="info">低延迟实时音频 · WebSocket</div>
  </div>

  <script>
    let audioContext = null;
    let ws = null;
    let isPlaying = false;
    let audioParams = null;
    let scriptNode = null;
    let sourceBuffer = null;
    let gainNode = null;

    const playBtn = document.getElementById('playBtn');
    const statusEl = document.getElementById('status');
    const canvas = document.getElementById('visualizer');
    const ctx = canvas.getContext('2d');
    const volSlider = document.getElementById('vol');
    const volVal = document.getElementById('volVal');

    // 音量控制
    volSlider.addEventListener('input', () => {
      const v = parseInt(volSlider.value) / 100;
      volVal.textContent = volSlider.value + '%';
      if (gainNode) {
        gainNode.gain.setTargetAtTime(v, audioContext.currentTime, 0.01);
      }
    });

    function connect() {
      const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
      ws = new WebSocket(proto + '//' + location.host);
      ws.binaryType = 'arraybuffer';

      ws.onopen = () => {
        statusEl.textContent = '已连接，等待音频参数...';
      };

      ws.onmessage = (event) => {
        if (typeof event.data === 'string') {
          // JSON 消息
          try {
            const msg = JSON.parse(event.data);
            if (msg.type === 'params') {
              audioParams = msg;
              statusEl.textContent = '参数: ' + msg.sampleRate + 'Hz, ' + msg.channels + '声道';
              // 如果已经点击播放，立即开始
              if (isPlaying) initAudio();
            }
          } catch(e) {}
        } else {
          // 音频数据
          if (sourceBuffer) {
            sourceBuffer.push(new Int16Array(event.data));
          }
        }
      };

      ws.onclose = () => {
        statusEl.textContent = '连接断开，3秒后重连...';
        setTimeout(connect, 3000);
      };

      ws.onerror = () => {
        statusEl.textContent = '连接错误';
      };
    }

    function initAudio() {
      if (!audioParams) return;

      audioContext = new (window.AudioContext || window.webkitAudioContext)(
        audioParams.sampleRate ? { sampleRate: audioParams.sampleRate } : {}
      );

      // 创建环形缓冲区
      const bufferSize = 4096;
      sourceBuffer = new RingBuffer(bufferSize * 8);

      // 创建 ScriptProcessorNode
      scriptNode = audioContext.createScriptProcessor(
        bufferSize,
        0,
        audioParams.channels
      );

      scriptNode.onaudioprocess = (e) => {
        const outputL = e.outputBuffer.getChannelData(0);
        const outputR = audioParams.channels > 1 
          ? e.outputBuffer.getChannelData(1) 
          : null;

        for (let i = 0; i < bufferSize; i++) {
          const sample = sourceBuffer.read();
          outputL[i] = sample !== null ? sample / 32768 : 0;
          if (outputR) {
            const sample2 = sourceBuffer.read();
            outputR[i] = sample2 !== null ? sample2 / 32768 : 0;
          }
        }
      };

      // 创建分析器用于可视化
      const analyser = audioContext.createAnalyser();
      analyser.fftSize = 256;

      // 创建 GainNode 用于独立音量控制
      gainNode = audioContext.createGain();
      gainNode.gain.value = parseInt(volSlider.value) / 100;

      scriptNode.connect(gainNode);
      gainNode.connect(analyser);
      analyser.connect(audioContext.destination);

      drawVisualizer(analyser);

      statusEl.textContent = '🔴 正在播放 · 延迟最低';
    }

    function drawVisualizer(analyser) {
      const data = new Uint8Array(analyser.frequencyBinCount);
      function draw() {
        requestAnimationFrame(draw);
        analyser.getByteFrequencyData(data);
        ctx.fillStyle = 'rgba(0,0,0,0.3)';
        ctx.fillRect(0, 0, canvas.width, canvas.height);
        const barWidth = canvas.width / data.length;
        for (let i = 0; i < data.length; i++) {
          const h = (data[i] / 255) * canvas.height;
          ctx.fillStyle = 'hsl(' + (i * 2) + ', 80%, 60%)';
          ctx.fillRect(i * barWidth, canvas.height - h, barWidth - 1, h);
        }
      }
      draw();
    }

    // 简单的环形缓冲区
    class RingBuffer {
      constructor(size) {
        this.buffer = new Float32Array(size);
        this.size = size;
        this.writePos = 0;
        this.readPos = 0;
      }
      push(chunk) {
        for (let i = 0; i < chunk.length; i++) {
          this.buffer[this.writePos] = chunk[i];
          this.writePos = (this.writePos + 1) % this.size;
        }
      }
      read() {
        if (this.readPos === this.writePos) return null;
        const val = this.buffer[this.readPos];
        this.readPos = (this.readPos + 1) % this.size;
        return val;
      }
    }

    playBtn.addEventListener('click', () => {
      if (!isPlaying) {
        isPlaying = true;
        playBtn.textContent = '⏸ 停止播放';
        playBtn.classList.add('playing');
        if (audioParams) {
          initAudio();
        } else if (!ws || ws.readyState !== WebSocket.OPEN) {
          connect();
        }
      } else {
        isPlaying = false;
        playBtn.textContent = '▶ 开始播放';
        playBtn.classList.remove('playing');
        if (audioContext) {
          audioContext.close();
          audioContext = null;
        }
      }
    });

    // 自动连接（但需要用户交互才能播放）
    connect();
  </script>
</body>
</html>
''';
  }

  /// 释放资源
  Future<void> dispose() async {
    await stop();
  }
}
