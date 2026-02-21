/// APU (Audio Processing Unit) — handles all GBA audio.
///
/// 4 PSG channels (2 square + 1 wave + 1 noise) and 2 DirectSound FIFO channels.
/// Generates stereo 16-bit signed PCM into a ring buffer for the frontend.
final class APU {

    // MARK: - Sound Control Registers

    /// SOUNDCNT_L (NR50/NR51): PSG volume + stereo assignment.
    private var soundcntL: UInt16 = 0

    /// SOUNDCNT_H: DirectSound control + PSG output ratio.
    private var soundcntH: UInt16 = 0

    /// SOUNDCNT_X: Master enable + channel status.
    private var soundcntX: UInt16 = 0

    /// SOUNDBIAS: Bias value and amplitude resolution.
    private var soundbias: UInt16 = 0x0200

    // MARK: - PSG Channels

    var channel1 = SquareChannel(hasSweep: true)
    var channel2 = SquareChannel(hasSweep: false)
    var channel3 = WaveChannel()
    var channel4 = NoiseChannel()

    // MARK: - DirectSound FIFO

    var fifoA = SoundFIFO()
    var fifoB = SoundFIFO()

    /// Current FIFO output samples (latched on timer overflow).
    private var fifoASample: Int16 = 0
    private var fifoBSample: Int16 = 0

    // MARK: - Sample Output Buffer

    /// Output sample rate in Hz. The scheduler fires at this rate.
    static let sampleRate: UInt32 = 32768

    /// Ring buffer for stereo output (left, right interleaved).
    private var sampleBuffer = [Int16](repeating: 0, count: 8192)
    private var writePos = 0
    private var readPos = 0

    // MARK: - Frame Sequencer

    /// 512Hz frame sequencer step (0-7).
    private var frameSequencerStep = 0

    weak var scheduler: Scheduler?
    weak var interrupts: InterruptController?
    weak var dma: DMAController?

    // MARK: - Register I/O

    func read16(_ reg: UInt32) -> UInt16 {
        switch reg {
        case 0x060: return channel1.readNR10()
        case 0x062: return channel1.readNR11_12()
        case 0x064: return channel1.readNR13_14()
        case 0x068: return channel2.readNR11_12()
        case 0x06C: return channel2.readNR13_14()
        case 0x070: return channel3.readNR30()
        case 0x072: return channel3.readNR31_32()
        case 0x074: return channel3.readNR33_34()
        case 0x078: return channel4.readNR41_42()
        case 0x07C: return channel4.readNR43_44()
        case 0x080: return soundcntL
        case 0x082: return soundcntH
        case 0x084:
            var status: UInt16 = soundcntX & 0x80
            if channel1.enabled { status |= 1 }
            if channel2.enabled { status |= 2 }
            if channel3.enabled { status |= 4 }
            if channel4.enabled { status |= 8 }
            return status
        case 0x088: return soundbias
        case 0x090...0x09E:
            return channel3.readWaveRAM(reg)
        default: return 0
        }
    }

    func write16(_ reg: UInt32, _ value: UInt16) {
        switch reg {
        case 0x060: channel1.writeNR10(value)
        case 0x062: channel1.writeNR11_12(value)
        case 0x064: channel1.writeNR13_14(value)
        case 0x068: channel2.writeNR11_12(value)
        case 0x06C: channel2.writeNR13_14(value)
        case 0x070: channel3.writeNR30(value)
        case 0x072: channel3.writeNR31_32(value)
        case 0x074: channel3.writeNR33_34(value)
        case 0x078: channel4.writeNR41_42(value)
        case 0x07C: channel4.writeNR43_44(value)
        case 0x080: soundcntL = value
        case 0x082: soundcntH = value
        case 0x084:
            soundcntX = value & 0x80
            if value & 0x80 == 0 {
                // Disable all sound
                channel1.enabled = false
                channel2.enabled = false
                channel3.enabled = false
                channel4.enabled = false
            }
        case 0x088: soundbias = value
        case 0x090...0x09E:
            channel3.writeWaveRAM(reg, value)
        case 0x0A0: // FIFO A low
            fifoA.write(UInt8(value & 0xFF))
            fifoA.write(UInt8(value >> 8))
        case 0x0A2: // FIFO A high
            fifoA.write(UInt8(value & 0xFF))
            fifoA.write(UInt8(value >> 8))
        case 0x0A4: // FIFO B low
            fifoB.write(UInt8(value & 0xFF))
            fifoB.write(UInt8(value >> 8))
        case 0x0A6: // FIFO B high
            fifoB.write(UInt8(value & 0xFF))
            fifoB.write(UInt8(value >> 8))
        default: break
        }
    }

