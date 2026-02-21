import Testing
@testable import GBAKit

@Suite("Memory Bus")
struct BusTests {
    private func makeBus() -> Bus {
        let bus = Bus()
        bus.io = IORegisters()
        bus.cartridge = Cartridge(rom: [UInt8](repeating: 0xAA, count: 256))
        return bus
    }

    // MARK: - Basic Read/Write

    @Test("EWRAM read/write round-trip")
    func ewramReadWrite() {
        let bus = makeBus()
        bus.write8(0x02000000, 0x42)
        #expect(bus.read8(0x02000000) == 0x42)

        bus.write16(0x02000010, 0xBEEF)
        #expect(bus.read16(0x02000010) == 0xBEEF)

        bus.write32(0x02000020, 0xDEADBEEF)
        #expect(bus.read32(0x02000020) == 0xDEADBEEF)
    }

    @Test("IWRAM read/write round-trip")
    func iwramReadWrite() {
        let bus = makeBus()
        bus.write32(0x03000000, 0x12345678)
        #expect(bus.read32(0x03000000) == 0x12345678)
    }

    // MARK: - Mirroring

    @Test("EWRAM mirrors every 256KB")
    func ewramMirror() {
        let bus = makeBus()
        bus.write8(0x02000000, 0xFF)
        #expect(bus.read8(0x02040000) == 0xFF) // 256KB offset = mirror
    }

    @Test("IWRAM mirrors every 32KB")
    func iwramMirror() {
        let bus = makeBus()
        bus.write8(0x03000000, 0xAB)
        #expect(bus.read8(0x03008000) == 0xAB)
    }

    @Test("Palette mirrors every 1KB")
    func paletteMirror() {
        let bus = makeBus()
        bus.write16(0x05000000, 0x1234)
        #expect(bus.read16(0x05000400) == 0x1234)
    }

    // MARK: - Alignment

    @Test("32-bit unaligned read rotates")
    func unalignedRead32Rotates() {
        let bus = makeBus()
        bus.write32(0x03000000, 0x04030201)
        // Read at +1: rotate right by 8
        let val = bus.read32(0x03000001)
        #expect(val == 0x01040302)
    }

    @Test("16-bit read force-aligns")
    func forceAlign16() {
        let bus = makeBus()
        bus.write16(0x03000000, 0xBEEF)
        // Reading at odd address should still return the aligned value
        let val = bus.read16(0x03000001)
        #expect(val == 0xBEEF)
    }

    // MARK: - Write Restrictions

    @Test("8-bit Palette write duplicates byte")
    func palette8bitDuplicate() {
        let bus = makeBus()
        bus.write8(0x05000010, 0xAB)
        #expect(bus.read16(0x05000010) == 0xABAB)
    }

    @Test("BIOS is read-only")
    func biosReadOnly() {
        let bus = makeBus()
        let biosData = [UInt8](repeating: 0x42, count: 16384)
        bus.loadBIOS(biosData)
        bus.cpuPC = 0x00000000 // inside BIOS

        // Attempt write should be ignored
        bus.write8(0x00000000, 0xFF)
        #expect(bus.read8(0x00000000) == 0x42)
    }

    // MARK: - BIOS Protection

    @Test("BIOS read protection blocks access from outside")
    func biosProtection() {
        let bus = makeBus()
        var biosData = [UInt8](repeating: 0, count: 16384)
        biosData[0] = 0x12
        biosData[1] = 0x34
        biosData[2] = 0x56
        biosData[3] = 0x78
        bus.loadBIOS(biosData)

        // Read from inside BIOS
        bus.cpuPC = 0x00000000
        let val = bus.read32(0x00000000)
        #expect(val == 0x78563412)

        // Read from outside BIOS — should return last successful read
        bus.cpuPC = 0x08000000
        let protected = bus.read32(0x00000000)
        #expect(protected == 0x78563412) // last BIOS read
    }

    // MARK: - VRAM Mirroring

    @Test("VRAM upper mirror")
    func vramUpperMirror() {
        let bus = makeBus()
        bus.write16(0x06010000, 0x1234)
        // 0x18000 maps back to 0x10000
        #expect(bus.read16(0x06018000) == 0x1234)
    }

    // MARK: - Open Bus

    @Test("Unmapped address returns open bus value")
    func openBus() {
        let bus = makeBus()
        bus.openBusValue = 0xCAFEBABE
        let val = bus.read32(0x01000000) // unmapped region
        #expect(val == 0xCAFEBABE)
    }
}
