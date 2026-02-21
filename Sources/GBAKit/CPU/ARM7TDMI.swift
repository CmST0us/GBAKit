/// ARM7TDMI CPU core.
///
/// Executes ARM and Thumb instruction sets using LUT-based decoding.
/// The CPU runs freely until the scheduler's next event.
final class ARM7TDMI {
    var regs = RegisterFile()
    let bus: Bus
    let scheduler: Scheduler

    weak var interrupts: InterruptController?

    /// Whether a BIOS HLE handler should intercept SWI.
    var biosHLE: ((ARM7TDMI, UInt8) -> Void)?

    /// Pipeline: stores the prefetched opcode.
    private var pipeline: [UInt32] = [0, 0]
    private var pipelineValid = false

    /// ARM instruction lookup table (4096 entries).
    var armLUT: [ARMHandler] = []

    /// Thumb instruction lookup table (1024 entries).
    var thumbLUT: [ThumbHandler] = []

    typealias ARMHandler = (ARM7TDMI, UInt32) -> Void
    typealias ThumbHandler = (ARM7TDMI, UInt16) -> Void

    /// Cycles consumed by the current instruction (accumulated, then flushed).
    var cyclesToAdd: UInt64 = 0

    // MARK: - Instruction Tracing (debug)
    nonisolated(unsafe) static var traceStep = 0
    nonisolated(unsafe) static var traceRing: [(pc: UInt32, op: UInt32, thumb: Bool)] = []
    nonisolated(unsafe) static var badPCReported = false

    // MARK: - Init

    init(bus: Bus, scheduler: Scheduler) {
        self.bus = bus
        self.scheduler = scheduler
        buildARMLUT()
        buildThumbLUT()
    }

    // MARK: - Execution

    // Debug counters
    nonisolated(unsafe) static var haltLoopCount: UInt64 = 0
    nonisolated(unsafe) static var haltLoopLogCount = 0

    /// Run until the given target cycle.
    func runUntil(_ targetCycle: UInt64) {
        let ints = interrupts!

        while scheduler.currentCycle < targetCycle {
            if ints.halted {
                #if DEBUG
                ARM7TDMI.haltLoopCount += 1
                if ARM7TDMI.haltLoopCount <= 5 || (ARM7TDMI.haltLoopLogCount < 10 && ARM7TDMI.haltLoopCount % 10000 == 0) {
                    ARM7TDMI.haltLoopLogCount += 1
                    print("[CPU] halt loop #\(ARM7TDMI.haltLoopCount) cycle=\(scheduler.currentCycle) target=\(targetCycle) nextEvent=\(scheduler.nextEventCycle) IE=0x\(String(ints.ie, radix:16)) IF=0x\(String(ints.interruptFlags, radix:16)) IME=\(ints.ime)")
                }
                #endif

                // Fast-forward to next event
                let remaining = scheduler.cyclesToNextEvent()
                if remaining > 0 {
                    scheduler.advance(cycles: remaining)
                }
                scheduler.processEvents()
                if ints.halted { continue }
            }

            // Check for pending IRQ
            if ints.hasPendingInterrupt() && !regs.cpsr.i {
                handleIRQ()
            }

            step()
            // Only call processEvents when we've reached the next event
            if scheduler.currentCycle >= scheduler.nextEventCycle {
                scheduler.processEvents()
            }
        }
    }

    /// Execute one instruction.
    func step() {
        cyclesToAdd = 0

        if regs.cpsr.t {
            stepThumb()
        } else {
            stepARM()
        }

        scheduler.advance(cycles: cyclesToAdd == 0 ? 1 : cyclesToAdd)
    }

    // MARK: - ARM Execution

