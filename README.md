# SimpleListening · 局域网实时音频共享

基于 Flutter 的跨平台实时音频广播应用。捕获设备**正在播放的声音**，通过局域网以低延迟推送到其他设备的浏览器；可选开启麦克风混音，把人声与设备播放声一起共享。

接收端**无需安装 App**，手机、平板、电脑通过浏览器打开同一地址即可收听。

Windows 电脑还可以使用随项目提供的 **`audio_player.py` 低资源播放器**：它通过 WebSocket 直接接收 PCM 并交给声卡播放，不启动浏览器、不渲染网页，**内存和 CPU 占用显著低于浏览器方案**，适合长期挂着收听。

---

## 功能特性

- 🔊 **系统播放声捕获**
  - Android：`MediaProjection` + `AudioPlaybackCapture`（捕获音乐、视频、游戏等播放声）
  - Linux：ffmpeg + PulseAudio / PipeWire 的 `.monitor` 音频源（捕获扬声器实际播放的声音）
- 🌐 **局域网网页收听**：内置 HTTP + WebSocket 服务器，浏览器打开即用
- ⚡ **低延迟**：PCM 裸流直推，WebSocket 传输，Web Audio API 实时播放
- 🎚️ **网页独立音量控制**：每个收听端可单独调节音量，互不影响
- 🎙️ **可选麦克风混音**：点击「开始录音」后开启麦克风，经降噪过滤后与播放声混合共享；停止后立即恢复纯播放声
- 📋 **地址一键复制**：自动优先选择物理网卡 IP，点击即可复制分享
- 👥 **多客户端同时收听**，实时显示连接数

> **注意**：「开始录音」按钮当前的语义是**开启/关闭麦克风混音广播**，不会在本地保存音频文件。

---

## 架构图

### 整体数据流

```mermaid
flowchart LR
    subgraph SRC["音频来源"]
        A1["Android<br/>MediaProjection<br/>系统播放声"]
        A2["Linux<br/>ffmpeg + PulseAudio/PipeWire<br/>.monitor source"]
        MIC["麦克风<br/>点击「开始录音」时开启"]
    end

    subgraph APP["Flutter App"]
        CAP["AudioCaptureService<br/>44100 Hz · 双声道 · s16le PCM"]
        MCAP["MicCaptureService<br/>独立麦克风采集"]
        MIX["AudioMixer<br/>DC 消除 · 自适应噪音门<br/>低通滤波 · 限幅 · 混音"]
        SRV["AudioServer<br/>0.0.0.0:8080<br/>HTTP + WebSocket"]
        UI["主界面<br/>开启直播 / 开始录音"]
    end

    subgraph NET["局域网接收端"]
        B1["浏览器 1"]
        B2["浏览器 2"]
        B3["浏览器 N"]
    end

    A1 --> CAP
    A2 --> CAP
    MIC --> MCAP

    CAP -->|"录音关闭：直接透传"| SRV
    CAP --> MIX
    MCAP --> MIX
    MIX -->|"录音开启：播放声 + 麦克风"| SRV

    SRV -->|"WebSocket 实时 PCM"| B1
    SRV -->|"WebSocket 实时 PCM"| B2
    SRV -->|"WebSocket 实时 PCM"| B3

    UI -.控制.-> CAP
    UI -.控制.-> MCAP
    UI -.控制.-> MIX
    UI -.状态展示.-> SRV
```

### 两种工作模式

```mermaid
stateDiagram-v2
    [*] --> 未直播

    未直播 --> 纯播放声直播: 点击「开启直播」
    纯播放声直播 --> 麦克风混音直播: 点击「开始录音」
    麦克风混音直播 --> 纯播放声直播: 点击「停止录音」
    纯播放声直播 --> 未直播: 点击「关闭直播」
    麦克风混音直播 --> 未直播: 点击「关闭直播」

    note right of 纯播放声直播
        广播内容 = 设备播放声
        服务器始终在线
    end note

    note right of 麦克风混音直播
        广播内容 = 设备播放声 + 过滤后的麦克风
        播放声暂停时可单独听到麦克风
    end note
```

