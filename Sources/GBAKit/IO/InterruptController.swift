/// Manages GBA interrupt registers (IE, IF, IME) and interrupt dispatch.
///
/// Interrupt sources are identified by bit position in the IE/IF registers.
/// An IRQ is pending when IME is set AND (IE & IF) != 0.
/// The CPU additionally checks CPSR.I before taking the interrupt.
final class InterruptController {

    // MARK: - Interrupt Source Bits

    static let vBlank:     UInt16 = 1 << 0
    static let hBlank:     UInt16 = 1 << 1
    static let vCounter:   UInt16 = 1 << 2
    static let timer0:     UInt16 = 1 << 3
    static let timer1:     UInt16 = 1 << 4
    static let timer2:     UInt16 = 1 << 5
    static let timer3:     UInt16 = 1 << 6
    static let serial:     UInt16 = 1 << 7
    static let dma0:       UInt16 = 1 << 8
    static let dma1:       UInt16 = 1 << 9
    static let dma2:       UInt16 = 1 << 10
    static let dma3:       UInt16 = 1 << 11
    static let keypad:     UInt16 = 1 << 12
    static let gamePak:    UInt16 = 1 << 13

    /// Returns the timer interrupt bit for a given timer index (0-3).
    static func timer(_ index: Int) -> UInt16 { 1 << (3 + index) }

    /// Returns the DMA interrupt bit for a given channel index (0-3).
    static func dma(_ index: Int) -> UInt16 { 1 << (8 + index) }

    // MARK: - Registers

    /// Interrupt Enable register (0x04000200).
    var ie: UInt16 = 0

    /// Interrupt Request Flags register (0x04000202).
    private(set) var interruptFlags: UInt16 = 0

    /// Interrupt Master Enable (0x04000208). Only bit 0 is used.
    var ime: UInt16 = 0

    /// Whether the CPU is halted (waiting for interrupt).
    private(set) var halted: Bool = false

    // Debug counters
    nonisolated(unsafe) static var requestCount = 0
    nonisolated(unsafe) static var haltCount = 0
    nonisolated(unsafe) static var wakeCount = 0

    // MARK: - Register Access

    func writeIE(_ value: UInt16) { ie = value }
    func writeIME(_ value: UInt16) { ime = value & 1 }

    /// Acknowledge (clear) interrupt flags. Write-1-to-clear semantic.
    func acknowledgeIF(_ value: UInt16) {
        interruptFlags &= ~value
    }

    /// Request an interrupt by setting a flag bit in IF.
    /// If the CPU is halted and the interrupt is enabled, wake it.
    func requestInterrupt(_ bit: UInt16) {
        interruptFlags |= bit
        InterruptController.requestCount += 1

        #if DEBUG
        let name: String
        switch bit {
        case InterruptController.vBlank: name = "VBlank"
        case InterruptController.hBlank: name = "HBlank"
        case InterruptController.vCounter: name = "VCounter"
        default: name = "0x\(String(bit, radix:16))"
        }

        if InterruptController.requestCount <= 20 {
            print("[INT] requestInterrupt(\(name)) IF=0x\(String(interruptFlags, radix:16)) IE=0x\(String(ie, radix:16)) IME=\(ime) halted=\(halted)")
        }

        if halted && (ie & interruptFlags) != 0 {
            halted = false
            InterruptController.wakeCount += 1
            if InterruptController.wakeCount <= 10 {
                print("[INT] CPU woke from halt by \(name) (wake #\(InterruptController.wakeCount))")
            }
        }
        #endif
    }

    /// Check if any interrupt is pending (IME enabled AND IE & IF != 0).
    /// The CPU additionally checks CPSR.I before taking the exception.
    func hasPendingInterrupt() -> Bool {
        ime != 0 && (ie & interruptFlags) != 0
    }

    // MARK: - HALT / STOP

    /// Put the CPU into HALT mode (stops until enabled interrupt).
    func requestHalt() {
        halted = true
        InterruptController.haltCount += 1
        #if DEBUG
        if InterruptController.haltCount <= 10 {
            print("[INT] requestHalt #\(InterruptController.haltCount) IE=0x\(String(ie, radix:16)) IF=0x\(String(interruptFlags, radix:16)) IME=\(ime)")
        }
        #endif
    }

    /// Clear the HALT state (called by CPU after taking IRQ).
    func clearHalt() {
        halted = false
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(ie); enc.write(interruptFlags)
        enc.write(ime); enc.write(halted)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        ie = try dec.readUInt16()
        interruptFlags = try dec.readUInt16()
        ime = try dec.readUInt16()
        halted = try dec.readBool()
    }
}
