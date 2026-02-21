/// GBA memory bus.
///
/// Dispatches memory reads/writes to the appropriate region based on the
/// top bits of the address. Simple regions use `UnsafeMutableRawPointer`
/// for direct, zero-overhead access.
final class Bus {

    // MARK: - Memory Regions

    private let bios: UnsafeMutableRawPointer
    private let ewram: UnsafeMutableRawPointer
    private let iwram: UnsafeMutableRawPointer
    let palette: UnsafeMutableRawPointer
    let vram: UnsafeMutableRawPointer
    let oam: UnsafeMutableRawPointer

    /// Whether BIOS data has been loaded.
    private var hasBIOS: Bool = false

    /// Last value successfully read from BIOS (for BIOS protection).
    private var lastBIOSRead: UInt32 = 0

    /// Last value on the bus (for open bus reads).
    var openBusValue: UInt32 = 0

    // MARK: - Sub-systems (set after init)

    var io: IORegisters!
    var cartridge: Cartridge!

    /// Current CPU PC, updated by the CPU for BIOS protection checks.
    var cpuPC: UInt32 = 0

    // MARK: - Lifecycle

    init() {
        bios    = .allocate(byteCount: biosSize, alignment: 4)
        ewram   = .allocate(byteCount: ewramSize, alignment: 4)
        iwram   = .allocate(byteCount: iwramSize, alignment: 4)
        palette = .allocate(byteCount: paletteSize, alignment: 4)
        vram    = .allocate(byteCount: vramSize, alignment: 4)
        oam     = .allocate(byteCount: oamSize, alignment: 4)

        bios.initializeMemory(as: UInt8.self, repeating: 0, count: biosSize)
        ewram.initializeMemory(as: UInt8.self, repeating: 0, count: ewramSize)
        iwram.initializeMemory(as: UInt8.self, repeating: 0, count: iwramSize)
        palette.initializeMemory(as: UInt8.self, repeating: 0, count: paletteSize)
        vram.initializeMemory(as: UInt8.self, repeating: 0, count: vramSize)
        oam.initializeMemory(as: UInt8.self, repeating: 0, count: oamSize)
    }

    deinit {
        bios.deallocate()
        ewram.deallocate()
        iwram.deallocate()
        palette.deallocate()
        vram.deallocate()
        oam.deallocate()
    }

    /// Load BIOS data.
    func loadBIOS(_ data: [UInt8]) {
        let count = min(data.count, biosSize)
        data.withUnsafeBufferPointer { buf in
            bios.copyMemory(from: buf.baseAddress!, byteCount: count)
        }
        hasBIOS = true
    }