---

## 目录结构

```
SimpleListening/
├── lib/
│   ├── main.dart                     # 主界面、状态管理、两个核心按钮
│   ├── settings_page.dart            # 设置、Apache/第三方许可、隐私与免责声明
│   └── services/
│       ├── audio_capture.dart        # 系统播放声捕获（Android / Linux）
│       ├── mic_capture.dart          # 独立麦克风采集
│       ├── audio_mixer.dart          # 实时混音 + 麦克风降噪过滤
│       ├── audio_server.dart         # HTTP/WebSocket 服务与网页播放器
│       └── audio_recorder.dart       # WAV 录制模块（预留，当前界面未启用）
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml       # 权限、前台服务、网络安全配置
│       └── kotlin/com/example/simple_listening/
│           ├── MainActivity.kt       # MethodChannel/EventChannel、音频采集
│           └── AudioCaptureService.kt# MediaProjection 必需的前台服务
├── audio_player.py                   # Windows/桌面端低资源 WebSocket 播放器（可选）
└── pubspec.yaml
```

---

## 环境要求

### 通用

- Flutter SDK（Dart 3.x）
- 发送端与接收端连接**同一个局域网 / Wi-Fi**
- 防火墙允许 TCP `8080` 端口（可在代码中修改）

### Android

- Android 6.0（API 23）及以上可安装
- 捕获**系统播放声**需要 Android 10（API 29）以上；推荐 Android 11+
- Android 14+ 已适配 `mediaProjection` 类型前台服务
- 所需权限：
  - `RECORD_AUDIO`：麦克风采集
  - `INTERNET` / `ACCESS_WIFI_STATE` / `ACCESS_NETWORK_STATE`：网络服务
  - `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PROJECTION`：投屏采集前台服务
  - `POST_NOTIFICATIONS`（可选）：显示直播常驻通知

### Linux 桌面

- 已安装 **ffmpeg**
- 运行中的 **PulseAudio** 或 **PipeWire（pipewire-pulse）**
- 系统中存在 `.monitor` 音频源（即扬声器输出的监听设备）

### 可选：`audio_player.py` 低资源播放器（Windows 推荐）

- **Python 3.8+**
- 第三方依赖：

  | 包名 | 用途 |
  |------|------|
  | `numpy` | PCM 样本转换与环形缓冲 |
  | `sounddevice` | 跨平台声卡输出（基于 PortAudio） |
  | `websocket-client` | 接收服务端 WebSocket 音频流（注意不是 `websockets` 包） |

- Windows 上 `sounddevice` 通常自带 PortAudio，可直接安装；若提示缺少 PortAudio，请安装对应声卡驱动或 PortAudio 运行库。

---

## 构建与运行

```bash
# 获取依赖
flutter pub get

# 运行（连接设备后）
flutter run

# 构建 Android APK
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk

# 构建 Linux 桌面版
flutter build linux --release
# 产物：build/linux/x64/release/bundle/SimpleListening
```

### Linux 音频服务检查

```bash
# 查看音频源，确认存在 *.monitor
pactl list short sources

# 若 PipeWire 未运行，可启动用户级服务
systemctl --user enable --now pipewire pipewire-pulse wireplumber

# 或 PulseAudio
systemctl --user enable --now pulseaudio
```

---

## 使用说明

### 1. 开启直播

1. 打开 App，点击 **「开启直播」**。
2. Android 首次使用会弹出系统授权窗口（“允许录制屏幕和音频”），请点击 **「立即开始 / 允许」**。
   - 该授权仅用于捕获音频，应用不会保存或传输画面。
3. 状态卡片会显示访问地址，例如：

   ```
   http://192.168.1.100:8080
   ```

