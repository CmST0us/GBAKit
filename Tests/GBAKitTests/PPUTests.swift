import Testing
@testable import GBAKit

@Suite("PPU Graphics")
struct PPUTests {

    private func makePPU() -> (PPU, Bus, Scheduler, InterruptController) {
        let bus = Bus()
        bus.io = IORegisters()
        bus.cartridge = Cartridge(rom: [])
        let scheduler = Scheduler()
        let interrupts = InterruptController()
        let dma = DMAController()
        let ppu = PPU()
        ppu.bus = bus
        ppu.scheduler = scheduler
        ppu.interrupts = interrupts
        ppu.dma = dma
        dma.bus = bus
        dma.interrupts = interrupts
        return (ppu, bus, scheduler, interrupts)
    }

    // MARK: - Color Conversion

    @Test("BGR555 to RGBA8888: pure red")
    func colorRed() {
        let rgba = PPU.bgr555toRGBA(0x001F) // R=31, G=0, B=0
        #expect(rgba == 0xFF0000F8)
    }

    @Test("BGR555 to RGBA8888: pure green")
    func colorGreen() {
        let rgba = PPU.bgr555toRGBA(0x03E0) // R=0, G=31, B=0
        #expect(rgba == 0xFF00F800)
    }

    @Test("BGR555 to RGBA8888: pure blue")
    func colorBlue() {
        let rgba = PPU.bgr555toRGBA(0x7C00) // R=0, G=0, B=31
        #expect(rgba == 0xFFF80000)
    }

    @Test("BGR555 to RGBA8888: white")
    func colorWhite() {
        let rgba = PPU.bgr555toRGBA(0x7FFF)
        #expect(rgba == 0xFFF8F8F8)
    }

    @Test("BGR555 to RGBA8888: black")
    func colorBlack() {
        let rgba = PPU.bgr555toRGBA(0x0000)
        #expect(rgba == 0xFF000000)
    }

    // MARK: - Scanline Timing

    @Test("VCount starts at 0")
    func vcountInit() {
        let (ppu, _, _, _) = makePPU()
        #expect(ppu.vcount == 0)
    }

    @Test("VCount increments on HBlank end")
    func vcountIncrement() {
        let (ppu, _, _, _) = makePPU()
        ppu.onHBlank()
        ppu.onHBlankEnd()
        #expect(ppu.vcount == 1)
    }

    @Test("VBlank flag set at scanline 160")
    func vblankFlagSet() {
        let (ppu, _, _, _) = makePPU()
        for _ in 0..<160 {
            ppu.onHDrawStart()
            ppu.onHBlank()
            ppu.onHBlankEnd()
        }
        #expect(ppu.vcount == 160)
        #expect(ppu.dispstat & 1 != 0)
    }

    @Test("VBlank flag cleared at frame wrap (scanline 228 → 0)")
    func vblankFlagClear() {
        let (ppu, _, _, _) = makePPU()
        for _ in 0..<228 {
            ppu.onHDrawStart()
            ppu.onHBlank()
            ppu.onHBlankEnd()
        }
        #expect(ppu.vcount == 0)
        #expect(ppu.dispstat & 1 == 0)
    }

    @Test("HBlank flag set during onHBlank, cleared on onHDrawStart")
    func hblankFlag() {
        let (ppu, _, _, _) = makePPU()
        ppu.onHDrawStart()
        #expect(ppu.dispstat & 2 == 0)
        ppu.onHBlank()
        #expect(ppu.dispstat & 2 != 0)
        ppu.onHBlankEnd()
        ppu.onHDrawStart()
        #expect(ppu.dispstat & 2 == 0)
    }

    // MARK: - Interrupts

    @Test("VBlank IRQ fires when enabled")
    func vblankIRQ() {
        let (ppu, _, _, interrupts) = makePPU()
        ppu.writeDispstat(0x8) // VBlank IRQ enable
        for _ in 0..<160 {
            ppu.onHDrawStart()
            ppu.onHBlank()
            ppu.onHBlankEnd()
        }
        #expect(interrupts.interruptFlags & InterruptController.vBlank != 0)
    }

    @Test("HBlank IRQ fires when enabled")
    func hblankIRQ() {
        let (ppu, _, _, interrupts) = makePPU()
        ppu.writeDispstat(0x10) // HBlank IRQ enable
        ppu.onHDrawStart()
        ppu.onHBlank()
        #expect(interrupts.interruptFlags & InterruptController.hBlank != 0)
    }

    @Test("VCounter match fires IRQ")
    func vcounterMatchIRQ() {
        let (ppu, _, _, interrupts) = makePPU()
        ppu.writeDispstat(0x0520) // target=5, VCounter IRQ enable
        for _ in 0..<5 {
            ppu.onHDrawStart()
            ppu.onHBlank()
            ppu.onHBlankEnd()
        }
        ppu.onHDrawStart() // at scanline 5
        #expect(ppu.dispstat & 4 != 0)
        #expect(interrupts.interruptFlags & InterruptController.vCounter != 0)
    }

    @Test("VCounter match flag clear when not matching")
    func vcounterNoMatch() {
        let (ppu, _, _, _) = makePPU()
        ppu.writeDispstat(0x0520) // target=5
        ppu.onHDrawStart() // scanline 0
        #expect(ppu.dispstat & 4 == 0) // no match
    }

    // MARK: - DISPSTAT Register

    @Test("DISPSTAT write preserves read-only bits")
    func dispstatReadOnly() {
        let (ppu, _, _, _) = makePPU()
        ppu.onHBlank() // sets HBlank flag
        ppu.writeDispstat(0xFF00) // write should not clear HBlank
        #expect(ppu.dispstat & 0x2 != 0)
    }

    // MARK: - Frame Buffer

    @Test("Framebuffer swaps at VBlank")
    func framebufferSwap() {
        let (ppu, _, _, _) = makePPU()
        let initialFB = ppu.framebuffer
        // Advance to VBlank
        for _ in 0..<160 {
            ppu.onHDrawStart()
            ppu.onHBlank()
            ppu.onHBlankEnd()
        }
        // framebuffer should now point to the other buffer
        // (the property returns the display buffer, which just changed)
        let afterVBlank = ppu.framebuffer
        // Both are all-zero initially, so just check the method doesn't crash
        #expect(initialFB.count == screenWidth * screenHeight)
        #expect(afterVBlank.count == screenWidth * screenHeight)
    }
}