    /// Install a minimal HLE BIOS stub so the IRQ vector at 0x18 works without a real BIOS.
    ///
    /// Null-safe trampoline layout (ARM32 little-endian):
    ///   0x00–0x17  Exception table: B . stubs
    ///   0x18       STMFD SP!, {R0-R3, R12, LR}
    ///   0x1C       LDR   R0, [PC, #0x20]    → loads from 0x44 (addr of user handler slot)
    ///   0x20       LDR   R0, [R0]           → dereference → user handler address
    ///   0x24       CMP   R0, #0             → null check
    ///   0x28       BEQ   0x34              → if null, skip call
    ///   0x2C       MOV   LR, PC             → LR = 0x34 (return address)
    ///   0x30       BX    R0                 → call user handler; returns to 0x34
    ///   0x34       LDMFD SP!, {R0-R3, R12, LR}
    ///   0x38       SUBS  PC, LR, #4         → return from IRQ
    ///   0x3C–0x43  padding
    ///   0x44       .word 0x03007FFC         → user handler pointer slot
    func installHLEBios() {
        let loop: [UInt8] = [0xFE, 0xFF, 0xFF, 0xEA] // B . (infinite loop)
        let irqStub: [UInt8] = [
            0x0F, 0x50, 0x2D, 0xE9,  // 0x18 STMFD SP!, {R0-R3, R12, LR}
            0x20, 0x00, 0x9F, 0xE5,  // 0x1C LDR R0, [PC, #0x20]  → addr 0x44
            0x00, 0x00, 0x90, 0xE5,  // 0x20 LDR R0, [R0]
            0x00, 0x00, 0x50, 0xE3,  // 0x24 CMP R0, #0
            0x01, 0x00, 0x00, 0x0A,  // 0x28 BEQ +1 → 0x34 (PC=0x30, off=1)
            0x0F, 0xE0, 0xA0, 0xE1,  // 0x2C MOV LR, PC  → LR=0x34
            0x10, 0xFF, 0x2F, 0xE1,  // 0x30 BX R0  → call handler, returns to 0x34
            0x0F, 0x50, 0xBD, 0xE8,  // 0x34 LDMFD SP!, {R0-R3, R12, LR}
            0x04, 0xF0, 0x5E, 0xE2,  // 0x38 SUBS PC, LR, #4
            0x00, 0x00, 0x00, 0x00,  // 0x3C padding
            0x00, 0x00, 0x00, 0x00,  // 0x40 padding
            0xFC, 0x7F, 0x00, 0x03,  // 0x44 .word 0x03007FFC
        ]

        // Write exception table 0x00–0x17 (6 vectors × 4 bytes, all loop)
        for i in 0..<6 {
            for (j, b) in loop.enumerated() {
                bios.storeBytes(of: b, toByteOffset: i * 4 + j, as: UInt8.self)
            }
        }
        // Write IRQ trampoline at 0x18
        for (i, b) in irqStub.enumerated() {
            bios.storeBytes(of: b, toByteOffset: 0x18 + i, as: UInt8.self)
        }
        hasBIOS = true
    }

    // MARK: - VRAM offset with mirroring

    @inline(__always)
    private func vramOffset(_ address: UInt32) -> Int {
        var offset = Int(address & 0x1FFFF) // 128KB mirror
        if offset >= vramSize {
            offset -= 0x8000 // upper 32KB mirrors to 0x10000-0x17FFF
        }
        return offset
    }

    // MARK: - 8-bit Read

    func read8(_ address: UInt32) -> UInt8 {
        switch address >> 24 {
        case 0x00:
            return biosRead8(address)
        case 0x02:
            return ewram.load(fromByteOffset: Int(address & 0x3FFFF), as: UInt8.self)
        case 0x03:
            return iwram.load(fromByteOffset: Int(address & 0x7FFF), as: UInt8.self)
        case 0x04:
            let val16 = io.read16(address & ~1)
            return (address & 1) == 0 ? UInt8(val16 & 0xFF) : UInt8(val16 >> 8)
        case 0x05:
            return palette.load(fromByteOffset: Int(address & 0x3FF), as: UInt8.self)
        case 0x06:
            return vram.load(fromByteOffset: vramOffset(address), as: UInt8.self)
        case 0x07:
            return oam.load(fromByteOffset: Int(address & 0x3FF), as: UInt8.self)
        case 0x08...0x0D:
            return cartridge.readROM8(address)
        case 0x0E, 0x0F:
            return cartridge.readSave8(address)
        default:
            return UInt8(truncatingIfNeeded: openBusValue)
        }
    }

    // MARK: - 16-bit Read

    func read16(_ address: UInt32) -> UInt16 {
        let addr = address & ~1 // force-align
        switch addr >> 24 {
        case 0x00:
            return biosRead16(addr)
        case 0x02:
            return ewram.load(fromByteOffset: Int(addr & 0x3FFFF), as: UInt16.self)
        case 0x03:
            return iwram.load(fromByteOffset: Int(addr & 0x7FFF), as: UInt16.self)
        case 0x04:
            return io.read16(addr)
        case 0x05:
            return palette.load(fromByteOffset: Int(addr & 0x3FF), as: UInt16.self)
        case 0x06:
            return vram.load(fromByteOffset: vramOffset(addr), as: UInt16.self)
        case 0x07:
            return oam.load(fromByteOffset: Int(addr & 0x3FF), as: UInt16.self)
        case 0x08...0x0D:
            return cartridge.readROM16(addr)
        case 0x0E, 0x0F:
            let lo = cartridge.readSave8(addr)
            let hi = cartridge.readSave8(addr &+ 1)
            return UInt16(hi) << 8 | UInt16(lo)
        default:
            return UInt16(truncatingIfNeeded: openBusValue)
        }
    }