    private func stepARM() {
        let pc = regs.pc &- 8 // Current instruction address
        bus.cpuPC = pc

        #if DEBUG
        // Detect bad PC before execution and dump recent history
        if pc >= 0x10000000 && !ARM7TDMI.badPCReported {
            ARM7TDMI.badPCReported = true
            print("[TRACE] *** BAD PC=0x\(String(pc, radix:16)) at ARM step #\(ARM7TDMI.traceStep) ***")
            print("[TRACE] Last \(ARM7TDMI.traceRing.count) instructions:")
            for entry in ARM7TDMI.traceRing {
                let mode = entry.thumb ? "T" : "A"
                print("[TRACE]   [\(mode)] PC=0x\(String(entry.pc, radix:16)) op=0x\(String(entry.op, radix:16))")
            }
        }
        #endif

        let opcode: UInt32
        if pipelineValid {
            opcode = pipeline[0]
            pipeline[0] = pipeline[1]
            pipeline[1] = bus.read32(regs.pc)  // fetch 2 instructions ahead (inst_addr + 8)
        } else {
            opcode = bus.read32(pc)
            pipeline[0] = bus.read32(pc &+ 4)
            pipeline[1] = bus.read32(pc &+ 8)
            pipelineValid = true
        }
        bus.openBusValue = opcode

        #if DEBUG
        // Trace: record in ring buffer + print first 150 steps
        ARM7TDMI.traceStep += 1
        if ARM7TDMI.traceStep <= 150 {
            print("[TRACE] #\(ARM7TDMI.traceStep) [ARM] PC=0x\(String(pc, radix:16)) op=0x\(String(opcode, radix:16)) R0=\(String(regs[0], radix:16)) R14=\(String(regs[14], radix:16))")
        }
        if ARM7TDMI.traceRing.count >= 32 { ARM7TDMI.traceRing.removeFirst() }
        ARM7TDMI.traceRing.append((pc: pc, op: opcode, thumb: false))
        #endif

        // Execute instruction BEFORE advancing PC
        // (so instructions read PC = inst_addr + 8, not inst_addr + 12)
        let cond = opcode >> 28
        if cond == 0xE || checkCondition(UInt8(cond)) {
            let index = Int((opcode >> 16) & 0xFF0 | (opcode >> 4) & 0xF)
            armLUT[index](self, opcode)
        }

        // Advance PC only if the instruction didn't branch
        // (flushPipeline sets pipelineValid = false and adjusts PC directly)
        if pipelineValid {
            regs.pc &+= 4
        }

        if cyclesToAdd == 0 { cyclesToAdd = 1 }
    }

    // MARK: - Thumb Execution

    private func stepThumb() {
        let pc = regs.pc &- 4 // Current instruction address
        bus.cpuPC = pc

        #if DEBUG
        // Detect bad PC before execution
        if pc >= 0x10000000 && !ARM7TDMI.badPCReported {
            ARM7TDMI.badPCReported = true
            print("[TRACE] *** BAD PC=0x\(String(pc, radix:16)) at THUMB step #\(ARM7TDMI.traceStep) ***")
            print("[TRACE] Last \(ARM7TDMI.traceRing.count) instructions:")
            for entry in ARM7TDMI.traceRing {
                let mode = entry.thumb ? "T" : "A"
                print("[TRACE]   [\(mode)] PC=0x\(String(entry.pc, radix:16)) op=0x\(String(entry.op, radix:16))")
            }
        }
        #endif

        let opcode: UInt16
        if pipelineValid {
            opcode = UInt16(truncatingIfNeeded: pipeline[0])
            pipeline[0] = UInt32(bus.read16(regs.pc &- 2))
            pipeline[1] = UInt32(bus.read16(regs.pc))
        } else {
            opcode = bus.read16(pc)
            pipeline[0] = UInt32(bus.read16(pc &+ 2))
            pipeline[1] = UInt32(bus.read16(pc &+ 4))
            pipelineValid = true
        }
        bus.openBusValue = UInt32(opcode)

        #if DEBUG
        // Trace: record in ring buffer + print first 150 steps
        ARM7TDMI.traceStep += 1
        if ARM7TDMI.traceStep <= 150 {
            print("[TRACE] #\(ARM7TDMI.traceStep) [THM] PC=0x\(String(pc, radix:16)) op=0x\(String(UInt32(opcode), radix:16)) R0=\(String(regs[0], radix:16)) R14=\(String(regs[14], radix:16))")
        }
        if ARM7TDMI.traceRing.count >= 32 { ARM7TDMI.traceRing.removeFirst() }
        ARM7TDMI.traceRing.append((pc: pc, op: UInt32(opcode), thumb: true))
        #endif

        // Execute instruction BEFORE advancing PC
        // (so instructions read PC = inst_addr + 4, not inst_addr + 6)
        let index = Int(opcode >> 6)
        thumbLUT[index](self, opcode)

        // Advance PC only if the instruction didn't branch
        if pipelineValid {
            regs.pc &+= 2
        }

        if cyclesToAdd == 0 { cyclesToAdd = 1 }
    }

    // MARK: - Pipeline

    /// Invalidate the pipeline without modifying PC (for test use).
    func invalidatePipeline() {
        pipelineValid = false
    }

    /// Flush the pipeline (on branch or PC write).
    func flushPipeline() {
        pipelineValid = false
        if regs.cpsr.t {
            regs.pc &= ~1
            regs.pc &+= 4
        } else {
            regs.pc &= ~3
            regs.pc &+= 8
        }
    }

