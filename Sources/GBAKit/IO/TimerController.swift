/// Timer Controller — manages 4 hardware timers (TM0-TM3).
///
/// Each timer has a 16-bit counter, reload value, and control register.
/// Timers count using the scheduler's event system rather than per-cycle updates.
/// The current counter value is computed on-demand from elapsed cycles.
final class TimerController {
    weak var scheduler: Scheduler?
    weak var interrupts: InterruptController?
    weak var apu: APU?

    /// Prescaler divisors indexed by the 2-bit prescaler field.
    static let prescalerDivisors: [UInt32] = [1, 64, 256, 1024]

    // MARK: - Timer State

    struct Timer {
        /// Reload value (written to TM*CNT_L).
        var reload: UInt16 = 0
        /// Internal counter value at the time the timer was last synchronized.
        var counter: UInt16 = 0
        /// Control register (TM*CNT_H).
        var control: UInt16 = 0
        /// Cycle at which the current counting period started.
        var startCycle: UInt64 = 0
        /// Whether the timer is currently running.
        var enabled: Bool { control & 0x80 != 0 }
        /// Prescaler selection (bits 0-1).
        var prescaler: Int { Int(control & 3) }
        /// Cascade (count-up) mode (bit 2).
        var cascade: Bool { control & 4 != 0 }
        /// IRQ on overflow (bit 6).
        var irqEnabled: Bool { control & 0x40 != 0 }
    }

    var timers = [Timer(), Timer(), Timer(), Timer()]

    // MARK: - Register I/O

    func read16(_ reg: UInt32) -> UInt16 {
        let timerIndex = Int((reg - 0x100) >> 2)
        let isControl = (reg & 2) != 0

        guard timerIndex >= 0 && timerIndex < 4 else { return 0 }

        if isControl {
            return timers[timerIndex].control
        } else {
            // Reading counter: compute current value from elapsed cycles
            return readCounter(timerIndex)
        }
    }

    func write16(_ reg: UInt32, _ value: UInt16) {
        let timerIndex = Int((reg - 0x100) >> 2)
        let isControl = (reg & 2) != 0

        guard timerIndex >= 0 && timerIndex < 4 else { return }

        if isControl {
            writeControl(timerIndex, value)
        } else {
            // Writing CNT_L sets the reload value (not the running counter)
            timers[timerIndex].reload = value
        }
    }

    // MARK: - Control Write

    private func writeControl(_ index: Int, _ value: UInt16) {
        let wasEnabled = timers[index].enabled
        let wasCascade = timers[index].cascade

        // Synchronize counter BEFORE changing control (need old config for calculation)
        if wasEnabled && !wasCascade {
            synchronizeCounter(index)
        }

        timers[index].control = value
        let nowEnabled = timers[index].enabled

        if !wasEnabled && nowEnabled {
            // Timer just enabled: load reload value into counter, start counting
            timers[index].counter = timers[index].reload
            timers[index].startCycle = scheduler?.currentCycle ?? 0

            if !timers[index].cascade {
                scheduleOverflow(index)
            }
        } else if wasEnabled && !nowEnabled {
            // Timer disabled: cancel scheduled event
            cancelOverflowEvent(index)
        } else if wasEnabled && nowEnabled {
            // Timer still enabled but config changed: reschedule
            timers[index].startCycle = scheduler?.currentCycle ?? 0
            cancelOverflowEvent(index)
            if !timers[index].cascade {
                scheduleOverflow(index)
            }
        }
    }

    // MARK: - Counter Read

    /// Read the current counter value, computing from elapsed cycles.
    func readCounter(_ index: Int) -> UInt16 {
        guard timers[index].enabled else { return timers[index].counter }
        if timers[index].cascade { return timers[index].counter }

        guard let sched = scheduler else { return timers[index].counter }

        let elapsed = sched.currentCycle - timers[index].startCycle
        let divisor = UInt64(TimerController.prescalerDivisors[timers[index].prescaler])
        let ticks = elapsed / divisor
        return timers[index].counter &+ UInt16(truncatingIfNeeded: ticks)
    }

