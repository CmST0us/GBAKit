## 1. Project Setup

- [x] 1.1 Create Swift Package structure (Package.swift, Sources/GBAKit/, Tests/GBAKitTests/)
- [x] 1.2 Define shared types (Types.swift: UInt8/16/32 typealiases, GBAKey enum, common constants like clock speed, screen dimensions)
- [x] 1.3 Set up basic test infrastructure with XCTest

## 2. Scheduler

- [x] 2.1 Implement Scheduler with event queue (EventType enum, schedule/cancel/reschedule methods, sorted by target cycle)
- [x] 2.2 Implement cycle tracking (currentCycle: UInt64, advance method, runUntil method)
- [x] 2.3 Write unit tests for Scheduler (event ordering, fire at correct cycle, cancel, reschedule)

## 3. CPU Register File

- [x] 3.1 Implement CPUMode enum (User, FIQ, IRQ, Supervisor, Abort, Undefined, System)
- [x] 3.2 Implement CPSR struct with individual Bool flag fields (N, Z, C, V, I, F, T) and rawValue conversion
- [x] 3.3 Implement RegisterFile with 16 GPR array, banked registers, and mode switching (swap r13/r14, FIQ r8-r12)
- [x] 3.4 Write unit tests for register file (mode switch preserves banked registers, CPSR bit packing round-trip)

## 4. Memory Bus

- [x] 4.1 Implement Bus skeleton with UnsafeMutableRawPointer regions (BIOS 16KB, EWRAM 256KB, IWRAM 32KB, Palette 1KB, VRAM 96KB, OAM 1KB) and init/deinit for memory allocation
- [x] 4.2 Implement read8/read16/read32 with top-level switch dispatch and address mirroring masks
- [x] 4.3 Implement write8/write16/write32 with write restrictions (BIOS read-only, 8-bit Palette/OAM duplication, VRAM 8-bit rules)
- [x] 4.4 Implement alignment handling (32-bit force-align + rotate, 16-bit force-align)
- [x] 4.5 Implement BIOS read protection (only readable when PC is in BIOS range)
- [x] 4.6 Implement open bus behavior (return last prefetched value for unmapped reads)
- [x] 4.7 Implement IORegisters skeleton (read16/write16 switch dispatch, stub handlers for all I/O addresses)
- [x] 4.8 Write unit tests for Bus (region reads/writes, mirroring, alignment rotation, BIOS protection)

## 5. CPU Core - ARM Decoder and Executor

- [x] 5.1 Implement ARM7TDMI CPU class skeleton (registers, pipeline state, references to Bus and Scheduler)
- [x] 5.2 Implement barrel shifter (LSL/LSR/ASR/ROR with immediate and register shift amounts, special cases for amount=0)
- [x] 5.3 Implement ARM LUT decoder (4096-entry table, index from bits[27:20][7:4], fill method with mask/pattern)
- [x] 5.4 Implement ARM condition checking (15 conditions evaluated against CPSR flags)
- [x] 5.5 Implement ARM Data Processing instructions (AND/EOR/SUB/RSB/ADD/ADC/SBC/RSC/TST/TEQ/CMP/CMN/ORR/MOV/BIC/MVN with register and immediate operands, flag updates)
- [x] 5.6 Implement ARM Multiply instructions (MUL, MLA, UMULL, UMLAL, SMULL, SMLAL)
- [x] 5.7 Implement ARM Single Data Transfer instructions (LDR, STR with immediate/register offsets, pre/post indexing, byte/word)
- [x] 5.8 Implement ARM Halfword/Signed Data Transfer instructions (LDRH, STRH, LDRSB, LDRSH)
- [x] 5.9 Implement ARM Block Data Transfer instructions (LDM, STM with all 4 addressing modes, S-bit for user bank transfer)
- [x] 5.10 Implement ARM Branch instructions (B, BL, BX)
- [x] 5.11 Implement ARM PSR Transfer instructions (MRS, MSR with register and immediate operands)
- [x] 5.12 Implement ARM Single Data Swap (SWP, SWPB)
- [x] 5.13 Implement ARM Software Interrupt (SWI)
- [x] 5.14 Implement ARM pipeline (fetch/execute flow, pipeline flush on branch/PC write, PC+8 behavior)
- [x] 5.15 Write unit tests for ARM instructions (each instruction category with known input/output)