    // MARK: - 32-bit Read

    func read32(_ address: UInt32) -> UInt32 {
        let addr = address & ~3 // force-align
        let value: UInt32
        switch addr >> 24 {
        case 0x00:
            value = biosRead32(addr)
        case 0x02:
            value = ewram.load(fromByteOffset: Int(addr & 0x3FFFF), as: UInt32.self)
        case 0x03:
            value = iwram.load(fromByteOffset: Int(addr & 0x7FFF), as: UInt32.self)
        case 0x04:
            let lo = UInt32(io.read16(addr))
            let hi = UInt32(io.read16(addr &+ 2))
            value = hi << 16 | lo
        case 0x05:
            value = palette.load(fromByteOffset: Int(addr & 0x3FF), as: UInt32.self)
        case 0x06:
            value = vram.load(fromByteOffset: vramOffset(addr), as: UInt32.self)
        case 0x07:
            value = oam.load(fromByteOffset: Int(addr & 0x3FF), as: UInt32.self)
        case 0x08...0x0D:
            value = cartridge.readROM32(addr)
        case 0x0E, 0x0F:
            let b0 = UInt32(cartridge.readSave8(addr))
            let b1 = UInt32(cartridge.readSave8(addr &+ 1))
            let b2 = UInt32(cartridge.readSave8(addr &+ 2))
            let b3 = UInt32(cartridge.readSave8(addr &+ 3))
            value = b3 << 24 | b2 << 16 | b1 << 8 | b0
        default:
            value = openBusValue
        }

        // Rotate for unaligned access
        let rotation = (address & 3) * 8
        if rotation != 0 {
            return (value >> rotation) | (value << (32 - rotation))
        }
        return value
    }

    // MARK: - 8-bit Write

    func write8(_ address: UInt32, _ value: UInt8) {
        switch address >> 24 {
        case 0x00:
            break // BIOS read-only
        case 0x02:
            ewram.storeBytes(of: value, toByteOffset: Int(address & 0x3FFFF), as: UInt8.self)
        case 0x03:
            iwram.storeBytes(of: value, toByteOffset: Int(address & 0x7FFF), as: UInt8.self)
        case 0x04:
            io.write8(address, value)
        case 0x05:
            // 8-bit Palette write: duplicate byte to both halves
            let aligned = Int(address & 0x3FE)
            let val16 = UInt16(value) | (UInt16(value) << 8)
            palette.storeBytes(of: val16, toByteOffset: aligned, as: UInt16.self)
        case 0x06:
            // 8-bit VRAM write: duplicate to 16-bit unit (BG area only)
            let offset = vramOffset(address)
            if offset < 0x10000 { // BG VRAM area
                let aligned = offset & ~1
                let val16 = UInt16(value) | (UInt16(value) << 8)
                vram.storeBytes(of: val16, toByteOffset: aligned, as: UInt16.self)
            }
            // OBJ VRAM area: 8-bit writes ignored
        case 0x07:
            // OAM: 8-bit writes ignored
            break
        case 0x08...0x0D:
            break // ROM read-only
        case 0x0E, 0x0F:
            cartridge.writeSave8(address, value)
        default:
            break
        }
    }

    // MARK: - 16-bit Write

