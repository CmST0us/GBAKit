## Why

使用纯 Swift 实现一个 GBA (Game Boy Advance) 模拟器核心库（GBAKit），不依赖任何第三方库。GBA 拥有大量经典游戏，一个高可读性、易维护的 Swift 原生模拟器可以作为学习和娱乐用途。目标是兼容性好、代码清晰、架构可扩展。

## What Changes

- 新建 Swift Package `GBAKit`，作为独立的模拟器核心库
- 实现 ARM7TDMI CPU 解释器（ARM 指令集 + Thumb 指令集）
- 实现 GBA 内存总线和内存映射系统
- 实现 PPU 图形渲染（逐扫描线渲染，支持 Mode 0-5）
- 实现事件驱动调度器（Scheduler）统一管理 CPU/PPU/Timer/DMA 时序
- 实现 DMA 控制器（4 通道）
- 实现定时器系统（4 个定时器，支持级联）
- 实现中断控制器
- 实现卡带加载与存档系统（SRAM/Flash/EEPROM）
- 实现 APU 音频系统（4 个传统通道 + 2 个 DirectSound 通道）
- 实现按键输入处理
- 提供平台无关的公共 API，前端通过 SDL 对接

## Capabilities

### New Capabilities
- `cpu-arm7tdmi`: ARM7TDMI CPU 解释器，包括 ARM/Thumb 双指令集、寄存器文件、条件执行、桶形移位器、流水线模拟
- `memory-bus`: 内存总线与地址映射系统，包括 BIOS/EWRAM/IWRAM/VRAM/OAM/Palette/IO 区域，对齐访问、镜像、Open Bus 行为
- `ppu-graphics`: PPU 图形处理单元，逐扫描线渲染，支持 4 个背景层、128 个精灵、窗口/混合/马赛克特效、Mode 0-5
- `scheduler`: 事件驱动调度器，统一管理所有子系统的时钟同步
- `dma-controller`: 4 通道 DMA 控制器，支持立即/HBlank/VBlank/Special 触发模式
- `timer-system`: 4 个硬件定时器，支持级联模式和溢出中断
- `interrupt-controller`: 中断管理系统，包括 IE/IF/IME 寄存器和中断优先级处理
- `cartridge`: 卡带系统，ROM 加载、头部解析、存档支持（SRAM/Flash 64K-128K/EEPROM 512B-8KB）
- `apu-audio`: 音频处理单元，方波/波形/噪声/DirectSound 通道，音频采样输出
- `keypad-input`: 按键输入处理与按键中断支持
- `gba-system`: 顶层 GBA 系统集成，组装所有子系统，提供 `runFrame()`/`framebuffer`/`audioSamples`/`setKeyState` 等公共 API

### Modified Capabilities

（无，这是全新项目）

## Impact

- 新建 Swift Package 项目结构（Sources/GBAKit + Tests/GBAKitTests）
- 可能使用 Swift Macros 辅助 CPU 指令解码（需要单独的 Macro target）
- 前端 SDL 集成不在本变更范围内，仅提供核心库 API
- 无外部依赖
