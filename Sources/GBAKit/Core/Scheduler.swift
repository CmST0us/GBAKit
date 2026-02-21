/// Identifies the type of a scheduled event.
enum EventType: Int, CaseIterable {
    case ppuHBlank
    case ppuHBlankEnd
    case ppuVBlank
    case timer0Overflow
    case timer1Overflow
    case timer2Overflow
    case timer3Overflow
    case apuSample
    case apuFrameSequencer
    case dma
}

/// A single scheduled event.
struct Event {
    var type: EventType
    var cycle: UInt64
    var active: Bool
}

/// Event-driven scheduler that manages all subsystem timing.
///
/// The CPU runs freely until the next event fires. Events are stored in
/// a flat array indexed by `EventType` for O(1) lookup, with `nextEventCycle`
/// cached to avoid scanning on every CPU step.
final class Scheduler {
    /// Current master cycle count.
    private(set) var currentCycle: UInt64 = 0

    /// The cycle at which the next (soonest) event fires.
    private(set) var nextEventCycle: UInt64 = .max

    /// Flat array of events indexed by `EventType.rawValue`.
    private var events: [Event]

    /// Handlers invoked when an event fires.
    private var handlers: [((Scheduler) -> Void)?]

    // Debug counters
    nonisolated(unsafe) static var scheduleLogCount = 0
    nonisolated(unsafe) static var processLogCount = 0

    init() {
        let count = EventType.allCases.count
        events = (0..<count).map { i in
            Event(type: EventType(rawValue: i)!, cycle: .max, active: false)
        }
        handlers = Array(repeating: nil, count: count)
    }

    // MARK: - Event Management

    /// Register a handler for an event type.
    func setHandler(for type: EventType, handler: @escaping (Scheduler) -> Void) {
        handlers[type.rawValue] = handler
    }

    /// Schedule an event to fire at a specific cycle.
    func schedule(_ type: EventType, at cycle: UInt64) {
        events[type.rawValue].cycle = cycle
        events[type.rawValue].active = true
        if cycle < nextEventCycle {
            nextEventCycle = cycle
        }

        #if DEBUG
        Scheduler.scheduleLogCount += 1
        if Scheduler.scheduleLogCount <= 20 {
            print("[SCHED] schedule \(type) at cycle \(cycle) (current=\(currentCycle) delta=\(cycle - currentCycle))")
        }
        #endif
    }

    /// Schedule an event to fire after a number of cycles from now.
    func schedule(_ type: EventType, after cycles: UInt64) {
        schedule(type, at: currentCycle + cycles)
    }

    /// Cancel a pending event.
    func cancel(_ type: EventType) {
        events[type.rawValue].active = false
        events[type.rawValue].cycle = .max
        recalculateNextEvent()
    }

    /// Reschedule an event to a new cycle.
    func reschedule(_ type: EventType, at cycle: UInt64) {
        schedule(type, at: cycle)
    }

    /// Check whether an event is currently scheduled.
    func isScheduled(_ type: EventType) -> Bool {
        events[type.rawValue].active
    }

    /// Returns the cycle at which the given event is scheduled, or nil.
    func scheduledCycle(for type: EventType) -> UInt64? {
        let e = events[type.rawValue]
        return e.active ? e.cycle : nil
    }

    // MARK: - Cycle Tracking

    /// Advance the current cycle by the given amount.
    @inline(__always)
    func advance(cycles: UInt64) {
        currentCycle &+= cycles
    }

    /// Process all events that are due (currentCycle >= event.cycle).
    func processEvents() {
        while currentCycle >= nextEventCycle {
            // Find and fire all events at nextEventCycle
            var fired = false
            for i in 0..<events.count {
                if events[i].active && events[i].cycle <= currentCycle {
                    let eventType = EventType(rawValue: i)!
                    events[i].active = false
                    events[i].cycle = .max
                    fired = true

                    #if DEBUG
                    Scheduler.processLogCount += 1
                    if Scheduler.processLogCount <= 20 {
                        print("[SCHED] fire \(eventType) at cycle \(currentCycle)")
                    }
                    #endif

                    handlers[i]?(self)
                }
            }
            if !fired { break }
            recalculateNextEvent()
        }
    }

    /// Run until the target cycle, processing events along the way.
    /// Returns the remaining cycles the caller should execute.
    func cyclesToNextEvent() -> UInt64 {
        if nextEventCycle <= currentCycle { return 0 }
        return nextEventCycle - currentCycle
    }

    // MARK: - Internal

    // MARK: - Save State

    func encodeState(_ enc: inout SaveStateEncoder) {
        enc.write(currentCycle)
        let count = EventType.allCases.count
        enc.write(UInt32(count))
        for i in 0..<count {
            enc.write(events[i].active)
            enc.write(events[i].cycle)
        }
    }

    func decodeState(_ dec: inout SaveStateDecoder) throws {
        currentCycle = try dec.readUInt64()
        let count = Int(try dec.readUInt32())
        for i in 0..<min(count, events.count) {
            events[i].active = try dec.readBool()
            events[i].cycle = try dec.readUInt64()
        }
        recalculateNextEvent()
    }

    private func recalculateNextEvent() {
        var minCycle: UInt64 = .max
        for e in events where e.active {
            if e.cycle < minCycle {
                minCycle = e.cycle
            }
        }
        nextEventCycle = minCycle
    }
}
