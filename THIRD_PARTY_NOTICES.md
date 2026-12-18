# 第三方开源许可声明 / Third-Party Notices

本文件适用于 `SimpleListening`（开发包名 `simple_listening`）项目。项目自身代码以 **Apache License 2.0** 发布，版权人为 **Wtoy-deep**，详见根目录 `LICENSE` 与 `NOTICE`。

本文件按分发方式区分：

- **A. 随编译后的 App 分发**：必须保留对应版权与许可声明。
- **B. 可选 Python 播放器依赖**：由使用者通过 pip 自行安装；分发便携版、打包 exe 或随安装包一起分发时，也必须保留对应许可。
- **C. 外部系统工具与服务**：本项目不捆绑、不重新分发它们的二进制文件；商用部署时仍需遵守其各自许可。

> 本文件是发布合规整理，不构成法律意见。若你修改依赖版本、增加新依赖、捆绑 FFmpeg 或打包 Python 播放器，请同步更新本文件，并以对应版本的上游 `LICENSE` / `NOTICE` 为准。

---

## A. 随 Flutter App 分发的组件

### 1. Flutter Framework / Dart SDK

- 项目：https://github.com/flutter/flutter
- 许可：**BSD-3-Clause**（Flutter Framework）；Dart SDK 同时包含其第三方组件许可。
- 说明：编译后的 Android / Linux App 包含 Flutter Engine、Dart 运行时等。完整许可证可在 App 的「设置 → Flutter 开源许可证」中查看，也可在 Flutter SDK 安装目录查看。
- 版权：Copyright 2014 The Flutter Authors 及贡献者。

Flutter Framework 的主要许可文本：

```
Copyright 2014 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### 2. path_provider 及平台实现

- 包名：`path_provider`、`path_provider_android`、`path_provider_foundation`、`path_provider_linux`、`path_provider_windows`、`path_provider_platform_interface`
- 项目：https://github.com/flutter/packages/tree/main/packages/path_provider
- 许可：**BSD-3-Clause**
- 版权：Copyright 2013 The Flutter Authors

```
Copyright 2013 The Flutter Authors

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### 3. 其他 Dart / Flutter 传递依赖

App 还包含 `pubspec.lock` 中列出的传递依赖。它们各自的版权与许可文本由 Flutter 的 License 注册表收集，可通过以下方式查看：

- App 内：**设置 → Flutter 开源许可证**
- 开发环境：`flutter pub get` 后查看各包目录下的 `LICENSE`
- 重新生成许可页面内容：`flutter build apk --release` 会自动收集依赖许可

---

## B. 可选 `audio_player.py` 的 Python 依赖

以下依赖**不包含在 Flutter APK 中**。用户按 README 执行 `pip install` 时由 PyPI 安装。若你将脚本与这些库一起分发，或使用 PyInstaller 等工具打包成 exe / 安装包，则必须随该分发物保留各自完整许可证。

### 1. numpy

- 项目：https://github.com/numpy/numpy
- 许可：**BSD-3-Clause**；NumPy 发行包还可能包含其他捆绑组件的许可（`BSD-3-Clause AND 0BSD AND MIT AND Zlib AND CC0-1.0`，以具体版本为准）。
- 版权：Copyright (c) 2005-2026, NumPy Developers.

```
Copyright (c) 2005-2026, NumPy Developers.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

    * Redistributions of source code must retain the above copyright
       notice, this list of conditions and the following disclaimer.

    * Redistributions in binary form must reproduce the above
       copyright notice, this list of conditions and the following
       disclaimer in the documentation and/or other materials provided
       with the distribution.

    * Neither the name of the NumPy Developers nor the names of any
       contributors may be used to endorse or promote products derived
       from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### 2. sounddevice

- 项目：https://github.com/spatialaudio/python-sounddevice
- 许可：**MIT License**
- 版权：Copyright (c) 2015-2025 Matthias Geier

```
Copyright (c) 2015-2025 Matthias Geier

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### 3. websocket-client