4. 点击地址即可复制，粘贴给局域网内的其他设备。

> 直播服务器会先于音频捕获启动。即使暂时没有捕获到声音，网页仍可正常打开；之后捕获成功会自动开始播放，无需重启服务或再次点击。

### 2. 网页收听

1. 接收设备用浏览器打开上述地址。
2. 点击页面中的 **「开始播放」**（浏览器要求用户交互后才能播放声音）。
3. 使用页面上的**音量滑块**单独调整本设备的收听音量。

### 3. Windows / 桌面低资源收听（`audio_player.py`）

浏览器播放需要维持完整的页面渲染、JavaScript 音频图和标签页进程。如果希望**更省内存、更低 CPU 占用**，可在接收端电脑使用本脚本：它只做「WebSocket 收 PCM → 环形缓冲 → 声卡播放」，无浏览器界面、无频谱动画。

#### 安装依赖

```bash
pip install numpy sounddevice websocket-client
```

> 注意包名是 **`websocket-client`**（导入名为 `websocket`），不要安装成另一个 `websockets`。

#### 指定服务器地址

脚本**不再写死 IP**，支持以下四种方式（优先级从高到低）：

| 优先级 | 方式 | 示例 |
|--------|------|------|
| 1 | `--url` 完整地址 | `python audio_player.py --url ws://192.168.1.100:8080/` |
| 2 | `--host`（可带 `--port`） | `python audio_player.py --host 192.168.1.100` |
| 3 | 环境变量 | `set AUDIO_APP_HOST=192.168.1.100`（Windows CMD） |
| 4 | 交互式输入 | 直接运行 `python audio_player.py`，按提示输入 IP |

`--host` 也支持直接粘贴 App 状态卡片里的完整地址，脚本会自动把 `http://` 转成 `ws://`：

```bash
# 以下三种写法等价（端口默认 8080）
python audio_player.py --host 192.168.1.100
python audio_player.py --host 192.168.1.100:8080
python audio_player.py --host http://192.168.1.100:8080
```

Windows PowerShell 设置环境变量：

```powershell
$env:AUDIO_APP_HOST="192.168.1.100"
python audio_player.py
```

Linux / macOS：

```bash
AUDIO_APP_HOST=192.168.1.100 python3 audio_player.py
```

#### 常用参数

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `--host` | 无 | 发送端 IP、主机名或 `http://IP:端口` 地址 |
| `--port` | `8080` | 服务端端口，可被 `AUDIO_APP_PORT` 覆盖 |
| `--url` | 无 | 完整 WebSocket URL，优先级最高 |
| `--volume` | `0.8` | 本地播放音量，范围 `0.0` ~ `1.0`，仅影响本机收听 |
| `--blocksize` | `4096` | 声卡回调块大小；网络抖动或爆音时可适当调大（如 `8192`） |

示例：

```bash
# 指定 IP 和 60% 音量
python audio_player.py --host 192.168.1.100 --volume 0.6

# 网络不稳定时增大缓冲块
python audio_player.py --host 192.168.1.100 --blocksize 8192

# 查看全部参数
python audio_player.py --help
```

启动后脚本会自动接收服务端下发的采样率与声道参数（默认 44100Hz / 双声道），听到声音后按 `Ctrl+C` 退出。

> 脚本与网页播放器相互独立，可同时连接多个接收端；脚本的 `--volume` 只调节本机播放音量，不会影响发送端和其他听众。

### 4. 麦克风混音（可选）

| 当前状态 | 操作 | 广播内容 |
|----------|------|----------|
| 直播中、录音未开启 | 点击「开始录音」 | 设备播放声 **+** 麦克风 |
| 录音混音中 | 点击「停止录音」 | 恢复为**纯设备播放声** |
| 播放声暂停 | 保持录音开启 | 仍可单独听到麦克风声音 |
| 任意状态 | 点击「关闭直播」 | 停止采集、混音与网络广播 |

