## Why

GBAKit 核心模拟器已完成，但缺少可交互的前端。需要一个跨平台的 SDL2 前端应用，将 `gba.framebuffer` 渲染到窗口，接入音频输出和按键输入，使用户能够实际运行和游玩 GBA ROM。

## What Changes

- 新增 `GBARunner` 可执行 target，基于 SDL2 实现完整的 GBA 前端
- SDL2 窗口渲染：将 240×160 RGBA8888 framebuffer 以整数倍缩放显示到窗口
- SDL2 音频输出：通过 SDL2 Audio 回调播放 GBA 立体声 PCM 音频
- SDL2 键盘映射：将键盘按键映射到 GBA 10 个按钮（A/B/L/R/Start/Select/方向键）
- 主循环：以 ~59.73Hz 帧率运行模拟器，处理事件/渲染/音频
- 命令行参数：接受 ROM 文件路径，可选 BIOS 文件路径
- Save state 快捷键：支持快速存档/读档
- 游戏存档持久化：自动保存/加载 `.sav` 文件
- 新增 Swift 对 SDL2 的 C interop 封装（system module）

## Capabilities

### New Capabilities
- `sdl2-rendering`: SDL2 窗口创建、framebuffer 纹理渲染、整数缩放显示
- `sdl2-audio`: SDL2 音频设备初始化、回调驱动的音频输出、采样率匹配
- `sdl2-input`: 键盘到 GBA 按键的映射、事件处理
- `emulator-main-loop`: 主循环架构、帧率控制、事件分发
- `frontend-cli`: 命令行参数解析、ROM/BIOS 加载、存档文件管理

### Modified Capabilities

## Impact

- **新增 target**: `GBARunner`（可执行文件）和 `CSDL2`（系统库模块）
- **Package.swift**: 添加新 target 和系统库依赖
- **外部依赖**: 需要系统安装 SDL2（通过 brew/apt 等包管理器）
- **GBAKit 库本身不受影响**: 前端仅通过 public API 交互
