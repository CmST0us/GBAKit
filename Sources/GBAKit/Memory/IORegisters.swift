/// Handles reads/writes to the I/O register region (0x04000000-0x040003FE).
///
/// Each register is dispatched to the appropriate subsystem. This class
/// acts as a router — it does not hold register state itself.
final class IORegisters {

    // Sub-system references (set during system assembly)
    weak var ppu: PPU?
    weak var apu: APU?
    weak var dma: DMAController?
    weak var timers: TimerController?
    weak var interrupts: InterruptController?
    weak var keypad: Keypad?
    weak var bus: Bus?

    /// Fallback storage for I/O registers not yet wired to a subsystem.
    /// Indexed by (address & 0x3FF) >> 1 (16-bit aligned).
    private var stubRegisters = [UInt16](repeating: 0, count: 0x200)

    // MARK: - 16-bit Read

    func read16(_ address: UInt32) -> UInt16 {
        let reg = address & 0x3FE

        switch reg {
        // PPU
        case 0x000: return ppu?.dispcnt ?? stubRegisters[0]
        case 0x002: return ppu?.greenSwap ?? 0
        case 0x004: return ppu?.dispstat ?? 0
        case 0x006: return ppu?.vcount ?? 0
        case 0x008...0x00E:
            return ppu?.readBGControl(reg) ?? 0
        case 0x048: return ppu?.readWININ() ?? 0
        case 0x04A: return ppu?.readWINOUT() ?? 0
        case 0x050: return ppu?.readBLDCNT() ?? 0
        case 0x052: return ppu?.readBLDALPHA() ?? 0

        // Sound
        case 0x060...0x0A8:
            return apu?.read16(reg) ?? 0

        // DMA
        case 0x0B0...0x0DE:
            return dma?.read16(reg) ?? 0

        // Timers
        case 0x100...0x10E:
            return timers?.read16(reg) ?? 0

        // Keypad
        case 0x130: return keypad?.readKEYINPUT() ?? 0x03FF
        case 0x132: return keypad?.readKEYCNT() ?? 0

        // Interrupts
        case 0x200: return interrupts?.ie ?? 0
        case 0x202: return interrupts?.interruptFlags ?? 0
        case 0x204: return stubRegisters[Int(reg >> 1)] // WAITCNT
        case 0x208: return interrupts?.ime ?? 0

        default:
            return stubRegisters[Int(reg >> 1)]
        }
    }

    // MARK: - 16-bit Write

    func write16(_ address: UInt32, _ value: UInt16) {
        let reg = address & 0x3FE

        switch reg {
        // PPU
        case 0x000: ppu?.writeDispcnt(value) ?? { stubRegisters[0] = value }()
        case 0x002: ppu?.writeGreenSwap(value)
        case 0x004: ppu?.writeDispstat(value)
        case 0x008...0x00E:
            ppu?.writeBGControl(reg, value)
        case 0x010...0x01E:
            ppu?.writeBGScroll(reg, value)
        case 0x020...0x03E:
            ppu?.writeBGAffine(reg, value)
        case 0x040...0x046:
            ppu?.writeWindow(reg, value)
        case 0x048: ppu?.writeWININ(value)
        case 0x04A: ppu?.writeWINOUT(value)
        case 0x04C: ppu?.writeMOSAIC(value)
        case 0x050: ppu?.writeBLDCNT(value)
        case 0x052: ppu?.writeBLDALPHA(value)
        case 0x054: ppu?.writeBLDY(value)

        // Sound
        case 0x060...0x0A8:
            apu?.write16(reg, value)

        // DMA
        case 0x0B0...0x0DE:
            dma?.write16(reg, value)

        // Timers
        case 0x100...0x10E:
            timers?.write16(reg, value)

        // Keypad
        case 0x132: keypad?.writeKEYCNT(value)

        // Interrupts
        case 0x200: interrupts?.writeIE(value)
        case 0x202: interrupts?.acknowledgeIF(value)
        case 0x204: stubRegisters[Int(reg >> 1)] = value // WAITCNT
        case 0x208: interrupts?.writeIME(value)

        // HALTCNT (byte-wide at 0x301 but sometimes accessed as 16-bit at 0x300)
        case 0x300:
            if value & 0x80 != 0 {
                // STOP mode — not commonly used
            } else {
                interrupts?.requestHalt()
            }

        default:
            stubRegisters[Int(reg >> 1)] = value
        }
    }

    // MARK: - 8-bit Write (split into 16-bit)

    func write8(_ address: UInt32, _ value: UInt8) {
        let reg = address & 0x3FF
        let aligned = reg & 0x3FE
        let isHigh = (reg & 1) != 0

        // Special case: HALTCNT at 0x04000301
        if reg == 0x301 {
            if value & 0x80 != 0 {
                // STOP
            } else {
                interrupts?.requestHalt()
            }
            return
        }

        // For most I/O registers, read-modify-write the 16-bit unit
        var current = read16(0x04000000 | UInt32(aligned))
        if isHigh {
            current = (current & 0x00FF) | (UInt16(value) << 8)
        } else {
            current = (current & 0xFF00) | UInt16(value)
        }
        write16(0x04000000 | UInt32(aligned), current)
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(stubRegisters)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        stubRegisters = try dec.readUInt16Array(0x200)
    }
}