    // MARK: - Timer Overflow (DirectSound clocking)

    func onTimerOverflow(timerIndex: Int) {
        // FIFO A timer select: bit 10 of SOUNDCNT_H
        let fifoATimer = Int((soundcntH >> 10) & 1)
        if timerIndex == fifoATimer {
            if let sample = fifoA.read() {
                fifoASample = Int16(Int8(bitPattern: sample)) << 1
            }
            if fifoA.count <= 16 {
                dma?.checkSoundDMA(channel: 0)
            }
        }

        // FIFO B timer select: bit 14 of SOUNDCNT_H
        let fifoBTimer = Int((soundcntH >> 14) & 1)
        if timerIndex == fifoBTimer {
            if let sample = fifoB.read() {
                fifoBSample = Int16(Int8(bitPattern: sample)) << 1
            }
            if fifoB.count <= 16 {
                dma?.checkSoundDMA(channel: 1)
            }
        }
    }

    // MARK: - Sample Generation

    /// Called by the scheduler to generate one output sample.
    func generateSample() {
        guard soundcntX & 0x80 != 0 else {
            pushSample(left: 0, right: 0)
            return
        }

        // Get PSG outputs (-128..127 range, roughly)
        let ch1 = channel1.sample()
        let ch2 = channel2.sample()
        let ch3 = channel3.sample()
        let ch4 = channel4.sample()

        // PSG master volume (0-7)
        let psgVolumeR = Int((soundcntL) & 7) + 1
        let psgVolumeL = Int((soundcntL >> 4) & 7) + 1

        // PSG stereo assignment
        let ch1R = soundcntL & 0x0100 != 0
        let ch2R = soundcntL & 0x0200 != 0
        let ch3R = soundcntL & 0x0400 != 0
        let ch4R = soundcntL & 0x0800 != 0
        let ch1L = soundcntL & 0x1000 != 0
        let ch2L = soundcntL & 0x2000 != 0
        let ch3L = soundcntL & 0x4000 != 0
        let ch4L = soundcntL & 0x8000 != 0

        var psgLeft = 0
        var psgRight = 0

        if ch1L { psgLeft += ch1 }
        if ch2L { psgLeft += ch2 }
        if ch3L { psgLeft += ch3 }
        if ch4L { psgLeft += ch4 }
        if ch1R { psgRight += ch1 }
        if ch2R { psgRight += ch2 }
        if ch3R { psgRight += ch3 }
        if ch4R { psgRight += ch4 }

        psgLeft = psgLeft * psgVolumeL / 8
        psgRight = psgRight * psgVolumeR / 8

        // PSG output ratio: bits 0-1 of SOUNDCNT_H (0=25%, 1=50%, 2=100%)
        let psgRatio = Int(soundcntH & 3)
        let psgShift = 2 - min(psgRatio, 2) // 0→shift 2, 1→shift 1, 2→shift 0
        psgLeft >>= psgShift
        psgRight >>= psgShift

        // DirectSound mixing
        var dsLeft = 0
        var dsRight = 0

        let dsAVolume = soundcntH & 0x04 != 0 ? 1 : 0 // bit 2: 0=50%, 1=100%
        let dsBVolume = soundcntH & 0x08 != 0 ? 1 : 0 // bit 3

        let dsARight = soundcntH & 0x100 != 0
        let dsALeft = soundcntH & 0x200 != 0
        let dsBRight = soundcntH & 0x1000 != 0
        let dsBLeft = soundcntH & 0x2000 != 0

        let sampleA = Int(fifoASample) >> (1 - dsAVolume)
        let sampleB = Int(fifoBSample) >> (1 - dsBVolume)

        if dsALeft { dsLeft += sampleA }
        if dsARight { dsRight += sampleA }
        if dsBLeft { dsLeft += sampleB }
        if dsBRight { dsRight += sampleB }

        // Mix PSG + DirectSound, then amplify to fill Int16 range.
        // Raw mixer output is roughly -600..+600; shift left 5 (×32) maps to ~±19200,
        // using ~60% of Int16 range with headroom to avoid clipping.
        let left = Int16(clamping: (psgLeft + dsLeft) << 5)
        let right = Int16(clamping: (psgRight + dsRight) << 5)

        pushSample(left: left, right: right)
    }

