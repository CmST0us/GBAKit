/// DMA Controller — manages 4 DMA channels (DMA0-DMA3).
///
/// DMA channels transfer data between memory regions. Each channel has
/// configurable source/destination addresses, word count, and control.
/// Priority: DMA0 (highest) > DMA1 > DMA2 > DMA3 (lowest).
final class DMAController {
    weak var bus: Bus?
    weak var scheduler: Scheduler?
    weak var interrupts: InterruptController?

    // MARK: - Address Control Modes

    enum AddressControl: UInt16 {
        case increment = 0
        case decrement = 1
        case fixed = 2
        case incrementReload = 3 // destination only
    }

    // MARK: - Start Timing

    enum StartTiming: UInt16 {
        case immediately = 0
        case vBlank = 1
        case hBlank = 2
        case special = 3
    }

    // MARK: - Channel State

    struct Channel {
        /// Source address register (SAD).
        var sourceAddr: UInt32 = 0
        /// Destination address register (DAD).
        var destAddr: UInt32 = 0
        /// Word count register (CNT_L).
        var wordCount: UInt16 = 0
        /// Control register (CNT_H).
        var control: UInt16 = 0

        // Internal latched values (loaded when DMA is first enabled)
        var internalSrc: UInt32 = 0
        var internalDst: UInt32 = 0
        var internalCount: UInt32 = 0

        /// Original destination for increment/reload mode.
        var originalDst: UInt32 = 0

        // Control field accessors
        var destControl: AddressControl {
            AddressControl(rawValue: (control >> 5) & 3) ?? .increment
        }
        var srcControl: AddressControl {
            AddressControl(rawValue: (control >> 7) & 3) ?? .increment
        }
        var repeat_: Bool { control & 0x200 != 0 }
        var transferWidth32: Bool { control & 0x400 != 0 }
        var startTiming: StartTiming {
            StartTiming(rawValue: (control >> 12) & 3) ?? .immediately
        }
        var irqEnabled: Bool { control & 0x4000 != 0 }
        var enabled: Bool { control & 0x8000 != 0 }
    }

    var channels = [Channel(), Channel(), Channel(), Channel()]

    /// Maximum word counts for each channel. DMA0-2: 14-bit, DMA3: 16-bit.
    private static let maxWordCounts: [UInt32] = [0x4000, 0x4000, 0x4000, 0x10000]

    // MARK: - Register I/O

    func read16(_ reg: UInt32) -> UInt16 {
        // DMA registers: 0x0B0 - 0x0DE
        // Each channel: SAD(4) + DAD(4) + CNT_L(2) + CNT_H(2) = 12 bytes
        let offset = reg - 0x0B0
        let channelIndex = Int(offset / 12)
        let regOffset = Int(offset % 12)

        guard channelIndex >= 0 && channelIndex < 4 else { return 0 }

        switch regOffset {
        case 0, 2:    return 0 // SAD is write-only
        case 4, 6:    return 0 // DAD is write-only
        case 8:       return 0 // CNT_L is write-only
        case 10:      return channels[channelIndex].control
        default:      return 0
        }
    }

    func write16(_ reg: UInt32, _ value: UInt16) {
        let offset = reg - 0x0B0
        let channelIndex = Int(offset / 12)
        let regOffset = Int(offset % 12)

        guard channelIndex >= 0 && channelIndex < 4 else { return }

        switch regOffset {
        case 0: // SAD low
            channels[channelIndex].sourceAddr = (channels[channelIndex].sourceAddr & 0xFFFF0000) | UInt32(value)
        case 2: // SAD high
            channels[channelIndex].sourceAddr = (channels[channelIndex].sourceAddr & 0x0000FFFF) | (UInt32(value) << 16)
        case 4: // DAD low
            channels[channelIndex].destAddr = (channels[channelIndex].destAddr & 0xFFFF0000) | UInt32(value)
        case 6: // DAD high
            channels[channelIndex].destAddr = (channels[channelIndex].destAddr & 0x0000FFFF) | (UInt32(value) << 16)
        case 8: // CNT_L
            channels[channelIndex].wordCount = value
        case 10: // CNT_H
            writeControl(channelIndex, value)
        default: break
        }
    }

    // MARK: - Control Write

    private func writeControl(_ index: Int, _ value: UInt16) {
        let wasEnabled = channels[index].enabled
        channels[index].control = value

        if !wasEnabled && channels[index].enabled {
            // DMA just enabled: latch internal registers
            channels[index].internalSrc = channels[index].sourceAddr
            channels[index].internalDst = channels[index].destAddr
            channels[index].originalDst = channels[index].destAddr

            let rawCount = UInt32(channels[index].wordCount)
            channels[index].internalCount = rawCount == 0
                ? DMAController.maxWordCounts[index]
                : rawCount

            // Mask source/dest addresses
            channels[index].internalSrc &= (index == 0 ? 0x07FFFFFF : 0x0FFFFFFF)
            channels[index].internalDst &= (index <= 2 ? 0x07FFFFFF : 0x0FFFFFFF)

            // If start timing is immediate, execute now
            if channels[index].startTiming == .immediately {
                executeTransfer(index)
            }
        }
    }

