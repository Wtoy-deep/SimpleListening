"""低资源 WebSocket 音频播放器（Windows / Linux / macOS）

依赖：
    pip install numpy sounddevice websocket-client

服务器地址指定方式（优先级从高到低）：
    1. --url ws://IP:8080/          完整 WebSocket 地址
    2. --host IP --port 8080        发送端 IP / 主机名（端口可省略）
    3. 环境变量 AUDIO_APP_HOST / AUDIO_APP_PORT
    4. 以上都未提供时，交互式输入发送端 IP

示例：
    python audio_player.py --host 192.168.1.100
    python audio_player.py --host 192.168.1.100 --port 8080 --volume 0.6
    python audio_player.py --url ws://192.168.1.100:8080/
    # 也可以直接粘贴 App 里显示的 http:// 地址：
    python audio_player.py --host http://192.168.1.100:8080

不指定地址且不是交互终端时，脚本会报错退出（不再使用写死的 IP）。
"""

import os
import sys
import json
import time
import threading
import argparse
import numpy as np
import sounddevice as sd
import websocket

# ============================================================
# 零依赖版：手写连续内存环形缓冲区 (SPSC Ring Buffer)
# 不需要 pip install ringbuffer —— 那个包是空壳，没有 Buffer 类。
# 连续读写 + 按样本对齐，修掉声道错位导致的"电流音"。
# ============================================================

CURRENT_VOLUME = 0.8
running = True

GLOBAL_SAMPLE_RATE = 44100      # 默认值，连上后由服务端 params 覆盖
GLOBAL_CHANNELS = 2
_params_ready = threading.Event()  # 收到参数后再启动声卡流


class RingBuffer:
    """单生产者(WebSocket线程) / 单消费者(声卡回调线程) 环形缓冲区。
    以 int16 样本为粒度连续读写，天然保持声道交错布局不错位。
    声卡回调频率很低(44100/8192约5.4Hz)，加锁开销可忽略，换取绝对线程安全。"""

    def __init__(self, capacity):
        self.buf = np.zeros(capacity, dtype=np.int16)
        self.capacity = capacity
        self.write_pos = 0   # 累计写入样本数(单调递增)
        self.read_pos = 0    # 累计读出样本数(单调递增)
        self.lock = threading.Lock()

    def write(self, samples):
        n = len(samples)
        with self.lock:
            available = self.capacity - (self.write_pos - self.read_pos)
            if available < n:
                # 缓冲区将满(读太慢)：丢弃最旧数据，强行保低延迟(追帧)
                drop = n - available
                self.read_pos += drop
            start = self.write_pos % self.capacity
            end = start + n
            if end <= self.capacity:
                self.buf[start:end] = samples
            else:
                first = self.capacity - start
                self.buf[start:] = samples[:first]
                self.buf[:end - self.capacity] = samples[first:]
            self.write_pos += n

    def read(self, out):
        n = len(out)
        with self.lock:
            avail = self.write_pos - self.read_pos
            take = min(avail, n)
            if take > 0:
                start = self.read_pos % self.capacity
                end = start + take
                if end <= self.capacity:
                    out[:take] = self.buf[start:end]
                else:
                    first = self.capacity - start
                    out[:first] = self.buf[start:]
                    out[first:take] = self.buf[:end - self.capacity]
                self.read_pos += take
            return take

    def level(self):
        with self.lock:
            return self.write_pos - self.read_pos


# 环形缓冲容量：约 2 秒音频样本量(逻辑与采样率无关，给足即可)
rb = RingBuffer(44100 * 2 * 2)


def on_message(ws, message):
    global GLOBAL_SAMPLE_RATE, GLOBAL_CHANNELS
    try:
        if isinstance(message, str):
            try:
                data = json.loads(message)
                if data.get("type") == "params":
                    r = data.get("sampleRate")
                    c = data.get("channels")
                    if r:
                        GLOBAL_SAMPLE_RATE = int(r)
                    if c:
                        GLOBAL_CHANNELS = int(c)
                    print("对齐服务端参数: %dHz, %d声道" % (GLOBAL_SAMPLE_RATE, GLOBAL_CHANNELS))
                    _params_ready.set()
            except Exception:
                pass
        elif isinstance(message, (bytes, bytearray)):
            samples = np.frombuffer(message, dtype=np.int16).astype(np.float32)
            samples *= CURRENT_VOLUME
            samples = np.clip(samples, -32768, 32767).astype(np.int16)
            rb.write(samples)
    except Exception as e:
        print("解析错误: %s" % e)


def on_error(ws, error):
    print("WebSocket 错误: %s" % error)