    private func pushSample(left: Int16, right: Int16) {
        sampleBuffer[writePos] = left
        sampleBuffer[(writePos + 1) % sampleBuffer.count] = right
        writePos = (writePos + 2) % sampleBuffer.count
    }

    /// Read available samples from the ring buffer.
    /// Returns interleaved stereo pairs (left, right, left, right...).
    func readSamples(maxCount: Int) -> [Int16] {
        var samples = [Int16]()
        samples.reserveCapacity(maxCount)
        var count = 0
        while readPos != writePos && count < maxCount {
            samples.append(sampleBuffer[readPos])
            readPos = (readPos + 1) % sampleBuffer.count
            count += 1
        }
        return samples
    }

    /// Number of available samples in the buffer.
    var availableSamples: Int {
        (writePos - readPos + sampleBuffer.count) % sampleBuffer.count
    }

    // MARK: - Frame Sequencer

    /// Called at 512Hz (every 32768 CPU cycles) to clock envelope, length, sweep.
    func clockFrameSequencer() {
        // Step 0: Length
        // Step 1: (nothing)
        // Step 2: Length, Sweep
        // Step 3: (nothing)
        // Step 4: Length
        // Step 5: (nothing)
        // Step 6: Length, Sweep
        // Step 7: Envelope

        if frameSequencerStep % 2 == 0 {
            channel1.clockLength()
            channel2.clockLength()
            channel3.clockLength()
            channel4.clockLength()
        }

        if frameSequencerStep == 2 || frameSequencerStep == 6 {
            channel1.clockSweep()
        }

        if frameSequencerStep == 7 {
            channel1.clockEnvelope()
            channel2.clockEnvelope()
            channel4.clockEnvelope()
        }

        frameSequencerStep = (frameSequencerStep + 1) & 7
    }

    // MARK: - Scheduler Integration

    func registerHandlers() {
        guard let sched = scheduler else { return }

        sched.setHandler(for: .apuSample) { [weak self] scheduler in
            self?.generateSample()
            // Reschedule: cpuClock / sampleRate cycles between samples
            let interval = UInt64(cpuClockSpeed / APU.sampleRate)
            scheduler.schedule(.apuSample, after: interval)
        }

        sched.setHandler(for: .apuFrameSequencer) { [weak self] scheduler in
            self?.clockFrameSequencer()
            // 512Hz: cpu_clock / 512 = 32768 cycles
            scheduler.schedule(.apuFrameSequencer, after: 32768)
        }
    }