---

## 技术细节

### 音频格式

| 参数 | 值 |
|------|-----|
| 采样率 | 44100 Hz |
| 声道 | 双声道（stereo） |
| 位深 | 16-bit PCM（小端，`s16le`） |
| 传输 | WebSocket 二进制帧 |

### 网络接口

| 路径 | 说明 |
|------|------|
| `GET /` | 内置网页播放器（含音量控制、频谱可视化） |
| `WS  /` | WebSocket 实时 PCM 音频流（低延迟主通道） |
| `GET /stream` | HTTP chunked PCM 流（备用） |
| `GET /status` | JSON 状态信息（直播状态、客户端数量等） |

### 麦克风过滤管线

仅在「开始录音」后对麦克风生效：

1. **DC 偏移消除**：一阶高通，滤除低频直流嗡鸣
2. **自适应噪音门**：跟踪环境底噪，抑制空调、风扇等稳态噪声，同时保留人声
3. **一阶低通**：平滑高频嘶嘶声
4. **限幅保护**：避免音量叠加导致削波失真

### 局域网 IP 选择

自动枚举网卡并按优先级筛选：

1. 优先物理网卡（`wlan` / `wifi` / `eth` / `enp` / `ens` / `eno` 等）
2. 排除虚拟与隧道网卡（`docker` / `veth` / `tun` / `tap` / `vpn` / `virbr` 等）
3. 找不到物理网卡时回退到第一个非回环地址

---

## 常见问题

**Q：Android 点「开启直播」后没有声音？**

- 确认在系统弹窗中点击了「允许 / 立即开始」。
- 部分 App 出于版权保护会禁止音频被捕获（`ALLOW_CAPTURED_BY_POLICY`），此类内容无法共享，属于系统限制。
- 检查媒体音量是否打开，并确认播放的是媒体声音而非通话音量。

**Q：Android 14 提示 MediaProjection 相关错误？**

请使用本项目最新构建。应用已声明并启动 `mediaProjection` 类型的前台服务，这是 Android 14+ 的强制要求。

**Q：Linux 提示找不到音频设备 / monitor source？**

```bash
pactl list short sources | grep monitor
```

- 若无输出，请先启动 PulseAudio / PipeWire。
- 部分系统需要先让播放器出声，monitor source 才会出现。
- 若使用纯 ALSA（无 PulseAudio/PipeWire），需要自行配置 loopback 设备。

**Q：网页打不开？**

- 确认手机/电脑与接收设备在同一局域网，且未开启 AP 隔离。
- 检查发送端防火墙是否放行 TCP `8080`。
- 确认使用的是状态卡片中显示的局域网 IP，而不是 `127.0.0.1`。

**Q：网页打开了但没有声音？**

- 浏览器要求用户交互，请先点击页面上的「开始播放」。
- 检查网页音量滑块和设备系统音量。
- 未捕获到音频时网页会保持静音等待，捕获恢复后自动出声。

**Q：为什么「开始录音」不保存文件？**

当前版本按实际使用需求，将该按钮定义为**麦克风混音开关**：开启后麦克风声音会与播放声一起实时广播，不写本地文件。`audio_recorder.dart` 作为预留模块保留，如需 WAV 录制可在此基础上扩展。

**Q：运行 `audio_player.py` 提示 `ModuleNotFoundError`？**

```bash
pip install numpy sounddevice websocket-client
```

- 提示 `No module named 'websocket'`：安装的是 `websocket-client`，不是 `websockets`。
- Windows 提示 PortAudio 相关错误：确认声卡驱动正常，或重新安装带 PortAudio 的 `sounddevice`：`pip install --force-reinstall sounddevice`。
- 连接失败：确认 `--host` 是发送端的**局域网 IP**，并检查防火墙是否放行 `8080`；可先用浏览器访问同一地址验证。

**Q：Python 播放器有声音但卡顿 / 爆音？**