def on_close(ws, code, msg):
    global running
    print("连接断开: %s" % code)
    running = False


def audio_callback(outdata, frames, time_info, status):
    if status:
        print("音频状态: %s (buffer_level=%d)" % (status, rb.level()))
    outdata.fill(0)
    view = outdata.reshape(-1)   # (frames, channels) 展平成连续一维
    rb.read(view)


def build_ws_url(host, port=8080):
    """把用户输入的 IP / 主机名 / http 地址统一成 ws://host:port/。"""
    host = host.strip()
    if not host:
        raise ValueError("服务器地址不能为空")

    # 允许直接粘贴 App 中显示的 http(s):// 地址
    if host.startswith("http://"):
        host = "ws://" + host[len("http://"):]
    elif host.startswith("https://"):
        host = "wss://" + host[len("https://"):]

    # 已带协议：仅在缺少路径时补 "/"，不要破坏 /ws 等自定义路径
    if host.startswith("ws://") or host.startswith("wss://"):
        rest = host.split("://", 1)[1]
        if "/" not in rest:
            host += "/"
        return host

    # 纯 IP / 主机名（可能自带 :端口）：去掉误带的路径，补协议
    host = host.split("/", 1)[0]
    if ":" in host and not host.startswith("["):
        _, _, maybe_port = host.rpartition(":")
        if maybe_port.isdigit():
            # host 已包含端口，优先使用，避免重复拼接
            return "ws://%s/" % host
    return "ws://%s:%d/" % (host, port)


def resolve_ws_url(args):
    """按优先级解析服务器地址：--url > --host > 环境变量 > 交互输入。"""
    if args.url:
        return build_ws_url(args.url)

    host = args.host or os.environ.get("AUDIO_APP_HOST")
    port = args.port or int(os.environ.get("AUDIO_APP_PORT", "8080"))

    if not host:
        if sys.stdin.isatty():
            try:
                host = input("请输入发送端 IP 地址（例如 192.168.1.100）: ").strip()
            except (EOFError, KeyboardInterrupt):
                host = ""
            if not host:
                raise ValueError("未输入服务器地址")
        else:
            raise ValueError(
                "未指定服务器地址。请使用 --host IP，"
                "或设置环境变量 AUDIO_APP_HOST")

    return build_ws_url(host, port)


def main():
    global CURRENT_VOLUME, running

    parser = argparse.ArgumentParser(
        description="低资源 WebSocket 音频流播放器（推荐 Windows 端使用，"
                    "比浏览器占用更少的内存和 CPU）")
    parser.add_argument("--host", type=str, default=None,
                        help="发送端 IP / 主机名，也可直接粘贴 http://IP:8080；"
                             "未指定时读取 AUDIO_APP_HOST，仍无则交互输入")
    parser.add_argument("--port", type=int, default=None,
                        help="发送端端口，默认 8080（或 AUDIO_APP_PORT）")
    parser.add_argument("--url", type=str, default=None,
                        help="完整 WebSocket 地址，例如 ws://192.168.1.100:8080/ "
                             "（优先级高于 --host/--port）")
    parser.add_argument("--volume", type=float, default=0.1, help="音量 (0.0 到 1.0)")
    parser.add_argument("--blocksize", type=int, default=4096, help="声卡块大小，默认4096")
    args = parser.parse_args()
    CURRENT_VOLUME = max(0.0, min(1.0, args.volume))

    try:
        ws_url = resolve_ws_url(args)
    except ValueError as e:
        parser.error(str(e))
        return

    print("启动音频流... 连接 %s" % ws_url)
    print("当前音量: %.0f%%" % (CURRENT_VOLUME * 100))

    ws = websocket.WebSocketApp(ws_url, on_message=on_message,
                                on_error=on_error, on_close=on_close)
    ws_thread = threading.Thread(target=ws.run_forever)
    ws_thread.daemon = True
    ws_thread.start()

    # 等服务端参数(采样率/声道)到达再启动声卡，最多等 5 秒
    _params_ready.wait(timeout=5.0)

    try:
        with sd.OutputStream(samplerate=GLOBAL_SAMPLE_RATE,
                             channels=GLOBAL_CHANNELS,
                             dtype='int16',
                             callback=audio_callback,
                             blocksize=args.blocksize):
            print("播放中... (按 Ctrl+C 退出)  blocksize=%d" % args.blocksize)
            while running:
                threading.Event().wait(1)
    except KeyboardInterrupt:
        print("\n用户停止")
    except Exception as e:
        print("音频错误: %s" % e)
    finally:
        ws.close()


if __name__ == "__main__":
    main()