    func start() {
        guard let sched = scheduler else { return }
        let sampleInterval = UInt64(cpuClockSpeed / APU.sampleRate)
        sched.schedule(.apuSample, after: sampleInterval)
        sched.schedule(.apuFrameSequencer, after: 32768)
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(soundcntL); enc.write(soundcntH)
        enc.write(soundcntX); enc.write(soundbias)
        channel1.encodeState(&enc)
        channel2.encodeState(&enc)
        channel3.encodeState(&enc)
        channel4.encodeState(&enc)
        fifoA.encodeState(&enc)
        fifoB.encodeState(&enc)
        enc.write(fifoASample); enc.write(fifoBSample)
        enc.write(frameSequencerStep)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        soundcntL = try dec.readUInt16(); soundcntH = try dec.readUInt16()
        soundcntX = try dec.readUInt16(); soundbias = try dec.readUInt16()
        try channel1.decodeState(&dec)
        try channel2.decodeState(&dec)
        try channel3.decodeState(&dec)
        try channel4.decodeState(&dec)
        try fifoA.decodeState(&dec)
        try fifoB.decodeState(&dec)
        fifoASample = try dec.readInt16(); fifoBSample = try dec.readInt16()
        frameSequencerStep = try dec.readInt()
        writePos = 0; readPos = 0
    }
}

// MARK: - Square Wave Channel (PSG 1 & 2)

struct SquareChannel {
    let hasSweep: Bool
    var enabled = false

    init(hasSweep: Bool) {
        self.hasSweep = hasSweep
    }

    // Sweep (channel 1 only)
    private var sweepPeriod: Int = 0
    private var sweepShift: Int = 0
    private var sweepNegate: Bool = false
    private var sweepTimer: Int = 0
    private var sweepEnabled: Bool = false
    private var sweepShadowFreq: Int = 0

    // Duty / Length
    private var duty: Int = 0
    private var lengthCounter: Int = 0
    private var lengthEnabled: Bool = false

    // Envelope
    private var envelopeInitial: Int = 0
    private var envelopeDir: Int = 0 // 1=increase, -1=decrease
    private var envelopePeriod: Int = 0
    private var envelopeTimer: Int = 0
    private var currentVolume: Int = 0

    // Frequency
    private var frequency: Int = 0
    private var frequencyTimer: Int = 0
    private var dutyPos: Int = 0

    private static let dutyTable: [[Int]] = [
        [0,0,0,0,0,0,0,1], // 12.5%
        [1,0,0,0,0,0,0,1], // 25%
        [1,0,0,0,0,1,1,1], // 50%
        [0,1,1,1,1,1,1,0], // 75%
    ]

    func sample() -> Int {
        guard enabled && currentVolume > 0 else { return 0 }
        let output = Self.dutyTable[duty][dutyPos]
        return output * currentVolume * 2 - currentVolume
    }

    mutating func clockLength() {
        if lengthEnabled && lengthCounter > 0 {
            lengthCounter -= 1
            if lengthCounter == 0 { enabled = false }
        }
    }

    mutating func clockEnvelope() {
        guard envelopePeriod > 0 else { return }
        envelopeTimer -= 1
        if envelopeTimer <= 0 {
            envelopeTimer = envelopePeriod
            let newVol = currentVolume + envelopeDir
            if newVol >= 0 && newVol <= 15 {
                currentVolume = newVol
            }
        }
    }

    mutating func clockSweep() {
        guard hasSweep && sweepEnabled && sweepPeriod > 0 else { return }
        sweepTimer -= 1
        if sweepTimer <= 0 {
            sweepTimer = sweepPeriod
            let newFreq = calculateSweepFreq()
            if newFreq <= 2047 && sweepShift > 0 {
                sweepShadowFreq = newFreq
                frequency = newFreq
                // Check again for overflow
                if calculateSweepFreq() > 2047 {
                    enabled = false
                }
            } else if newFreq > 2047 {
                enabled = false
            }
        }
    }

    private func calculateSweepFreq() -> Int {
        let shifted = sweepShadowFreq >> sweepShift
        return sweepNegate ? sweepShadowFreq - shifted : sweepShadowFreq + shifted
    }

    // Register access
    func readNR10() -> UInt16 {
        UInt16(sweepPeriod << 4 | (sweepNegate ? 8 : 0) | sweepShift)
    }

    func readNR11_12() -> UInt16 {
        UInt16(duty << 6 | envelopeInitial << 12 | (envelopeDir > 0 ? 0x800 : 0) | envelopePeriod << 8)
    }

