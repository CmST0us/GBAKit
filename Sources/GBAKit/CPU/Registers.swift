// MARK: - CPU Mode

/// ARM7TDMI processor modes.
enum CPUMode: UInt8 {
    case user       = 0x10
    case fiq        = 0x11
    case irq        = 0x12
    case supervisor = 0x13
    case abort      = 0x17
    case undefined  = 0x1B
    case system     = 0x1F

    /// Index into banked register arrays.
    var bankIndex: Int {
        switch self {
        case .user, .system: return 0
        case .fiq:           return 1
        case .irq:           return 2
        case .supervisor:    return 3
        case .abort:         return 4
        case .undefined:     return 5
        }
    }

    /// Whether this mode has a SPSR.
    var hasSPSR: Bool {
        switch self {
        case .user, .system: return false
        default: return true
        }
    }

    /// Create from raw mode bits, returns nil for invalid.
    init?(bits: UInt8) {
        self.init(rawValue: bits & 0x1F)
    }
}

// MARK: - CPSR

/// Current Program Status Register.
///
/// Flags are stored as individual Bools for fast access on the hot path.
struct CPSR {
    var n: Bool = false   // Negative / Less Than
    var z: Bool = false   // Zero
    var c: Bool = false   // Carry / Borrow / Extend
    var v: Bool = false   // Overflow
    var i: Bool = false   // IRQ disable
    var f: Bool = false   // FIQ disable
    var t: Bool = false   // Thumb state (0 = ARM, 1 = Thumb)
    var mode: CPUMode = .system

    /// Human-readable description for debug logging.
    var description: String {
        let flags = "\(n ? "N" : "-")\(z ? "Z" : "-")\(c ? "C" : "-")\(v ? "V" : "-")"
        return "\(flags) \(t ? "T" : "A") \(i ? "I" : "-")\(f ? "F" : "-") \(mode)"
    }

    /// Pack into a 32-bit value.
    var rawValue: UInt32 {
        get {
            var val = UInt32(mode.rawValue)
            if t { val |= 1 << 5 }
            if f { val |= 1 << 6 }
            if i { val |= 1 << 7 }
            if v { val |= 1 << 28 }
            if c { val |= 1 << 29 }
            if z { val |= 1 << 30 }
            if n { val |= 1 << 31 }
            return val
        }
        set {
            mode = CPUMode(bits: UInt8(newValue & 0x1F)) ?? .system
            t = newValue & (1 << 5) != 0
            f = newValue & (1 << 6) != 0
            i = newValue & (1 << 7) != 0
            v = newValue & (1 << 28) != 0
            c = newValue & (1 << 29) != 0
            z = newValue & (1 << 30) != 0
            n = newValue & (1 << 31) != 0
        }
    }
}

// MARK: - Register File

/// ARM7TDMI register file with banked registers.
///
/// 16 GPRs are directly accessible via subscript. Mode switching
/// swaps banked r13/r14 (and r8-r12 for FIQ).
struct RegisterFile {
    /// General-purpose registers r0-r15.
    /// r13 = SP, r14 = LR, r15 = PC
    var gpr = [UInt32](repeating: 0, count: 16)

    /// Current Program Status Register.
    var cpsr = CPSR()

    // MARK: - Banked Registers

    /// Banked r13 (SP) for each mode bank. Index via CPUMode.bankIndex.
    private var bankedR13 = [UInt32](repeating: 0, count: 6)

    /// Banked r14 (LR) for each mode bank.
    private var bankedR14 = [UInt32](repeating: 0, count: 6)

    /// FIQ banked r8-r12.
    private var fiqR8_12 = [UInt32](repeating: 0, count: 5)

    /// Non-FIQ saved r8-r12 (saved when switching TO FIQ).
    private var usrR8_12 = [UInt32](repeating: 0, count: 5)

    /// Saved Program Status Registers (indexed 1-5; index 0 unused for user/system).
    private var spsr = [UInt32](repeating: 0, count: 6)

    // MARK: - Access

    /// Read/write GPR by index.
    subscript(_ index: Int) -> UInt32 {
        get { gpr[index] }
        set { gpr[index] = newValue }
    }

    /// PC shorthand.
    var pc: UInt32 {
        get { gpr[15] }
        set { gpr[15] = newValue }
    }

    /// SP shorthand.
    var sp: UInt32 {
        get { gpr[13] }
        set { gpr[13] = newValue }
    }

    /// LR shorthand.
    var lr: UInt32 {
        get { gpr[14] }
        set { gpr[14] = newValue }
    }

    // MARK: - SPSR

    /// Read the current mode's SPSR. Returns CPSR for user/system modes.
    func readSPSR() -> UInt32 {
        if cpsr.mode.hasSPSR {
            return spsr[cpsr.mode.bankIndex]
        }
        return cpsr.rawValue
    }

    /// Write the current mode's SPSR. No-op for user/system modes.
    mutating func writeSPSR(_ value: UInt32) {
        if cpsr.mode.hasSPSR {
            spsr[cpsr.mode.bankIndex] = value
        }
    }

    // MARK: - Mode Switching

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(gpr)
        enc.write(cpsr.rawValue)
        enc.write(bankedR13)
        enc.write(bankedR14)
        enc.write(fiqR8_12)
        enc.write(usrR8_12)
        enc.write(spsr)
    }

    mutating func decodeState(_ dec: inout SaveStateDecoder) throws {
        gpr = try dec.readUInt32Array(16)
        cpsr.rawValue = try dec.readUInt32()
        bankedR13 = try dec.readUInt32Array(6)
        bankedR14 = try dec.readUInt32Array(6)
        fiqR8_12 = try dec.readUInt32Array(5)
        usrR8_12 = try dec.readUInt32Array(5)
        spsr = try dec.readUInt32Array(6)
    }

    /// Switch CPU mode, swapping banked registers.
    mutating func switchMode(to newMode: CPUMode) {
        let oldMode = cpsr.mode
        if oldMode == newMode { return }

        // Save current r13/r14 to old mode's bank
        bankedR13[oldMode.bankIndex] = gpr[13]
        bankedR14[oldMode.bankIndex] = gpr[14]

        // Handle FIQ r8-r12 banking
        if oldMode == .fiq && newMode != .fiq {
            // Leaving FIQ: save FIQ r8-r12, restore user r8-r12
            for i in 0..<5 {
                fiqR8_12[i] = gpr[8 + i]
                gpr[8 + i] = usrR8_12[i]
            }
        } else if oldMode != .fiq && newMode == .fiq {
            // Entering FIQ: save user r8-r12, restore FIQ r8-r12
            for i in 0..<5 {
                usrR8_12[i] = gpr[8 + i]
                gpr[8 + i] = fiqR8_12[i]
            }
        }

        // Restore new mode's r13/r14
        gpr[13] = bankedR13[newMode.bankIndex]
        gpr[14] = bankedR14[newMode.bankIndex]

        cpsr.mode = newMode
    }
}
