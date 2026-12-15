<div align="center">

![汇芯录屏 Huixin Screen Studio Banner](assets/hero-banner.png)

# 汇芯录屏（Huixin Screen Studio）

**免费、开源、纯 Swift 原生的 macOS 高清露脸录屏工具**  
零订阅费 · 无水印 · 原生二进制仅 1.7 MB · 轻松拍出 Screen Studio 级别的软件教程与产品演示视频

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)](https://github.com/sixwei2025/huixin-screen-studio)
[![Swift](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)](https://github.com/sixwei2025/huixin-screen-studio)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-Native-C8102E)](https://github.com/sixwei2025/huixin-screen-studio)
[![License](https://img.shields.io/badge/License-MIT-22C55E)](LICENSE)
[![Version](https://img.shields.io/badge/Version-v1.0.0-C8102E)](CHANGELOG.md)

</div>

---

## 📸 真实界面预览（所见即所得）

![汇芯录屏后期调参与导出工作台](assets/editor-screenshot.png)

---

## ✨ 为什么选择「汇芯录屏」？

| 对比维度 | **汇芯录屏（本项目）** | Screen Studio | OBS Studio |
| :--- | :---: | :---: | :---: |
| **价格与授权** | **永久免费开源（MIT）** | \$108 / 年（纯订阅制） | 免费开源（GPL） |
| **安装体积** | **~1.7 MB 纯原生 Swift** | ~150 MB+ | ~250 MB+ |
| **60FPS 录屏 + 系统内录** | ✅ 原生免装虚拟声卡 | ✅ | 需手动配置虚拟声卡 |
| **高清圆形 / 圆角露脸** | ✅ 开箱即用 + 支持 iPhone 相机 | ✅ | 需手动做遮罩滤镜 |
| **点击自动平滑缩放** | ✅ 自动聚类 + 时间轴逐段开关 | ✅ | ❌ 不支持 |
| **6 套精选渐变背景 + 圆角投影** | ✅ 实时预览一键切换 | ✅ | ❌ 需手动拼素材 |
| **防白录实时音量绿条** | ✅ 物理隔离采集 + 自动过滤虚拟麦 | ✅ | 有混音器 |
| **Apple VideoToolbox 硬件加速** | ✅ 1080P / 4K 60fps MP4 | ✅ | ✅ |

---

## 🎨 6 套精选渐变画布与露脸排版

![内置 6 套精选渐变画布与露脸排版](assets/themes-showcase.png)

- **自由外观微调**：支持实时拖动调节画面边距（Padding）、窗口圆角、柔和投影强度。
- **灵活露脸控制**：圆形 / 圆角矩形一键切换，左下 / 右下 / 左上 / 右上四角任意摆放，支持大小缩放与自拍水平镜像。
- **画质外挂技巧**：把 iPhone 架在屏幕上方，在摄像头下拉框直接选你的 **iPhone（连续互通相机）**，即可零成本获得单反级人像虚化高清露脸！

---

## 🚀 快速安装（零门槛）

### 方式一：AI 对话框一句话全自动安装（推荐新手）

直接复制下面这段话，发给你的 **Antigravity / WorkBuddy / Codex / Claude Code**：

```text
请帮我克隆 https://github.com/sixwei2025/huixin-screen-studio 并运行里面的 ./build_app.sh，编译打包安装到 /Applications/汇芯录屏.app 后直接帮我打开。
```

### 方式二：终端 5 秒一键编译安装

前置要求：**macOS 14.0+**（推荐 Apple Silicon M1/M2/M3/M4）且已安装 Xcode 或 Command Line Tools。

```bash
git clone https://github.com/sixwei2025/huixin-screen-studio.git
cd huixin-screen-studio
chmod +x build_app.sh
./build_app.sh
open "/Applications/汇芯录屏.app"
```

> `build_app.sh` 会自动以 Release 模式编译原生 arm64 二进制、生成汇芯红高清应用图标、自动使用本机 Apple Development 证书签名（无证书时回退本地签名），并安装至 `/Applications/汇芯录屏.app`。

---

## 🔐 首次运行 3 步权限指南

1. **屏幕录制**：点击软件右上角「开启录屏」→ 在「系统设置 → 隐私与安全性 → 录屏与系统录音」勾选 **汇芯录屏** → 点击软件内的 **「已开启？重启生效」**。
2. **摄像头 & 麦克风**：点击对应胶囊并在弹窗中点击「允许」，准备页会立刻出现圆形实时露脸与绿色音量跳动条。
3. **开始与停止**：点击汇芯红 **「开始高清录制」** 后主窗口自动收起不挡画面；点击 Mac 顶部菜单栏 `🔴 00:xx 停止` 即可结束并直达后期预览台。

---

## 🏗️ 纯原生三阶段硬件加速架构

![汇芯录屏三阶段硬件加速流水线架构](assets/pipeline-architecture.png)

<details>
<summary><b>📂 点击展开：核心源码模块清单（Sources/HuixinScreenStudio/）</b></summary>

| 文件 | 职责说明 |
| :--- | :--- |
| `HuixinScreenStudioApp.swift` | 应用入口、沉浸式透明顶栏与顶部菜单栏红点停止控制 |
| `ContentView.swift` | 暗色工作室 UI：准备页实时预览、录制页、后期预览与调参导出台 |
| `StudioViewModel.swift` | 全局状态机、录制/预览/人声同步播放/导出调度与权限管理 |
| `ScreenRecorder.swift` | 基于 `ScreenCaptureKit` 的高清全屏/窗口与系统音频采集 |
| `CameraManager.swift` | 摄像头与麦克风物理隔离采集、虚拟声卡过滤与实时音量电平计算 |
| `CursorTracker.swift` | 全局鼠标坐标/点击采样与自动平滑缩放区间规划算法（`ZoomPlanner`） |
| `StudioRenderer.swift` | Metal/CoreImage 单帧 GPU 合成、点击波纹、圆角投影与硬件加速 MP4 导出 |
| `PermissionsManager.swift` | macOS 录屏/摄像头/麦克风权限检测与系统设置跳转 |
| `Models.swift` | 6 套背景预设、导出规格、外观参数与轨迹数据模型 |

</details>

---

## 🗺️ 迭代路线图（Roadmap）

- [x] macOS 原生 60fps 高清录屏 + 系统音频内录
- [x] 独立通道高清圆形/圆角露脸 + 实时音量绿条防白录
- [x] 点击自动平滑缩放 + 点击红圈波纹 + 时间轴逐段开关
- [x] 6 套精选背景 + 1080P / 4K 60fps 硬件加速导出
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

如果这个开源小工具帮到了你，欢迎点一颗 **Star ⭐** 支持！