    func readNR13_14() -> UInt16 {
        UInt16((lengthEnabled ? 0x4000 : 0))
    }

    mutating func writeNR10(_ value: UInt16) {
        sweepPeriod = Int((value >> 4) & 7)
        sweepNegate = value & 8 != 0
        sweepShift = Int(value & 7)
    }

    mutating func writeNR11_12(_ value: UInt16) {
        duty = Int((value >> 6) & 3)
        lengthCounter = 64 - Int(value & 0x3F)
        envelopeInitial = Int((value >> 12) & 0xF)
        envelopeDir = value & 0x800 != 0 ? 1 : -1
        envelopePeriod = Int((value >> 8) & 7)
    }

    mutating func writeNR13_14(_ value: UInt16) {
        frequency = Int(value & 0x7FF)
        lengthEnabled = value & 0x4000 != 0

        if value & 0x8000 != 0 { // Trigger
            enabled = true
            if lengthCounter == 0 { lengthCounter = 64 }
            frequencyTimer = (2048 - frequency) * 4
            currentVolume = envelopeInitial
            envelopeTimer = envelopePeriod

            if hasSweep {
                sweepShadowFreq = frequency
                sweepTimer = sweepPeriod > 0 ? sweepPeriod : 8
                sweepEnabled = sweepPeriod > 0 || sweepShift > 0
                if sweepShift > 0 && calculateSweepFreq() > 2047 {
                    enabled = false
                }
            }

            if envelopeInitial == 0 && envelopeDir < 0 {
                enabled = false
            }
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(enabled)
        enc.write(sweepPeriod); enc.write(sweepShift); enc.write(sweepNegate)
        enc.write(sweepTimer); enc.write(sweepEnabled); enc.write(sweepShadowFreq)
        enc.write(duty); enc.write(lengthCounter); enc.write(lengthEnabled)
        enc.write(envelopeInitial); enc.write(envelopeDir); enc.write(envelopePeriod)
        enc.write(envelopeTimer); enc.write(currentVolume)
        enc.write(frequency); enc.write(frequencyTimer); enc.write(dutyPos)
    }

    mutating func decodeState(_ dec: inout SaveStateDecoder) throws {
        enabled = try dec.readBool()
        sweepPeriod = try dec.readInt(); sweepShift = try dec.readInt(); sweepNegate = try dec.readBool()
        sweepTimer = try dec.readInt(); sweepEnabled = try dec.readBool(); sweepShadowFreq = try dec.readInt()
        duty = try dec.readInt(); lengthCounter = try dec.readInt(); lengthEnabled = try dec.readBool()
        envelopeInitial = try dec.readInt(); envelopeDir = try dec.readInt(); envelopePeriod = try dec.readInt()
        envelopeTimer = try dec.readInt(); currentVolume = try dec.readInt()
        frequency = try dec.readInt(); frequencyTimer = try dec.readInt(); dutyPos = try dec.readInt()
    }
}

// MARK: - Wave Channel (PSG 3)

struct WaveChannel {
    var enabled = false

    private var dacEnabled = false
    private var lengthCounter: Int = 0
    private var lengthEnabled: Bool = false
    private var volumeShift: Int = 0
    private var frequency: Int = 0
    private var frequencyTimer: Int = 0
    private var samplePos: Int = 0
    private var dimension: Bool = false // false=32 samples, true=64 samples
    private var bankSelect: Int = 0

    /// 2 banks × 16 bytes = 32 bytes of wave RAM.
    var waveRAM = [UInt8](repeating: 0, count: 32)

    func sample() -> Int {
        guard enabled && dacEnabled else { return 0 }
        let bank = dimension ? 0 : bankSelect
        let byteIndex = bank * 16 + samplePos / 2
        let byte = waveRAM[byteIndex]
        let nibble = (samplePos & 1) == 0 ? Int(byte >> 4) : Int(byte & 0xF)

        if volumeShift == 0 { return 0 }
        let shifted = nibble >> (volumeShift - 1)
        return shifted * 2 - (nibble > 0 ? 1 : 0)
    }

