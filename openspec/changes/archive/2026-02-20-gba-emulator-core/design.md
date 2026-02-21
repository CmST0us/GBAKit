## Context

GBAKit 是一个从零构建的纯 Swift GBA 模拟器核心库。GBA 硬件基于 16.78MHz ARM7TDMI CPU，配合 PPU（240×160 LCD）、APU（6 通道音频）、DMA、Timer 等子系统。整个系统通过共享内存总线通信。

当前项目是空白状态，需要从 Swift Package 骨架开始构建。前端将通过 SDL 对接，但不在本变更范围内。

关键约束：
- 纯 Swift 实现，零第三方依赖
- 核心库平台无关（不依赖 UIKit/AppKit/Metal）
- 优先可读性和可维护性，其次才是极致性能

## Goals / Non-Goals

**Goals:**
- 构建功能完整的 GBA 模拟器核心库
- 高游戏兼容性（可通过标准测试 ROM 如 AGS、mGBA test suite）
- 代码可读性高，模块职责清晰，新贡献者容易理解
- 架构可扩展（后续可加 JIT、像素级精确渲染等）

**Non-Goals:**
- 不包含前端 UI / SDL 集成（仅提供核心 API）
- 不实现 JIT 动态重编译（初版使用解释器）
- 不实现 GBA 联机/串口通信
- 不实现调试器 UI（但架构上预留接口）
- 不追求逐周期精确（cycle-accurate），以逐扫描线级别为目标

## Decisions

### D1: CPU — 解释执行 + LUT 解码

**选择**: 使用查找表（LUT）解码 + 解释执行
**替代方案**: 逐周期模拟 / JIT 动态重编译
**理由**:
- LUT 解码将 ARM 指令按 bits[27:20][7:4] 编为 12-bit 索引（4096 条目），Thumb 按 bits[15:6] 编为 10-bit 索引（1024 条目），O(1) 查表
- 解释执行在现代硬件上性能充足（GBA 仅 16.78MHz）
- 可读性远优于 JIT，每条指令逻辑独立可测
- 后续可选引入 Swift Macro 在编译期生成 LUT 并检测 pattern 冲突

### D2: 寄存器 — 直接数组 + 模式切换时 swap

**选择**: 16 个 GPR 存储在数组中，模式切换时交换 banked 寄存器
**替代方案**: 统一大数组 + 索引映射
**理由**:
- GBA 游戏 99%+ 时间在 User/IRQ 模式，模式切换极稀少
- 直接数组访问（`gpr[rn]`）是最热路径，必须零开销
- CPSR 标志位拆分存储为独立 Bool，避免条件判断时的位操作

### D3: 内存总线 — Switch 派发 + UnsafeMutableRawPointer

**选择**: 顶层 switch(address >> 24) 分发到不同区域，底层用 UnsafeMutableRawPointer 直接内存访问
**替代方案**: 页表函数指针 / Protocol-based 派发
**理由**:
- switch 在仅 ~15 个区域时编译器会生成跳转表，开销极小
- UnsafeMutableRawPointer.load(as:) 单指令完成 8/16/32-bit 读取，无字节拼接开销
- GBA 和 Apple 平台都是小端序，无需字节序转换
- I/O 寄存器区域（0x04000000）由专用 IORegisters 类处理，每个寄存器显式匹配读写副作用

### D4: 时序同步 — 事件驱动调度器

**选择**: 中心化事件调度器（Scheduler），CPU 自由运行到下一个事件点
**替代方案**: 逐周期锁步同步
**理由**:
- CPU 可以批量执行多条指令直到下一个事件，减少 90%+ 函数调用开销
- 事件队列按周期排序，PPU scanline、Timer 溢出、DMA 触发等都注册为事件
- 兼容性不受影响 — 事件在精确周期触发
- 大多数现代模拟器（mGBA、NanoBoyAdvance）采用此方案

### D5: PPU — 逐扫描线渲染

**选择**: 逐扫描线（scanline-by-scanline）渲染
**替代方案**: 逐像素精确渲染 / 基于帧的渲染
**理由**:
- 绝大多数 GBA 游戏在扫描线粒度上编程，scanline 渲染兼容性好
- 比逐像素快得多，比基于帧兼容性好得多
- 每条扫描线结束时触发 HBlank 事件，自然契合事件驱动调度器
- 后续可扩展到逐像素级别以支持 mid-scanline 特效

### D6: 音频 — 采样缓冲输出

**选择**: APU 按固定采样率（32768Hz 或 48000Hz）生成采样填入环形缓冲，前端按需读取
**替代方案**: 回调驱动
**理由**:
- 解耦核心库与音频后端
- 前端（SDL audio callback）只需从缓冲区读取，不影响模拟器运行节奏
- 可以在不同采样率的后端之间切换

### D7: 卡带存档 — 运行时自动检测类型

**选择**: 通过 ROM 内容特征（搜索字符串签名如 "SRAM_V", "FLASH_V", "EEPROM_V"）自动检测存档类型
**替代方案**: 需要用户手动指定 / 维护数据库
**理由**:
- 大多数商业 ROM 包含存档类型签名字符串
- mGBA 等成熟模拟器也使用此方案
- 对未检测到的 ROM 可回退到默认行为

### D8: 项目结构 — Swift Package + 可选 Macro Target

```
GBAKit/
├── Package.swift
├── Sources/
│   ├── GBAKit/
│   │   ├── Core/           ← GBA, Scheduler, Types
│   │   ├── CPU/            ← ARM7TDMI, Decoder, Executor, Registers
│   │   ├── Memory/         ← Bus, RAM, BIOS, IORegisters
│   │   ├── Graphics/       ← PPU, Background, Sprite, Effects
│   │   ├── Audio/          ← APU, Channels, DirectSound
│   │   ├── IO/             ← DMA, Timer, Keypad, Interrupts
│   │   └── Cartridge/      ← ROM, SRAM, Flash, EEPROM
│   └── GBAKitMacros/       ← (可选) Swift Macro 实现
├── Tests/
│   └── GBAKitTests/
│       ├── CPUTests/
│       ├── MemoryTests/
│       └── ...
```

## Risks / Trade-offs

- **[纯解释执行性能]** → 现代 Mac/iPhone 性能充裕，GBA 仅 16.78MHz；若不足可后续引入基本块缓存或 JIT
- **[UnsafePointer 安全性]** → 内存区域读写使用 unsafe 指针，需要仔细验证边界检查；通过单元测试和测试 ROM 覆盖
- **[I/O 寄存器副作用复杂度]** → 400+ 个 I/O 寄存器，部分有复杂的读写副作用；逐步实现，优先覆盖高频使用的寄存器
- **[边缘硬件行为]** → 非对齐访问旋转、open bus 行为等对兼容性关键；参考 GBATEK 文档和 mGBA 测试套件逐步修正
- **[Swift Macro 复杂度]** → Macro target 增加构建复杂度；作为可选增强，初期用运行时 LUT 构建替代
