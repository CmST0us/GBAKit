import Foundation

/// Main GBA emulator system. Assembles all subsystems and provides the public API.
///
/// Usage:
/// ```swift
/// let gba = GBA(bios: biosData, rom: romData)
/// gba.runFrame()
/// let pixels = gba.framebuffer // 240×160 RGBA
/// let audio = gba.readAudioSamples(maxCount: 2048)
/// ```
public final class GBA {

    // MARK: - Subsystems

    let cpu: ARM7TDMI
    let bus: Bus
    let ppu: PPU
    let apu: APU
    let dma: DMAController
    let timers: TimerController
    let interrupts: InterruptController
    let keypad: Keypad
    let cartridge: Cartridge
    let scheduler: Scheduler
    let io: IORegisters

    // MARK: - Init

    /// Initialize the GBA emulator.
    /// - Parameters:
    ///   - bios: Optional 16KB BIOS data. If nil, BIOS HLE is used.
    ///   - rom: The GBA ROM data.
    public init(bios: [UInt8]? = nil, rom: [UInt8]) {
        // Create all subsystems
        scheduler = Scheduler()
        bus = Bus()
        cpu = ARM7TDMI(bus: bus, scheduler: scheduler)
        ppu = PPU()
        apu = APU()
        dma = DMAController()
        timers = TimerController()
        interrupts = InterruptController()
        keypad = Keypad()
        cartridge = Cartridge(rom: rom)
        io = IORegisters()

        // Wire subsystems together
        bus.io = io
        bus.cartridge = cartridge

        io.ppu = ppu
        io.apu = apu
        io.dma = dma
        io.timers = timers
        io.interrupts = interrupts
        io.keypad = keypad
        io.bus = bus

        cpu.interrupts = interrupts

        ppu.bus = bus
        ppu.scheduler = scheduler
        ppu.interrupts = interrupts
        ppu.dma = dma

        apu.scheduler = scheduler
        apu.interrupts = interrupts
        apu.dma = dma

        dma.bus = bus
        dma.scheduler = scheduler
        dma.interrupts = interrupts

        timers.scheduler = scheduler
        timers.interrupts = interrupts
        timers.apu = apu

        keypad.interrupts = interrupts

        // Register event handlers
        ppu.registerHandlers()
        apu.registerHandlers()
        timers.registerHandlers()

        // Load BIOS or setup HLE
        if let biosData = bios {
            bus.loadBIOS(biosData)
            cpu.regs.pc = 0x00000000
            cpu.flushPipeline()
        } else {
            cpu.biosHLE = { cpu, comment in
                BiosHLE.handle(cpu: cpu, comment: comment)
            }
            setupPostBootState()
        }

        // Start PPU and APU
        ppu.start()
        apu.start()
    }

    // MARK: - Post-Boot State (no BIOS)

    private func setupPostBootState() {
        // Install minimal BIOS stub so the IRQ vector at 0x18 works in HLE mode.
        // Without this, VBlankIntrWait halts forever because the IRQ handler
        // at 0x18 would execute invalid (zero) bytes and crash/loop.
        bus.installHLEBios()

        // Set stack pointers for each mode (mirrors real GBA post-BIOS state)
        cpu.regs.switchMode(to: .irq)
        cpu.regs.sp = 0x03007FA0

        cpu.regs.switchMode(to: .supervisor)
        cpu.regs.sp = 0x03007FE0

        cpu.regs.switchMode(to: .system)
        cpu.regs.sp = 0x03007F00

        // Mirror real GBA post-BIOS DISPSTAT state: VBlank IRQ Enable (bit 3) is set.
        // The BIOS boot animation enables this, and games like Pokemon Emerald depend on it
        // because they use an IWRAM shadow register for DISPSTAT that only flushes during
        // VBlank — without bit 3 already set, VBlank IRQs never fire and the shadow never
        // reaches hardware.
        ppu.writeDispstat(0x0008)

        // Start at ROM entry point
        cpu.regs.pc = 0x08000000
        cpu.regs.cpsr.mode = .system
        cpu.regs.cpsr.t = false
        cpu.flushPipeline()
    }

    // MARK: - Frame Execution

    /// Run one frame of emulation (280896 CPU cycles).
    public func runFrame() {
        let targetCycle = scheduler.currentCycle + UInt64(cyclesPerFrame)
        cpu.runUntil(targetCycle)
    }

    // MARK: - Public API

    /// The current framebuffer (240×160 pixels, RGBA8888 format).
    public var framebuffer: [UInt32] {
        ppu.framebuffer
    }

    /// Read available audio samples from the APU ring buffer.
    /// Returns interleaved stereo 16-bit PCM (left, right, left, right...).
    public func readAudioSamples(maxCount: Int) -> [Int16] {
        apu.readSamples(maxCount: maxCount)
    }

    /// Set a button's pressed state.
    public func setKeyState(_ key: GBAKey, pressed: Bool) {
        keypad.setKeyState(key, pressed: pressed)
    }

    /// Export save data for persistence.
    public func exportSaveData() -> [UInt8] {
        cartridge.exportSaveData()
    }

    /// Import save data from a previously exported blob.
    public func importSaveData(_ data: [UInt8]) {
        cartridge.importSaveData(data)
    }

    /// The detected save type for this ROM.
    var saveType: Cartridge.SaveType {
        cartridge.saveType
    }

    /// The parsed ROM header information.
    var romHeader: Cartridge.Header {
        cartridge.header
    }
}