    mutating func clockLength() {
        if lengthEnabled && lengthCounter > 0 {
            lengthCounter -= 1
            if lengthCounter == 0 { enabled = false }
        }
    }

    func readNR30() -> UInt16 {
        UInt16((dimension ? 0x20 : 0) | (bankSelect << 6) | (dacEnabled ? 0x80 : 0))
    }

    func readNR31_32() -> UInt16 {
        UInt16(volumeShift << 13)
    }

    func readNR33_34() -> UInt16 {
        UInt16(lengthEnabled ? 0x4000 : 0)
    }

    mutating func writeNR30(_ value: UInt16) {
        dimension = value & 0x20 != 0
        bankSelect = Int((value >> 6) & 1)
        dacEnabled = value & 0x80 != 0
        if !dacEnabled { enabled = false }
    }

    mutating func writeNR31_32(_ value: UInt16) {
        lengthCounter = 256 - Int(value & 0xFF)
        volumeShift = Int((value >> 13) & 3)
    }

    mutating func writeNR33_34(_ value: UInt16) {
        frequency = Int(value & 0x7FF)
        lengthEnabled = value & 0x4000 != 0

        if value & 0x8000 != 0 { // Trigger
            enabled = dacEnabled
            if lengthCounter == 0 { lengthCounter = 256 }
            frequencyTimer = (2048 - frequency) * 2
            samplePos = 0
        }
    }

    func readWaveRAM(_ reg: UInt32) -> UInt16 {
        let offset = Int(reg - 0x090)
        // Reading wave RAM reads the non-playing bank
        let bank = dimension ? 0 : (1 - bankSelect)
        let base = bank * 16 + offset
        if base + 1 < waveRAM.count {
            return UInt16(waveRAM[base]) | (UInt16(waveRAM[base + 1]) << 8)
        }
        return 0
    }

    mutating func writeWaveRAM(_ reg: UInt32, _ value: UInt16) {
        let offset = Int(reg - 0x090)
        let bank = dimension ? 0 : (1 - bankSelect)
        let base = bank * 16 + offset
        if base + 1 < waveRAM.count {
            waveRAM[base] = UInt8(value & 0xFF)
            waveRAM[base + 1] = UInt8(value >> 8)
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(enabled); enc.write(dacEnabled)
        enc.write(lengthCounter); enc.write(lengthEnabled)
        enc.write(volumeShift); enc.write(frequency)
        enc.write(frequencyTimer); enc.write(samplePos)
        enc.write(dimension); enc.write(bankSelect)
        enc.write(waveRAM)
    }

    mutating func decodeState(_ dec: inout SaveStateDecoder) throws {
        enabled = try dec.readBool(); dacEnabled = try dec.readBool()
        lengthCounter = try dec.readInt(); lengthEnabled = try dec.readBool()
        volumeShift = try dec.readInt(); frequency = try dec.readInt()
        frequencyTimer = try dec.readInt(); samplePos = try dec.readInt()
        dimension = try dec.readBool(); bankSelect = try dec.readInt()
        waveRAM = try dec.readBytes(32)
    }
}

// MARK: - Noise Channel (PSG 4)

struct NoiseChannel {
    var enabled = false

    private var lengthCounter: Int = 0
    private var lengthEnabled: Bool = false

    private var envelopeInitial: Int = 0
    private var envelopeDir: Int = 0
    private var envelopePeriod: Int = 0
    private var envelopeTimer: Int = 0
    private var currentVolume: Int = 0

    private var clockShift: Int = 0
    private var widthMode7bit: Bool = false
    private var divisorCode: Int = 0
    private var frequencyTimer: Int = 0

    /// Linear feedback shift register.
    private var lfsr: UInt16 = 0x7FFF

    private static let divisorTable: [Int] = [8, 16, 32, 48, 64, 80, 96, 112]

    func sample() -> Int {
        guard enabled && currentVolume > 0 else { return 0 }
        // Output is inverted bit 0 of LFSR
        let output = (~lfsr) & 1
        return Int(output) * currentVolume * 2 - currentVolume
    }

