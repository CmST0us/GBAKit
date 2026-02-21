## ADDED Requirements

### Requirement: System initialization
The GBA system SHALL be initialized with an optional BIOS (Data?) and a ROM (Data). If no BIOS is provided, the system SHALL skip BIOS boot sequence and initialize registers to post-boot state (SP_usr=0x03007F00, SP_irq=0x03007FA0, SP_svc=0x03007FE0, PC=0x08000000, CPSR=System mode).

#### Scenario: Init with BIOS
- **WHEN** GBA is initialized with a valid 16KB BIOS and ROM
- **THEN** the CPU SHALL start executing from address 0x00000000 (BIOS entry) and the BIOS boot animation SHALL play

#### Scenario: Init without BIOS
- **WHEN** GBA is initialized with bios: nil and a ROM
- **THEN** the CPU SHALL start at 0x08000000 with registers preset to post-boot values

### Requirement: Frame execution
The public method `runFrame()` SHALL execute exactly one frame worth of emulation (280896 CPU cycles). After runFrame() returns, the framebuffer SHALL contain the completed frame and audio samples SHALL be available.

#### Scenario: Run one frame
- **WHEN** runFrame() is called
- **THEN** the system SHALL execute 280896 CPU cycles, process all scheduled events (PPU scanlines, timers, DMA), and produce a complete 240×160 frame

### Requirement: Framebuffer output
The system SHALL expose a framebuffer as `UnsafeBufferPointer<UInt32>` containing 240×160 pixels in RGBA8888 format (or ABGR8888, consistent across all pixels). The framebuffer SHALL be double-buffered to prevent tearing during reads.

#### Scenario: Read framebuffer
- **WHEN** the frontend accesses the framebuffer property after runFrame()
- **THEN** it SHALL receive a pointer to 38400 (240×160) UInt32 values representing the rendered frame

### Requirement: Audio output
The system SHALL provide an `audioSamples(buffer:) -> Int` method that fills the provided buffer with interleaved stereo 16-bit signed PCM samples and returns the number of samples written.

#### Scenario: Read audio samples
- **WHEN** the frontend calls audioSamples(buffer:) with a 2048-sample buffer
- **THEN** the method SHALL copy available samples into the buffer and return the actual count written

### Requirement: Save state
The system SHALL support save states via `saveState() -> Data` and `loadState(_ data: Data)`. A save state SHALL capture the complete machine state: all CPU registers, all memory contents (EWRAM, IWRAM, VRAM, Palette, OAM, I/O), all subsystem state (PPU, APU, DMA, Timer, Interrupt), and the scheduler event queue.

#### Scenario: Save and restore state
- **WHEN** saveState() is called, the state is modified, then loadState(data) is called with the saved data
- **THEN** the machine SHALL be restored to the exact state at the time of saveState()

### Requirement: Subsystem assembly
The GBA system SHALL instantiate and wire together all subsystems: CPU, Bus, PPU, APU, DMA, Timers, InterruptController, Keypad, Cartridge, and Scheduler. Each subsystem SHALL communicate through the Bus and Scheduler, not through direct references to other subsystems' internals.

#### Scenario: PPU triggers interrupt
- **WHEN** the PPU reaches VBlank
- **THEN** the PPU SHALL set the VBlank flag in DISPSTAT, request a VBlank interrupt through the InterruptController (setting IF bit 0), and the CPU SHALL check for pending interrupts at the start of the next instruction

### Requirement: BIOS high-level emulation (HLE)
When no BIOS is provided, the system SHALL implement high-level emulation for commonly used BIOS functions: SoftReset (0x00), RegisterRamReset (0x01), Halt (0x02), Stop (0x03), IntrWait (0x04), VBlankIntrWait (0x05), Div (0x06), DivArm (0x07), Sqrt (0x08), ArcTan (0x09), ArcTan2 (0x0A), CpuSet (0x0B), CpuFastSet (0x0C), BiosChecksum (0x0D), BgAffineSet (0x0E), ObjAffineSet (0x0F), LZ77 decompress (0x11), Huffman decompress (0x13), RLUnComp (0x14), and MidiKey2Freq (0x1F).

#### Scenario: SWI Div without BIOS
- **WHEN** the CPU executes SWI 0x06 (Div) without BIOS loaded, with R0=numerator R1=denominator
- **THEN** the HLE handler SHALL compute R0=R0/R1, R1=R0%R1, R3=abs(R0/R1) and return

#### Scenario: SWI LZ77 decompress
- **WHEN** the CPU executes SWI 0x11 (LZ77UnCompWram) without BIOS
- **THEN** the HLE handler SHALL decompress the LZ77-compressed data from the source address (R0) to the destination address (R1)