- 尝试增大声卡块大小：`python audio_player.py --host <IP> --blocksize 8192`。
- 使用有线网络或信号良好的 5GHz Wi-Fi，避免接收端离路由器过远。
- 脚本会在缓冲积压时丢弃最旧数据以追帧，因此偶发网络抖动时可能出现短暂断点，这是为保证实时性而设计的。

---

## 开源协议与商用说明

### 本项目协议

本项目自身代码基于 **Apache License 2.0** 发布，完整文本见 [LICENSE](LICENSE)，版权与归属声明见 [NOTICE](NOTICE)。

Apache-2.0 允许个人与商业使用、修改、复制、分发、再许可和销售，**不要求公开你的修改源码**，并且包含明确的专利授权条款。主要义务是：

- 在软件副本或衍生作品中保留原版权声明、Apache-2.0 许可文本和 `NOTICE` 归属声明
- 如果修改了文件，需在修改的文件中注明已修改
- 不得使用项目名称、商标进行背书（许可证不授予商标使用权）
- 若因专利诉讼攻击本项目，相关专利授权可能终止

> 本项目 0.1.1 起采用 Apache License 2.0；此前已按 MIT 发布的版本副本仍适用其原许可。

### MIT、GPL、Apache 等协议怎么选

| 协议 | 可否商用 | 修改后是否必须开源 | 典型义务 / 注意点 |
|------|----------|--------------------|--------------------|
| **MIT** | ✅ 可以 | ❌ 不要求 | 保留版权与许可声明；无专利授权条款 |
| **BSD-3-Clause** | ✅ 可以 | ❌ 不要求 | 保留版权/许可/免责声明；不得用贡献者名义背书 |
| **Apache-2.0** | ✅ 可以 | ❌ 不要求（修改文件需注明） | 保留许可与 NOTICE；含明确专利授权与专利终止条款 |
| **LGPL-2.1 / LGPL-3.0** | ✅ 可以 | ✅ 仅限 LGPL 库本身的修改 | 允许与闭源应用动态链接/独立进程组合；必须允许用户替换该库，并提供许可/源码获取方式 |
| **GPL-2.0 / GPL-3.0** | ✅ 可以 | ⚠️ 分发衍生作品时通常要求整体以 GPL 开源 | 与 GPL 代码形成衍生作品并分发时，闭源商用通常不可行；仅内部使用不分发一般不触发源码交付 |
| **AGPL-3.0** | ✅ 可以 | ⚠️ 通过网络提供服务也可能触发源码提供义务 | 对 SaaS / 网络服务尤其严格，闭源商业产品应重点规避 |
| **SSPL / 非商业许可 / 自定义“源码可用”协议** | ⚠️ 看具体条款 | ⚠️ 可能限制商业服务 | **不属于标准 OSI 开源协议**，不能仅凭“能看到源码”就认为可商用 |
| **CC BY-NC 等 NC 条款** | ❌ 通常禁止商业使用 | — | 不要用于代码；素材、图标、文档需单独确认 |

> 没有任何开源协议等于“保证不侵权”或“保证可直接上架”。专利、商标、隐私、音频内容版权、应用商店政策仍需单独处理。

### 本项目依赖的实际协议

详细版权与完整许可文本见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和 [`LICENSES/`](LICENSES/)（第三方 Apache-2.0 全文），App 内也可在 **设置 → 第三方开源许可 / Apache License 2.0（第三方组件） / Flutter 开源许可证** 查看。