    mutating func clockLength() {
        if lengthEnabled && lengthCounter > 0 {
            lengthCounter -= 1
            if lengthCounter == 0 { enabled = false }
        }
    }

    mutating func clockEnvelope() {
        guard envelopePeriod > 0 else { return }
        envelopeTimer -= 1
        if envelopeTimer <= 0 {
            envelopeTimer = envelopePeriod
            let newVol = currentVolume + envelopeDir
            if newVol >= 0 && newVol <= 15 {
                currentVolume = newVol
            }
        }
    }

    func readNR41_42() -> UInt16 {
        UInt16(envelopeInitial << 12 | (envelopeDir > 0 ? 0x800 : 0) | envelopePeriod << 8)
    }

    func readNR43_44() -> UInt16 {
        UInt16(clockShift << 12 | (widthMode7bit ? 0x800 : 0) | divisorCode << 8
            | (lengthEnabled ? 0x4000 : 0))
    }

    mutating func writeNR41_42(_ value: UInt16) {
        lengthCounter = 64 - Int(value & 0x3F)
        envelopeInitial = Int((value >> 12) & 0xF)
        envelopeDir = value & 0x800 != 0 ? 1 : -1
        envelopePeriod = Int((value >> 8) & 7)
    }

    mutating func writeNR43_44(_ value: UInt16) {
        clockShift = Int((value >> 4) & 0xF)
        widthMode7bit = value & 8 != 0
        divisorCode = Int(value & 7)
        lengthEnabled = value & 0x4000 != 0

        if value & 0x8000 != 0 { // Trigger
            enabled = true
            if lengthCounter == 0 { lengthCounter = 64 }
            lfsr = 0x7FFF
            currentVolume = envelopeInitial
            envelopeTimer = envelopePeriod
            frequencyTimer = Self.divisorTable[divisorCode] << clockShift

            if envelopeInitial == 0 && envelopeDir < 0 {
                enabled = false
            }
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(enabled)
        enc.write(lengthCounter); enc.write(lengthEnabled)
        enc.write(envelopeInitial); enc.write(envelopeDir); enc.write(envelopePeriod)
        enc.write(envelopeTimer); enc.write(currentVolume)
        enc.write(clockShift); enc.write(widthMode7bit); enc.write(divisorCode)
        enc.write(frequencyTimer); enc.write(lfsr)
    }

    mutating func decodeState(_ dec: inout SaveStateDecoder) throws {
        enabled = try dec.readBool()
        lengthCounter = try dec.readInt(); lengthEnabled = try dec.readBool()
        envelopeInitial = try dec.readInt(); envelopeDir = try dec.readInt(); envelopePeriod = try dec.readInt()
        envelopeTimer = try dec.readInt(); currentVolume = try dec.readInt()
        clockShift = try dec.readInt(); widthMode7bit = try dec.readBool(); divisorCode = try dec.readInt()
        frequencyTimer = try dec.readInt(); lfsr = try dec.readUInt16()
    }
}

// MARK: - Sound FIFO

struct SoundFIFO {
    private var buffer = [UInt8](repeating: 0, count: 32)
    private var head = 0
    private var tail = 0
    private(set) var count = 0

    mutating func write(_ value: UInt8) {
        guard count < 32 else { return }
        buffer[tail] = value
        tail = (tail + 1) & 31
        count += 1
    }

    mutating func read() -> UInt8? {
        guard count > 0 else { return nil }
        let value = buffer[head]
        head = (head + 1) & 31
        count -= 1
        return value
    }

    mutating func reset() {
        head = 0
        tail = 0
        count = 0
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(buffer)
        enc.write(head); enc.write(tail); enc.write(count)
    }

    mutating func decodeState(_ dec: inout SaveStateDecoder) throws {
        buffer = try dec.readBytes(32)
        head = try dec.readInt(); tail = try dec.readInt(); count = try dec.readInt()
    }
}