    // MARK: - Overflow Scheduling

    /// Calculate when the timer will overflow and schedule the event.
    private func scheduleOverflow(_ index: Int) {
        guard let sched = scheduler else { return }
        guard timers[index].enabled && !timers[index].cascade else { return }

        let remaining = UInt64(0x10000) - UInt64(timers[index].counter)
        let divisor = UInt64(TimerController.prescalerDivisors[timers[index].prescaler])
        let cyclesUntilOverflow = remaining * divisor

        let eventType = timerEventType(index)
        sched.schedule(eventType, at: timers[index].startCycle + cyclesUntilOverflow)
    }

    private func cancelOverflowEvent(_ index: Int) {
        scheduler?.cancel(timerEventType(index))
    }

    private func timerEventType(_ index: Int) -> EventType {
        switch index {
        case 0: return .timer0Overflow
        case 1: return .timer1Overflow
        case 2: return .timer2Overflow
        case 3: return .timer3Overflow
        default: fatalError("Invalid timer index")
        }
    }

    /// Synchronize the counter from elapsed cycles (bring it up to date).
    private func synchronizeCounter(_ index: Int) {
        guard timers[index].enabled && !timers[index].cascade else { return }
        guard let sched = scheduler else { return }

        let elapsed = sched.currentCycle - timers[index].startCycle
        let divisor = UInt64(TimerController.prescalerDivisors[timers[index].prescaler])
        let ticks = elapsed / divisor
        timers[index].counter &+= UInt16(truncatingIfNeeded: ticks)
        timers[index].startCycle = sched.currentCycle
    }

    // MARK: - Overflow Handling

    /// Called by the scheduler when a timer overflow event fires.
    func handleOverflow(_ index: Int) {
        // Reload counter
        timers[index].counter = timers[index].reload
        timers[index].startCycle = scheduler?.currentCycle ?? 0

        // Request IRQ if enabled
        if timers[index].irqEnabled {
            interrupts?.requestInterrupt(InterruptController.timer(index))
        }

        // Notify APU for sound FIFO (timers 0 and 1 drive DirectSound)
        if index == 0 || index == 1 {
            apu?.onTimerOverflow(timerIndex: index)
        }

        // Cascade: increment next timer if it's in count-up mode
        if index < 3 && timers[index + 1].enabled && timers[index + 1].cascade {
            incrementCascade(index + 1)
        }

        // Reschedule if still enabled and not cascade
        if timers[index].enabled && !timers[index].cascade {
            scheduleOverflow(index)
        }
    }

    // MARK: - Cascade

    /// Increment a cascade timer by 1, handling overflow recursively.
    private func incrementCascade(_ index: Int) {
        let newValue = UInt32(timers[index].counter) + 1
        if newValue > 0xFFFF {
            // Cascade timer overflowed
            timers[index].counter = timers[index].reload

            if timers[index].irqEnabled {
                interrupts?.requestInterrupt(InterruptController.timer(index))
            }

            if index == 0 || index == 1 {
                apu?.onTimerOverflow(timerIndex: index)
            }

            // Chain to next timer
            if index < 3 && timers[index + 1].enabled && timers[index + 1].cascade {
                incrementCascade(index + 1)
            }
        } else {
            timers[index].counter = UInt16(newValue)
        }
    }

    // MARK: - Scheduler Event Registration

    /// Register timer overflow handlers with the scheduler.
    func registerHandlers() {
        guard let sched = scheduler else { return }
        for i in 0..<4 {
            let index = i
            sched.setHandler(for: timerEventType(i)) { [weak self] _ in
                self?.handleOverflow(index)
            }
        }
    }

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        for t in timers {
            enc.write(t.reload); enc.write(t.counter)
            enc.write(t.control); enc.write(t.startCycle)
        }
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        for i in 0..<4 {
            timers[i].reload = try dec.readUInt16()
            timers[i].counter = try dec.readUInt16()
            timers[i].control = try dec.readUInt16()
            timers[i].startCycle = try dec.readUInt64()
        }
    }
}