- 项目：https://github.com/websocket-client/websocket-client
- 许可：**Apache License 2.0**
- 要求：保留版权、许可与 NOTICE（如有）；说明对文件的修改；专利授权与终止条款适用。
- 完整许可文本：见 [`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt)（与根目录 [`LICENSE`](LICENSE) 文本相同），或 https://www.apache.org/licenses/LICENSE-2.0.txt 。App 内可在「设置 → Apache License 2.0（第三方组件）」查看。

如果你重新分发 websocket-client 的源码或二进制，必须随附完整 Apache-2.0 许可证；若上游发行包包含 NOTICE 文件，也必须一并保留。

### 4. PortAudio（sounddevice 的原生音频库）

- 项目：https://www.portaudio.com/
- 许可：**PortAudio License（MIT 风格，允许商用与闭源分发）**
- 版权：Copyright (c) 1999-2006 Ross Bencina and Phil Burk 及贡献者。
- 说明：Windows / macOS 的 `sounddevice` wheel 可能捆绑 `libportaudio` / `portaudio.dll`。若你打包 Python 播放器，必须保留 PortAudio 许可。
- 完整许可：https://github.com/PortAudio/portaudio/blob/master/LICENSE.txt

PortAudio 许可核心文本：

```
PortAudio Portable Real-Time Audio Library
Copyright (c) 1999-2006 Ross Bencina and Phil Burk

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files
(the "Software"), to deal in the Software without restriction,
including without limitation the rights to use, copy, modify, merge,
publish, distribute, sublicense, and/or sell copies of the Software,
and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

> PortAudio 社区还提出两项**非约束性请求**：希望将修改反馈给上游，并在分发时保留这些请求。它们不是强制条件。
>
> 若使用的是启用 **ASIO** 的 PortAudio 二进制，还涉及 Steinberg ASIO SDK 的条款；商用分发前请单独核查，或使用不含 ASIO 的标准构建。

---

## C. 外部系统工具与服务（不随本项目捆绑）

### 1. FFmpeg（仅桌面端运行时外部调用）

- 项目：https://ffmpeg.org/
- 当前用法：Linux / 桌面端通过 `Process.start('ffmpeg', ...)` 调用用户系统安装的 FFmpeg，**未将 FFmpeg 二进制编入 APK，也未随仓库分发**。
- 许可：FFmpeg 默认构建通常为 **LGPL-2.1-or-later**；启用某些组件（如 x264、x265、libxvid 等）后整体可能变为 **GPL-2.0-or-later 或 GPL-3.0**，具体取决于构建配置。
- 商用要求：
  - 仅调用系统 PATH 中的 FFmpeg 进程，通常不把 FFmpeg 的许可义务传染给你的 App 代码；但如果**下载、捆绑或随安装包分发 FFmpeg**，必须按该构建的实际许可证履行义务（提供对应源码、许可文本、构建配置等）。
  - 发布前用 `ffmpeg -version` 与 `ffmpeg -buildconf` 检查实际构建的 `--enable-gpl`、`--enable-nonfree` 等标志。
  - **不要分发启用了 `--enable-nonfree` 的构建用于商业用途**；GPL 构建若要分发，必须履行 GPL 源码开放义务。
  - 最稳妥的商业方案：使用官方 LGPL 构建、动态链接/独立进程调用、保留其许可与源码获取方式，或改用合法授权的商业音频采集 SDK。

### 2. PulseAudio / PipeWire / ALSA

- 这些是 Linux 系统音频服务，由操作系统发行版提供，本项目不复制其代码或二进制。
- 通过 `pactl` / `pw-cli` / `wpctl` 等系统命令枚举音频源；商用设备的系统镜像若包含这些组件，应遵守各发行版与组件自身的许可证。

### 3. Android SDK / AndroidX / Kotlin

- Android SDK 构建工具、Kotlin 编译器、Gradle 插件等仅用于开发与构建，不代表本项目代码采用其许可证。
- 本项目已移除未使用的 `androidx.media:media` 依赖。Android 系统 API（MediaProjection、AudioRecord 等）的使用还需遵守 Android SDK 条款与设备厂商政策。

---

## D. 商标、图标与内容权利

- “Flutter”“Android”“Google”“Python”“NumPy”“FFmpeg”等名称和标识属于各自权利人。本项目名称与应用图标如需用于商业上架，请自行确认不侵犯他人商标或版权。
- `assets/app_icon.png` 的来源与授权由项目维护者负责。若该图标来自第三方素材库、AI 生成或他人作品，发布前应确认其许可允许商业使用与修改。
- 应用捕获、传输、播放的音频内容（音乐、视频、游戏声音等）的版权归原权利人。技术工具本身的开源许可**不包含任何音频内容授权**，商用运营时需另行取得必要的内容授权。

---

## E. 每次发布前的检查清单

1. 更新 `pubspec.yaml` 与 `lib/settings_page.dart` 中的版本号。
2. 执行 `flutter pub get`，如依赖有变化，更新本文件与 `pubspec.lock`。
3. 打开 App → 设置 → 本项目开源协议 / NOTICE 归属声明 / 第三方开源许可 / Flutter 开源许可证，确认可正常查看。
4. 若分发 Python 脚本或其打包版，把 B 节完整许可一并放入分发包。
5. 若捆绑 FFmpeg，核查 `ffmpeg -buildconf` 并按实际 LGPL/GPL/nonfree 配置履行义务。
6. 使用自己的正式签名密钥替换 debug 签名；不要把密钥库、密码或 `key.properties` 提交到 GitHub。
7. 确认应用图标、名称、隐私政策、局域网无认证风险提示均符合发布地区和应用商店要求。