    // MARK: - Condition Check

    @inline(__always)
    func checkCondition(_ cond: UInt8) -> Bool {
        switch cond {
        case 0x0: return regs.cpsr.z                               // EQ
        case 0x1: return !regs.cpsr.z                              // NE
        case 0x2: return regs.cpsr.c                               // CS
        case 0x3: return !regs.cpsr.c                              // CC
        case 0x4: return regs.cpsr.n                               // MI
        case 0x5: return !regs.cpsr.n                              // PL
        case 0x6: return regs.cpsr.v                               // VS
        case 0x7: return !regs.cpsr.v                              // VC
        case 0x8: return regs.cpsr.c && !regs.cpsr.z              // HI
        case 0x9: return !regs.cpsr.c || regs.cpsr.z              // LS
        case 0xA: return regs.cpsr.n == regs.cpsr.v               // GE
        case 0xB: return regs.cpsr.n != regs.cpsr.v               // LT
        case 0xC: return !regs.cpsr.z && regs.cpsr.n == regs.cpsr.v // GT
        case 0xD: return regs.cpsr.z || regs.cpsr.n != regs.cpsr.v  // LE
        case 0xE: return true                                      // AL
        default:  return false                                     // NV
        }
    }

    // MARK: - Exceptions

    func handleIRQ() {
        let returnAddr = regs.pc &- (regs.cpsr.t ? 0 : 4)
        let savedCPSR = regs.cpsr.rawValue

        regs.switchMode(to: .irq)
        regs.writeSPSR(savedCPSR)
        regs.lr = returnAddr
        regs.cpsr.i = true
        regs.cpsr.t = false
        regs.pc = 0x00000018
        flushPipeline()

        interrupts?.clearHalt()
    }

    func handleSWI(comment: UInt32) {
        if let hle = biosHLE, !bus.cpuPC.isInBIOS {
            hle(self, UInt8(comment))
            return
        }

        let returnAddr = regs.pc &- (regs.cpsr.t ? 2 : 4)
        let savedCPSR = regs.cpsr.rawValue

        regs.switchMode(to: .supervisor)
        regs.writeSPSR(savedCPSR)
        regs.lr = returnAddr
        regs.cpsr.i = true
        regs.cpsr.t = false
        regs.pc = 0x00000008
        flushPipeline()
    }

    func handleUndefined() {
        let returnAddr = regs.pc &- (regs.cpsr.t ? 2 : 4)
        let savedCPSR = regs.cpsr.rawValue

        regs.switchMode(to: .undefined)
        regs.writeSPSR(savedCPSR)
        regs.lr = returnAddr
        regs.cpsr.i = true
        regs.cpsr.t = false
        regs.pc = 0x00000004
        flushPipeline()
    }

    // MARK: - Flag Helpers

    /// Set N and Z flags from a 32-bit result.
    @inline(__always)
    func setNZ(_ result: UInt32) {
        regs.cpsr.n = result & 0x80000000 != 0
        regs.cpsr.z = result == 0
    }

    /// Add with carry, setting all flags.
    @inline(__always)
    func addWithFlags(_ a: UInt32, _ b: UInt32, carry: Bool = false) -> UInt32 {
        let c: UInt64 = carry ? 1 : 0
        let result64 = UInt64(a) &+ UInt64(b) &+ c
        let result = UInt32(truncatingIfNeeded: result64)
        regs.cpsr.n = result & 0x80000000 != 0
        regs.cpsr.z = result == 0
        regs.cpsr.c = result64 > 0xFFFFFFFF
        regs.cpsr.v = (~(a ^ b) & (a ^ result)) & 0x80000000 != 0
        return result
    }

    /// Subtract with borrow, setting all flags.
    @inline(__always)
    func subWithFlags(_ a: UInt32, _ b: UInt32, carry: Bool = true) -> UInt32 {
        return addWithFlags(a, ~b, carry: carry)
    }
}

// MARK: - Save State

extension ARM7TDMI {
    func encodeState(_ enc: inout SaveStateEncoder) {
        regs.encodeState(&enc)
        enc.write(pipeline)
        enc.write(pipelineValid)
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        try regs.decodeState(&dec)
        pipeline = try dec.readUInt32Array(2)
        pipelineValid = try dec.readBool()
    }
}

// MARK: - Helpers

private extension UInt32 {
    var isInBIOS: Bool { self < UInt32(biosSize) }
}