    // MARK: - DMA Triggers

    /// Called at the start of HBlank during visible scanlines.
    func checkHBlankDMA() {
        for i in 0..<4 {
            if channels[i].enabled && channels[i].startTiming == .hBlank {
                executeTransfer(i)
            }
        }
    }

    /// Called at the start of VBlank.
    func checkVBlankDMA() {
        for i in 0..<4 {
            if channels[i].enabled && channels[i].startTiming == .vBlank {
                executeTransfer(i)
            }
        }
    }

    /// Called when a Sound FIFO needs refilling (DMA1/DMA2 Special).
    func checkSoundDMA(channel fifoChannel: Int) {
        // DMA1 for FIFO A, DMA2 for FIFO B
        let dmaIndex = fifoChannel + 1 // FIFO A → DMA1, FIFO B → DMA2
        guard dmaIndex >= 1 && dmaIndex <= 2 else { return }
        if channels[dmaIndex].enabled && channels[dmaIndex].startTiming == .special {
            executeSoundFIFOTransfer(dmaIndex)
        }
    }

    // MARK: - Transfer Execution

    private func executeTransfer(_ index: Int) {
        guard let bus = bus else { return }

        let width32 = channels[index].transferWidth32
        let step: UInt32 = width32 ? 4 : 2
        let count = channels[index].internalCount

        let srcStep = addressStep(channels[index].srcControl, width: step)
        let dstStep = addressStep(channels[index].destControl, width: step)

        var src = channels[index].internalSrc
        var dst = channels[index].internalDst

        for _ in 0..<count {
            if width32 {
                let value = bus.read32(src)
                bus.write32(dst, value)
            } else {
                let value = bus.read16(src)
                bus.write16(dst, value)
            }
            src = UInt32(bitPattern: Int32(bitPattern: src) &+ Int32(bitPattern: srcStep))
            dst = UInt32(bitPattern: Int32(bitPattern: dst) &+ Int32(bitPattern: dstStep))
        }

        channels[index].internalSrc = src
        channels[index].internalDst = dst

        // Post-transfer handling
        if channels[index].irqEnabled {
            interrupts?.requestInterrupt(InterruptController.dma(index))
        }

        if channels[index].repeat_ && channels[index].startTiming != .immediately {
            // Repeat: reload word count, reload dest if increment/reload
            let rawCount = UInt32(channels[index].wordCount)
            channels[index].internalCount = rawCount == 0
                ? DMAController.maxWordCounts[index]
                : rawCount

            if channels[index].destControl == .incrementReload {
                channels[index].internalDst = channels[index].originalDst
            }
        } else {
            // Disable DMA (clear enable bit)
            channels[index].control &= ~0x8000
        }
    }

    /// Sound FIFO DMA: always transfers 4 words (32-bit) to fixed destination.
    private func executeSoundFIFOTransfer(_ index: Int) {
        guard let bus = bus else { return }

        let src = channels[index].internalSrc
        let dst = channels[index].internalDst
        let srcStep = addressStep(channels[index].srcControl, width: 4)

        var currentSrc = src
        for _ in 0..<4 {
            let value = bus.read32(currentSrc)
            bus.write32(dst, value) // FIFO address is fixed
            currentSrc = UInt32(bitPattern: Int32(bitPattern: currentSrc) &+ Int32(bitPattern: srcStep))
        }
        channels[index].internalSrc = currentSrc

        // Sound DMA does not disable after transfer (always repeats)
    }

    // MARK: - Address Step Calculation

    private func addressStep(_ mode: AddressControl, width: UInt32) -> UInt32 {
        switch mode {
        case .increment, .incrementReload:
            return width
        case .decrement:
            return UInt32(bitPattern: -Int32(width))
        case .fixed:
            return 0
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        for ch in channels {
            enc.write(ch.sourceAddr); enc.write(ch.destAddr)
            enc.write(ch.wordCount); enc.write(ch.control)
            enc.write(ch.internalSrc); enc.write(ch.internalDst)
            enc.write(ch.internalCount); enc.write(ch.originalDst)
        }
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        for i in 0..<4 {
            channels[i].sourceAddr = try dec.readUInt32()
            channels[i].destAddr = try dec.readUInt32()
            channels[i].wordCount = try dec.readUInt16()
            channels[i].control = try dec.readUInt16()
            channels[i].internalSrc = try dec.readUInt32()
            channels[i].internalDst = try dec.readUInt32()
            channels[i].internalCount = try dec.readUInt32()
            channels[i].originalDst = try dec.readUInt32()
        }
    }
}
