# 汇芯录屏（Huixin Screen Studio）

> **免费、开源、纯 Swift 原生的 macOS 高清露脸录屏工具** —— 零订阅费、无水印、原生二进制仅 ~1.7 MB，轻松拍出 Screen Studio 级别的软件教程与产品演示视频。

![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
![Architecture](https://img.shields.io/badge/Apple%20Silicon-Native-C8102E)
![License](https://img.shields.io/badge/License-MIT-green)
![Version](https://img.shields.io/badge/Version-v1.0.0-C8102E)

---

## ✨ 为什么做「汇芯录屏」？

商业录屏软件（如 Screen Studio）每年订阅费动辄 $108+/年，而传统免费工具又往往缺少自动缩放、精致圆角背景和开箱即用的圆形露脸画中画。

**汇芯录屏**基于苹果官方原生框架（`ScreenCaptureKit` + `AVFoundation` + `CoreImage / Metal` + `VideoToolbox`）从零打造，**零第三方依赖、完全本地离线运行、永久免费开源**：

- 🎥 **60 FPS 高清录屏 + 系统内录**：原生支持全屏与指定窗口录制，无需安装 BlackHole 等虚拟声卡即可直接内录电脑系统声音。
- 🧑‍💻 **高清露脸画中画**：独立摄像头采集通道，完美支持 Mac 内置摄像头与 **iPhone 连续互通相机（人像虚化单反级画质）**；支持圆形 / 圆角矩形、四角位置、大小缩放与水平镜像。
- 🎙️ **防白录麦克风设计**：音视频采集通道物理隔离 + 48kHz 16-bit PCM 标准重采样，自动避开腾讯会议/Zoom 等虚拟声卡，开录前提供**实时音量跳动条**肉眼确认收音。
- 🔍 **点击自动平滑缩放 + 红圈波纹**：录制时后台轻量捕获鼠标轨迹与点击事件，停止后自动规划丝滑缓动推近缩放区间，支持时间轴逐个开启/关闭与倍率微调（`1.2x ~ 2.4x`）。
- 🎨 **6 套精选渐变背景 + 实时预览**：内置汇芯暗红、午夜极光、深海蔚蓝、日落琥珀、极简暗岩、霜白画布 6 套背景，支持实时调节画面边距、圆角、投影并同步播放声音预览。
- ⚡ **苹果硬件加速导出 MP4**：支持一键导出 **1080P / 4K、30 / 60 FPS** 高清 MP4，自动混入系统声音与麦克风人声。
- 🔴 **顶部菜单栏一键控录**：点击开始录制后主窗口自动收起不挡画面，点击 Mac 顶部菜单栏 `🔴 00:xx 停止` 即可随时结束并直达后期预览台。

---

## 🚀 快速安装（两种方式）

### 方式一：AI 对话框零门槛一键安装（推荐新手）

直接复制下面这段话，发给你的 **Antigravity / WorkBuddy / Codex / Claude Code**：

```text
请帮我克隆 https://github.com/sixwei2025/huixin-screen-studio 并运行里面的 ./build_app.sh，编译打包安装到 /Applications/汇芯录屏.app 后直接帮我打开。
```

### 方式二：终端一键编译安装（仅需 5 秒）

前置要求：**macOS 14.0+**（建议 Apple Silicon M1/M2/M3/M4）且已安装 Xcode 或 Command Line Tools。

```bash
git clone https://github.com/sixwei2025/huixin-screen-studio.git
cd huixin-screen-studio
chmod +x build_app.sh
./build_app.sh
open "/Applications/汇芯录屏.app"
```

> `build_app.sh` 会自动以 Release 模式编译原生二进制、生成应用图标、自动检测本机 Apple Development 证书签名（无证书时回退本地签名），并安装至 `/Applications/汇芯录屏.app`。

---

## 🔐 首次运行权限配置

首次打开「汇芯录屏」时，请按右上角三颗状态胶囊引导依次开启权限：

1. **屏幕录制**：前往「系统设置 → 隐私与安全性 → 录屏与系统录音」，开启 **「汇芯录屏」** 后点击软件内的 **「已开启？重启生效」**。
2. **摄像头 & 麦克风**：点击对应胶囊并在系统弹窗中允许即可，界面将立刻出现实时露脸预览与绿色音量条。

> 💡 **小技巧**：如果手头有 iPhone，把 iPhone 架在电脑屏幕上方并在摄像头下拉框选择你的 iPhone，即可零成本开启苹果连续互通相机 + 系统人像虚化，露脸画质瞬间翻倍！

---

## 🏗️ 架构与模块说明

```mermaid
flowchart LR
    A[ScreenCaptureKit<br/>60fps 屏幕 + 系统内录] --> D[RecordingSession<br/>原始素材包]
    B[AVFoundation 双独立会话<br/>高清摄像头 + 48kHz 麦克风] --> D
    C[CursorTracker<br/>鼠标轨迹与点击事件] --> E[ZoomPlanner<br/>点击聚类与缓动曲线]
    D --> F[StudioRenderer<br/>Metal/CoreImage GPU 合成]
    E --> F
    F --> G[实时预览画布 + AVAudioPlayer]
    F --> H[VideoToolbox 硬件加速<br/>1080P / 4K 60fps MP4 导出]
```

核心源码目录（`Sources/HuixinScreenStudio/`）：

| 文件 | 职责说明 |
| :--- | :--- |
| `HuixinScreenStudioApp.swift` | 应用入口、沉浸式透明顶栏与顶部菜单栏红点停止控制 |
| `ContentView.swift` | 暗色工作室 UI：准备页实时预览、录制页、后期预览与调参导出台 |
| `StudioViewModel.swift` | 全局状态机、录制/预览/音频播放/导出调度与自动权限刷新 |
| `ScreenRecorder.swift` | 基于 `ScreenCaptureKit` 的高清全屏/窗口与系统音频采集 |
| `CameraManager.swift` | 摄像头与麦克风物理隔离采集、虚拟声卡过滤与实时音量电平计算 |
| `CursorTracker.swift` | 全局鼠标坐标/点击采样与自动平滑缩放区间规划算法（`ZoomPlanner`） |
| `StudioRenderer.swift` | Metal/CoreImage 单帧 GPU 合成、点击波纹、圆角投影与硬件加速 MP4 导出 |
| `PermissionsManager.swift` | macOS 录屏/摄像头/麦克风权限检测与系统设置跳转 |
| `Models.swift` | 6 套背景预设、导出规格、外观参数与轨迹数据模型 |

---

## 🗺️ 迭代路线图（Roadmap）

- [x] macOS 原生 60fps 高清录屏 + 系统音频内录
- [x] 独立通道高清圆形/圆角露脸 + 实时音量绿条防白录
- [x] 点击自动平滑缩放 + 点击红圈波纹 + 时间轴开关
- [x] 6 套精选背景 + 1080P/4K 60fps 硬件加速导出
- [ ] 时间轴首尾快速裁剪与片段剪切
- [ ] 自定义缩放时间点手动增删与缩放焦点拖拽
- [ ] 录制时一键自动隐藏桌面图标与键盘快捷键悬浮提示
- [ ] 本地 Whisper 自动生成单行字幕烧录

欢迎提交 Issue 或 Pull Request 一起把它打磨成最好用的 Mac 开源录屏工具！

---

## 👤 关于作者

**袁六伟** · 台州汇芯创始人，得到 / 华为分享老师，多家企业 AI 落地顾问；累计带出实战学员 **7,000+**，服务企业商单客户 **100+**（覆盖近 20 个行业）。

- 微信公众号 / 视频号：**袁六伟**
- GitHub：[https://github.com/sixwei2025](https://github.com/sixwei2025)

如果这个小工具帮到了你，欢迎点一颗 **Star ⭐** 支持开源！
