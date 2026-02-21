import Testing
@testable import GBAKit

@Suite("DMA Controller")
struct DMATests {

    private func makeDMASystem() -> (DMAController, Bus, InterruptController) {
        let bus = Bus()
        bus.io = IORegisters()
        bus.cartridge = Cartridge(rom: [])
        let scheduler = Scheduler()
        let interrupts = InterruptController()
        let dma = DMAController()
        dma.bus = bus
        dma.scheduler = scheduler
        dma.interrupts = interrupts
        return (dma, bus, interrupts)
    }

    // MARK: - Immediate Transfer

    @Test("DMA0 immediate 16-bit transfer")
    func immediateTransfer16() {
        let (dma, bus, _interrupts) = makeDMASystem()

        // Write test data to IWRAM source
        bus.write16(0x03000000, 0x1234)
        bus.write16(0x03000002, 0x5678)

        // Set source = 0x03000000
        dma.write16(0x0B0, 0x0000) // SAD low
        dma.write16(0x0B2, 0x0300) // SAD high

        // Set dest = 0x03001000
        dma.write16(0x0B4, 0x1000) // DAD low
        dma.write16(0x0B6, 0x0300) // DAD high

        // Word count = 2
        dma.write16(0x0B8, 0x0002)

        // Control: enable, 16-bit, immediate
        dma.write16(0x0BA, 0x8000)

        #expect(bus.read16(0x03001000) == 0x1234)
        #expect(bus.read16(0x03001002) == 0x5678)
    }

    @Test("DMA0 immediate 32-bit transfer")
    func immediateTransfer32() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write32(0x03000000, 0xDEADBEEF)
        bus.write32(0x03000004, 0xCAFEBABE)

        // Source = 0x03000000
        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)

        // Dest = 0x03001000
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)

        // Word count = 2
        dma.write16(0x0B8, 0x0002)

        // Control: enable, 32-bit (bit 10), immediate
        dma.write16(0x0BA, 0x8400)

        #expect(bus.read32(0x03001000) == 0xDEADBEEF)
        #expect(bus.read32(0x03001004) == 0xCAFEBABE)
    }

    // MARK: - Address Modes

    @Test("DMA with decrement destination")
    func decrementDest() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0xAAAA)
        bus.write16(0x03000002, 0xBBBB)

        // Source = 0x03000000, increment
        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)

        // Dest = 0x03001004, will decrement
        dma.write16(0x0B4, 0x1004)
        dma.write16(0x0B6, 0x0300)

        // Word count = 2
        dma.write16(0x0B8, 0x0002)

        // Control: enable, 16-bit, dest decrement (bits 6:5 = 01)
        dma.write16(0x0BA, 0x8020)

        #expect(bus.read16(0x03001004) == 0xAAAA)
        #expect(bus.read16(0x03001002) == 0xBBBB)
    }

    @Test("DMA with fixed destination")
    func fixedDest() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0x1111)
        bus.write16(0x03000002, 0x2222)

        // Source = 0x03000000
        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)

        // Dest = 0x03001000 (fixed)
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)

        // Word count = 2
        dma.write16(0x0B8, 0x0002)

        // Control: enable, 16-bit, dest fixed (bits 6:5 = 10)
        dma.write16(0x0BA, 0x8040)

        // Both writes go to same address; last value wins
        #expect(bus.read16(0x03001000) == 0x2222)
    }

    // MARK: - IRQ on Complete

    @Test("DMA IRQ fires on completion")
    func dmaIRQ() {
        let (dma, bus, interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0x0001)

        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)
        dma.write16(0x0B8, 0x0001) // 1 word

        // Control: enable, 16-bit, IRQ (bit 14)
        dma.write16(0x0BA, 0xC000)

        #expect(interrupts.interruptFlags & InterruptController.dma0 != 0)
    }

    // MARK: - Auto-Disable

    @Test("DMA disables after non-repeat immediate transfer")
    func autoDisable() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0x0001)

        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)
        dma.write16(0x0B8, 0x0001)
        dma.write16(0x0BA, 0x8000) // no repeat

        #expect(dma.channels[0].enabled == false)
    }

    // MARK: - Control Register Read

    @Test("Control register readable, SAD/DAD/CNT_L write-only")
    func registerReadability() {
        let (dma, _, _) = makeDMASystem()

        dma.write16(0x0B0, 0xFFFF) // SAD low
        dma.write16(0x0B2, 0xFFFF) // SAD high
        dma.write16(0x0B4, 0xFFFF) // DAD low
        dma.write16(0x0B6, 0xFFFF) // DAD high
        dma.write16(0x0B8, 0xFFFF) // CNT_L

        #expect(dma.read16(0x0B0) == 0) // write-only
        #expect(dma.read16(0x0B2) == 0) // write-only
        #expect(dma.read16(0x0B4) == 0) // write-only
        #expect(dma.read16(0x0B6) == 0) // write-only
        #expect(dma.read16(0x0B8) == 0) // write-only
    }

    // MARK: - VBlank / HBlank Trigger

    @Test("VBlank DMA triggers on checkVBlankDMA")
    func vblankTrigger() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0xABCD)

        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)
        dma.write16(0x0B8, 0x0001)

        // Control: enable, VBlank timing (bits 13:12 = 01)
        dma.write16(0x0BA, 0x9000)

        // Not transferred yet
        #expect(bus.read16(0x03001000) == 0)

        // Trigger VBlank DMA
        dma.checkVBlankDMA()
        #expect(bus.read16(0x03001000) == 0xABCD)
    }

    @Test("HBlank DMA triggers on checkHBlankDMA")
    func hblankTrigger() {
        let (dma, bus, _interrupts) = makeDMASystem()

        bus.write16(0x03000000, 0x9999)

        dma.write16(0x0B0, 0x0000)
        dma.write16(0x0B2, 0x0300)
        dma.write16(0x0B4, 0x1000)
        dma.write16(0x0B6, 0x0300)
        dma.write16(0x0B8, 0x0001)

        // Control: enable, HBlank timing (bits 13:12 = 10)
        dma.write16(0x0BA, 0xA000)

        dma.checkHBlankDMA()
        #expect(bus.read16(0x03001000) == 0x9999)
    }
}
