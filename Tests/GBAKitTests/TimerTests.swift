import Testing
@testable import GBAKit

@Suite("Timer System")
struct TimerTests {

    private func makeTimerSystem() -> (TimerController, Scheduler, InterruptController) {
        let scheduler = Scheduler()
        let interrupts = InterruptController()
        let timers = TimerController()
        timers.scheduler = scheduler
        timers.interrupts = interrupts
        timers.registerHandlers()
        return (timers, scheduler, interrupts)
    }

    // MARK: - Basic Timer Setup

    @Test("Write reload value via CNT_L")
    func writeReload() {
        let (timers, _, _) = makeTimerSystem()
        timers.write16(0x100, 0xFF00) // TM0CNT_L = 0xFF00
        #expect(timers.timers[0].reload == 0xFF00)
    }

    @Test("Read control register")
    func readControl() {
        let (timers, _, _) = makeTimerSystem()
        timers.write16(0x102, 0x0080) // TM0CNT_H: enable
        #expect(timers.read16(0x102) == 0x0080)
    }

    @Test("Enable timer loads reload into counter")
    func enableLoadsReload() {
        let (timers, _, _) = makeTimerSystem()
        timers.write16(0x100, 0xFF00) // reload = 0xFF00
        timers.write16(0x102, 0x0080) // enable
        #expect(timers.readCounter(0) == 0xFF00)
    }

    // MARK: - Prescaler Counting

    @Test("Timer prescaler 1: counter increments each cycle")
    func prescaler1() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0x0000) // reload = 0
        timers.write16(0x102, 0x0080) // enable, prescaler = 1
        scheduler.advance(cycles: 100)
        #expect(timers.readCounter(0) == 100)
    }

    @Test("Timer prescaler 64: counter increments every 64 cycles")
    func prescaler64() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0x0000) // reload = 0
        timers.write16(0x102, 0x0081) // enable, prescaler = 64
        scheduler.advance(cycles: 640)
        #expect(timers.readCounter(0) == 10)
    }

    @Test("Timer prescaler 256: counter increments every 256 cycles")
    func prescaler256() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0x0000)
        timers.write16(0x102, 0x0082) // enable, prescaler = 256
        scheduler.advance(cycles: 2560)
        #expect(timers.readCounter(0) == 10)
    }

    // MARK: - Overflow

    @Test("Timer overflow reloads counter")
    func overflowReloads() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0xFF00) // reload = 0xFF00
        timers.write16(0x102, 0x0080) // enable, prescaler 1

        // 0x10000 - 0xFF00 = 256 cycles to overflow
        scheduler.advance(cycles: 256)
        scheduler.processEvents()

        // After overflow, counter should have been reloaded to 0xFF00
        #expect(timers.timers[0].counter == 0xFF00)
    }

    @Test("Timer overflow with IRQ enabled requests interrupt")
    func overflowIRQ() {
        let (timers, scheduler, interrupts) = makeTimerSystem()
        timers.write16(0x100, 0xFFFF) // reload = 0xFFFF
        timers.write16(0x102, 0x00C0) // enable + IRQ

        // 1 cycle to overflow from 0xFFFF
        scheduler.advance(cycles: 1)
        scheduler.processEvents()

        #expect(interrupts.interruptFlags & InterruptController.timer0 != 0)
    }

    @Test("Timer overflow reschedules for next overflow")
    func overflowReschedules() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0xFFFE) // reload = 0xFFFE
        timers.write16(0x102, 0x0080) // enable, prescaler 1

        // 2 cycles to first overflow
        scheduler.advance(cycles: 2)
        scheduler.processEvents()
        #expect(timers.timers[0].counter == 0xFFFE) // reloaded

        // 2 more cycles to second overflow
        scheduler.advance(cycles: 2)
        scheduler.processEvents()
        #expect(timers.timers[0].counter == 0xFFFE) // reloaded again
    }

    // MARK: - Cascade Mode

    @Test("Cascade timer increments on predecessor overflow")
    func cascadeIncrement() {
        let (timers, scheduler, _) = makeTimerSystem()
        // Timer 0: reload=0xFFFF, prescaler 1, enabled
        timers.write16(0x100, 0xFFFF)
        timers.write16(0x102, 0x0080)

        // Timer 1: reload=0, cascade mode, enabled
        timers.write16(0x104, 0x0000) // reload = 0
        timers.write16(0x106, 0x0084) // enable + cascade (bit 2)

        // Timer 0 overflows after 1 cycle, incrementing Timer 1
        scheduler.advance(cycles: 1)
        scheduler.processEvents()

        #expect(timers.timers[1].counter == 1)
    }

    @Test("Cascade chain: Timer 0 → Timer 1 → Timer 2")
    func cascadeChain() {
        let (timers, scheduler, _) = makeTimerSystem()
        // Timer 0: reload=0xFFFF, prescaler 1
        timers.write16(0x100, 0xFFFF)
        timers.write16(0x102, 0x0080)

        // Timer 1: reload=0xFFFF, cascade
        timers.write16(0x104, 0xFFFF)
        timers.write16(0x106, 0x0084)

        // Timer 2: reload=0, cascade
        timers.write16(0x108, 0x0000)
        timers.write16(0x10A, 0x0084)

        // Timer 0 overflow → Timer 1 to 0x0000 (reloaded 0xFFFF + 1 = overflow!)
        // Timer 1 overflow → Timer 2 increment
        scheduler.advance(cycles: 1)
        scheduler.processEvents()

        // Timer 1 was at 0xFFFF, increment overflows → reloads
        #expect(timers.timers[1].counter == 0xFFFF) // reloaded
        // Timer 2 was at 0, incremented by 1
        #expect(timers.timers[2].counter == 1)
    }

    // MARK: - Counter Read

    @Test("Read counter returns computed value without per-cycle update")
    func readCounterMidCount() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0x0000) // reload = 0
        timers.write16(0x102, 0x0080) // enable, prescaler 1
        scheduler.advance(cycles: 42)
        // Read via I/O register interface
        #expect(timers.read16(0x100) == 42)
    }

    @Test("Disabled timer returns last counter value")
    func disabledTimerRead() {
        let (timers, scheduler, _) = makeTimerSystem()
        timers.write16(0x100, 0x0000)
        timers.write16(0x102, 0x0080) // enable
        scheduler.advance(cycles: 50)

        // Disable
        timers.write16(0x102, 0x0000)
        scheduler.advance(cycles: 100) // more cycles pass

        // Should still read the value when disabled (50)
        #expect(timers.read16(0x100) == 50)
    }

    // MARK: - Timer Index Routing

    @Test("Different timer indices route correctly")
    func timerIndexRouting() {
        let (timers, _, _) = makeTimerSystem()
        timers.write16(0x100, 0x1111) // TM0 reload
        timers.write16(0x104, 0x2222) // TM1 reload
        timers.write16(0x108, 0x3333) // TM2 reload
        timers.write16(0x10C, 0x4444) // TM3 reload

        #expect(timers.timers[0].reload == 0x1111)
        #expect(timers.timers[1].reload == 0x2222)
        #expect(timers.timers[2].reload == 0x3333)
        #expect(timers.timers[3].reload == 0x4444)
    }
}
