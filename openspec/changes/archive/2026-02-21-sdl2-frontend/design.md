## Context

GBAKit 是一个纯 Swift 实现的 GBA 模拟器核心库，提供 `framebuffer`（240×160 RGBA8888）、`readAudioSamples`（立体声 16-bit PCM）、`setKeyState` 和 `saveState/loadState` 等 public API。目前缺少可交互的前端应用。

SDL2 是成熟的跨平台多媒体库，通过 Swift 的 C interop 可以直接调用，无需额外 wrapper 库。

## Goals / Non-Goals

**Goals:**
- 通过 SDL2 将 GBA framebuffer 渲染到窗口，支持整数倍缩放
- 通过 SDL2 Audio 播放 GBA 音频输出
- 将键盘输入映射到 GBA 按钮
- 稳定的 ~59.73Hz 主循环
- 支持 save state 快捷键和游戏存档持久化
- 简洁的命令行界面：`GBARunner <rom.gba> [--bios bios.bin] [--scale 3]`

**Non-Goals:**
- GUI 菜单系统（文件选择器、设置面板等）
- 手柄/手掣控制器支持（后续可扩展）
- 网络功能（联机、ROM 下载等）
- 全屏模式或动态缩放
- 多平台打包/安装器
- 调试器界面

## Decisions

### 1. SDL2 C interop 方式：System Module

使用 Swift Package Manager 的 `systemLibrary` target 引入 SDL2。创建 `CSDL2` 模块，通过 `module.modulemap` 映射系统安装的 SDL2 头文件。

**备选方案:**
- 手动编写 Swift bridging header → SPM 不支持 bridging header
- 将 SDL2 源码编译为 SPM target → 过于复杂，SDL2 构建系统不兼容
- 使用 `@_implementationOnly import` → 不必要，CSDL2 本身就是内部依赖

**决定:** systemLibrary 是 SPM 引入系统 C 库的标准做法，使用 `pkg-config` 自动发现库路径。

### 2. 渲染方式：SDL_Texture streaming

创建一个 `SDL_TEXTUREACCESS_STREAMING` 纹理（240×160，`SDL_PIXELFORMAT_ABGR8888`），每帧将 framebuffer 数据通过 `SDL_UpdateTexture` 拷贝到纹理，再用 `SDL_RenderCopy` 以整数倍缩放输出到窗口。

**备选方案:**
- `SDL_Surface` + `SDL_BlitScaled` → 软件缩放，性能差
- OpenGL/Metal 直接渲染 → 过度复杂

**决定:** Streaming texture 是 SDL2 帧缓冲显示的标准方式，利用 GPU 硬件缩放。

### 3. 音频输出方式：SDL2 Audio 回调

使用 `SDL_OpenAudioDevice` 打开音频设备，设置回调函数。回调中从 GBA APU 读取音频样本填充缓冲区。采样率 32768Hz，格式 S16 立体声。

**备选方案:**
- `SDL_QueueAudio` 推送模式 → 延迟控制不如回调精确
- 重采样到标准 44100/48000Hz → 增加复杂度，SDL2 可配置设备采样率

**决定:** 回调模式延迟低，且能自然同步帧率和音频。

### 4. 帧率控制：音视频同步

音频回调驱动消费速率，主循环中 `runFrame()` 后用 `SDL_Delay` 补偿到 ~16.74ms/帧。如果单帧模拟耗时超过帧时间则跳过 delay。

### 5. 项目结构

```
Sources/
  GBAKit/          (现有库，不修改)
  CSDL2/           (system module)
    module.modulemap
  GBARunner/       (可执行 target)
    main.swift     (入口：参数解析、初始化 SDL2、创建 Emulator)
    Emulator.swift (主循环、帧率控制、事件分发)
    Renderer.swift (SDL2 窗口、纹理、渲染)
    Audio.swift    (SDL2 音频设备、回调)
    Input.swift    (键盘映射、事件处理)
    SaveManager.swift (存档文件 I/O)
```

### 6. 像素格式匹配

GBAKit framebuffer 输出 RGBA8888（`UInt32`，字节序：R-G-B-A on little-endian）。SDL2 纹理使用 `SDL_PIXELFORMAT_ABGR8888`（在 little-endian 上字节序匹配 R-G-B-A），可直接 memcpy 无需转换。

## Risks / Trade-offs

- **SDL2 系统依赖** → 用户需要预装 SDL2。文档中说明 `brew install sdl2`（macOS）或 `apt install libsdl2-dev`（Linux）
- **音频同步** → 如果模拟器帧率不稳，音频可能出现爆音。通过环形缓冲区和动态延迟调节缓解
- **Swift 6 并发安全** → SDL2 回调在不同线程。使用 `@unchecked Sendable` 标记共享状态，音频回调中只做内存拷贝，不调用复杂 GBA API
- **pkg-config 路径** → 不同系统 SDL2 安装路径不同。modulemap 中使用 pkg-config 自动发现