| 组件 | 用途 / 分发方式 | 协议 |
|------|------------------|------|
| 本项目代码 | App、脚本、文档 | Apache-2.0 |
| Flutter / Dart | 编译进 App | BSD-3-Clause 及 Dart SDK 第三方许可 |
| `path_provider` 及平台实现 | 编译进 App（预留录音模块） | BSD-3-Clause |
| `numpy` | Python 播放器依赖 | BSD-3-Clause 及捆绑组件许可 |
| `sounddevice` | Python 播放器依赖 | MIT |
| `websocket-client` | Python 播放器依赖 | Apache-2.0 |
| PortAudio | sounddevice 可能捆绑的原生库 | MIT 风格许可 |
| FFmpeg | **外部系统程序，未随项目分发** | 取决于构建：常见 LGPL；启用 GPL 组件后为 GPL；`nonfree` 构建不可自由再分发 |
| PulseAudio / PipeWire | Linux 系统服务，外部调用 | 以系统发行版与组件协议为准 |

**结论：**

- **Flutter App 自身**：当前直接依赖均为宽松许可（MIT/BSD/Apache 类），与 Apache-2.0 兼容，没有引入 GPL 代码，可用于闭源商业分发，但必须保留版权、许可与 NOTICE 声明。
- **Python 播放器**：依赖为 BSD/MIT/Apache-2.0，可商用；若打包成 exe 分发，必须随包附带这些许可文本、Apache-2.0 全文及 PortAudio 许可。
- **FFmpeg**：本项目只是调用用户系统中的 `ffmpeg`，没有把它编进 App，因此当前仓库不承担 FFmpeg 二进制再分发义务。**如果你把 FFmpeg 打包进安装包，必须核查构建参数**：优先使用 LGPL 构建并履行对应义务，不要分发 `--enable-nonfree` 版本；GPL 构建的再分发会带来源码开放义务。

### 发布 GitHub 前检查

- [x] 根目录包含 `LICENSE`（Apache-2.0）、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与第三方许可目录 `LICENSES/`。
- [x] App 设置页可查看本项目协议、NOTICE、第三方声明及 Flutter 许可证。
- [x] `.gitignore` 已排除密钥库、`key.properties`、Python 虚拟环境与构建产物。
- [x] `LICENSE` / `NOTICE` 版权人已设置为 `Wtoy-deep`。
- [ ] 确认 `assets/app_icon.png` 的来源和商用授权；如使用第三方图标，补充其许可。
- [ ] 检查 Git 历史中是否曾提交签名密钥、密码、个人隐私地址或其他敏感信息。
- [ ] 在 GitHub 仓库 Settings 中添加 About、Topics，并确认 License 被识别为 Apache-2.0。

### 商业上架前仍需你完成

1. **正式签名**：当前 Android `release` 构建仍使用 debug 签名，只能用于测试，**不能用于正式上架**。请生成自己的 keystore，配置 `key.properties`（已被 `.gitignore` 排除），并妥善备份。
2. **应用包名**：当前为 `com.example.simple_listening`，正式发布前应改为你自己的唯一 applicationId。
3. **应用名称与图标**：确认不侵犯他人商标/版权。
4. **隐私政策**：App 涉及麦克风、MediaProjection、局域网传输，上架商店通常需要隐私政策并说明数据用途；本项目不收集、不上传个人数据，但局域网音频流本身无加密、无鉴权。
5. **安全提示**：默认 `0.0.0.0:8080` 无身份验证，请勿在公共网络使用；商业部署建议增加配对码、TLS 或访问控制。
6. **内容版权**：共享的音乐、视频等音频内容需有合法授权；本项目许可证不覆盖内容版权。
7. **目标 SDK 与商店合规**：随 Flutter/Android 更新检查 targetSdk、前台服务类型、通知权限及应用商店最新政策。
8. **分发 Python 播放器**：若提供打包好的 Windows exe，请把 `THIRD_PARTY_NOTICES.md` 及 numpy / sounddevice / websocket-client / PortAudio 的完整许可一并放入安装包。

---

## 免责声明

本项目仅用于**个人设备之间、同一局域网内的音频共享与技术学习**。请勿用于未经授权的录音、传播受版权保护的内容或侵犯他人隐私。因使用本项目产生的一切法律责任由使用者自行承担。