## 6. CPU Core - Thumb Decoder and Executor

- [x] 6.1 Implement Thumb LUT decoder (1024-entry table, index from bits[15:6])
- [x] 6.2 Implement Thumb Format 1-2: Move shifted register, Add/Subtract
- [x] 6.3 Implement Thumb Format 3: MOV/CMP/ADD/SUB immediate
- [x] 6.4 Implement Thumb Format 4: ALU operations (16 operations: AND/EOR/LSL/LSR/ASR/ADC/SBC/ROR/TST/NEG/CMP/CMN/ORR/MUL/BIC/MVN)
- [x] 6.5 Implement Thumb Format 5: Hi register operations and BX
- [x] 6.6 Implement Thumb Format 6: PC-relative load (LDR Rd, [PC, #imm])
- [x] 6.7 Implement Thumb Format 7-8: Load/Store with register offset
- [x] 6.8 Implement Thumb Format 9-10: Load/Store with immediate offset, halfword
- [x] 6.9 Implement Thumb Format 11: SP-relative load/store
- [x] 6.10 Implement Thumb Format 12: Load address (ADD Rd, PC/SP, #imm)
- [x] 6.11 Implement Thumb Format 13: Add offset to SP
- [x] 6.12 Implement Thumb Format 14: Push/Pop registers
- [x] 6.13 Implement Thumb Format 15: Multiple load/store (LDMIA, STMIA)
- [x] 6.14 Implement Thumb Format 16-17: Conditional branch, SWI
- [x] 6.15 Implement Thumb Format 18: Unconditional branch
- [x] 6.16 Implement Thumb Format 19: Long branch with link (BL, two-instruction sequence)
- [x] 6.17 Write unit tests for Thumb instructions

## 7. Interrupt Controller

- [x] 7.1 Implement InterruptController with IE, IF, IME registers
- [x] 7.2 Implement interrupt request (set IF bit), acknowledge (write-1-to-clear), and pending check (IME && IE & IF && !CPSR.I)
- [x] 7.3 Implement CPU exception handling (mode switch, LR/SPSR save, vector jump) for IRQ, SWI, and Undefined exceptions
- [x] 7.4 Implement HALT behavior (CPU stops until pending interrupt, scheduler fast-forward)
- [x] 7.5 Write unit tests for interrupt controller

## 8. Timer System

- [x] 8.1 Implement TimerController with 4 timers (counter, reload, control registers)
- [x] 8.2 Implement prescaler-based counting via Scheduler events (calculate overflow cycle, schedule event)
- [x] 8.3 Implement cascade (count-up) mode (timer N increments on timer N-1 overflow)
- [x] 8.4 Implement timer overflow handling (reload, IRQ request, cascade trigger, Sound FIFO notification)
- [x] 8.5 Implement timer counter read (compute current value from elapsed cycles without per-cycle update)
- [x] 8.6 Write unit tests for timers (overflow timing, cascade chain, prescaler accuracy)

## 9. DMA Controller

- [x] 9.1 Implement DMAController with 4 channels (SAD, DAD, CNT_L, CNT_H registers)
- [x] 9.2 Implement immediate DMA transfer (16-bit/32-bit width, source/dest address control modes)
- [x] 9.3 Implement HBlank/VBlank/Special DMA start timing triggers
- [x] 9.4 Implement DMA repeat mode and Increment/Reload address mode
- [x] 9.5 Implement Sound FIFO DMA (DMA1/DMA2 Special: 4-word transfer to FIFO)
- [x] 9.6 Implement DMA-CPU interaction (CPU halted during DMA, priority ordering)
- [x] 9.7 Write unit tests for DMA controller

## 10. PPU - Graphics

- [x] 10.1 Implement PPU skeleton (scanline state machine: HDraw→HBlank→next line, VCOUNT, DISPSTAT flags)
- [x] 10.2 Implement FrameBuffer (240×160 UInt32 RGBA buffer, double-buffered)
- [x] 10.3 Implement palette color conversion (15-bit BGR555 → 32-bit RGBA8888)
- [x] 10.4 Implement Mode 3 bitmap rendering (direct 15-bit color, 240×160)
- [x] 10.5 Implement Mode 4 bitmap rendering (8-bit paletted, page flipping)
- [x] 10.6 Implement Mode 5 bitmap rendering (160×128 direct color, page flipping)
- [x] 10.7 Implement text background rendering (tile fetch, 4bpp/8bpp, screen size, scroll)
- [x] 10.8 Implement affine background rendering (rotation/scaling with PA/PB/PC/PD, reference point)
- [x] 10.9 Implement Mode 0 (4 text BG layers with priority sorting)
- [x] 10.10 Implement Mode 1 (2 text + 1 affine) and Mode 2 (2 affine)
- [x] 10.11 Implement sprite rendering (OAM parsing, tile fetch, size/shape, 4bpp/8bpp, flip, priority)
- [x] 10.12 Implement affine sprites (rotation/scaling via OAM rotation parameters)
- [x] 10.13 Implement layer compositing (BG + sprite priority sorting, transparent pixels)
- [x] 10.14 Implement window effects (WIN0, WIN1, OBJ window, outside window layer masking)
- [x] 10.15 Implement color blending (alpha blend, brightness increase/decrease)
- [x] 10.16 Implement mosaic effect (BG mosaic, OBJ mosaic)
- [x] 10.17 Wire PPU events to Scheduler (HBlank, VBlank, VCounter match) and interrupt requests
- [x] 10.18 Write unit tests for PPU (scanline timing, palette conversion, basic rendering)

## 11. APU - Audio

- [x] 11.1 Implement APU skeleton (sample generation, ring buffer output)
- [x] 11.2 Implement PSG Channel 1 (square wave with sweep, duty cycle, envelope)
- [x] 11.3 Implement PSG Channel 2 (square wave, duty cycle, envelope)
- [x] 11.4 Implement PSG Channel 3 (wave channel, wave RAM, volume, bank switching)
- [x] 11.5 Implement PSG Channel 4 (noise, LFSR 15-bit/7-bit, envelope)
- [x] 11.6 Implement DirectSound channels A and B (FIFO, DMA refill, Timer-driven sample rate)
- [x] 11.7 Implement audio mixing (6 channels, stereo assignment, master volume, PSG/DirectSound ratio)
- [x] 11.8 Wire APU sample generation to Scheduler events
- [x] 11.9 Write unit tests for APU (channel output, FIFO behavior, mixing)

## 12. Cartridge

- [x] 12.1 Implement ROM loading and header parsing (game title, game code, maker code)
- [x] 12.2 Implement save type auto-detection (scan ROM for signature strings)
- [x] 12.3 Implement SRAM save (32KB byte-addressable at 0x0E000000)
- [x] 12.4 Implement Flash save (64KB/128KB, command sequences, sector erase, bank switch)
- [x] 12.5 Implement EEPROM save (512B/8KB, serial bit-stream protocol)
- [x] 12.6 Implement save data export/import (Data blob for frontend persistence)
- [x] 12.7 Write unit tests for cartridge (header parsing, save type detection, SRAM/Flash read-write)

## 13. Keypad Input

- [x] 13.1 Implement Keypad with KEYINPUT register (active-low, 10 buttons) and external setKeyState API
- [x] 13.2 Implement KEYCNT register and keypad interrupt logic (OR/AND mode, IRQ trigger)
- [x] 13.3 Write unit tests for keypad

## 14. System Integration

- [x] 14.1 Implement GBA main class (init with BIOS/ROM, assemble all subsystems, wire Bus↔IORegisters↔subsystems)
- [x] 14.2 Implement runFrame() (execute 280896 cycles via Scheduler, produce framebuffer and audio)
- [x] 14.3 Implement BIOS HLE for common SWI functions (Div, Sqrt, CpuSet, CpuFastSet, LZ77, VBlankIntrWait, etc.)
- [x] 14.4 Implement post-boot register initialization for BIOS-less startup
- [x] 14.5 Implement public API surface (framebuffer, audioSamples, setKeyState, saveState/loadState)
- [x] 14.6 Wire all I/O register reads/writes to subsystems in IORegisters
- [x] 14.7 Integration test: boot a simple homebrew ROM to first frame output

## 15. Save State

- [x] 15.1 Implement Codable/binary serialization for all subsystem state (CPU, Bus memory, PPU, APU, DMA, Timer, Interrupt, Scheduler)
- [x] 15.2 Implement saveState() → Data and loadState(Data) on GBA class
- [x] 15.3 Write unit tests for save state round-trip