    func write16(_ address: UInt32, _ value: UInt16) {
        let addr = address & ~1
        switch addr >> 24 {
        case 0x00:
            break
        case 0x02:
            ewram.storeBytes(of: value, toByteOffset: Int(addr & 0x3FFFF), as: UInt16.self)
        case 0x03:
            iwram.storeBytes(of: value, toByteOffset: Int(addr & 0x7FFF), as: UInt16.self)
        case 0x04:
            io.write16(addr, value)
        case 0x05:
            palette.storeBytes(of: value, toByteOffset: Int(addr & 0x3FF), as: UInt16.self)
        case 0x06:
            vram.storeBytes(of: value, toByteOffset: vramOffset(addr), as: UInt16.self)
        case 0x07:
            oam.storeBytes(of: value, toByteOffset: Int(addr & 0x3FF), as: UInt16.self)
        case 0x08...0x0D:
            break
        case 0x0E, 0x0F:
            cartridge.writeSave8(addr, UInt8(value & 0xFF))
            cartridge.writeSave8(addr &+ 1, UInt8(value >> 8))
        default:
            break
        }
    }

    // MARK: - 32-bit Write

    func write32(_ address: UInt32, _ value: UInt32) {
        let addr = address & ~3
        switch addr >> 24 {
        case 0x00:
            break
        case 0x02:
            ewram.storeBytes(of: value, toByteOffset: Int(addr & 0x3FFFF), as: UInt32.self)
        case 0x03:
            iwram.storeBytes(of: value, toByteOffset: Int(addr & 0x7FFF), as: UInt32.self)
        case 0x04:
            io.write16(addr, UInt16(truncatingIfNeeded: value))
            io.write16(addr &+ 2, UInt16(truncatingIfNeeded: value >> 16))
        case 0x05:
            palette.storeBytes(of: value, toByteOffset: Int(addr & 0x3FF), as: UInt32.self)
        case 0x06:
            vram.storeBytes(of: value, toByteOffset: vramOffset(addr), as: UInt32.self)
        case 0x07:
            oam.storeBytes(of: value, toByteOffset: Int(addr & 0x3FF), as: UInt32.self)
        case 0x08...0x0D:
            break
        case 0x0E, 0x0F:
            for i: UInt32 in 0..<4 {
                cartridge.writeSave8(addr &+ i, UInt8(truncatingIfNeeded: value >> (i * 8)))
            }
        default:
            break
        }
    }

    // MARK: - BIOS Read Helpers

    private func biosRead8(_ address: UInt32) -> UInt8 {
        guard hasBIOS else { return UInt8(truncatingIfNeeded: openBusValue) }
        if cpuPC < UInt32(biosSize) {
            let val = bios.load(fromByteOffset: Int(address & 0x3FFF), as: UInt8.self)
            return val
        }
        return UInt8(truncatingIfNeeded: lastBIOSRead)
    }

    private func biosRead16(_ address: UInt32) -> UInt16 {
        guard hasBIOS else { return UInt16(truncatingIfNeeded: openBusValue) }
        if cpuPC < UInt32(biosSize) {
            let val = bios.load(fromByteOffset: Int(address & 0x3FFE), as: UInt16.self)
            lastBIOSRead = UInt32(val)
            return val
        }
        return UInt16(truncatingIfNeeded: lastBIOSRead)
    }

    private func biosRead32(_ address: UInt32) -> UInt32 {
        guard hasBIOS else { return openBusValue }
        if cpuPC < UInt32(biosSize) {
            let val = bios.load(fromByteOffset: Int(address & 0x3FFC), as: UInt32.self)
            lastBIOSRead = val
            return val
        }
        return lastBIOSRead
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.writeRawMemory(ewram, count: ewramSize)
        enc.writeRawMemory(iwram, count: iwramSize)
        enc.writeRawMemory(palette, count: paletteSize)
        enc.writeRawMemory(vram, count: vramSize)
        enc.writeRawMemory(oam, count: oamSize)
        enc.write(lastBIOSRead)
        enc.write(openBusValue)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        try dec.readRawMemory(into: ewram, count: ewramSize)
        try dec.readRawMemory(into: iwram, count: iwramSize)
        try dec.readRawMemory(into: palette, count: paletteSize)
        try dec.readRawMemory(into: vram, count: vramSize)
        try dec.readRawMemory(into: oam, count: oamSize)
        lastBIOSRead = try dec.readUInt32()
        openBusValue = try dec.readUInt32()
    }
}
